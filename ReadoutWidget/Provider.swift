import WidgetKit

extension WidgetCanvas {
    init?(family: WidgetFamily) {
        switch family {
        case .systemSmall: self = .small
        case .systemMedium: self = .medium
        case .systemLarge: self = .large
        case .systemExtraLarge: self = .extraLarge
        default: return nil
        }
    }
}

struct DashboardEntry: TimelineEntry {
    let date: Date
    /// Privacy-rendered metrics for this widget's privacy mode.
    let metrics: [DashboardMetric]
    let configuration: WidgetInstanceConfiguration
    /// The tile layout for Home Screen widgets; nil for Lock Screen widgets.
    let design: WidgetDesign?
    let connectedSources: Set<DataSource>
    let updatedAtBySource: [DataSource: Date]
    let errorsBySource: [DataSource: String]

    /// Automatic skips values hidden on Today; a chosen metric always shows.
    var orderedMetrics: [DashboardMetric] {
        let layout = TodayLayoutStore.layout
        return configuration.orderedMetrics(metrics.filter {
            layout.isShown($0.id) || $0.id == configuration.primaryMetricID
        })
    }

    /// Metrics this widget actually draws; freshness covers only these.
    var displayedMetrics: [DashboardMetric] {
        if let design {
            let ids = Set(design.tiles.map(\.metricID))
            return metrics.filter { ids.contains($0.id) }
        }
        let ordered = orderedMetrics
        guard let primary = ordered.first else { return [] }
        if primary.id != "nextEvent", let event = ordered.first(where: { $0.id == "nextEvent" }) {
            return [primary, event]
        }
        return [primary]
    }

    var freshness: DashboardFreshness {
        DashboardFreshness(metrics: displayedMetrics, updatedAtBySource: updatedAtBySource, errorsBySource: errorsBySource)
    }

    /// `metrics` are the stored values, before privacy rendering; the timeline
    /// passes them with the weather stepped to `date`.
    static func cached(
        at date: Date,
        configuration: WidgetInstanceConfiguration,
        family: WidgetFamily,
        metrics: [DashboardMetric] = DashboardStore.metrics
    ) -> DashboardEntry {
        var updates: [DataSource: Date] = [:]
        var errors: [DataSource: String] = [:]
        for source in DataSource.allCases {
            updates[source] = DashboardStore.updatedAt(for: source)
            errors[source] = DashboardStore.error(for: source)
        }
        return DashboardEntry(
            date: date,
            metrics: configuration.renderedMetrics(metrics.filter { !$0.isExpired(at: date) }),
            configuration: configuration,
            design: WidgetCanvas(family: family).map { WidgetDesignStore.resolvedDesign(id: configuration.designID, for: $0) },
            connectedSources: DashboardStore.connectedSources,
            updatedAtBySource: updates,
            errorsBySource: errors
        )
    }

    static func preview(at date: Date = .now, configuration: WidgetInstanceConfiguration, family: WidgetFamily) -> DashboardEntry {
        DashboardEntry(
            date: date,
            metrics: configuration.renderedMetrics(DashboardMetric.defaults),
            configuration: configuration,
            design: WidgetCanvas(family: family).map { WidgetDesignStore.resolvedDesign(id: configuration.designID, for: $0) },
            connectedSources: Set(DataSource.allCases),
            updatedAtBySource: Dictionary(uniqueKeysWithValues: DataSource.allCases.map { ($0, date) }),
            errorsBySource: [:]
        )
    }

    func scheduled(at date: Date) -> DashboardEntry {
        DashboardEntry(
            date: date,
            metrics: metrics.filter { !$0.isExpired(at: date) },
            configuration: configuration,
            design: design,
            connectedSources: connectedSources,
            updatedAtBySource: updatedAtBySource,
            errorsBySource: errorsBySource
        )
    }
}

struct Provider<Configuration: DashboardWidgetIntent>: AppIntentTimelineProvider {
    typealias Intent = Configuration

    func placeholder(in context: Context) -> DashboardEntry {
        .preview(configuration: Configuration.defaultConfiguration, family: context.family)
    }

    func snapshot(for configuration: Configuration, in context: Context) async -> DashboardEntry {
        context.isPreview
            ? .preview(configuration: configuration.instanceConfiguration, family: context.family)
            : .cached(at: .now, configuration: configuration.instanceConfiguration, family: context.family)
    }

    func timeline(for configuration: Configuration, in context: Context) async -> Timeline<DashboardEntry> {
        // Weather, Health, and Calendar can be read here, so a widget stays
        // current without opening the app. Recently fetched sources are skipped.
        await WidgetDataRefresher.refresh(userInitiated: false)

        let now = Date.now
        let instance = configuration.instanceConfiguration
        let stored = DashboardStore.metrics
        let forecast = WeatherForecastCache.entry
        let weatherConnected = DashboardStore.connectedSources.contains(.weather)
        func entry(at date: Date) -> DashboardEntry {
            let metrics = WeatherForecastCache.stepping(stored, to: date, using: forecast, weatherConnected: weatherConnected)
            return .cached(at: date, configuration: instance, family: context.family, metrics: metrics)
        }

        let first = entry(at: now)
        // Refetch when a value expires (the next event once the shown one
        // ends), and less often at night or in Low Power Mode.
        let reloadAt = WidgetReloadSchedule.nextReload(
            after: now,
            expiries: first.metrics.compactMap(\.expiresAt),
            lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled
        )

        // One entry per minute, aligned to the oldest fetch, steps the age
        // label and event countdowns without a per-second relative clock.
        // Each new hour also steps the weather from the cached forecast.
        let anchor = first.freshness.oldestFetchAt ?? now
        let elapsed = max(0, now.timeIntervalSince(anchor))
        var next = anchor.addingTimeInterval((floor(elapsed / 60) + 1) * 60)
        var entries = [first]
        var hourEntry = first
        var hour = Calendar.current.dateInterval(of: .hour, for: now)
        while next < reloadAt {
            if let current = hour, !current.contains(next) {
                hour = Calendar.current.dateInterval(of: .hour, for: next)
                hourEntry = entry(at: next)
            }
            entries.append(hourEntry.scheduled(at: next))
            next = next.addingTimeInterval(60)
        }
        return Timeline(entries: entries, policy: .after(reloadAt))
    }
}
