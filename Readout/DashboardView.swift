import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var connectorManager: ConnectorManager
    @EnvironmentObject private var todayLayout: TodayLayoutModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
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
                                        LazyVGrid(
                                            columns: dynamicTypeSize.isAccessibilitySize
                                                ? [.init(.flexible())]
                                                : [.init(.flexible(), spacing: 12), .init(.flexible())],
                                            spacing: 12
                                        ) {
                                            ForEach(section.metrics) {
                                                MetricCard(metric: $0, showsOrigin: section.showsOriginOnTiles, now: timeline.date)
                                            }
                                        }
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

private struct MetricCard: View {
    let metric: DashboardMetric
    let showsOrigin: Bool
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Only the icon is tinted: the tints are too light for text this size.
            Label {
                Text(metric.title)
            } icon: {
                Image(systemName: metric.symbol).foregroundStyle(TileTint.color(metric.tint))
            }
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
            if metric.id == "nextEvent", let start = metric.observedAt {
                // Start time and title belong together on one line.
                (Text(EventTiming.isOngoing(start: start, end: metric.endsAt, now: now) ? "Now" : EventTiming.startText(start, now: now)).bold()
                    + Text(" " + metric.displayValue))
                    .font(.title3)
                    .fixedSize(horizontal: false, vertical: true)
                Text(EventTiming.relativeText(start: start, end: metric.endsAt, now: now))
                    .font(.caption).foregroundStyle(.secondary)
            } else if metric.id == "agenda", let items = metric.items, !items.isEmpty {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    (Text(EventTiming.agendaText(item, now: now)).bold() + Text(" " + (item.title ?? "Busy")))
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text(metric.displayValue).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                // The humidity detail only names the value, for widget tiles without a title.
                if metric.id != "humidity" {
                    Text(metric.detail).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if showsOrigin {
                Text("From \(metric.originLabel)")
                    .font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding()
        // The plain background colour is black in dark mode and vanishes
        // against the grouped page background.
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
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
