import XCTest
@testable import Readout

final class WeatherForecastStepTests: XCTestCase {
    /// Midnight of "today" in the forecast's own unix times.
    private let today = 1_799_971_200.0

    /// Three days of hourly data: the temperature equals the hour of the day,
    /// UV is 6 from 12:00 to 14:00, and humidity counts up through the days.
    private func forecast(withCurrentHourFields: Bool = true) throws -> OpenMeteoForecast {
        let hours = (0..<72).map { String(Int(today) + $0 * 3600) }
        func series(_ value: (Int) -> String) -> String { (0..<72).map(value).joined(separator: ",") }
        let extra = withCurrentHourFields ? """
                   ,"apparent_temperature":[\(series { "\($0 % 24 - 2)" })],
                   "relative_humidity_2m":[\(series { "\(40 + $0 / 24 * 10)" })],
                   "weather_code":[\(series { _ in "3" })],
                   "is_day":[\(series { ($0 % 24 >= 6 && $0 % 24 < 21) ? "1" : "0" })],
                   "wind_speed_10m":[\(series { _ in "4" })],
                   "wind_direction_10m":[\(series { _ in "270" })],
                   "wind_gusts_10m":[\(series { _ in "8" })]
        """ : ""
        let json = """
        {"current":{"time":\(Int(today) + 10 * 3600 + 900),"temperature_2m":10.2,"weather_code":2,"uv_index":2,"is_day":1,
                    "apparent_temperature":9,"relative_humidity_2m":55,"wind_speed_10m":3,"wind_direction_10m":180,"wind_gusts_10m":5},
         "hourly":{"time":[\(hours.joined(separator: ","))],
                   "temperature_2m":[\(series { "\($0 % 24)" })],
                   "uv_index":[\(series { (12...14).contains($0 % 24) ? "6" : "1" })],
                   "precipitation_probability":[\(series { _ in "10" })]\(extra)},
         "daily":{"time":[\(Int(today)),\(Int(today) + 86_400),\(Int(today) + 172_800)],"weather_code":[2,61,0],
                  "temperature_2m_max":[23,22,21],"temperature_2m_min":[0,1,2],
                  "precipitation_sum":[0,3.1,0],"precipitation_probability_max":[10,80,5],"uv_index_max":[6,4,3]}}
        """
        return try JSONDecoder().decode(OpenMeteoForecast.self, from: Data(json.utf8))
    }

    private func metrics(_ forecast: OpenMeteoForecast, at hour: Double) -> [String: DashboardMetric]? {
        let entry = WeatherForecastCache.Entry(forecast: forecast, airQuality: nil)
        return entry.metrics(at: Date(timeIntervalSince1970: today + hour * 3600))
            .map { Dictionary(uniqueKeysWithValues: $0.map { ($0.id, $0) }) }
    }

    func testTheFetchedHourIsNotStepped() throws {
        XCTAssertNil(metrics(try forecast(), at: 10.5), "10:30 is in the hour that was fetched")
        XCTAssertNil(metrics(try forecast(), at: 9), "Earlier hours are never stepped back to")
        XCTAssertNil(metrics(try forecast(), at: 80), "Past the end of the forecast")
    }

    func testLaterHoursUseThatHoursForecast() throws {
        let noon = try XCTUnwrap(metrics(try forecast(), at: 13.25))
        XCTAssertEqual(noon["temperature"]?.value, WeatherFormat.temperature(13))
        XCTAssertEqual(noon["uv"]?.value, "6")
        XCTAssertEqual(noon["feelsLike"]?.value, WeatherFormat.temperature(11))
        XCTAssertEqual(noon["wind"]?.numericValue, 4)
        XCTAssertEqual(noon["temperature"]?.observedAt, Date(timeIntervalSince1970: today + 13 * 3600))
        XCTAssertEqual(noon["temperature"]?.expiresAt, Date(timeIntervalSince1970: today + 86_400))
    }

    func testAfterMidnightTheNextDayBecomesToday() throws {
        let night = try XCTUnwrap(metrics(try forecast(), at: 26))
        XCTAssertEqual(night["temperature"]?.value, WeatherFormat.temperature(2))
        XCTAssertEqual(night["humidity"]?.numericValue, 50, "Humidity comes from the second day's hours")
        XCTAssertEqual(night["rain"]?.numericValue, 3.1, "Today's rain is the second day's")
        XCTAssertEqual(night["temperature"]?.expiresAt, Date(timeIntervalSince1970: today + 172_800))
        XCTAssertEqual(night["temperature"]?.symbol, WeatherCode.symbol(for: 3, isDay: false))
        XCTAssertNotNil(night["tomorrow"], "A three-day forecast still knows tomorrow")
    }

    func testAnOlderCacheKeepsFetchedValuesForMissingHourlyFields() throws {
        let noon = try XCTUnwrap(metrics(try forecast(withCurrentHourFields: false), at: 13))
        XCTAssertEqual(noon["temperature"]?.value, WeatherFormat.temperature(13))
        XCTAssertEqual(noon["humidity"]?.numericValue, 55)
        XCTAssertEqual(noon["wind"]?.numericValue, 3)
    }

    func testTheCachedForecastSurvivesEncoding() throws {
        let entry = WeatherForecastCache.Entry(forecast: try forecast(), airQuality: nil)
        let decoded = try JSONDecoder().decode(WeatherForecastCache.Entry.self, from: JSONEncoder().encode(entry))
        let date = Date(timeIntervalSince1970: today + 15 * 3600)
        XCTAssertEqual(decoded.metrics(at: date)?.map(\.value), entry.metrics(at: date)?.map(\.value))
    }

    func testSteppingReplacesOnlyWeather() throws {
        let entry = WeatherForecastCache.Entry(forecast: try forecast(), airQuality: nil)
        let date = Date(timeIntervalSince1970: today + 13 * 3600)
        let stored = DashboardMetric.defaults.filter { $0.id == "steps" || $0.id == "temperature" }

        let stepped = WeatherForecastCache.stepping(stored, to: date, using: entry, weatherConnected: true)
        XCTAssertEqual(stepped.first { $0.id == "steps" }?.value, "8,420")
        XCTAssertEqual(stepped.first { $0.id == "temperature" }?.value, WeatherFormat.temperature(13))
        XCTAssertEqual(stepped.filter { $0.id == "temperature" }.count, 1)

        let expired = stored.filter { $0.source != .weather }
        XCTAssertTrue(WeatherForecastCache.stepping(expired, to: date, using: entry, weatherConnected: true)
            .contains { $0.id == "temperature" }, "Weather returns after its fetched values expired")

        XCTAssertEqual(WeatherForecastCache.stepping(stored, to: date, using: entry, weatherConnected: false).map(\.value),
                       stored.map(\.value), "A disconnected source is never brought back")
    }
}

final class WidgetReloadScheduleTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 3, day: 10, hour: hour, minute: minute))!
    }

    private func reload(_ now: Date, expiries: [Date] = [], lowPower: Bool = false) -> Date {
        WidgetReloadSchedule.nextReload(after: now, expiries: expiries, lowPower: lowPower, calendar: calendar)
    }

    func testDaytimeReloadsEveryHalfHour() {
        XCTAssertEqual(reload(at(12)), at(12, 30))
        XCTAssertEqual(reload(at(12), lowPower: true), at(12, 45))
    }

    func testNightReloadsLessAndWakesAtSix() {
        XCTAssertEqual(reload(at(23, 30)).timeIntervalSince(at(23, 30)), 2 * 3600)
        XCTAssertEqual(reload(at(5)), at(6))
        XCTAssertEqual(reload(at(22, 45)), at(23, 15), "Quiet hours start with the first reload after 23:00")
    }

    func testAnExpiringValueReloadsSooner() {
        XCTAssertEqual(reload(at(12), expiries: [at(12, 10)]), at(12, 10).addingTimeInterval(1))
        XCTAssertEqual(reload(at(12), expiries: [at(12).addingTimeInterval(30)]), at(12, 30),
                       "A value expiring within a minute is left to the next reload")
    }

    func testValuesStayFreshLongerAtNight() {
        XCTAssertEqual(WidgetReloadSchedule.staleInterval(at: at(14), calendar: calendar), 3600)
        XCTAssertEqual(WidgetReloadSchedule.staleInterval(at: at(2), calendar: calendar), 3 * 3600)
    }
}
