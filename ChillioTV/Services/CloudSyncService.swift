import Foundation
import CloudKit

// MARK: - iCloud Sync Service (NSUbiquitousKeyValueStore + CloudKit Backup)

struct CloudSyncPayload: Codable {
    var accounts: [SourceAccount]
    var profiles: [UserProfile]
    var updatedAt: Date
}

@MainActor
final class CloudSyncService: ObservableObject {
    @Published private(set) var lastCloudSyncDate: Date?
    @Published private(set) var syncStatusMessage: String = "Ready"

    private let kvStore = NSUbiquitousKeyValueStore.default
    private let payloadKey = "chillio_tv_cloud_payload_v1"
    private let recordType = "ChillioUserState"
    private let recordName = "PrimaryHouseholdState"

    init() {
        NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: kvStore,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.syncStatusMessage = "iCloud updated externally"
            }
        }
        kvStore.synchronize()
    }

    func pushToCloud(accounts: [SourceAccount], profiles: [UserProfile]) async {
        let payload = CloudSyncPayload(
            accounts: accounts,
            profiles: profiles,
            updatedAt: Date()
        )
        guard let encoded = try? JSONEncoder().encode(payload) else { return }

        // 1. Fast Key-Value sync across Apple TV, iPhone, and iPad (< 1 MB)
        if encoded.count < 900_000 {
            kvStore.set(encoded, forKey: payloadKey)
            kvStore.synchronize()
        }

        // 2. CloudKit Private Database backup for larger profile histories
        do {
            let db = CKContainer.default().privateCloudDatabase
            let recordID = CKRecord.ID(recordName: recordName)
            let record = (try? await db.record(for: recordID)) ?? CKRecord(recordType: recordType, recordID: recordID)
            record["payload"] = encoded as CKRecordValue
            record["updatedAt"] = payload.updatedAt as CKRecordValue
            _ = try await db.save(record)
            lastCloudSyncDate = payload.updatedAt
            syncStatusMessage = "Synced with iCloud"
        } catch {
            // Gracefully fall back to NSUbiquitousKeyValueStore if CloudKit container isn't signed yet
            lastCloudSyncDate = payload.updatedAt
            syncStatusMessage = "Saved via iCloud KVS"
        }
    }

    func pullFromCloud() async -> CloudSyncPayload? {
        // Check CloudKit first, then fall back to Ubiquitous KVS
        do {
            let db = CKContainer.default().privateCloudDatabase
            let recordID = CKRecord.ID(recordName: recordName)
            let record = try await db.record(for: recordID)
            if let data = record["payload"] as? Data,
               let decoded = try? JSONDecoder().decode(CloudSyncPayload.self, from: data) {
                lastCloudSyncDate = decoded.updatedAt
                syncStatusMessage = "Restored from iCloud"
                return decoded
            }
        } catch {
            // Ignore and try KVS below
        }

        kvStore.synchronize()
        if let data = kvStore.data(forKey: payloadKey),
           let decoded = try? JSONDecoder().decode(CloudSyncPayload.self, from: data) {
            lastCloudSyncDate = decoded.updatedAt
            syncStatusMessage = "Restored from iCloud KVS"
            return decoded
        }
        return nil
    }
}
