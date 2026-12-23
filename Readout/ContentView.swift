import SwiftUI
import UIKit

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    #if DEBUG
    @State private var selection = ScreenshotDemo.isActive ? ScreenshotDemo.initialTab : 0
    #else
    @State private var selection = 0
    #endif
    @StateObject private var connectorManager = ConnectorManager.shared
    @StateObject private var todayLayout = TodayLayoutModel.shared

    var body: some View {
        TabView(selection: $selection) {
            DashboardView(openSources: { selection = 1 })
                .tabItem { Label("Today", systemImage: "square.grid.2x2.fill") }
                .tag(0)
            SourcesView()
                .tabItem { Label("Sources", systemImage: "link") }
                .tag(1)
            LayoutsView()
                .tabItem { Label("Widgets", systemImage: "rectangle.3.group.fill") }
                .tag(2)
        }
        .tint(.indigo)
        .environmentObject(connectorManager)
        .environmentObject(todayLayout)
        .onChange(of: connectorManager.dataDeletionResult != nil) { _, _ in todayLayout.reload() }
        .task { await connectorManager.refreshIfNeeded() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await connectorManager.refreshIfNeeded() }
            }
        }
        .onOpenURL { open($0) }
    }

    /// A tapped widget tile: hand calendar and health tiles to their own app,
    /// and show Today for the rest.
    private func open(_ url: URL) {
        guard let metricID = TileLink.metricID(from: url) else { return }
        selection = 0
        if let external = TileLink.externalURL(
            for: metricID,
            metrics: connectorManager.metrics,
            ouraMethod: connectorManager.ouraConnectionMethod
        ) {
            UIApplication.shared.open(external)
        }
    }
}

#Preview { ContentView() }
