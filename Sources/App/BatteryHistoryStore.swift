import Foundation

/// Battery history for the last 14 days, kept in a file on this iPhone only.
/// Fed by `BudsController` on every battery change (also in the background).
final class BatteryHistoryStore: ObservableObject {
    static let shared = BatteryHistoryStore()

    @Published private(set) var samples: [BatterySample] = []
    @Published private(set) var left: BatteryEstimate?
    @Published private(set) var right: BatteryEstimate?

    private let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("battery-history.json")
    private let io = DispatchQueue(label: "pinna.battery-history", qos: .utility)

    private init() {
        if let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([BatterySample].self, from: data) {
            samples = saved
        }
        update()
    }

    /// Time until the first earbud runs out; nil while charging or without enough data.
    var timeLeft: TimeInterval? {
        let estimates = [left, right].compactMap { $0 }
        guard !estimates.contains(where: \.charging) else { return nil }
        return estimates.compactMap(\.remaining).min()
    }

    /// How long a full charge lasts at the recent drain, averaged over both earbuds.
    var fullCharge: TimeInterval? {
        let rates = [left, right].compactMap { $0?.drainPerHour }
        guard !rates.isEmpty else { return nil }
        return 100 / (rates.reduce(0, +) / Double(rates.count)) * 3600
    }

    func record(_ b: BatteryLevels, now: Date = Date()) {
        let s = BatterySample(time: now, left: b.left, right: b.right, caseLevel: b.caseLevel)
        guard BatteryStats.shouldRecord(s, after: samples.last) else { return }
        samples.append(s)
        if let first = samples.first, now.timeIntervalSince(first.time) > BatteryStats.keep {
            samples.removeAll { now.timeIntervalSince($0.time) > BatteryStats.keep }
        }
        update()
        let snapshot = samples, file = url
        io.async {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? JSONEncoder().encode(snapshot).write(to: file, options: .atomic)
        }
    }

    func clear() {
        samples = []
        update()
        let file = url
        io.async { try? FileManager.default.removeItem(at: file) }
    }

    private func update() {
        left = BatteryStats.estimate(samples, .left)
        right = BatteryStats.estimate(samples, .right)
    }
}
