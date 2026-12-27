import AppKit
import ApplicationServices
import AudioToolbox
import CoreAudio

// MARK: - Volume (CoreAudio)

final class VolumeController: ObservableObject {
    @Published private(set) var volume: Float = 0
    @Published private(set) var muted = false
    /// Fired when volume/mute changes (not when the output device switches).
    var onChange: (() -> Void)?

    private var device = AudioDeviceID(kAudioObjectUnknown)
    private var volumeAddr = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    private var muteAddr = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    private var defaultDeviceAddr = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)

    private lazy var valueListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.valuesChanged() }
    private lazy var deviceListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.attach() }

    /// `readsMac: false` (demo mode, test fixtures): a fixed sample level that the HUD and sliders change in memory only;
    /// the Mac's volume is never read or set.
    private let readsMac: Bool
    static let sample: Float = 0.6

    init(readsMac: Bool = true) {
        self.readsMac = readsMac
        guard readsMac else { volume = Self.sample; return }
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defaultDeviceAddr, .main, deviceListener)
        attach()
    }

    private func attach() {
        if device != kAudioObjectUnknown {
            AudioObjectRemovePropertyListenerBlock(device, &volumeAddr, .main, valueListener)
            AudioObjectRemovePropertyListenerBlock(device, &muteAddr, .main, valueListener)
        }
        var id = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &defaultDeviceAddr, 0, nil, &size, &id)
        device = id
        AudioObjectAddPropertyListenerBlock(device, &volumeAddr, .main, valueListener)
        AudioObjectAddPropertyListenerBlock(device, &muteAddr, .main, valueListener)
        read()
    }

    private func read() {
        var v = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        if AudioObjectGetPropertyData(device, &volumeAddr, 0, nil, &size, &v) == noErr { volume = v }
        var m = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        muted = AudioObjectGetPropertyData(device, &muteAddr, 0, nil, &size, &m) == noErr && m != 0
    }

    private func valuesChanged() {
        let (oldVolume, oldMuted) = (volume, muted)
        read()
        if abs(oldVolume - volume) > 0.001 || oldMuted != muted { onChange?() }
    }

    var canSetVolume: Bool {
        guard readsMac else { return true }
        var settable: DarwinBoolean = false
        return AudioObjectIsPropertySettable(device, &volumeAddr, &settable) == noErr && settable.boolValue
    }

    func setVolume(_ v: Float) {
        var value = Float32(min(max(v, 0), 1))
        if readsMac { AudioObjectSetPropertyData(device, &volumeAddr, 0, nil, UInt32(MemoryLayout<Float32>.size), &value) }
        volume = value
        if muted && value > 0 { setMuted(false) }
    }

    func setMuted(_ m: Bool) {
        var value = UInt32(m ? 1 : 0)
        if readsMac { AudioObjectSetPropertyData(device, &muteAddr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) }
        muted = m
    }

    func toggleMute() { setMuted(!muted) }

    /// Matches the system: 16 steps, or 64 with ⌥⇧.
    func step(up: Bool, fine: Bool) {
        let s: Float = fine ? 1 / 64 : 1 / 16
        let current = muted && up ? 0 : volume
        setVolume(((current / s).rounded() + (up ? 1 : -1)) * s)
    }
}

// MARK: - Brightness (private DisplayServices framework)

final class BrightnessController: ObservableObject {
    @Published private(set) var level: Float = 0
    var onChange: (() -> Void)?

    private typealias GetFn = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (UInt32, Float) -> Int32
    private typealias RegisterFn = @convention(c) (UInt32, UnsafeRawPointer?, CFNotificationCallback) -> Int32
    private let getFn: GetFn?
    private let setFn: SetFn?
    private var displayID: CGDirectDisplayID = CGMainDisplayID()
    private var timer: Timer?
    /// DisplayServices tells us about changes on the built-in display (an event, no permission needed); the poll is then
    /// only a slow backstop.
    private var notified = false
    private var notifiedDisplay: CGDirectDisplayID = 0
    private var unregister: (@convention(c) (UInt32, UnsafeRawPointer?) -> Int32)?
    private var step = BrightnessStep()

    var canSet: Bool { !readsMac || (setFn != nil && read() != nil) }

    /// `readsMac: false` (demo mode, test fixtures): a fixed sample level that sliders change in memory only; the
    /// display's brightness is never read, polled or set.
    private let readsMac: Bool
    static let sample: Float = 0.7

    init(readsMac: Bool = true) {
        self.readsMac = readsMac
        guard readsMac else {
            getFn = nil
            setFn = nil
            level = Self.sample
            return
        }
        let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
        getFn = handle.flatMap { dlsym($0, "DisplayServicesGetBrightness") }.map { unsafeBitCast($0, to: GetFn.self) }
        setFn = handle.flatMap { dlsym($0, "DisplayServicesSetBrightness") }.map { unsafeBitCast($0, to: SetFn.self) }
        resolveDisplay()
        level = read() ?? 0
        // There's no public change notification. DisplayServices has a private one (about 10 ms after a change); if it
        // isn't there, poll cheaply (~100µs per read).
        if let register = handle.flatMap({ dlsym($0, "DisplayServicesRegisterForBrightnessChangeNotifications") })
            .map({ unsafeBitCast($0, to: RegisterFn.self) }) {
            notified = register(displayID, Unmanaged.passUnretained(self).toOpaque()) { _, observer, _, _, _ in
                guard let observer else { return }
                let controller = Unmanaged<BrightnessController>.fromOpaque(observer).takeUnretainedValue()
                if Thread.isMainThread { controller.changeNotified() } else { DispatchQueue.main.async { controller.changeNotified() } }
            } == 0
            notifiedDisplay = displayID
            unregister = handle.flatMap { dlsym($0, "DisplayServicesUnregisterForBrightnessChangeNotifications") }
                .map { unsafeBitCast($0, to: (@convention(c) (UInt32, UnsafeRawPointer?) -> Int32).self) }
        }
        setPollInterval(0.5)
    }

    deinit {
        timer?.invalidate()
        if notified { _ = unregister?(notifiedDisplay, Unmanaged.passUnretained(self).toOpaque()) }
    }

    /// DisplayServices reported a change. A key press or a slider moves brightness by a step; auto-brightness drifts
    /// slowly, and doesn't count (`BrightnessStep`).
    private func changeNotified() {
        guard let b = read() else { return }
        let old = level
        guard abs(b - old) > 0.0005 else { return }
        level = b
        if step.notice(old: old, new: b, at: ProcessInfo.processInfo.systemUptime) {
            history = [b]
            onChange?()
        }
    }

    private func resolveDisplay() {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &count)
        displayID = ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 } ?? CGMainDisplayID()
    }

    private func read() -> Float? {
        guard let getFn else { return nil }
        var b: Float = 0
        return getFn(displayID, &b) == 0 ? b : nil
    }

    private var history: [Float] = []

    /// How often to re-read brightness. Fast (0.5s) only when we rely on it to notice key presses;
    /// slow (2s) when our key tap already handles the keys and this only keeps the slider in sync.
    func setPollInterval(_ seconds: TimeInterval) {
        guard readsMac else { return }
        timer?.invalidate()
        timer = Timer.every(notified ? max(seconds, 2) : seconds) { [weak self] _ in self?.poll() }
    }

    private func poll() {
        guard let b = read() else { resolveDisplay(); return }
        history.append(b)
        if history.count > 4 { history.removeFirst() }
        guard abs(b - level) > 0.0005 else { return }
        level = b
        // Brightness keys move ~6% per press (animated over a few hundred ms). Compare against the
        // reading ~0.75s ago so key presses register but slow auto-brightness drift doesn't.
        if let old = history.first, abs(b - old) >= 0.025 {
            history = [b]
            onChange?()
        }
    }

    func set(_ value: Float) {
        let v = min(max(value, 0), 1)
        guard readsMac else { level = v; return }
        guard let setFn else { return }
        _ = setFn(displayID, v)
        level = v
        history = [v]
    }

    func step(up: Bool, fine: Bool) {
        let s: Float = fine ? 1 / 64 : 1 / 16
        let current = read() ?? level
        let target = min(max(((current / s).rounded() + (up ? 1 : -1)) * s, 0), 1)
        guard readsMac else { level = target; return }
        guard let setFn else { return }
        _ = setFn(displayID, target)
        level = target
        history = [target]
    }
}

/// Tells a brightness step (a key, a slider: about 6% at once) from auto-brightness drift (a slow fade), for change
/// notifications that can arrive many times per step.
struct BrightnessStep {
    /// A step moves brightness at least this much within `window`.
    static let threshold: Float = 0.025
    static let window: TimeInterval = 1
    private var anchor: (level: Float, at: TimeInterval)?

    /// Brightness went from `old` to `new`. True if that's a step.
    mutating func notice(old: Float, new: Float, at now: TimeInterval) -> Bool {
        if anchor == nil || now - anchor!.at > Self.window { anchor = (old, now) }
        guard let anchor, abs(new - anchor.level) >= Self.threshold else { return false }
        self.anchor = (new, now)
        return true
    }
}

// MARK: - Media key interception (to replace the system HUD)

final class MediaKeyTap {
    enum Key { case volumeUp, volumeDown, mute, brightnessUp, brightnessDown }

    /// Return true if the key was handled (it is then swallowed so the system HUD doesn't appear).
    var handler: ((_ key: Key, _ fine: Bool, _ isDown: Bool, _ isRepeat: Bool) -> Bool)?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func requestTrust() {
        guard !isDemoMode else { return } // the demo asks for nothing
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
    }

    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        guard Self.isTrusted else { return false }
        let mask = CGEventMask(1 << 14) // NX_SYSDEFINED
        guard let t = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                return Unmanaged<MediaKeyTap>.fromOpaque(refcon).takeUnretainedValue().handle(type, event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        tap = t
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        return true
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return pass
        }
        guard type.rawValue == 14, let ns = NSEvent(cgEvent: event), ns.type == .systemDefined,
              ns.subtype.rawValue == 8 else { return pass }
        let code = (ns.data1 & 0xFFFF_0000) >> 16
        let flags = ns.data1 & 0xFFFF
        let isDown = (flags & 0xFF00) >> 8 == 0xA
        let isRepeat = flags & 0x1 == 1
        let key: Key
        switch code {
        case 0: key = .volumeUp
        case 1: key = .volumeDown
        case 7: key = .mute
        case 2: key = .brightnessUp
        case 3: key = .brightnessDown
        default: return pass
        }
        let fine = ns.modifierFlags.contains(.option) && ns.modifierFlags.contains(.shift)
        return handler?(key, fine, isDown, isRepeat) == true ? nil : pass
    }
}
