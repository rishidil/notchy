import AppKit
import CoreBluetooth
import IOBluetooth

/// Paired Bluetooth devices, their battery levels, and connect/disconnect.
/// Battery levels come from IOKit (Apple keyboards/mice/trackpads) and system_profiler (AirPods & headphones).
final class BluetoothService: NSObject, ObservableObject {
    enum Kind: Equatable {
        case airpods, airpodsPro, airpodsMax, headphones, speaker, keyboard, mouse, trackpad, phone, controller, computer, other

        var symbol: String {
            switch self {
            case .airpods: "airpods"
            case .airpodsPro: "airpodspro"
            case .airpodsMax: "airpodsmax"
            case .headphones: "headphones"
            case .speaker: "hifispeaker.fill"
            case .keyboard: "keyboard.fill"
            case .mouse: "magicmouse.fill"
            case .trackpad: "hand.point.up.left.fill"
            case .phone: "iphone"
            case .controller: "gamecontroller.fill"
            case .computer: "laptopcomputer"
            case .other: "dot.radiowaves.left.and.right"
            }
        }
    }

    struct Battery: Equatable {
        var main: Int?
        var left: Int?
        var right: Int?
        var caseLevel: Int?
        var lowest: Int? { [main, left, right].compactMap { $0 }.min() }
        var isEmpty: Bool { main == nil && left == nil && right == nil && caseLevel == nil }
    }

    struct Device: Identifiable, Equatable {
        let id: String // address, "aa-bb-cc-dd-ee-ff"
        var name: String
        var isConnected: Bool
        var kind: Kind
        var battery: Battery?
        /// Whether the device says it's made by Apple (AirPods and Beats report Apple's vendor ID), whatever the user
        /// named it. Nil when its maker record couldn't be read, which isn't the same as "not Apple".
        var isAppleVendor: Bool?
        /// What the Bluetooth class of device says the audio gear is (never the name). Nil when the class is missing
        /// or doesn't say, which isn't the same as `.other`.
        var audioRole: AudioRole?
    }

    /// The part a piece of Bluetooth audio gear plays, from its class of device.
    enum AudioRole: Equatable {
        case headphones // headsets, hands-free, headphones, earbuds
        case speaker    // loudspeakers, portable and hi-fi audio
        case other      // not audio, or audio that isn't worn (car audio, set-top boxes...)
    }

    /// Bluetooth class of device: major 0x04 is Audio/Video, with the minor class below. Zero and 0x1F (uncategorized)
    /// mean the device didn't say, so the result is nil.
    /// Minor classes: 0x01 wearable headset, 0x02 hands-free, 0x06 headphones; 0x05 loudspeaker, 0x07 portable audio,
    /// 0x0A hi-fi audio, 0x0F video display and loudspeaker; everything else (including an unset minor) isn't worn.
    static func audioRole(major: Int, minor: Int) -> AudioRole? {
        switch major {
        case 0, 0x1F: return nil
        case 0x04:
            switch minor {
            case 0x00: return nil
            case 0x01, 0x02, 0x06: return .headphones
            case 0x05, 0x07, 0x0A, 0x0F: return .speaker
            default: return .other
            }
        default: return .other
        }
    }

    /// Builds a device from what the system reports: class of device, name and maker. The name only picks the icon (and
    /// is the ownership fallback when the class and the maker are both unknown); the class decides the role.
    static func makeDevice(id: String, name: String, isConnected: Bool, major: Int, minor: Int,
                           battery: Battery? = nil, isAppleVendor: Bool? = nil) -> Device {
        Device(id: id, name: name, isConnected: isConnected, kind: kind(name: name, major: major, minor: minor),
               battery: battery, isAppleVendor: isAppleVendor, audioRole: audioRole(major: major, minor: minor))
    }

    /// Apple's vendor ID in the Bluetooth Device ID record (Beats use it too). The record's source says whose
    /// numbering it is: 1 = Bluetooth SIG, 2 = USB-IF (Apple is 0x05AC there). Nil when the source isn't one we know,
    /// so the caller falls back to the device's name.
    static func isAppleVendor(id: Int, source: Int?) -> Bool? {
        switch source ?? 1 {
        case 1: return id == 0x004C
        case 2: return id == 0x05AC
        default: return nil
        }
    }

    @Published private(set) var devices: [Device] = []
    @Published private(set) var powerOn = true
    @Published private(set) var busy: Set<String> = []
    /// Fired when a device connects (after its battery level has been read). Returns whether the pop-up was shown (a device only counts as announced when it was).
    var onConnect: ((Device) -> Bool)?
    /// Fired the moment a new connection is seen (before `onConnect`, which waits for the battery level), so Notchy can
    /// make room for Apple's island announcing AirPods. The device is what's known so far.
    var onConnecting: ((Device) -> Void)?

    private var connectNote: IOBluetoothUserNotification?
    /// One disconnect registration per device: macOS reports the same connection more than once (and again on every
    /// reconnect), and unregistered extras would pile up and fire `deviceDisconnected` several times per disconnect.
    private var disconnectNotes: [String: IOBluetoothUserNotification] = [:]
    /// Announces each device at most once per ten minutes, however often it drops and rejoins.
    private var announcer = DeviceAnnouncer()
    private var batteries: [String: Battery] = [:]
    /// Vendor read from each device's Device ID record: true/false once known. Read once off the main thread.
    private var vendors: [String: Bool] = [:]
    private var vendorAsked: [String: Date] = [:]
    private var timer: Timer?
    private var startedAt = Date.distantFuture
    private(set) var isRunning = false
    private let queue = DispatchQueue(label: "notchisland.bluetooth")

    static var authorization: CBManagerAuthorization { CBManager.authorization }
    /// Published so the Bluetooth tab swaps its "Allow Bluetooth" message for the devices once the prompt is answered.
    @Published private(set) var needsPermission = false

    /// IOBluetooth asks for permission itself, and waits on the calling (main) thread until the prompt is answered: the
    /// whole notch froze on launch while it was up, or forever on a locked screen. So it only starts once the question
    /// has been decided; until then CoreBluetooth asks, without blocking (`requestAccess`).
    static func startsWithoutPrompt(_ authorization: CBManagerAuthorization) -> Bool { authorization != .notDetermined }

    /// Only the CoreBluetooth manager whose creation shows the permission prompt; released once it's answered.
    private var permissionRequest: CBCentralManager?
    /// Waiting for the answer to the Bluetooth prompt (Allow all's next step).
    private var accessAnswered: [() -> Void] = []

    private func finishAccessRequest() {
        permissionRequest = nil
        let waiting = accessAnswered
        accessAnswered = []
        waiting.forEach { $0() }
    }

    /// Starts if Bluetooth access has been decided; otherwise waits for `requestAccess` (the tab, Settings or Allow all).
    func start() {
        guard !isRunning, !isDemoMode else { return }
        guard Self.startsWithoutPrompt(Self.authorization) else {
            if !needsPermission { needsPermission = true }
            return
        }
        if needsPermission { needsPermission = false }
        isRunning = true
        startedAt = Date()
        connectNote = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(deviceConnected(_:device:)))
        reload()
        refreshBatteries(full: true)
        updateBatteryTimer()
    }

    /// The two-minute battery refresh is for the Bluetooth tab. "Devices connecting" alone only listens for connections
    /// (an event, free while idle): the connection itself refreshes that one device's battery before its pop-up.
    var pollsBatteries = false {
        didSet { if pollsBatteries != oldValue { updateBatteryTimer() } }
    }

    /// Whether the battery timer should be ticking: only while observing and the tab wants levels.
    static func runsBatteryTimer(isRunning: Bool, pollsBatteries: Bool) -> Bool { isRunning && pollsBatteries }

    private func updateBatteryTimer() {
        if Self.runsBatteryTimer(isRunning: isRunning, pollsBatteries: pollsBatteries) {
            guard timer == nil else { return }
            timer = Timer.every(120) { [weak self] _ in self?.refreshBatteries(full: false) }
        } else {
            timer?.invalidate()
            timer = nil
        }
    }

    /// Shows macOS's Bluetooth prompt without blocking, then starts once it's answered. Only for something the user
    /// did (the tab's Allow button, Settings → Permissions, Allow all).
    /// `then` runs once the question is answered (or right away if it already was), so Allow all asks one thing after
    /// another without blocking the main thread.
    func requestAccess(then done: (() -> Void)? = nil) {
        guard !isDemoMode else { done?(); return }
        guard !Self.startsWithoutPrompt(Self.authorization) else { start(); done?(); return }
        if let done { accessAnswered.append(done) }
        guard permissionRequest == nil else { return }
        permissionRequest = CBCentralManager(delegate: self, queue: .main,
                                             options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    func stop() {
        isRunning = false
        finishAccessRequest() // nothing waits on a prompt for a feature that was just turned off
        connectNote?.unregister()
        connectNote = nil
        disconnectNotes.values.forEach { $0.unregister() }
        disconnectNotes = [:]
        announcer.cancelChecks()
        timer?.invalidate()
        timer = nil
        // Off means no live readings: a Home battery tile must never keep showing the last AirPods level as current.
        if !devices.isEmpty { devices = [] }
    }

    /// Call when the Bluetooth tab is shown, to pick up AirPods battery levels.
    func refreshDetails() {
        guard isRunning else { return }
        reload()
        refreshBatteries(full: true)
    }

    func toggleConnection(_ device: Device) {
        guard !isDemoMode else { return } // sample devices: nothing to connect, and no reading the real ones
        guard !busy.contains(device.id) else { return }
        busy.insert(device.id)
        queue.async { [weak self] in
            if let d = IOBluetoothDevice(addressString: device.id) {
                if d.isConnected() { d.closeConnection() } else { d.openConnection() }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                self?.busy.remove(device.id)
                self?.reload()
                self?.refreshBatteries(full: true)
            }
        }
    }

    func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Notifications

    @objc private func deviceConnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        guard let address = device.addressString else { reload(); return }
        let id = Self.normalize(address)
        disconnectNotes[id]?.unregister() // replace, never add: one registration per device
        disconnectNotes[id] = device.register(forDisconnectNotification: self, selector: #selector(deviceDisconnected(_:device:)))
        reload()
        // Registration reports already-connected devices too (the first seconds after launch), and a device that just
        // dropped and rejoined (iPhones do, for Handoff) was already announced. Only a genuinely new connection waits
        // for its battery level, and it only counts as announced if it's still connected when the pop-up shows.
        guard announcer.connected(id, sinceLaunch: Date().timeIntervalSince(startedAt)) == .verify else { return }
        if let known = devices.first(where: { $0.id == id }) { onConnecting?(known) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            // Whose device this is decides whether Apple's island announces it, so a lookup that failed earlier is
            // tried once more before the pop-up decision. If the record is still missing, the pop-up goes ahead.
            self?.retryVendor(id: id) {
                self?.refreshBatteries(full: true) {
                    guard let self else { return }
                    self.reload() // the state now, not when it connected
                    let device = self.devices.first { $0.id == id && $0.isConnected }
                    guard self.announcer.verified(id, stillConnected: self.isRunning && device != nil), let device else { return }
                    if self.onConnect?(device) == true { self.announcer.shown(id) }
                }
            }
        }
    }

    @objc private func deviceDisconnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        note.unregister()
        if let address = device.addressString {
            let id = Self.normalize(address)
            if disconnectNotes[id] === note { disconnectNotes[id] = nil }
            announcer.disconnected(id)
        }
        reload()
    }

    // MARK: Reading state

    private func reload() {
        powerOn = IOBluetoothHostController.default()?.powerState == kBluetoothHCIPowerStateON
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        devices = paired.compactMap { d -> Device? in
            guard let address = d.addressString else { return nil }
            let id = Self.normalize(address)
            let name = d.name ?? d.nameOrAddress ?? "Unknown"
            requestVendor(id: id)
            return Self.makeDevice(id: id, name: name, isConnected: d.isConnected(),
                                   major: Int(d.deviceClassMajor), minor: Int(d.deviceClassMinor),
                                   battery: batteries[id], isAppleVendor: vendors[id])
        }
        .sorted { ($0.isConnected ? 0 : 1, $0.name.lowercased()) < ($1.isConnected ? 0 : 1, $1.name.lowercased()) }
    }

    /// Reads who made a device once, on the background queue (no polling). A device whose record isn't available yet
    /// is asked again at most every 30 s, and only when something else already reloaded the list.
    private func requestVendor(id: String) {
        guard vendors[id] == nil, Date().timeIntervalSince(vendorAsked[id] ?? .distantPast) > 30 else { return }
        vendorAsked[id] = Date()
        queue.async { [weak self] in
            guard let known = Self.readVendorIsApple(address: id) else { return }
            DispatchQueue.main.async {
                guard let self, self.vendors[id] != known else { return }
                self.vendors[id] = known
                self.devices = self.devices.map { var d = $0; if d.id == id { d.isAppleVendor = known }; return d }
            }
        }
    }

    /// A connection asks again for a record that wasn't there before (no 30 s limit; this runs once per genuine
    /// connection, never on a timer). A known vendor is kept as is. `then` runs on the main thread either way.
    private func retryVendor(id: String, then: @escaping () -> Void) {
        guard vendors[id] == nil else { then(); return }
        vendorAsked[id] = Date()
        queue.async { [weak self] in
            let known = Self.readVendorIsApple(address: id)
            DispatchQueue.main.async {
                if let self, let known, self.vendors[id] != known {
                    self.vendors[id] = known
                    self.devices = self.devices.map { var d = $0; if d.id == id { d.isAppleVendor = known }; return d }
                }
                then()
            }
        }
    }

    /// The public Device ID service record (0x1200): VendorID 0x0201, VendorIDSource 0x0205. Nil if the record isn't there.
    private static func readVendorIsApple(address: String) -> Bool? {
        guard let device = IOBluetoothDevice(addressString: address),
              let record = device.getServiceRecord(for: IOBluetoothSDPUUID(uuid16: 0x1200)),
              let vendor = record.getAttributeDataElement(0x0201)?.getNumberValue()?.intValue else { return nil }
        let source = record.getAttributeDataElement(0x0205)?.getNumberValue()?.intValue
        return isAppleVendor(id: vendor, source: source)
    }

    private func refreshBatteries(full: Bool, then: (() -> Void)? = nil) {
        queue.async { [weak self] in
            var found = Self.ioregBatteries()
            if full {
                for (k, v) in Self.profilerBatteries() { found[k] = v }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                for (k, v) in found { self.batteries[k] = v }
                self.devices = self.devices.map { var d = $0; d.battery = self.batteries[d.id]; return d }
                then?()
            }
        }
    }

    /// Apple HID devices (Magic Keyboard / Mouse / Trackpad) report BatteryPercent in the IORegistry.
    private static func ioregBatteries() -> [String: Battery] {
        guard let out = Shell.output("/usr/sbin/ioreg", ["-r", "-a", "-k", "BatteryPercent"]),
              let data = out.data(using: .utf8),
              let list = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [[String: Any]]
        else { return [:] }
        var result: [String: Battery] = [:]
        for item in list {
            guard let address = item["DeviceAddress"] as? String, let pct = item["BatteryPercent"] as? Int else { continue }
            result[normalize(address)] = Battery(main: pct)
        }
        return result
    }

    /// AirPods and other headphones only expose battery levels through system_profiler.
    private static func profilerBatteries() -> [String: Battery] {
        guard let out = Shell.output("/usr/sbin/system_profiler", ["SPBluetoothDataType", "-json"]),
              let data = out.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = json["SPBluetoothDataType"] as? [[String: Any]] else { return [:] }
        func pct(_ v: Any?) -> Int? {
            (v as? String).flatMap { Int($0.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)) }
        }
        var result: [String: Battery] = [:]
        for section in sections {
            for group in (section["device_connected"] as? [[String: Any]]) ?? [] {
                for (_, value) in group {
                    guard let info = value as? [String: Any], let address = info["device_address"] as? String else { continue }
                    let b = Battery(main: pct(info["device_batteryLevelMain"]), left: pct(info["device_batteryLevelLeft"]),
                                    right: pct(info["device_batteryLevelRight"]), caseLevel: pct(info["device_batteryLevelCase"]))
                    if !b.isEmpty { result[normalize(address)] = b }
                }
            }
        }
        return result
    }

    private static func normalize(_ address: String) -> String {
        address.lowercased().replacingOccurrences(of: ":", with: "-")
    }

    /// The icon: the name first (a Magic Mouse says so), then the class of device.
    static func kind(name: String, major: Int, minor: Int) -> Kind {
        let n = name.lowercased()
        if n.contains("airpods max") { return .airpodsMax }
        if n.contains("airpods pro") { return .airpodsPro }
        if n.contains("airpods") { return .airpods }
        if n.contains("trackpad") { return .trackpad }
        if n.contains("mouse") { return .mouse }
        if n.contains("keyboard") { return .keyboard }
        if n.contains("controller") || n.contains("dualsense") || n.contains("xbox") { return .controller }
        switch major {
        case 0x01: return .computer
        case 0x02: return .phone
        case 0x04:
            switch audioRole(major: major, minor: minor) {
            case .speaker: return .speaker
            case .other: return .other
            case .headphones, nil: return .headphones
            }
        case 0x05:
            if minor & 0x10 != 0 { return .keyboard }
            if minor & 0x20 != 0 { return .mouse }
            if minor & 0x0F == 0x01 || minor & 0x0F == 0x02 { return .controller }
            return .other
        default: return .other
        }
    }

    func applyDemo() {
        devices = [
            Device(id: "demo-1", name: "AirPods Pro", isConnected: true, kind: .airpodsPro,
                   battery: Battery(left: 84, right: 86, caseLevel: 62)),
            Device(id: "demo-2", name: "Magic Keyboard", isConnected: true, kind: .keyboard, battery: Battery(main: 71)),
            Device(id: "demo-3", name: "Magic Mouse", isConnected: true, kind: .mouse, battery: Battery(main: 38)),
            Device(id: "demo-4", name: "Studio Speaker", isConnected: false, kind: .speaker),
            Device(id: "demo-5", name: "Game Controller", isConnected: false, kind: .controller),
        ]
    }
}

extension BluetoothService: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central === permissionRequest, Self.startsWithoutPrompt(Self.authorization) else { return }
        start()
        finishAccessRequest()
    }
}
