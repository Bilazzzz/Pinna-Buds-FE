import SwiftUI
import UniformTypeIdentifiers

struct BluetoothDiagnosticsView: View {
    @EnvironmentObject private var buds: BudsController

    var body: some View {
        BluetoothDiagnosticsContent(diagnostics: buds.diagnostics)
    }
}

private struct BluetoothDiagnosticsContent: View {
    @EnvironmentObject private var buds: BudsController
    @ObservedObject var diagnostics: BluetoothDiagnosticsStore
    @State private var export = BluetoothLogDocument()
    @State private var exporting = false
    @State private var exportError: String?

    var body: some View {
        SettingsPage(title: L("Bluetooth Diagnostics"), needsBuds: false) {
            GlassSection(title: L("Status"), symbol: "antenna.radiowaves.left.and.right") {
                InfoRow(title: "CBCentralManager", value: L(diagnostics.managerState))
                RowDivider()
                InfoRow(title: L("Bluetooth permission"), value: L(diagnostics.authorization))
                RowDivider()
                InfoRow(title: L("Scan"), value: L(diagnostics.scan))
                RowDivider()
                InfoRow(title: L("Current audio output"), value: diagnostics.bluetoothAudioOutput ?? L("No Bluetooth audio output"))
                if buds.controlCheck != .idle {
                    RowDivider()
                    InfoRow(title: L("Control channel"), value: buds.controlCheck == .checking
                            ? L("Checking Bluetooth control…") : L("No compatible control channel found"))
                }
                if buds.model.id == "budsfe" { samsungDiagnostics }
                if let error = buds.lastError {
                    RowDivider()
                    InfoRow(title: L("Last error"), value: error)
                }
            }

            GlassSection(title: L("Devices reported by Core Bluetooth"), symbol: "dot.radiowaves.left.and.right") {
                if diagnostics.devices.isEmpty {
                    Text(L("No devices reported yet.")).foregroundStyle(.secondary).padding(16)
                }
                ForEach(diagnostics.devices) { entry in
                    deviceRow(entry)
                    if entry.id != diagnostics.devices.last?.id { RowDivider() }
                }
            }

            GlassSection(title: L("GATT services and characteristics"), symbol: "list.bullet.indent") {
                if let id = diagnostics.lastGattDevice {
                    InfoRow(title: L("Last GATT inventory"), value: id.uuidString)
                } else {
                    Text(L("Services appear after a GATT connection.")).foregroundStyle(.secondary).padding(16)
                }
                if diagnostics.lastGattDevice != nil && diagnostics.services.isEmpty {
                    Text(L("No services reported.")).foregroundStyle(.secondary).padding(16)
                }
                ForEach(diagnostics.services) { service in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(service.uuid).font(.footnote.monospaced().bold())
                        if let characteristics = service.characteristics {
                            if characteristics.isEmpty {
                                Text(L("No characteristics reported.")).foregroundStyle(.secondary)
                            }
                            ForEach(characteristics) { characteristic in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(characteristic.uuid).font(.caption.monospaced())
                                    Text(characteristic.properties.map { L($0) }.joined(separator: ", "))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        } else {
                            Text(L("Characteristics pending")).foregroundStyle(.secondary)
                        }
                    }
                    .font(.caption)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .textSelection(.enabled)
                    if service.id != diagnostics.services.last?.id { RowDivider() }
                }
            }

            GlassSection(title: L("Connection and packet log"), symbol: "list.bullet.rectangle") {
                Button {
                    buds.refreshNearby()
                    export = BluetoothLogDocument(text: diagnostics.export(connectionLog: buds.logText))
                    exporting = true
                } label: {
                    Label(L("Export log"), systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                }
                .glassButton()
                .padding(12)
                RowDivider()
                VStack(alignment: .leading, spacing: 4) {
                    if buds.log.isEmpty { Text(L("Empty so far.")).foregroundStyle(.secondary) }
                    ForEach(buds.log.suffix(80).reversed()) { line in
                        Text("\(line.date.formatted(date: .omitted, time: .standard))  \(line.text)")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .font(.caption2.monospaced())
                .padding(12)
                .textSelection(.enabled)
            }
        }
        .task {
            diagnostics.clearCapture()
            buds.captureDiagnostics(true)
            defer { buds.captureDiagnostics(false) }
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 1_000_000_000) }
                catch { break }
                buds.refreshNearby()
            }
        }
        .fileExporter(isPresented: $exporting, document: export, contentType: .plainText,
                      defaultFilename: "Pinna-Bluetooth-Diagnostics.txt") { result in
            if case .failure(let error) = result { exportError = error.localizedDescription }
        }
        .alert(L("Log export failed"), isPresented: Binding(
            get: { exportError != nil },
            set: { if !$0 { exportError = nil } }
        )) {
            Button(L("Close"), role: .cancel) { exportError = nil }
        } message: {
            Text(exportError ?? "")
        }
    }

    @ViewBuilder
    private var samsungDiagnostics: some View {
        if buds.canProbeFE {
            RowDivider()
            Button { buds.probeFEReply() } label: {
                Label(L("Request Samsung version"), systemImage: "waveform")
            }
            .disabled(buds.feProbeResult == "Waiting for Samsung reply…")
            .padding(12)
        }
        if let result = buds.feProbeResult {
            RowDivider()
            InfoRow(title: L("Samsung probe result"), value: L(result))
        }
        if let preset = buds.feReportedEqualizer {
            RowDivider()
            let names = EqualizerPresets.list(for: buds.model)
            InfoRow(title: L("Equalizer reported by earbuds"),
                    value: names.indices.contains(preset) ? names[preset].0 : String(preset))
        }
    }

    private func deviceRow(_ entry: BluetoothDiagnosticDevice) -> some View {
        let device = entry.device
        return DisclosureGroup {
            VStack(alignment: .leading, spacing: 8) {
                Text(device.id.uuidString).font(.caption.monospaced())
                InfoRow(title: L("Connectable status"), value: L(diagnostics.connectabilityText(device.connectable)))
                if let manufacturer = entry.manufacturer {
                    if let company = AdvertisementDecoder.manufacturerID(manufacturer) {
                        Text("\(L("Manufacturer ID")) \(String(format: "0x%04X", Int(company)))")
                    }
                    Text(L("Manufacturer Data"))
                    Text(BudsFrame.hex(manufacturer)).font(.caption.monospaced())
                }
                Text(L("Advertising Data")).fontWeight(.semibold)
                if entry.advertisement.isEmpty {
                    Text(L("No advertisement received.")).foregroundStyle(.secondary)
                }
                ForEach(entry.advertisement.keys.sorted(), id: \.self) { key in
                    Text("\(key) = \(entry.advertisement[key] ?? "")").font(.caption.monospaced())
                }
                if diagnostics.gattDevice != entry.id && (device.connectable != false || device.connectedToPhone) {
                    Button { buds.selectNearbyDevice(entry.id) } label: {
                        Label(L("Select and discover GATT"), systemImage: "link")
                    }
                    .glassButton()
                    .disabled(Date().timeIntervalSince(device.lastSeen) >= 30 && !device.connectedToPhone)
                }
            }
            .font(.footnote)
            .padding(.top, 8)
            .textSelection(.enabled)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(device.name).fontWeight(.medium)
                Text([device.rssi == 0 ? nil : "\(device.rssi) dBm",
                      device.connectedToPhone ? L("Connected to iPhone") : L(diagnostics.connectabilityText(device.connectable))]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(14)
    }
}

private struct BluetoothLogDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }
    var text = ""

    init(text: String = "") { self.text = text }

    init(configuration: ReadConfiguration) throws {
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
