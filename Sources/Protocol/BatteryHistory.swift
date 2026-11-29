import Foundation

enum BatteryPart: String, CaseIterable {
    case left, right, caseLevel
}

/// One battery reading in the local history. Stored compactly as
/// `[seconds since 1970, left, right, case]`, -1 meaning unknown.
struct BatterySample: Equatable, Codable {
    var time: Date
    var left: Int?
    var right: Int?
    var caseLevel: Int?

    init(time: Date, left: Int?, right: Int?, caseLevel: Int?) {
        self.time = time; self.left = left; self.right = right; self.caseLevel = caseLevel
    }

    func level(_ part: BatteryPart) -> Int? {
        switch part {
        case .left: return left
        case .right: return right
        case .caseLevel: return caseLevel
        }
    }

    var isEmpty: Bool { left == nil && right == nil && caseLevel == nil }

    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        let t = try c.decode(Int.self), l = try c.decode(Int.self), r = try c.decode(Int.self), k = try c.decode(Int.self)
        self.init(time: Date(timeIntervalSince1970: TimeInterval(t)),
                  left: l < 0 ? nil : l, right: r < 0 ? nil : r, caseLevel: k < 0 ? nil : k)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(Int(time.timeIntervalSince1970))
        for v in [left, right, caseLevel] { try c.encode(v ?? -1) }
    }
}

/// What the history says about one earbud right now.
struct BatteryEstimate: Equatable {
    var level: Int
    /// Recent drain in % per hour; nil until there is enough data.
    var drainPerHour: Double?
    /// The last change was a rise: the earbud is in the case.
    var charging: Bool

    var remaining: TimeInterval? {
        guard !charging, let drainPerHour else { return nil }
        return Double(level) / drainPerHour * 3600
    }
}

enum BatteryStats {
    /// Longer without a reading means the earbuds were away (or the case closed).
    static let gap: TimeInterval = 30 * 60
    /// Unchanged values are still written this often, so a gap means "away", not "no change".
    static let heartbeat: TimeInterval = 10 * 60
    static let keep: TimeInterval = 14 * 86400

    static func shouldRecord(_ s: BatterySample, after last: BatterySample?) -> Bool {
        guard !s.isEmpty else { return false }
        guard let last else { return true }
        // Whole seconds apart: the file keeps whole seconds and the chart keys points by time.
        guard s.time.timeIntervalSince(last.time) >= 1 else { return false }
        let same = BatteryPart.allCases.allSatisfy { s.level($0) == last.level($0) }
        return !same || s.time.timeIntervalSince(last.time) >= heartbeat
    }

    typealias Point = (time: Date, level: Int)

    /// Unbroken stretches of one part's level: a missing value or a gap starts a new one.
    static func runs(_ samples: [BatterySample], _ part: BatteryPart) -> [[Point]] {
        var result: [[Point]] = [], current: [Point] = []
        for s in samples {
            guard let level = s.level(part) else {
                if !current.isEmpty { result.append(current); current = [] }
                continue
            }
            if let last = current.last, s.time.timeIntervalSince(last.time) > gap { result.append(current); current = [] }
            current.append((s.time, level))
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    /// Recent drain in % per hour, from the newest discharges back until 40 % of drop
    /// is covered. Timed from the first to the last 1 % step of each discharge, so time
    /// at 100 % in the open case or a pause before the next step doesn't dilute it.
    static func drainPerHour(_ samples: [BatterySample], _ part: BatteryPart) -> Double? {
        var drop = 0, time: TimeInterval = 0
        outer: for run in runs(samples, part).reversed() {
            // A rise (charging) splits a run into separate discharges.
            var discharges: [[Point]] = [[]]
            for (i, p) in run.enumerated() {
                if i > 0, p.level > run[i - 1].level { discharges.append([]) }
                if i > 0, p.level < run[i - 1].level { discharges[discharges.count - 1].append(p) }
            }
            for steps in discharges.reversed() {
                guard let first = steps.first, let last = steps.last, last.time > first.time else { continue }
                drop += first.level - last.level
                time += last.time.timeIntervalSince(first.time)
                if drop >= 40 { break outer }
            }
        }
        guard drop >= 5, time >= 15 * 60 else { return nil }
        let rate = Double(drop) / (time / 3600)
        return (1...100).contains(rate) ? rate : nil
    }

    static func estimate(_ samples: [BatterySample], _ part: BatteryPart) -> BatteryEstimate? {
        guard let run = runs(samples, part).last, let last = run.last else { return nil }
        let previous = run.last { $0.level != last.level }
        return BatteryEstimate(level: last.level, drainPerHour: drainPerHour(samples, part),
                               charging: previous.map { last.level > $0.level } ?? false)
    }

    /// Points for a chart from `from` on, at most about `maxPoints` per run: the
    /// newest reading per time bucket, always keeping each run's first and last.
    static func chartPoints(_ samples: [BatterySample], _ part: BatteryPart, from: Date, to: Date, maxPoints: Int) -> [(run: Int, time: Date, level: Int)] {
        let bucket = max(1, to.timeIntervalSince(from) / Double(maxPoints))
        var result: [(run: Int, time: Date, level: Int)] = []
        for (index, run) in runs(samples.filter { $0.time >= from }, part).enumerated() {
            var kept: [Point] = []
            for p in run {
                if kept.count > 1, let last = kept.last,
                   Int(last.time.timeIntervalSince(from) / bucket) == Int(p.time.timeIntervalSince(from) / bucket) {
                    kept[kept.count - 1] = p
                } else {
                    kept.append(p)
                }
            }
            result += kept.map { (run: index, time: $0.time, level: $0.level) }
        }
        return result
    }
}
