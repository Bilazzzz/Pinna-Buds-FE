import Charts
import SwiftUI

extension BatteryPart {
    var title: String {
        switch self {
        case .left: return L("Left")
        case .right: return L("Right")
        case .caseLevel: return L("Case")
        }
    }

    var color: Color {
        switch self {
        case .left: return Palette.accent
        case .right: return .purple
        case .caseLevel: return .gray
        }
    }
}

enum BatteryFormat {
    /// "3 h 40 min", rounded to 10 minutes (5 under an hour): an estimate, not a countdown.
    static func duration(_ t: TimeInterval) -> String {
        let step: TimeInterval = t < 3600 ? 300 : 600
        let f = DateComponentsFormatter()
        f.unitsStyle = .abbreviated
        f.allowedUnits = [.hour, .minute]
        return f.string(from: max(step, (t / step).rounded() * step)) ?? ""
    }
}

struct BatteryHistoryView: View {
    @EnvironmentObject private var buds: BudsController
    @ObservedObject private var history = BatteryHistoryStore.shared
    @State private var days = 1
    @State private var confirmClear = false

    var body: some View {
        SettingsPage(title: L("Battery history"), needsBuds: false) {
            VStack(spacing: 16) {
                Picker(L("Range"), selection: $days) {
                    Text(L("24 hours")).tag(1)
                    Text(L("7 days")).tag(7)
                }
                .pickerStyle(.segmented)
                BatteryChart(samples: history.samples, days: days)
                    .frame(height: 220)
            }
            .padding(18)
            .glassCard()

            GlassSection(title: L("Estimates"), symbol: "clock",
                         footer: L("Estimates follow how fast your earbuds drained recently, so they adapt to how you use them – for example with noise cancelling on. The history stays on this iPhone for 14 days.")) {
                EstimateRow(part: .left, estimate: history.left, live: buds.state == .ready)
                RowDivider()
                EstimateRow(part: .right, estimate: history.right, live: buds.state == .ready)
                if let full = history.fullCharge {
                    RowDivider()
                    StatRow(symbol: "battery.100", title: L("Full charge lasts"), subtitle: nil,
                            value: "≈ " + BatteryFormat.duration(full))
                }
            }

            Button(role: .destructive) { confirmClear = true } label: {
                Label(L("Clear history"), systemImage: "trash").frame(maxWidth: .infinity)
            }
            .glassButton()
            .disabled(history.samples.isEmpty)
        }
        .confirmationDialog(L("Clear battery history?"), isPresented: $confirmClear, titleVisibility: .visible) {
            Button(L("Clear"), role: .destructive) { history.clear() }
        }
    }
}

private struct ChartPoint: Identifiable {
    let part: BatteryPart
    let run: Int
    let time: Date
    let level: Int
    var id: String { "\(part.rawValue)\(time.timeIntervalSince1970)" }
    /// Each unbroken stretch is its own line, so time away leaves a gap.
    var series: String { "\(part.rawValue)\(run)" }
    /// The case is drawn thinner and dashed, so the lines differ without colour too.
    var style: StrokeStyle {
        part == .caseLevel
            ? StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [4, 3])
            : StrokeStyle(lineWidth: 2.5, lineCap: .round)
    }
}

private struct BatteryChart: View {
    let samples: [BatterySample]
    let days: Int

    var body: some View {
        let now = Date()
        let unit: Calendar.Component = days == 1 ? .hour : .day
        let format: Date.FormatStyle = days == 1 ? .dateTime.hour() : .dateTime.weekday(.abbreviated)
        let dateStyle: Date.FormatStyle.DateStyle = days == 1 ? .omitted : .abbreviated
        let from = now.addingTimeInterval(-Double(days) * 86400)
        // ~240 points per line keeps the chart smooth on iPhone X with a week of data.
        let points = BatteryPart.allCases.flatMap { part in
            BatteryStats.chartPoints(samples, part, from: from, to: now, maxPoints: 240)
                .map { ChartPoint(part: part, run: $0.run, time: $0.time, level: $0.level) }
        }
        if points.count < 2 {
            VStack(spacing: 10) {
                Image(systemName: "chart.xyaxis.line").font(.largeTitle).foregroundStyle(Palette.accent)
                Text(L("No battery data yet")).font(.headline)
                Text(L("Pinna records the battery while your earbuds are near this iPhone, even with the app closed."))
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Chart {
                RuleMark(y: .value(L("Battery"), 15))
                    .foregroundStyle(.red.opacity(0.4))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                ForEach(points) { p in
                    LineMark(x: .value("Time", p.time), y: .value(L("Battery"), p.level),
                             series: .value("Run", p.series))
                        .foregroundStyle(by: .value("Part", p.part.title))
                        .lineStyle(p.style)
                        .interpolationMethod(.stepEnd)
                        .accessibilityLabel(p.part.title + ", " + p.time.formatted(date: dateStyle, time: .shortened))
                        .accessibilityValue(String(p.level) + " %")
                }
            }
            .chartForegroundStyleScale(domain: BatteryPart.allCases.map(\.title), range: BatteryPart.allCases.map(\.color))
            .chartXScale(domain: from...now)
            .chartYScale(domain: 0...100)
            .chartYAxis {
                AxisMarks(position: .leading, values: [0, 50, 100]) { value in
                    AxisGridLine()
                    AxisValueLabel { if let v = value.as(Int.self) { Text("\(v) %") } }
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: unit, count: days == 1 ? 6 : 1)) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: format)
                }
            }
            .chartLegend(position: .bottom, alignment: .center)
        }
    }
}

private struct EstimateRow: View {
    let part: BatteryPart
    let estimate: BatteryEstimate?
    /// Connected now: otherwise the last reading may be old, so no "left" time.
    let live: Bool

    var body: some View {
        StatRow(symbol: part == .left ? "l.circle" : "r.circle", title: part.title, subtitle: subtitle, value: value)
    }

    private var value: String {
        guard let e = estimate else { return "–" }
        if e.charging { return L("Charging") }
        if live, let t = e.remaining { return L("≈ %@ left", BatteryFormat.duration(t)) }
        return "\(e.level) %"
    }

    private var subtitle: String {
        guard let rate = estimate?.drainPerHour else { return L("Not enough data yet") }
        return L("Uses ≈ %ld %% per hour", Int(rate.rounded()))
    }
}

private struct StatRow: View {
    let symbol: String
    let title: String
    let subtitle: String?
    let value: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Palette.accent).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 8)
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .layoutPriority(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}
