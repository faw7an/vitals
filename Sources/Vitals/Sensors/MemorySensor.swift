import Darwin
import Foundation

struct MemorySnapshot: Equatable, Sendable {
    enum Pressure: String, Sendable {
        case normal = "Normal"
        case warning = "Elevated"
        case critical = "Critical"
    }

    let usedGiB: Double
    let totalGiB: Double
    let pressure: Pressure?
    /// Swap in use / allocated, in GiB. Nil when the kernel reports none.
    var swapUsedGiB: Double?
    var swapTotalGiB: Double?
}

enum MemorySensor {
    static func read(host: host_t) -> MemorySnapshot? {
        var stats = vm_statistics64_data_t()
        let capacity = MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        var count = mach_msg_type_number_t(capacity)
        let status = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }

        var pageSize: vm_size_t = 0
        guard host_page_size(host, &pageSize) == KERN_SUCCESS else { return nil }
        let usage = usage(anonymous: stats.internal_page_count, purgeable: stats.purgeable_count,
                          wired: stats.wire_count, compressed: stats.compressor_page_count,
                          pageSize: UInt64(pageSize), totalBytes: ProcessInfo.processInfo.physicalMemory)
        let swap = swap()
        return MemorySnapshot(usedGiB: usage.used, totalGiB: usage.total, pressure: pressure(),
                              swapUsedGiB: swap?.used, swapTotalGiB: swap?.total)
    }

    static func usage(anonymous: UInt32, purgeable: UInt32, wired: UInt32, compressed: UInt32,
                      pageSize: UInt64, totalBytes: UInt64) -> (used: Double, total: Double) {
        let appPages = max(0, Int64(anonymous) - Int64(purgeable))
        let pages = appPages + Int64(wired) + Int64(compressed)
        let gibibyte = Double(1 << 30)
        let total = Double(totalBytes) / gibibyte
        let used = Double(pages) * Double(pageSize) / gibibyte
        return (min(total, (used * 10).rounded() / 10), total)
    }

    /// `vm.swapusage`; macOS grows the swap file on demand, so `total` is what is allocated now, not a cap.
    static func swap() -> (used: Double, total: Double)? {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return nil }
        let gibibyte = Double(1 << 30)
        return (Double(usage.xsu_used) / gibibyte, Double(usage.xsu_total) / gibibyte)
    }

    private static func pressure() -> MemorySnapshot.Pressure? {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0
        else { return nil }
        // The sysctl exposes the kernel's remapped dispatch pressure flags.
        switch level {
        case 1: return .normal
        case 2: return .warning
        case 4: return .critical
        default: return nil
        }
    }
}
