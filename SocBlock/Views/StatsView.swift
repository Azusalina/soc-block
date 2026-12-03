import Charts
import SwiftUI

/// The Stats tab: time in each app, opens and blocked attempts.
struct StatsView: View {
    enum Period: String, CaseIterable, Identifiable {
        case today = "Today"
        case week = "7 Days"
        case month = "30 Days"

        var id: Self { self }

        var dayCount: Int {
            switch self {
            case .today: return 1
            case .week: return 7
            case .month: return 30
            }
        }
    }

    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var stats: StatsStore
    @State private var period: Period = .week
    @State private var selectedDay: Date?

    var body: some View {
        NavigationStack {
            ScrollView {
                let dates = stats.lastDays(period.dayCount)
                let total = stats.combined(dates)

                VStack(alignment: .leading, spacing: 24) {
                    Picker("Period", selection: $period) {
                        ForEach(Period.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    StatTiles(total: total, dayCount: period.dayCount)

                    if total.totalSeconds == 0 && total.totalAttempts == 0 && total.totalOpens == 0 {
                        EmptyStats()
                    } else {
                        if period != .today {
                            DailyTimeChart(
                                dates: dates,
                                period: period,
                                selectedDay: $selectedDay,
                                palette: palette
                            )
                            DailyAttemptsChart(dates: dates, period: period, selectedDay: selectedDay)
                        }
                        ServiceTable(total: total, palette: palette)
                        ZoneTable(total: total)
                    }
                }
                .padding(Theme.pagePadding)
            }
            .background(Theme.page.ignoresSafeArea())
            .navigationTitle("Stats")
            .onChange(of: period) { _ in selectedDay = nil }
        }
    }

    private var palette: SeriesPalette {
        SeriesPalette(services: settings.services)
    }
}

/// Maps services to chart series. Color follows the service's position in the
/// app list (never its rank), and the ninth service onwards folds into "Other".
struct SeriesPalette {
    let services: [Service]

    static let otherName = "Other"

    func seriesName(for serviceID: String) -> String {
        guard let index = services.firstIndex(where: { $0.id == serviceID }) else {
            return Self.otherName
        }
        return index < Theme.series.count ? services[index].name : Self.otherName
    }

    func color(for serviceID: String) -> Color {
        guard let index = services.firstIndex(where: { $0.id == serviceID }),
              index < Theme.series.count
        else { return Theme.otherSeries }
        return Theme.series[index]
    }

    /// Domain and range for the series that actually appear, in list order.
    func scale(for serviceIDs: Set<String>) -> (domain: [String], range: [Color]) {
        var domain: [String] = []
        var range: [Color] = []
        for (index, service) in services.enumerated()
        where index < Theme.series.count && serviceIDs.contains(service.id) {
            domain.append(service.name)
            range.append(Theme.series[index])
        }
        let hasOther = serviceIDs.contains { id in
            (services.firstIndex { $0.id == id } ?? Int.max) >= Theme.series.count
        }
        if hasOther {
            domain.append(Self.otherName)
            range.append(Theme.otherSeries)
        }
        return (domain, range)
    }
}

// MARK: - Tiles

private struct StatTiles: View {
    let total: DayStats
    let dayCount: Int

    var body: some View {
        HStack(spacing: 12) {
            StatTile(
                value: Format.duration(total.totalSeconds),
                label: "Time in apps",
                note: dayCount > 1 ? "\(Format.duration(total.totalSeconds / Double(dayCount))) a day" : nil
            )
            StatTile(value: "\(total.totalAttempts)", label: "Blocked", note: nil)
            StatTile(value: "\(total.totalOpens)", label: "Opens", note: nil)
        }
    }
}

private struct StatTile: View {
    let value: String
    let label: String
    let note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 24, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(note ?? " ")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Theme.card)
        )
        .accessibilityElement(children: .combine)
    }
}

private struct EmptyStats: View {
    var body: some View {
        Card(padding: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Nothing recorded yet")
                    .font(.headline)
                Text("Open an app from the Apps tab. Time, opens and blocked attempts appear here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - Charts

private struct DailyTimeChart: View {
    struct Point: Identifiable {
        let id: String
        let day: Date
        let series: String
        let minutes: Double
    }

    let dates: [Date]
    let period: StatsView.Period
    @Binding var selectedDay: Date?
    let palette: SeriesPalette
    @EnvironmentObject private var stats: StatsStore

    var body: some View {
        let points = makePoints()
        let ids = Set(dates.flatMap { stats.day($0).seconds.filter { $0.value > 0 }.keys })
        let scale = palette.scale(for: ids)

        Card {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Time in apps")
                        .font(.headline)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Chart(points) { point in
                    BarMark(
                        x: .value("Day", point.day, unit: .day),
                        y: .value("Minutes", point.minutes)
                    )
                    .foregroundStyle(by: .value("App", point.series))
                    .cornerRadius(3, style: .continuous)
                    .opacity(isDimmed(point.day) ? 0.3 : 1)
                }
                .chartForegroundStyleScale(domain: scale.domain, range: scale.range)
                .chartLegend(position: .bottom, alignment: .leading, spacing: 12)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: period == .week ? 1 : 7)) { _ in
                        AxisValueLabel(format: period == .week ? .dateTime.weekday(.narrow) : .dateTime.day().month(.abbreviated))
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        AxisValueLabel {
                            if let minutes = value.as(Double.self) {
                                Text("\(Int(minutes))m")
                            }
                        }
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { geometry in
                        Rectangle()
                            .fill(Color.clear)
                            .contentShape(Rectangle())
                            .gesture(SpatialTapGesture().onEnded { tap in
                                select(at: tap.location, proxy: proxy, geometry: geometry)
                            })
                    }
                }
                .frame(height: 200)
                .accessibilityLabel("Daily time in apps, stacked by app")
            }
        }
    }

    private var subtitle: String {
        if let day = selectedDay {
            let dayStats = stats.day(day)
            let label = day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
            return "\(label) · \(Format.duration(dayStats.totalSeconds)) · \(dayStats.totalAttempts) blocked"
        }
        return "Tap a day for details"
    }

    private func isDimmed(_ day: Date) -> Bool {
        guard let selectedDay else { return false }
        return !Calendar.current.isDate(day, inSameDayAs: selectedDay)
    }

    private func select(at location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) {
        let origin = geometry[proxy.plotAreaFrame].origin
        guard let date: Date = proxy.value(atX: location.x - origin.x) else { return }
        let day = Calendar.current.startOfDay(for: date)
        if let selectedDay, Calendar.current.isDate(selectedDay, inSameDayAs: day) {
            self.selectedDay = nil
        } else if dates.contains(where: { Calendar.current.isDate($0, inSameDayAs: day) }) {
            self.selectedDay = day
        }
    }

    private func makePoints() -> [Point] {
        var points: [Point] = []
        for day in dates {
            var bySeries: [String: Double] = [:]
            for (serviceID, seconds) in stats.day(day).seconds where seconds > 0 {
                bySeries[palette.seriesName(for: serviceID), default: 0] += seconds / 60
            }
            for (series, minutes) in bySeries {
                points.append(Point(
                    id: "\(stats.dayKey(for: day))|\(series)",
                    day: day,
                    series: series,
                    minutes: minutes
                ))
            }
        }
        return points
    }
}

private struct DailyAttemptsChart: View {
    struct Point: Identifiable {
        var id: Date { day }
        let day: Date
        let attempts: Int
    }

    let dates: [Date]
    let period: StatsView.Period
    let selectedDay: Date?
    @EnvironmentObject private var stats: StatsStore

    var body: some View {
        let points = dates.map { Point(day: $0, attempts: stats.day($0).totalAttempts) }
        let total = points.reduce(0) { $0 + $1.attempts }

        Card {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Blocked attempts")
                        .font(.headline)
                    Text(total == 0 ? "None. Nice." : Format.count(total, "attempt", "attempts") + " stopped")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Chart(points) { point in
                    BarMark(
                        x: .value("Day", point.day, unit: .day),
                        y: .value("Attempts", point.attempts)
                    )
                    .foregroundStyle(Theme.neutralMark)
                    .cornerRadius(3, style: .continuous)
                    .opacity(isDimmed(point.day) ? 0.3 : 1)
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: period == .week ? 1 : 7)) { _ in
                        AxisValueLabel(format: period == .week ? .dateTime.weekday(.narrow) : .dateTime.day().month(.abbreviated))
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        AxisValueLabel()
                    }
                }
                .frame(height: 120)
                .accessibilityLabel("Blocked attempts per day")
            }
        }
    }

    private func isDimmed(_ day: Date) -> Bool {
        guard let selectedDay else { return false }
        return !Calendar.current.isDate(day, inSameDayAs: selectedDay)
    }
}

// MARK: - Tables

private struct ServiceTable: View {
    let total: DayStats
    let palette: SeriesPalette
    @EnvironmentObject private var settings: SettingsStore

    private func seconds(_ service: Service) -> Double {
        total.seconds[service.id] ?? 0
    }

    private func hasActivity(_ service: Service) -> Bool {
        if seconds(service) > 0 { return true }
        if (total.opens[service.id] ?? 0) > 0 { return true }
        return total.attempts(serviceID: service.id) > 0
    }

    var body: some View {
        let rows: [Service] = settings.services
            .filter(hasActivity)
            .sorted { seconds($0) > seconds($1) }
        let longest: Double = rows.map(seconds).max() ?? 0

        VStack(alignment: .leading, spacing: 10) {
            SectionHeading("By app")
            Card(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, service in
                        if index > 0 {
                            Divider().padding(.leading, 16)
                        }
                        ServiceRow(
                            service: service,
                            seconds: seconds(service),
                            opens: total.opens[service.id] ?? 0,
                            attempts: total.attempts(serviceID: service.id),
                            share: longest > 0 ? seconds(service) / longest : 0,
                            color: palette.color(for: service.id)
                        )
                    }
                }
            }
        }
    }
}

private struct ServiceRow: View {
    let service: Service
    let seconds: Double
    let opens: Int
    let attempts: Int
    let share: Double
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(color)
                    .frame(width: 10, height: 10)
                    .accessibilityHidden(true)
                Text(service.name)
                    .font(.body.weight(.medium))
                Spacer()
                Text(Format.duration(seconds))
                    .font(.body)
                    .monospacedDigit()
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.06))
                    Capsule().fill(color).frame(width: max(4, proxy.size.width * share))
                }
            }
            .frame(height: 4)
            .accessibilityHidden(true)
            Text("\(Format.count(opens, "open", "opens")) · \(attempts) blocked")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(16)
        .accessibilityElement(children: .combine)
    }
}

private struct ZoneTable: View {
    struct Row: Identifiable {
        var id: String { serviceID + "|" + zoneID }
        let serviceID: String
        let zoneID: String
        let count: Int
    }

    let total: DayStats
    @EnvironmentObject private var settings: SettingsStore

    private var rows: [Row] {
        var result: [Row] = []
        for (serviceID, zones) in total.attempts {
            for (zoneID, count) in zones where count > 0 {
                result.append(Row(serviceID: serviceID, zoneID: zoneID, count: count))
            }
        }
        result.sort { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.id < rhs.id
        }
        return result
    }

    var body: some View {
        let rows = self.rows

        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeading("Most blocked")
                Card(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(rows.prefix(8).enumerated()), id: \.element.id) { index, row in
                            if index > 0 {
                                Divider().padding(.leading, 16)
                            }
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(settings.zoneName(serviceID: row.serviceID, zoneID: row.zoneID))
                                        .font(.body.weight(.medium))
                                    Text(settings.service(id: row.serviceID)?.name ?? row.serviceID)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("\(row.count)")
                                    .font(.body)
                                    .monospacedDigit()
                            }
                            .padding(16)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
    }
}
