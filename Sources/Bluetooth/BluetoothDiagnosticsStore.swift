import AVFAudio
import Combine
import CoreBluetooth
import Foundation

struct BluetoothDiagnosticDevice: Identifiable, Equatable {
    var device: NearbyDevice
    var manufacturer: Data?
    var advertisement: [String: String]
    var id: UUID { device.id }
}

struct BluetoothDiagnosticService: Identifiable, Equatable {
    let id: Int
    let uuid: String
    let characteristics: [Characteristic]?

    struct Characteristic: Identifiable, Equatable {
        let id: Int
        let uuid: String
        let properties: [String]
    }
}

final class BluetoothDiagnosticsStore: ObservableObject {
    @Published private(set) var managerState = "Unknown"
    @Published private(set) var authorization = "Not determined"
    @Published private(set) var scan = "Stopped"
    @Published private(set) var bluetoothAudioOutput: String?
    @Published private(set) var devices: [BluetoothDiagnosticDevice] = []
    @Published private(set) var gattDevice: UUID?
    @Published private(set) var lastGattDevice: UUID?
    @Published private(set) var services: [BluetoothDiagnosticService] = []

    var capturing = false
    private var discovered: [UUID: NearbyDevice] = [:]
    private var advertisements: [UUID: [String: Any]] = [:]

    func updateCentral(state: CBManagerState, authorization: CBManagerAuthorization, scan: String) {
        let stateText: String
        switch state {
        case .unknown: stateText = "Unknown"
        case .resetting: stateText = "Resetting"
        case .unsupported: stateText = "Unsupported"
        case .unauthorized: stateText = "Unauthorized"
        case .poweredOff: stateText = "Powered off"
        case .poweredOn: stateText = "Powered on"
        @unknown default: stateText = "Unknown"
        }
        let authorizationText: String
        switch authorization {
        case .notDetermined: authorizationText = "Not determined"
        case .restricted: authorizationText = "Restricted"
        case .denied: authorizationText = "Denied"
        case .allowedAlways: authorizationText = "Allowed"
        @unknown default: authorizationText = "Unknown"
        }
        if managerState != stateText { managerState = stateText }
        if self.authorization != authorizationText { self.authorization = authorizationText }
        if self.scan != scan { self.scan = scan }
    }

    func record(_ device: NearbyDevice, advertisement: [String: Any] = [:]) {
        guard capturing else { return }
        discovered[device.id] = device
        if !advertisement.isEmpty {
            advertisements[device.id, default: [:]].merge(advertisement) { _, latest in latest }
        }
    }

    func publishDevices() {
        guard capturing else { return }
        let snapshot = discovered.values.map { device in
            let fields = advertisements[device.id] ?? [:]
            return BluetoothDiagnosticDevice(device: device,
                                             manufacturer: fields[CBAdvertisementDataManufacturerDataKey] as? Data,
                                             advertisement: fields.mapValues(Self.describe))
        }.sorted { ($0.device.name, $0.id.uuidString) < ($1.device.name, $1.id.uuidString) }
        if devices != snapshot { devices = snapshot }
    }

    func refreshAudioOutput() {
        // Read the route without configuring or activating the audio session.
        let bluetooth = AVAudioSession.sharedInstance().currentRoute.outputs.filter {
            [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE].contains($0.portType)
        }
        let routes = bluetooth.map { "\($0.portName) (\($0.portType.rawValue))" }
        let value = routes.isEmpty ? nil : routes.joined(separator: ", ")
        if bluetoothAudioOutput != value { bluetoothAudioOutput = value }
    }

    func clearCapture() {
        discovered.removeAll()
        advertisements.removeAll()
        devices = []
    }

    func beginGatt(for id: UUID) {
        if gattDevice != id { gattDevice = id }
    }

    func clearGatt() {
        if gattDevice != nil { gattDevice = nil }
    }

    func recordGatt(_ peripheral: CBPeripheral) {
        let snapshot = (peripheral.services ?? []).enumerated().map { index, service in
            let characteristics = service.characteristics?.enumerated().map { offset, characteristic in
                BluetoothDiagnosticService.Characteristic(id: offset, uuid: characteristic.uuid.uuidString,
                                                         properties: Self.describe(characteristic.properties))
            }
            return BluetoothDiagnosticService(id: index, uuid: service.uuid.uuidString, characteristics: characteristics)
        }
        if lastGattDevice != peripheral.identifier { lastGattDevice = peripheral.identifier }
        if services != snapshot { services = snapshot }
    }

    func export(connectionLog: String) -> String {
        var lines = [
            "Pinna Bluetooth Diagnostics",
            "iOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "CBCentralManager: \(managerState) / \(authorization) / \(scan)",
            "Current Bluetooth audio output: \(bluetoothAudioOutput ?? "-")",
            "",
            "Devices reported by Core Bluetooth"
        ]
        for entry in devices {
            let device = entry.device
            lines.append("\(device.name) [\(device.id)] · \(device.rssi == 0 ? "RSSI unavailable" : "\(device.rssi) dBm") · \(connectabilityText(device.connectable)) · \(device.lastSeen.formatted(.iso8601))")
            if let company = AdvertisementDecoder.manufacturerID(entry.manufacturer) {
                lines.append("  Manufacturer ID = \(String(format: "0x%04X", Int(company)))")
            }
            for key in entry.advertisement.keys.sorted() {
                lines.append("  \(key) = \(entry.advertisement[key] ?? "")")
            }
        }
        if let lastGattDevice {
            lines.append(contentsOf: ["", "Last GATT inventory for \(lastGattDevice)"])
            for service in services {
                lines.append("  Service \(service.uuid)")
                for characteristic in service.characteristics ?? [] {
                    lines.append("    \(characteristic.uuid) [\(characteristic.properties.joined(separator: ", "))]")
                }
            }
        }
        lines.append(contentsOf: ["", "Connection and packet log", connectionLog])
        return lines.joined(separator: "\n")
    }

    func connectabilityText(_ connectable: Bool?) -> String {
        guard let connectable else { return "Connectable status unknown" }
        return connectable ? "Connectable" : "Advertising only"
    }

    private static func describe(_ value: Any) -> String {
        switch value {
        case let data as Data: return BudsFrame.hex(data)
        case let uuid as CBUUID: return uuid.uuidString
        case let fields as [CBUUID: Data]:
            return fields.map { "\($0.key.uuidString)=\(BudsFrame.hex($0.value))" }.sorted().joined(separator: ", ")
        case let elements as [Any]: return elements.map(describe).joined(separator: ", ")
        default: return String(describing: value)
        }
    }

    private static func describe(_ properties: CBCharacteristicProperties) -> [String] {
        let known: [(CBCharacteristicProperties, String)] = [
            (.read, "Read"), (.write, "Write"), (.writeWithoutResponse, "Write without response"),
            (.notify, "Notify"), (.indicate, "Indicate"), (.broadcast, "Broadcast"),
            (.authenticatedSignedWrites, "Authenticated signed writes"), (.extendedProperties, "Extended properties"),
            (.notifyEncryptionRequired, "Notify with encryption"), (.indicateEncryptionRequired, "Indicate with encryption")
        ]
        return known.compactMap { properties.contains($0.0) ? $0.1 : nil }
    }
}
