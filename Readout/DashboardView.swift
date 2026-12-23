import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var connectorManager: ConnectorManager
    @EnvironmentObject private var todayLayout: TodayLayoutModel
    @State private var showingEditor = false
    let openSources: () -> Void

    private var metrics: [DashboardMetric] { connectorManager.metrics }
    private var isRefreshing: Bool { connectorManager.activities.values.contains { $0.isBusy } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    SourceRefreshWarnings()

                    if metrics.isEmpty {
                        if isRefreshing {
                            VStack(spacing: 12) {
                                ProgressView()
                                Text("Refreshing…").foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 240)
                        } else {
                            emptyState
                                .frame(minHeight: 240)
                        }
                    } else {
                        // Minute steps keep event countdowns and ages current.
                        TimelineView(.everyMinute) { timeline in
                            VStack(alignment: .leading, spacing: 28) {
                                ForEach(DashboardSection.sections(for: metrics, layout: todayLayout.layout)) { section in
                                    VStack(alignment: .leading, spacing: 10) {
                                        SectionHeader(section: section, now: timeline.date)
                                        MetricGroup(section: section, now: timeline.date)
                                    }
                                }
                                if !metrics.contains(where: { todayLayout.isShown($0.id) }) {
                                    Text("Every tile is hidden. Tap Edit to choose what Today shows.")
                                        .font(.subheadline).foregroundStyle(.secondary)
                                }
                                sourcesWithoutTiles(now: timeline.date)
                            }
                        }
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Today")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Edit") { showingEditor = true }
                        .accessibilityLabel("Choose and arrange Today tiles")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await connectorManager.refreshConnectedSources() }
                    } label: {
                        if isRefreshing {
                            ProgressView()
                        } else {
                            Label("Refresh data", systemImage: "arrow.clockwise")
                        }
                    }
                    .disabled(isRefreshing || connectorManager.connectedSources.isEmpty)
                    .accessibilityLabel("Refresh connected data sources")
                }
            }
            .refreshable { await connectorManager.refreshConnectedSources() }
            .sheet(isPresented: $showingEditor) { TodayEditView() }
        }
    }

    private var emptyState: some View {
        let nothingConnected = connectorManager.connectedSources.isEmpty
        return ContentUnavailableView {
            Label(nothingConnected ? "Nothing connected" : "No data yet",
                  systemImage: nothingConnected ? "link.badge.plus" : "tray")
        } description: {
            Text(nothingConnected
                ? "Connect weather, Apple Health, Oura, or Calendar in Sources."
                : "Your connected sources have no values to show. Pull down to refresh, or check them in Sources.")
        } actions: {
            Button("Open Sources", action: openSources)
                .buttonStyle(.borderedProminent)
        }
    }

    /// Section headers carry freshness for sources with tiles. A connected
    /// source that shows nothing is accounted for here instead.
    @ViewBuilder
    private func sourcesWithoutTiles(now: Date) -> some View {
        let idle = DataSource.allCases.filter { source in
            connectorManager.connectedSources.contains(source) && !metrics.contains { $0.source == source }
        }
        if !idle.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(idle) { source in
                    if let date = DashboardStore.updatedAt(for: source) {
                        Text("\(source.displayName): no data · \(UpdatedLabel.long(since: date, now: now).lowercased())")
                    } else {
                        Text("\(source.displayName): waiting for a successful refresh")
                    }
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}

private struct SectionHeader: View {
    let section: DashboardSection
    let now: Date

    /// "Open-Meteo · updated 2 min ago". The age is the oldest fetch among
    /// the section's sources and is left out until all of them have one.
    private var caption: String? {
        var parts: [String] = []
        if let origin = section.headerOrigin { parts.append(origin) }
        let dates = section.sources.map { DashboardStore.updatedAt(for: $0) }
        if let oldest = dates.compactMap({ $0 }).min(), dates.allSatisfy({ $0 != nil }) {
            let updated = UpdatedLabel.long(since: oldest, now: now)
            parts.append(parts.isEmpty ? updated : updated.lowercased())
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(section.title, systemImage: section.symbol)
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
            if let caption {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 4)
    }
}

/// One surface per group: the first tile leads in large type and the rest
/// follow as compact rows. The order comes from Edit, so people choose the lead.
private struct MetricGroup: View {
    let section: DashboardSection
    let now: Date
    @ScaledMetric(relativeTo: .subheadline) private var iconWidth: CGFloat = 24

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let lead = section.lead {
                MetricLead(metric: lead, showsOrigin: section.showsOriginOnTiles, now: now)
                    .padding(.vertical, 14)
            }
            ForEach(section.supporting) { metric in
                Divider()
                MetricRow(metric: metric, showsOrigin: section.showsOriginOnTiles, now: now, iconWidth: iconWidth)
                    .padding(.vertical, 10)
            }
        }
        .padding(.horizontal)
        .frame(maxWidth: .infinity, alignment: .leading)
        // The plain background colour is black in dark mode and vanishes
        // against the grouped page background.
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }
}

private struct MetricLead: View {
    let metric: DashboardMetric
    let showsOrigin: Bool
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Only the icon is tinted: the tints are too light for text this size.
            Label {
                Text(metric.title)
            } icon: {
                Image(systemName: metric.symbol).foregroundStyle(TileTint.color(metric.tint))
            }
            .font(.subheadline)
            if metric.hasEventContent {
                EventContent(metric: metric, now: now, font: .title2)
            } else {
                Text(metric.displayValue).font(.largeTitle.bold())
                if let detail = metric.todayDetail {
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if showsOrigin { OriginLabel(metric: metric) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct MetricRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let metric: DashboardMetric
    let showsOrigin: Bool
    let now: Date
    let iconWidth: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: metric.symbol)
                .font(.subheadline)
                .foregroundStyle(TileTint.color(metric.tint))
                .frame(width: iconWidth)
                .accessibilityHidden(true)
            if metric.hasEventContent {
                VStack(alignment: .leading, spacing: 4) {
                    Text(metric.title).font(.subheadline)
                    EventContent(metric: metric, now: now, font: .body)
                    if showsOrigin { OriginLabel(metric: metric) }
                }
            } else if dynamicTypeSize.isAccessibilitySize {
                // Side by side, large text would squeeze both columns.
                VStack(alignment: .leading, spacing: 2) {
                    Text(metric.title).font(.subheadline)
                    value
                    notes
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(metric.title).font(.subheadline)
                    notes
                }
                Spacer(minLength: 0)
                value
                    .multilineTextAlignment(.trailing)
                    .layoutPriority(1)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var value: some View {
        Text(metric.displayValue).font(.body.weight(.semibold)).monospacedDigit()
    }

    @ViewBuilder
    private var notes: some View {
        if let detail = metric.todayDetail {
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        if showsOrigin { OriginLabel(metric: metric) }
    }
}

/// The next event or the agenda, whose times are worked out when shown.
private struct EventContent: View {
    let metric: DashboardMetric
    let now: Date
    let font: Font

    var body: some View {
        if metric.id == "agenda" {
            ForEach(Array((metric.items ?? []).enumerated()), id: \.offset) { _, item in
                (Text(EventTiming.agendaText(item, now: now)).bold() + Text(" " + (item.title ?? "Busy")))
                    .font(.subheadline)
            }
        } else if let start = metric.observedAt {
            // Start time and title belong together on one line.
            (Text(EventTiming.isOngoing(start: start, end: metric.endsAt, now: now) ? "Now" : EventTiming.startText(start, now: now)).bold()
                + Text(" " + metric.displayValue))
                .font(font)
            Text(EventTiming.relativeText(start: start, end: metric.endsAt, now: now))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct OriginLabel: View {
    let metric: DashboardMetric

    var body: some View {
        Text("From \(metric.originLabel)").font(.caption2).foregroundStyle(.secondary)
    }
}

private extension DashboardMetric {
    var hasEventContent: Bool {
        (id == "nextEvent" && observedAt != nil) || (id == "agenda" && items?.isEmpty == false)
    }

    /// The humidity detail only names the value, for widget tiles without a title.
    var todayDetail: String? {
        id == "humidity" || detail.isEmpty ? nil : detail
    }
}

/// A warning whose icon carries the color, so the text stays readable.
struct WarningLabel: View {
    let message: String
    var iconColor: Color = .orange

    init(_ message: String, iconColor: Color = .orange) {
        self.message = message
        self.iconColor = iconColor
    }

    var body: some View {
        Label {
            Text(message).foregroundStyle(Color.primary)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(iconColor)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct SourceRefreshWarnings: View {
    @EnvironmentObject private var connectorManager: ConnectorManager

    private var failedSources: [DataSource] {
        DataSource.allCases.filter {
            if case .failed = connectorManager.activity(for: $0) { return true }
            return false
        }
    }

    var body: some View {
        if !failedSources.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                WarningLabel("Some sources need attention")
                    .font(.subheadline.bold())
                ForEach(failedSources) { source in
                    if case .failed(let message) = connectorManager.activity(for: source) {
                        Text("\(source.displayName): \(message)").font(.footnote)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Text("Cached values may be older. Manage connections or try Refresh in Sources.")
                    .font(.footnote)
            }
        }
    }
}
