import Foundation

struct StorageSnapshot: Equatable, Sendable {
    let usedGB: Double
    let totalGB: Double

    var freeGB: Double { max(0, totalGB - usedGB) }
    var usedFraction: Double { totalGB > 0 ? min(1, max(0, usedGB / totalGB)) : 0 }
}

enum StorageSensor {
    /// The user's data volume, with the same "available" figure Finder shows (purgeable space counts as free).
    /// Decimal GB, matching System Settings.
    static func read(at url: URL = URL(fileURLWithPath: NSHomeDirectory())) -> StorageSnapshot? {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let values = try? url.resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity,
              let available = values.volumeAvailableCapacityForImportantUsage, total > 0
        else { return nil }
        return make(totalBytes: Int64(total), availableBytes: available)
    }

    static func make(totalBytes: Int64, availableBytes: Int64) -> StorageSnapshot {
        let gigabyte = 1_000_000_000.0
        let total = Double(totalBytes) / gigabyte
        let used = Double(max(0, totalBytes - max(0, availableBytes))) / gigabyte
        return StorageSnapshot(usedGB: used, totalGB: total)
    }
}
