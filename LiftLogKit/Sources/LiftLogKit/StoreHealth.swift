import CloudKit
import CoreData
import Foundation
import Observation
import os
import SwiftData

private let log = Logger(subsystem: "com.sainissankula.liftlog", category: "store")

/// What went wrong opening the store, if anything (#68).
public enum StoreProblem: Sendable, Equatable {
    /// iCloud couldn't be set up, so this device keeps its data to itself for now.
    case syncOff(String)
    /// The store file couldn't be opened at all. The app runs on an empty, unsaved store.
    case cannotOpen(String)

    public var message: String {
        switch self {
        case .syncOff(let e): "iCloud sync is off on this device: \(e). Your workouts are saved here and will sync once it's fixed."
        case .cannotOpen(let e): "LiftLog couldn't open your data: \(e). Nothing you do now will be saved. Share the data file to keep a copy, then reopen the app."
        }
    }
}

public enum StoreLoader {
    /// Opens the store without ever crashing: with iCloud, then without it, then an empty
    /// in-memory store as a last resort, with the problem to show.
    public static func open(cloud: Bool, url: URL? = nil) -> (ModelContainer, StoreProblem?) {
        if cloud {
            do { return (try LiftLogStore.container(cloud: true, url: url), nil) } catch {
                log.error("Opening with iCloud failed: \(String(describing: error), privacy: .public)")
                do { return (try LiftLogStore.container(cloud: false, url: url), .syncOff(error.localizedDescription)) } catch {
                    log.error("Opening locally failed too: \(String(describing: error), privacy: .public)")
                }
            }
        }
        do {
            return (try LiftLogStore.container(cloud: false, url: url), nil)
        } catch {
            log.fault("Store can't be opened: \(String(describing: error), privacy: .public)")
            // swiftlint:disable:next force_try
            let empty = try! LiftLogStore.container(cloud: false, inMemory: true)
            return (empty, .cannotOpen(error.localizedDescription))
        }
    }

    #if DEBUG
    /// Pushes every record type and field to the CloudKit development schema, so the
    /// Production deploy (#23) has the whole schema, not just the fields that happened to
    /// sync. Uses a throwaway store file; CloudKit gets test records it deletes again.
    /// Run it from a device Debug build with the `-initCloudKitSchema` launch argument.
    public static func initializeCloudKitSchema() throws {
        guard let model = NSManagedObjectModel.makeManagedObjectModel(for: LiftLogStore.models) else {
            throw CocoaError(.featureUnsupported)
        }
        let url = URL.temporaryDirectory.appending(path: "schema-init-\(UUID().uuidString).store")
        let description = NSPersistentStoreDescription(url: url)
        description.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(
            containerIdentifier: LiftLogStore.cloudContainer)
        description.shouldAddStoreAsynchronously = false
        let container = NSPersistentCloudKitContainer(name: "LiftLogSchema", managedObjectModel: model)
        container.persistentStoreDescriptions = [description]
        var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        if let loadError { throw loadError }
        try container.initializeCloudKitSchema()
        log.notice("CloudKit development schema initialized")
        for store in container.persistentStoreCoordinator.persistentStores {
            try? container.persistentStoreCoordinator.remove(store)
        }
        try? FileManager.default.removeItem(at: url)
    }
    #endif

    /// The default store file, for sharing a copy when it won't open.
    public static var defaultStoreURL: URL {
        URL.applicationSupportDirectory.appending(path: "default.store")
    }
}

/// Save failures, kept for a banner instead of being dropped (#68).
@Observable
public final class SaveReporter {
    public static let shared = SaveReporter()
    public var lastError: String?
    public var lastErrorAt: Date?

    public func report(_ error: Error, while what: String) {
        log.error("Save failed (\(what, privacy: .public)): \(String(describing: error), privacy: .public)")
        lastError = "Couldn't save \(what). Your last change may not be kept. (\(error.localizedDescription))"
        lastErrorAt = Date()
    }

    public func dismiss() { lastError = nil }
}

public extension ModelContext {
    /// Saves, and reports a failure instead of hiding it.
    func saveOrReport(_ what: String = "your changes") {
        guard hasChanges else { return }
        do { try save() } catch { SaveReporter.shared.report(error, while: what) }
    }
}

/// iCloud's state, for Settings on both apps: signed out, quota full, or when it last synced.
@Observable
public final class SyncMonitor {
    public static let shared = SyncMonitor()
    public private(set) var account: String = "Checking…"
    public private(set) var lastSync: Date?
    public private(set) var lastError: String?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    /// Call once with iCloud on. Without the iCloud entitlement CloudKit can't be touched.
    public func start() {
        guard observers.isEmpty else { return }
        observers.append(NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                as? NSPersistentCloudKitContainer.Event, event.endDate != nil else { return }
            let failed = event.error?.localizedDescription
            MainActor.assumeIsolated {
                if let failed { self?.lastError = failed } else { self?.lastSync = event.endDate; self?.lastError = nil }
            }
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: .CKAccountChanged, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.checkAccount() } })
        checkAccount()
    }

    private func checkAccount() {
        CKContainer(identifier: LiftLogStore.cloudContainer).accountStatus { status, error in
            let text = switch status {
            case .available: "On"
            case .noAccount: "Off: not signed in to iCloud"
            case .restricted: "Off: restricted on this device"
            case .temporarilyUnavailable: "Paused: iCloud is temporarily unavailable"
            default: error.map { "Unknown: \($0.localizedDescription)" } ?? "Unknown"
            }
            Task { @MainActor in self.account = text }
        }
    }

    /// "On · synced 2 min ago", or the problem.
    public var summary: String {
        if let lastError { return "\(account) · last sync failed: \(lastError)" }
        guard let lastSync else { return account }
        return "\(account) · synced \(lastSync.formatted(.relative(presentation: .named)))"
    }
}
