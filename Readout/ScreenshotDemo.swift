#if DEBUG
import Foundation

/// Sample data for App Store screenshots, captured in the simulator by the
/// App Store screenshots workflow. Debug builds only: launch with
/// `-ReadoutScreenshotDemo YES`, and optionally `-ReadoutTab <index>`.
/// Release builds contain none of this.
enum ScreenshotDemo {
    static var isActive: Bool {
        UserDefaults.standard.bool(forKey: "ReadoutScreenshotDemo")
    }

    static var initialTab: Int {
        UserDefaults.standard.integer(forKey: "ReadoutTab")
    }

    /// Replaces the stored data with sample values that look freshly fetched,
    /// so nothing refreshes and no permission prompt appears.
    static func seed() {
        DashboardStore.deleteLocalData()
        CalendarPreferences.showEventTitles = true
        WeatherLocationStore.save(WeatherLocation(name: "Helsinki", detail: "Finland",
                                                  latitude: 60.17, longitude: 24.94, isCurrentLocation: false))
        let fetchedAt = Date.now.addingTimeInterval(-2 * 60)
        for source in DataSource.allCases {
            DashboardStore.replaceMetrics(DashboardMetric.defaults, for: source, fetchedAt: fetchedAt)
        }
        DashboardStore.connectedSources = Set(DataSource.allCases)
    }

    @MainActor
    static var connectors: [any DashboardConnector] {
        DataSource.allCases.map(Connector.init)
    }

    /// Serves the sample values without touching any system service.
    @MainActor
    private struct Connector: DashboardConnector {
        let source: DataSource
        func authorize() async throws {}
        func refresh() async throws -> [DashboardMetric] {
            DashboardMetric.defaults.filter { $0.source == source }
        }
        func disconnect() async -> DisconnectResult { .localOnly }
    }
}
#endif
