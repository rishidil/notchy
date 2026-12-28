import Foundation
import Testing
@testable import NotchIsland

@Suite("Battery tile")
struct BatteryTileTests {
    /// The Battery tile told its devices apart by name, so two devices with the same name (two pairs of "AirPods", or a
    /// Bluetooth device named "This Mac") had the same ID and SwiftUI could draw one of them twice and drop the other.
    /// Sweeps every mix of names: each device the tile lists is its own.
    @Test func twoDevicesWithTheSameNameBothShow() {
        let names = ["AirPods", "AirPods", "This Mac", "Magic Mouse", ""]
        for mask in 1..<(1 << names.count) {
            let devices = names.indices.filter { mask & (1 << $0) != 0 }.map { i in
                BluetoothService.makeDevice(id: "aa-bb-cc-dd-ee-0\(i)", name: names[i], isConnected: true, major: 4, minor: 6,
                                            battery: .init(main: 10 * (i + 1)))
            }
            for mac in [nil, (level: 80, charging: false, onAC: false)] as [(level: Int, charging: Bool, onAC: Bool)?] {
                let shown = BatteryTile.devices(mac: mac, bluetooth: devices)
                #expect(shown.count == devices.count + (mac == nil ? 0 : 1))
                #expect(Set(shown.map(\.id)).count == shown.count, "IDs repeat: \(shown.map(\.name))")
            }
        }
    }
}
