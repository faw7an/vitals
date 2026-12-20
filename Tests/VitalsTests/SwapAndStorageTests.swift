import Foundation
import Testing
@testable import Vitals

struct SwapAndStorageTests {
    @Test func readsTheKernelSwapFigures() throws {
        let swap = try #require(MemorySensor.swap())
        #expect(swap.used >= 0 && swap.total >= swap.used)
    }

    @Test func storageUsesDecimalGigabytesLikeSystemSettings() {
        let snapshot = StorageSensor.make(totalBytes: 245_000_000_000, availableBytes: 58_000_000_000)
        #expect(snapshot.totalGB == 245)
        #expect(snapshot.usedGB == 187)
        #expect(snapshot.freeGB == 58)
        #expect(abs(snapshot.usedFraction - 187.0 / 245.0) < 1e-9)
        #expect(StorageStrip.summary(snapshot) == "58 GB free of 245 GB")
        #expect(StorageStrip.summary(StorageSensor.make(totalBytes: 1_000_000_000_000, availableBytes: 420_000_000_000)) == "420 GB free of 1.00 TB")
    }

    @Test func availableSpaceAboveTotalNeverGoesNegative() {
        let snapshot = StorageSensor.make(totalBytes: 100_000_000_000, availableBytes: 120_000_000_000)
        #expect(snapshot.usedGB == 0 && snapshot.usedFraction == 0)
    }

    @Test func liveStorageReadingIsPlausible() throws {
        let snapshot = try #require(StorageSensor.read())
        #expect(snapshot.totalGB > 10 && snapshot.usedGB > 0 && snapshot.usedGB <= snapshot.totalGB)
    }

    @Test func swapTextSaysNoneBelowAFiftiethOfAGiB() {
        #expect(MemoryCard.swapText(0.0) == "None")
        #expect(MemoryCard.swapText(1.5) == "1.5 GiB")
    }
}
