import Foundation

/// The last fetched forecast, kept in the shared container so widgets can show
/// later hours without fetching again. Open-Meteo forecasts hour by hour, so a
/// widget can step its weather tiles at each hour on its own.
enum WeatherForecastCache {
    struct Entry: Codable {
        let forecast: OpenMeteoForecast
        let airQuality: OpenMeteoAirQuality?

        /// Weather metrics as they would read at `date`, or nil while `date` is
        /// still in the fetched hour or past the end of the forecast. Air
        /// quality is only fetched for now, so it keeps its fetched value.
        func metrics(at date: Date, locale: Locale = .current) -> [DashboardMetric]? {
            guard let stepped = forecast.stepped(to: date) else { return nil }
            return WeatherSnapshotBuilder.metrics(from: stepped, airQuality: airQuality, now: date, locale: locale)
        }
    }

    private static let key = "weather.forecastCache"

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: DashboardStore.appGroupID) ?? .standard
    }

    static var entry: Entry? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(Entry.self, from: data)
    }

    static func save(_ forecast: OpenMeteoForecast, airQuality: OpenMeteoAirQuality?) {
        defaults.set(try? JSONEncoder().encode(Entry(forecast: forecast, airQuality: airQuality)), forKey: key)
    }

    static func clear() {
        defaults.removeObject(forKey: key)
    }

    /// `metrics` with its weather values moved on to `date` when weather is
    /// connected and the cached forecast covers that hour. This also restores
    /// weather after midnight, when the fetched values have expired.
    static func stepping(
        _ metrics: [DashboardMetric],
        to date: Date,
        using entry: Entry?,
        weatherConnected: Bool
    ) -> [DashboardMetric] {
        guard weatherConnected, let stepped = entry?.metrics(at: date) else { return metrics }
        let order = MetricCatalog.all.map(\.id)
        return (metrics.filter { $0.source != .weather } + stepped).sorted {
            (order.firstIndex(of: $0.id) ?? order.count) < (order.firstIndex(of: $1.id) ?? order.count)
        }
    }
}

extension OpenMeteoForecast {
    /// This forecast as it would have been fetched at `date`: "current" comes
    /// from the hour that contains `date`, and days before it are dropped.
    /// Nil when that hour is the fetched one, earlier, or not in the forecast.
    func stepped(to date: Date) -> OpenMeteoForecast? {
        guard let hourly else { return nil }
        let time = date.timeIntervalSince1970
        guard let hour = hourly.time.lastIndex(where: { $0 <= time }),
              time < hourly.time[hour] + 3600,
              hourly.time[hour] > current.time,
              let day = daily.time.lastIndex(where: { $0 <= time }) else { return nil }

        func value(_ values: [Double?]?, or fallback: Double?) -> Double? {
            guard let values, values.indices.contains(hour), let value = values[hour] else { return fallback }
            return value
        }
        // A forecast cached before the extra hourly fields keeps the fetched
        // values for them rather than dropping their tiles.
        let stepped = Current(
            time: hourly.time[hour],
            temperature: value(hourly.temperature, or: current.temperature),
            weatherCode: value(hourly.weatherCode, or: current.weatherCode),
            uvIndex: value(hourly.uvIndex, or: current.uvIndex),
            isDay: value(hourly.isDay, or: current.isDay),
            apparentTemperature: value(hourly.apparentTemperature, or: current.apparentTemperature),
            humidity: value(hourly.humidity, or: current.humidity),
            windSpeed: value(hourly.windSpeed, or: current.windSpeed),
            windDirection: value(hourly.windDirection, or: current.windDirection),
            windGusts: value(hourly.windGusts, or: current.windGusts)
        )
        return OpenMeteoForecast(current: stepped, hourly: hourly, daily: daily.dropping(day))
    }
}

extension OpenMeteoForecast.Daily {
    /// The forecast from day `count` on, so "today" is the day `count`.
    func dropping(_ count: Int) -> OpenMeteoForecast.Daily {
        guard count > 0 else { return self }
        func drop(_ values: [Double?]?) -> [Double?]? { values.map { Array($0.dropFirst(count)) } }
        return OpenMeteoForecast.Daily(
            time: Array(time.dropFirst(count)),
            weatherCode: drop(weatherCode),
            temperatureMax: drop(temperatureMax),
            temperatureMin: drop(temperatureMin),
            precipitationSum: drop(precipitationSum),
            precipitationProbabilityMax: drop(precipitationProbabilityMax),
            uvIndexMax: drop(uvIndexMax),
            sunrise: drop(sunrise),
            sunset: drop(sunset)
        )
    }
}
