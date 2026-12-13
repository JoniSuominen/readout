import Foundation

/// When a widget asks iOS to reload. iOS allows roughly 40 to 70 reloads a
/// day, so the widget spends them by day, saves them at night, and steps the
/// weather from its cached forecast in between (WeatherForecastCache).
enum WidgetReloadSchedule {
    static let dayInterval: TimeInterval = 30 * 60
    static let quietInterval: TimeInterval = 2 * 60 * 60
    /// Low Power Mode stretches the interval, but keeps daytime reloads
    /// inside the hour after which values count as stale.
    static let lowPowerFactor = 1.5
    /// Quiet hours run from 23:00 to 06:00 local time.
    static let quietStartHour = 23
    static let quietEndHour = 6

    static func isQuiet(_ date: Date, calendar: Calendar = .current) -> Bool {
        let hour = calendar.component(.hour, from: date)
        return hour >= quietStartHour || hour < quietEndHour
    }

    /// The next reload: the regular interval, the end of quiet hours so the
    /// morning starts fresh, or just after a shown value expires (an event
    /// ending, or midnight for today's totals), whichever comes first.
    static func nextReload(
        after now: Date,
        expiries: [Date],
        lowPower: Bool,
        calendar: Calendar = .current
    ) -> Date {
        let quiet = isQuiet(now, calendar: calendar)
        var interval = quiet ? quietInterval : dayInterval
        if lowPower { interval *= lowPowerFactor }
        var reload = now.addingTimeInterval(interval)
        if quiet, let morning = calendar.nextDate(
            after: now,
            matching: DateComponents(hour: quietEndHour, minute: 0),
            matchingPolicy: .nextTime
        ) {
            reload = min(reload, morning)
        }
        if let expiry = expiries.filter({ $0 > now.addingTimeInterval(60) }).min() {
            reload = min(reload, expiry.addingTimeInterval(1))
        }
        return reload
    }

    /// How old values may get before they show as stale: longer at night,
    /// when the widget reloads less often.
    static func staleInterval(at date: Date, calendar: Calendar = .current) -> TimeInterval {
        isQuiet(date, calendar: calendar) ? quietInterval + 60 * 60 : 60 * 60
    }
}
