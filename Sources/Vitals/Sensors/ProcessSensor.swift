import Darwin
import Foundation

struct ProcessUsage: Equatable, Identifiable, Sendable {
    let name: String
    /// Share of one core, like Activity Monitor (a process using two cores shows 200).
    let cpuPercent: Double
    let memoryMiB: Double
    var id: String { name }
}

/// Per-app CPU and memory from libproc. Only processes the user may inspect are visible, so some root
/// daemons are missing; that is the same limit Activity Monitor has without elevated rights.
actor ProcessSampler {
    private struct Raw {
        let name: String
        let cpuNanoseconds: UInt64
        let footprint: UInt64
    }

    private var previous: [Int32: UInt64] = [:]
    private var previousDate: Date?
    private let timebase: (numer: UInt64, denom: UInt64) = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return (UInt64(info.numer), UInt64(max(1, info.denom)))
    }()

    /// Usage per app. The first call measures over a short window so it never returns empty CPU figures.
    func sample() async -> [ProcessUsage] {
        if previousDate == nil {
            _ = readAll()
            try? await Task.sleep(for: .milliseconds(400))
        }
        return readAll()
    }

    func reset() {
        previous = [:]
        previousDate = nil
    }

    private func readAll() -> [ProcessUsage] {
        let now = Date.now
        let elapsed = previousDate.map { now.timeIntervalSince($0) } ?? 0
        var current: [Int32: UInt64] = [:]
        var deltas: [(name: String, cpu: UInt64, footprint: UInt64)] = []
        for (pid, raw) in Self.processes(timebase: timebase) {
            current[pid] = raw.cpuNanoseconds
            // A process we have not seen before has no baseline; counting its whole lifetime would spike.
            let delta = previous[pid].map { raw.cpuNanoseconds >= $0 ? raw.cpuNanoseconds - $0 : 0 } ?? 0
            deltas.append((raw.name, delta, raw.footprint))
        }
        previous = current
        previousDate = now
        return Self.group(deltas, elapsed: elapsed)
    }

    static func group(_ items: [(name: String, cpu: UInt64, footprint: UInt64)], elapsed: TimeInterval) -> [ProcessUsage] {
        var totals: [String: (cpu: UInt64, footprint: UInt64)] = [:]
        for item in items {
            let existing = totals[item.name] ?? (0, 0)
            totals[item.name] = (existing.cpu + item.cpu, existing.footprint + item.footprint)
        }
        return totals.map { name, total in
            let cpu = elapsed > 0 ? Double(total.cpu) / (elapsed * 1_000_000_000) * 100 : 0
            return ProcessUsage(name: name, cpuPercent: cpu, memoryMiB: Double(total.footprint) / 1_048_576)
        }
    }

    /// "Google Chrome Helper (Renderer)" inside "Google Chrome.app" becomes "Google Chrome".
    static func appName(path: String, fallback: String) -> String {
        for component in path.split(separator: "/") where component.hasSuffix(".app") {
            return String(component.dropLast(4))
        }
        return fallback
    }

    private static func processes(timebase: (numer: UInt64, denom: UInt64)) -> [Int32: Raw] {
        let capacity = Int(proc_listallpids(nil, 0))
        guard capacity > 0 else { return [:] }
        var pids = [Int32](repeating: 0, count: capacity + 32)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<Int32>.size)))
        guard count > 0 else { return [:] }
        var result: [Int32: Raw] = [:]
        var pathBuffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        var nameBuffer = [CChar](repeating: 0, count: 256)
        for pid in pids.prefix(count) where pid > 0 {
            var usage = rusage_info_v4()
            let status = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
            }
            guard status == 0 else { continue }
            let machTime = usage.ri_user_time &+ usage.ri_system_time
            let nanoseconds = machTime &* timebase.numer / timebase.denom
            let pathLength = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
            let path = pathLength > 0 ? String(cString: pathBuffer) : ""
            let nameLength = proc_name(pid, &nameBuffer, UInt32(nameBuffer.count))
            let short = nameLength > 0 ? String(cString: nameBuffer) : "pid \(pid)"
            result[pid] = Raw(name: appName(path: path, fallback: short), cpuNanoseconds: nanoseconds,
                              footprint: usage.ri_phys_footprint)
        }
        return result
    }
}

enum ProcessRanking {
    case cpu, memory

    func top(_ usage: [ProcessUsage], count: Int) -> [ProcessUsage] {
        let sorted = usage.sorted {
            switch self {
            case .cpu: ($0.cpuPercent, $0.memoryMiB) > ($1.cpuPercent, $1.memoryMiB)
            case .memory: ($0.memoryMiB, $0.cpuPercent) > ($1.memoryMiB, $1.cpuPercent)
            }
        }
        return Array(sorted.prefix(count))
    }
}
