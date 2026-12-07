import Foundation

/// Sleep Mode: the apps inside SocBlock lock from a wind-down time before bed
/// until a while after waking, on the nights the user picks.
///
/// A night belongs to the evening it starts on. With a bedtime of 23:00 and a
/// wake time of 07:00, "Monday" locks from Monday 23:00 (minus wind-down) to
/// Tuesday 07:00 (plus the morning buffer). A bedtime before noon, such as 01:00,
/// is taken as after midnight, so "Monday" then starts at Tuesday 01:00.
struct SleepSchedule: Codable, Equatable {
    /// The zone ID used when an open is refused during Sleep Mode.
    static let zoneID = "sleep"
    static let zoneName = "Sleep Mode"

    var isEnabled = false
    /// Minutes after midnight.
    var bedtimeMinutes = 23 * 60
    /// Minutes after midnight.
    var wakeMinutes = 7 * 60
    /// Apps lock this many minutes before bedtime.
    var windDownMinutes = 30
    /// Apps stay locked this many minutes after the wake time.
    var morningMinutes = 30
    /// Nights the schedule runs, as `Calendar` weekdays of the evening (1 is Sunday).
    var nights: Set<Int> = Set(1...7)
    /// Services that stay open during Sleep Mode.
    var exemptServiceIDs: Set<String> = []

    struct Window: Equatable {
        let start: Date
        let end: Date
        /// The bedtime and wake time inside the window, for display.
        let bedtime: Date
        let wake: Date

        func contains(_ date: Date) -> Bool {
            start <= date && date < end
        }
    }

    /// The lock window of the night that starts on the evening of `day`.
    func window(forNightOf day: Date, calendar: Calendar) -> Window? {
        let evening = calendar.startOfDay(for: day)
        let bedtimeDay = bedtimeMinutes < 12 * 60
            ? calendar.date(byAdding: .day, value: 1, to: evening)
            : evening
        guard
            let bedtimeDay,
            let bedtime = time(bedtimeMinutes, on: bedtimeDay, calendar: calendar),
            var wake = time(wakeMinutes, on: bedtimeDay, calendar: calendar)
        else { return nil }
        if wake <= bedtime {
            guard
                let nextDay = calendar.date(byAdding: .day, value: 1, to: bedtimeDay),
                let nextWake = time(wakeMinutes, on: nextDay, calendar: calendar)
            else { return nil }
            wake = nextWake
        }
        let start = bedtime.addingTimeInterval(-Double(max(0, windDownMinutes)) * 60)
        let end = wake.addingTimeInterval(Double(max(0, morningMinutes)) * 60)
        return Window(start: start, end: end, bedtime: bedtime, wake: wake)
    }

    /// The window in force at `date`, if any.
    func activeWindow(at date: Date, calendar: Calendar = .current) -> Window? {
        guard isEnabled else { return nil }
        // A window lasts under 28 hours, so it started on one of the last three evenings.
        for offset in [-2, -1, 0] {
            guard
                let day = calendar.date(byAdding: .day, value: offset, to: date),
                nights.contains(calendar.component(.weekday, from: day)),
                let window = window(forNightOf: day, calendar: calendar),
                window.contains(date)
            else { continue }
            return window
        }
        return nil
    }

    /// The next window that starts after `date`, for "Locks at …".
    func nextWindow(after date: Date, calendar: Calendar = .current) -> Window? {
        guard isEnabled else { return nil }
        for offset in -1...8 {
            guard
                let day = calendar.date(byAdding: .day, value: offset, to: date),
                nights.contains(calendar.component(.weekday, from: day)),
                let window = window(forNightOf: day, calendar: calendar),
                window.start > date
            else { continue }
            return window
        }
        return nil
    }

    /// Whether a service is locked at `date`.
    func isLocked(serviceID: String, at date: Date, calendar: Calendar = .current) -> Bool {
        !exemptServiceIDs.contains(serviceID) && activeWindow(at: date, calendar: calendar) != nil
    }

    private func time(_ minutes: Int, on day: Date, calendar: Calendar) -> Date? {
        let clamped = min(max(minutes, 0), 24 * 60 - 1)
        return calendar.date(bySettingHour: clamped / 60, minute: clamped % 60, second: 0, of: day)
    }
}

extension SleepSchedule {
    private enum CodingKeys: String, CodingKey {
        case isEnabled, bedtimeMinutes, wakeMinutes, windDownMinutes, morningMinutes, nights, exemptServiceIDs
    }

    /// Missing keys fall back to the defaults, so later versions can add fields.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = SleepSchedule()
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? defaults.isEnabled
        bedtimeMinutes = try container.decodeIfPresent(Int.self, forKey: .bedtimeMinutes) ?? defaults.bedtimeMinutes
        wakeMinutes = try container.decodeIfPresent(Int.self, forKey: .wakeMinutes) ?? defaults.wakeMinutes
        windDownMinutes = try container.decodeIfPresent(Int.self, forKey: .windDownMinutes) ?? defaults.windDownMinutes
        morningMinutes = try container.decodeIfPresent(Int.self, forKey: .morningMinutes) ?? defaults.morningMinutes
        nights = try container.decodeIfPresent(Set<Int>.self, forKey: .nights) ?? defaults.nights
        exemptServiceIDs = try container.decodeIfPresent(Set<String>.self, forKey: .exemptServiceIDs)
            ?? defaults.exemptServiceIDs
    }
}
