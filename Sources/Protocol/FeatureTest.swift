import Foundation

/// One check of the guided test in Diagnostics. Titles and labels are English
/// localisation keys: shown through `L()`, reported to GitHub in English.
struct FeatureTest: Identifiable {
    enum Kind: String {
        case battery, volume, anc, ambient, adaptive, ancLevel, ambientLevel, voiceDetect, ancOneEarbud
        case equalizer, customEqualizer, balance, sidetone, gamingMode, pauseMedia, inEarCalls
        case gestures, tap, doubleTap, tripleTap, hold, swipe, callsDoubleTap, callsHold, lighting
        case touchHold, touchHoldModes, edgeVolume, seamless, neckStretch, find
    }
    struct Step {
        let label: String
        let commands: [BudsCommand]
        init(_ label: String, _ commands: BudsCommand...) { self.label = label; self.commands = commands }
    }

    let kind: Kind
    let title: String
    var hint: String?
    /// Empty for values the app only reads.
    var steps: [Step] = []
    var id: String { kind.rawValue }

    /// Everything that can be tested on `m`.
    static func all(for m: BudsModel) -> [FeatureTest] {
        let reading = "Check that the value in the app is correct."
        let call = "Test during a call."
        var tests = [FeatureTest(kind: .battery, title: "Battery", hint: reading),
                     FeatureTest(kind: .volume, title: "Earbud volume", hint: reading)]
        func add(_ kind: Kind, _ title: String, hint: String? = nil, _ steps: Step...) {
            tests.append(FeatureTest(kind: kind, title: title, hint: hint, steps: steps))
        }
        func toggle(_ feature: Feature, _ kind: Kind, _ title: String, hint: String? = nil, _ command: (Bool) -> BudsCommand) {
            if m.has(feature) { add(kind, title, hint: hint, Step("On", command(true)), Step("Off", command(false))) }
        }
        func noise(_ mode: NoiseMode, _ kind: Kind, _ title: String) {
            if m.noiseModes.contains(mode) { add(kind, title, Step("On", .noise(mode)), Step("Off", .noise(.off))) }
        }
        noise(.anc, .anc, "ANC")
        noise(.ambient, .ambient, "Ambient")
        noise(.adaptive, .adaptive, "Adaptive")
        if m.has(.ancLevel) {
            add(.ancLevel, "Cancelling strength",
                Step("Low", .noise(.anc), .ancLevel(0, levels: m.ancLevels)),
                Step("High", .noise(.anc), .ancLevel(m.ancLevels - 1, levels: m.ancLevels)))
        }
        if m.has(.ambientLevel) {
            add(.ambientLevel, "Ambient volume",
                Step("Low", .noise(.ambient), .ambientLevel(0, levels: m.ambientLevels)),
                Step("High", .noise(.ambient), .ambientLevel(m.ambientLevels - 1, levels: m.ambientLevels)))
        }
        toggle(.voiceDetect, .voiceDetect, "Voice detect", BudsCommand.voiceDetect)
        toggle(.ancOneEarbud, .ancOneEarbud, "With one earbud") { .ancOneEarbud($0, padded: m.paddedAncOneEarbud) }
        if m.has(.equalizer) {
            add(.equalizer, "Equalizer", Step("Bass boost", .equalizer(1)), Step("Treble boost", .equalizer(5)))
        }
        if m.has(.customEqualizer) {
            let bass = [10, 10, 10, 0, 0, 0, -10, -10, -10]
            add(.customEqualizer, "Custom",
                Step("Bass boost", .customEqualizer(bass), .equalizer(BudsCommand.customPreset)),
                Step("Treble boost", .customEqualizer(bass.reversed()), .equalizer(BudsCommand.customPreset)))
        }
        if m.has(.balance) { add(.balance, "Balance", Step("Left", .balance(0)), Step("Right", .balance(32))) }
        toggle(.sidetone, .sidetone, "Ambient sound during calls", hint: call, BudsCommand.sidetone)
        toggle(.gamingMode, .gamingMode, "Game mode", BudsCommand.gamingMode)
        toggle(.inEarDetection, .pauseMedia, "Pause when removed", BudsCommand.pauseMediaOnRemove)
        toggle(.inEarDetection, .inEarCalls, "Calls to earbuds", hint: call, BudsCommand.inEarCalls)
        if m.has(.touchLock) {
            func gesture(_ kind: Kind, _ title: String, hint: String? = nil, _ key: WritableKeyPath<TouchSettings, Bool>) {
                toggle(.touchLock, kind, title, hint: hint) { on in
                    var t = TouchSettings()
                    t[keyPath: key] = on
                    return .touch(t, layout: m.touchLayout)
                }
            }
            gesture(.gestures, "Gestures", \.enabled)
            if m.touchLayout != .single {
                gesture(.tap, "Pinch", \.tap)
                gesture(.doubleTap, "Double pinch", \.doubleTap)
                gesture(.tripleTap, "Triple pinch", \.tripleTap)
                if m.touchLayout == .advanced { gesture(.hold, "Pinch and hold", \.hold) }
                if m.touchLayout == .advancedLighting { gesture(.swipe, "Swipe", \.swipe) }
                gesture(.callsDoubleTap, "Double pinch", hint: call, \.callsDoubleTap)
                gesture(.callsHold, "Pinch and hold", hint: call, \.callsHold)
            }
        }
        if m.has(.lighting) {
            var steady = TouchSettings(), breathing = TouchSettings()
            steady.lighting = 1; breathing.lighting = 3
            add(.lighting, "Lights", Step("Steady", .touch(steady, layout: m.touchLayout)),
                Step("Breathing", .touch(breathing, layout: m.touchLayout)))
        }
        if m.has(.touchHold) {
            add(.touchHold, "Pinch and hold actions", Step("Noise control", .touchHold(left: 2, right: 2)),
                Step("Volume", .touchHold(left: 3, right: 3)))
            if m.noiseModes.count > 2 {
                add(.touchHoldModes, "Switches between", hint: "Then pinch and hold an earbud.",
                    Step("Off + ANC", .touchHold(left: 2, right: 2), .touchHoldNoiseModes(left: [.off, .anc], right: [.off, .anc], for: m)),
                    Step("Off + Ambient", .touchHold(left: 2, right: 2), .touchHoldNoiseModes(left: [.off, .ambient], right: [.off, .ambient], for: m)))
            }
        }
        toggle(.edgeVolume, .edgeVolume, "Double-tap edge for volume", BudsCommand.edgeVolume)
        toggle(.seamless, .seamless, "Seamless switching", BudsCommand.seamless)
        toggle(.neckStretch, .neckStretch, "Neck stretch reminder", BudsCommand.neckStretch)
        if m.has(.findMyBuds) {
            add(.find, "Find earbuds", hint: "Take the earbuds out of your ears first – the sound is loud.",
                Step("Start", .find(true)), Step("Stop", .find(false)))
        }
        return tests
    }

    /// GitHub issue text, one line per test. The id tells apart tests that share a title.
    static func report(_ m: BudsModel, modelNumber: String?, firmware: String?, results: [String: Bool]) -> String {
        let lines = all(for: m).map { t -> String in
            let mark = results[t.id].map { $0 ? "✅" : "❌" } ?? "▫️"
            return "\(mark) \(t.title) (\(t.id))"
        }
        return "**\(m.name)** \(modelNumber ?? "-") fw \(firmware ?? "-")\n✅ works, ❌ doesn't work, ▫️ not tested\n\n" + lines.joined(separator: "\n")
    }
}
