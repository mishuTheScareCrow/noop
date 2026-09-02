import Foundation

/// Personal-fork signing identity. Bundle IDs, the App Group, and background-task identifiers
/// must stay in lockstep with `project.yml`. Do not ship cloud sync under `com.noopapp.noop`.
public enum ForkIdentity {
    public static let bundleID = "com.mishuTSC.noop"
    public static let appGroupID = "group.com.mishuTSC.noop"
    public static let bgDebugExport = "com.mishuTSC.noop.debugexport"
    public static let bgCloudSync = "com.mishuTSC.noop.cloudsync"
    public static let bgCloudSyncProcessing = "com.mishuTSC.noop.cloudsync.processing"
}
