import SwiftUI

struct StorageDetail: View {
    let storage: StorageSnapshot?

    var body: some View {
        if let storage {
            VStack(spacing: 3) {
                MetricDetail(title: "Total", value: StorageStrip.size(storage.totalGB))
                MetricDetail(title: "Free", value: StorageStrip.size(storage.freeGB))
            }
        }
    }
}
