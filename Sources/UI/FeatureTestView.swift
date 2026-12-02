import SwiftUI

/// Guided test of every feature, reported to GitHub so a model can be marked verified.
struct FeatureTestView: View {
    @EnvironmentObject private var buds: BudsController
    @EnvironmentObject private var store: SettingsStore
    // shortcut: results last only while this screen is open; store them if people lose long tests.
    @State private var results: [String: Bool] = [:]
    /// Tests that changed something on the earbuds and weren't put back yet.
    @State private var changed: Set<FeatureTest.Kind> = []
    @State private var copied = false

    var body: some View {
        let tests = FeatureTest.all(for: buds.model)
        SettingsPage(title: L("Test earbuds")) {
            GlassSection(title: buds.model.name, symbol: "checklist",
                         footer: L("Tap a button, check whether the earbuds react, then mark the result. The app then sends back the settings it shows. Skip what you can't check.")) {
                InfoRow(title: L("Tested"), value: "\(results.count) / \(tests.count)")
                ForEach(tests) { test in
                    RowDivider()
                    row(test)
                }
            }
            GlassSection(title: L("Results"), symbol: "paperplane",
                         footer: L("The issue opens in your browser so you can check it before sending. It is public and includes the log with the name of your earbuds.")) {
                if let url = AppInfo.issueURL(log: buds.logText, title: "Test: \(buds.model.name)", intro: report, lines: 15) {
                    Link(destination: url) {
                        Label(L("Send results to GitHub"), systemImage: "paperplane")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(16)
                    .disabled(results.isEmpty)
                    RowDivider()
                }
                Button {
                    UIPasteboard.general.string = report + "\n\n```\n" + buds.logText + "\n```"
                    copied = true
                    Haptics.tap()
                } label: {
                    Label(copied ? L("Copied") : L("Copy"), systemImage: "doc.on.doc")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(16)
            }
        }
        .onValueChange(of: buds.model) { _ in results = [:]; changed = [] }
        .onDisappear { for kind in changed { restore(kind) } }
    }

    private var report: String {
        FeatureTest.report(buds.model, modelNumber: buds.modelNumber, firmware: buds.firmware, results: results)
    }

    private func row(_ test: FeatureTest) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L(test.title)).font(.subheadline.weight(.semibold))
            if let hint = test.hint { Text(L(hint)).font(.caption).foregroundStyle(.secondary) }
            if !test.steps.isEmpty {
                HStack(spacing: 8) {
                    ForEach(test.steps, id: \.label) { step in
                        Button { run(step, of: test) } label: {
                            Text(L(step.label)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
                        }
                        .glassButton()
                        .disabled(!buds.canControl)
                    }
                }
            }
            Picker(L(test.title), selection: result(test)) {
                Text(L("Not tested")).tag(Bool?.none)
                Text(L("Works")).tag(Bool?.some(true))
                Text(L("Doesn't work")).tag(Bool?.some(false))
            }
            .pickerStyle(.segmented)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func run(_ step: FeatureTest.Step, of test: FeatureTest) {
        for command in step.commands where buds.send(command) { changed.insert(test.kind) }
        Haptics.tap()
    }

    private func result(_ test: FeatureTest) -> Binding<Bool?> {
        Binding(get: { results[test.id] }, set: { value in
            results[test.id] = value
            copied = false
            if value != nil, changed.contains(test.kind), restore(test.kind) { changed.remove(test.kind) }
        })
    }

    /// Sends what the app shows for this feature; true if everything was sent.
    @discardableResult
    private func restore(_ kind: FeatureTest.Kind) -> Bool {
        let v = store.values, m = buds.model
        let noise = BudsCommand.noise(v.noiseMode ?? .off)
        let commands: [BudsCommand]
        switch kind {
        case .battery, .volume: commands = []
        case .anc, .ambient, .adaptive: commands = [noise]
        case .ancLevel: commands = [.ancLevel(v.ancLevel, levels: m.ancLevels), noise]
        case .ambientLevel: commands = [.ambientLevel(v.ambientLevel, levels: m.ambientLevels), noise]
        case .voiceDetect: commands = [.voiceDetect(v.voiceDetect)]
        case .ancOneEarbud: commands = [.ancOneEarbud(v.ancOneEarbud, padded: m.paddedAncOneEarbud)]
        case .equalizer, .customEqualizer:
            let curve: [BudsCommand] = m.has(.customEqualizer) ? [.customEqualizer(store.customBands)] : []
            let preset = !m.has(.customEqualizer) && v.equalizer == BudsCommand.customPreset ? 0 : v.equalizer
            commands = curve + [BudsCommand.equalizer(preset)]
        case .balance: commands = [.balance(v.balance)]
        case .sidetone: commands = [.sidetone(v.sidetone)]
        case .gamingMode: commands = [.gamingMode(v.gamingMode)]
        case .pauseMedia: commands = [.pauseMediaOnRemove(v.pauseMediaOnRemove)]
        case .inEarCalls: commands = [.inEarCalls(v.inEarCalls)]
        case .gestures, .tap, .doubleTap, .tripleTap, .hold, .swipe, .callsDoubleTap, .callsHold, .lighting:
            commands = [.touch(v.touch, layout: m.touchLayout)]
        case .touchHold: commands = [.touchHold(left: v.holdLeft, right: v.holdRight)]
        case .touchHoldModes:
            commands = [.touchHoldNoiseModes(left: store.holdModes(left: true), right: store.holdModes(left: false), for: m),
                        .touchHold(left: v.holdLeft, right: v.holdRight)]
        case .edgeVolume: commands = [.edgeVolume(v.edgeVolume)]
        case .seamless: commands = [.seamless(v.seamless)]
        case .neckStretch: commands = [.neckStretch(v.neckStretch)]
        case .find: commands = [.find(false)]
        }
        return commands.reduce(true) { ok, command in buds.send(command) && ok }
    }
}
