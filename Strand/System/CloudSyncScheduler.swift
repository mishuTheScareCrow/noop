import Foundation
#if os(iOS)
import BackgroundTasks
import StrandDesign
import StrandSync
#endif

enum CloudSyncScheduler {
    #if os(iOS)
    static let bgTaskIdentifier = ForkIdentity.bgCloudSync
    static let processingIdentifier = ForkIdentity.bgCloudSyncProcessing

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: bgTaskIdentifier, using: nil) { task in
            handle(task)
        }
        BGTaskScheduler.shared.register(forTaskWithIdentifier: processingIdentifier, using: nil) { task in
            handle(task)
        }
    }

    private static func handle(_ task: BGTask) {
        task.expirationHandler = { task.setTaskCompleted(success: false) }
        Task { @MainActor in
            if let model = AppModel.shared {
                // The 15-minute DispatchSource backfill timer does not fire while iOS has suspended
                // the process. A BGAppRefresh wake is the chance to drain strap history anyway.
                model.ble.requestSync(.periodic)
                if let store = await model.repo.storeHandle() {
                    _ = await model.cloudSync.sync(store: store, deviceId: model.deviceId)
                }
            }
            task.setTaskCompleted(success: true)
            schedule()
        }
    }

    static func schedule() {
        let refresh = BGAppRefreshTaskRequest(identifier: bgTaskIdentifier)
        refresh.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(refresh)

        let processing = BGProcessingTaskRequest(identifier: processingIdentifier)
        processing.requiresNetworkConnectivity = true
        processing.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(processing)
    }
    #else
    static func register() {}
    static func schedule() {}
    #endif
}
