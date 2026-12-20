import Darwin

struct CPUSnapshot: Equatable, Sendable {
    let percent: Int?
    let tempC: Double?
    /// Load of each logical core over the last interval (empty until a delta exists).
    var cores: [CoreLoad] = []
    /// Every temperature sensor, grouped; shown in the CPU detail view.
    var sensors: [TemperatureGroup] = []
}

struct CPUSensor {
    private var previousTicks: [UInt32] = []
    /// Busy percentage of each logical core from the most recent `consume`, in `host_processor_info` order.
    private(set) var cores: [Int] = []

    mutating func reset() {
        previousTicks.removeAll(keepingCapacity: true)
        cores.removeAll(keepingCapacity: true)
    }

    mutating func read(host: host_t) -> Int? {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var count: mach_msg_type_number_t = 0
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &count) == KERN_SUCCESS,
              let info else { return nil }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)),
                          vm_size_t(Int(count) * MemoryLayout<integer_t>.stride))
        }

        let length = Int(cpuCount) * Int(CPU_STATE_MAX)
        guard length > 0, length == Int(count) else { return nil }
        return consume(ticks: UnsafeBufferPointer(start: info, count: length))
    }

    mutating func consume(ticks: UnsafeBufferPointer<integer_t>) -> Int? {
        let stateCount = Int(CPU_STATE_MAX)
        let length = ticks.count
        guard length > 0, length.isMultiple(of: stateCount) else { return nil }
        if previousTicks.count != length {
            reset()
            for index in 0..<length { previousTicks.append(UInt32(bitPattern: ticks[index])) }
            return nil
        }

        var busy: UInt64 = 0
        var idle: UInt64 = 0
        var coreBusy = [UInt64](repeating: 0, count: length / stateCount)
        var coreIdle = coreBusy
        for index in 0..<length {
            let current = UInt32(bitPattern: ticks[index])
            let delta = UInt64(current &- previousTicks[index])
            previousTicks[index] = current
            if index % stateCount == Int(CPU_STATE_IDLE) {
                idle += delta
                coreIdle[index / stateCount] += delta
            } else {
                busy += delta
                coreBusy[index / stateCount] += delta
            }
        }
        cores = zip(coreBusy, coreIdle).map { busy, idle in
            busy + idle > 0 ? Int((100 * Double(busy) / Double(busy + idle)).rounded()) : 0
        }
        let sum = busy + idle
        guard sum > 0 else { return nil }
        return Int((100 * Double(busy) / Double(sum)).rounded())
    }
}
