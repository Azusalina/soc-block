import Foundation

/// Usage for one calendar day.
struct DayStats: Codable, Equatable {
    /// Foreground seconds per service ID.
    var seconds: [String: Double] = [:]
    /// Times each service was opened.
    var opens: [String: Int] = [:]
    /// Blocked attempts per service ID, then per zone ID.
    var attempts: [String: [String: Int]] = [:]

    var totalSeconds: Double { seconds.values.reduce(0, +) }
    var totalOpens: Int { opens.values.reduce(0, +) }
    var totalAttempts: Int { attempts.values.flatMap(\.values).reduce(0, +) }

    func attempts(serviceID: String) -> Int {
        attempts[serviceID]?.values.reduce(0, +) ?? 0
    }
}

struct StatsData: Codable, Equatable {
    /// Keyed by `yyyy-MM-dd` in the device's calendar and time zone.
    var days: [String: DayStats] = [:]
}

/// Records time spent in each service, opens and blocked attempts. Data stays
/// on the device, in Application Support.
@MainActor
final class StatsStore: ObservableObject {
    @Published private(set) var data: StatsData

    static let keepDays = 120
    private static let flushInterval: TimeInterval = 15
    /// A single measured stretch longer than this is treated as a missed pause.
    private static let maxSegment: TimeInterval = 5 * 60

    private let fileURL: URL
    private let calendar: Calendar
    private var activeServiceID: String?
    private var segmentStart: Date?
    private var appIsActive = true
    private var timer: Timer?

    init(fileURL: URL = StatsStore.defaultFileURL, calendar: Calendar = .current) {
        self.fileURL = fileURL
        self.calendar = calendar
        if let raw = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(StatsData.self, from: raw) {
            data = decoded
        } else {
            data = StatsData()
        }
        prune()
    }

    nonisolated static var defaultFileURL: URL {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return directory.appendingPathComponent("stats.json")
    }

    // MARK: Sessions

    func beginSession(serviceID: String, now: Date = Date()) {
        flush(now: now)
        activeServiceID = serviceID
        segmentStart = appIsActive ? now : nil
        modifyDay(now) { $0.opens[serviceID, default: 0] += 1 }
        startTimer()
        save()
    }

    func endSession(now: Date = Date()) {
        flush(now: now)
        activeServiceID = nil
        segmentStart = nil
        stopTimer()
        save()
    }

    /// Called when the app moves between foreground and background.
    func setAppActive(_ active: Bool, now: Date = Date()) {
        guard active != appIsActive else { return }
        if active {
            appIsActive = true
            if activeServiceID != nil {
                segmentStart = now
                startTimer()
            }
        } else {
            flush(now: now)
            appIsActive = false
            segmentStart = nil
            stopTimer()
            save()
        }
    }

    func flush(now: Date = Date()) {
        guard let serviceID = activeServiceID, let start = segmentStart else { return }
        let elapsed = min(max(now.timeIntervalSince(start), 0), Self.maxSegment)
        segmentStart = now
        guard elapsed > 0 else { return }
        modifyDay(now) { $0.seconds[serviceID, default: 0] += elapsed }
    }

    // MARK: Attempts

    /// Records a blocked attempt and returns today's count for that zone.
    @discardableResult
    func recordAttempt(serviceID: String, zoneID: String, now: Date = Date()) -> Int {
        var count = 0
        modifyDay(now) { day in
            day.attempts[serviceID, default: [:]][zoneID, default: 0] += 1
            count = day.attempts[serviceID]?[zoneID] ?? 1
        }
        save()
        return count
    }

    func reset() {
        data = StatsData()
        save()
    }

    // MARK: Queries

    func dayKey(for date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    func day(_ date: Date) -> DayStats {
        data.days[dayKey(for: date)] ?? DayStats()
    }

    /// The last `count` days, oldest first, ending with today.
    func lastDays(_ count: Int, endingAt end: Date = Date()) -> [Date] {
        let today = calendar.startOfDay(for: end)
        return (0..<count).reversed().compactMap {
            calendar.date(byAdding: .day, value: -$0, to: today)
        }
    }

    func combined(_ dates: [Date]) -> DayStats {
        var total = DayStats()
        for date in dates {
            let day = day(date)
            total.seconds.merge(day.seconds, uniquingKeysWith: +)
            total.opens.merge(day.opens, uniquingKeysWith: +)
            for (service, zones) in day.attempts {
                total.attempts[service, default: [:]].merge(zones, uniquingKeysWith: +)
            }
        }
        return total
    }

    // MARK: Storage

    private func modifyDay(_ date: Date, _ change: (inout DayStats) -> Void) {
        let key = dayKey(for: date)
        var day = data.days[key] ?? DayStats()
        change(&day)
        data.days[key] = day
    }

    private func prune() {
        guard let cutoff = calendar.date(byAdding: .day, value: -Self.keepDays, to: Date()) else { return }
        let oldest = dayKey(for: cutoff)
        data.days = data.days.filter { $0.key >= oldest }
    }

    private func startTimer() {
        guard timer == nil, appIsActive else { return }
        timer = Timer.scheduledTimer(withTimeInterval: Self.flushInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.flush()
                self.save()
            }
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try JSONEncoder().encode(data).write(to: fileURL, options: .atomic)
        } catch {
            assertionFailure("Could not save stats: \(error)")
        }
    }
}
