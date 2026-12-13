import HealthKit
import UIKit
import WidgetKit

/// Lets Apple Health wake the app when new data arrives, so widgets do not
/// wait for their next scheduled reload. Steps change all day and iOS wakes
/// the app for them at most hourly: the cache updates and widgets show it at
/// their next reload, saving the reload budget. A finished workout or Oura's
/// sleep, which arrive once, also reload widgets at once.
@MainActor
enum HealthBackgroundDelivery {
    private struct Observation {
        let type: HKSampleType
        let frequency: HKUpdateFrequency
        let source: DataSource
        let reloadsWidgets: Bool
    }

    private static let store = HKHealthStore()
    private static var queries: [HKObserverQuery] = []
    private static var observed: Set<DataSource>?

    /// Data fetched more recently than this is not fetched again.
    static let minimumAge: TimeInterval = 2 * 60

    /// Call at launch and whenever sources change. Observer queries must be
    /// running before iOS can deliver an update to a relaunched app.
    static func update(connected: Set<DataSource>, ouraMethod: OuraConnectionMethod) {
        #if DEBUG
        if ScreenshotDemo.isActive { return }
        #endif
        guard HKHealthStore.isHealthDataAvailable() else { return }
        var sources = connected.intersection([.appleHealth, .oura])
        if ouraMethod == .direct { sources.remove(.oura) }
        guard sources != observed else { return }
        observed = sources

        for query in queries { store.stop(query) }
        queries = []
        let observations = observations(for: sources)
        store.disableAllBackgroundDelivery { _, _ in
            Task { @MainActor in
                // Sources may have changed again while delivery was turned off.
                guard observed == sources else { return }
                for observation in observations { start(observation) }
            }
        }
    }

    private static func observations(for sources: Set<DataSource>) -> [Observation] {
        var result: [Observation] = []
        if sources.contains(.appleHealth) {
            if let steps = HKObjectType.quantityType(forIdentifier: .stepCount) {
                result.append(Observation(type: steps, frequency: .hourly, source: .appleHealth, reloadsWidgets: false))
            }
            result.append(Observation(type: HKObjectType.workoutType(), frequency: .immediate, source: .appleHealth, reloadsWidgets: true))
        }
        if sources.contains(.oura), let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) {
            result.append(Observation(type: sleep, frequency: .immediate, source: .oura, reloadsWidgets: true))
        }
        return result
    }

    private static func start(_ observation: Observation) {
        let query = HKObserverQuery(sampleType: observation.type, predicate: nil) { _, completion, error in
            guard error == nil else { completion(); return }
            Task { @MainActor in
                await deliver(observation)
                completion()
            }
        }
        store.execute(query)
        queries.append(query)
        store.enableBackgroundDelivery(for: observation.type, frequency: observation.frequency) { _, _ in }
    }

    private static func deliver(_ observation: Observation) async {
        // In the foreground the app refreshes on its own schedule.
        guard UIApplication.shared.applicationState != .active,
              observed?.contains(observation.source) == true else { return }
        let changed = await WidgetDataRefresher.refresh([observation.source], olderThan: minimumAge)
        if changed && observation.reloadsWidgets {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}
