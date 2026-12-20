import Foundation

struct HealthLog {
    struct Entry: Codable, Identifiable, Sendable {
        var id: Date { date }
        let date: Date
        let cycles: Int
        let nominalCapacity: Int
        let designCapacity: Int
        let estimatedHealth: Double
    }

    private let file: URL
    private var entries: [Entry]

    init(file: URL) {
        self.file = file
        let lines = (try? String(contentsOf: file, encoding: .utf8))?.split(whereSeparator: \.isNewline) ?? []
        entries = lines.compactMap { try? JSONDecoder().decode(Entry.self, from: Data($0.utf8)) }
            .sorted { $0.date < $1.date }
    }

    mutating func record(_ battery: BatterySnapshot?, at date: Date) throws {
        guard let battery, let cycles = battery.cycles,
              let nominal = battery.nominalCapacity, nominal > 0,
              let design = battery.designCapacity, design > 0 else { return }
        let day = Calendar.current.startOfDay(for: date)
        guard entries.last.map({ $0.date < day }) ?? true else { return }
        let entry = Entry(date: day, cycles: cycles, nominalCapacity: nominal, designCapacity: design,
                          // Prefer the percentage macOS itself reports; fall back to the capacity ratio.
                          estimatedHealth: min(100, battery.health?.percent ?? 100 * Double(nominal) / Double(design)))
        var encoded = Data()
        let encoder = JSONEncoder()
        for entry in entries + [entry] {
            encoded.append(try encoder.encode(entry))
            encoded.append(10)
        }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoded.write(to: file, options: .atomic)
        entries.append(entry)
    }

    func recent(now: Date) -> [Entry] {
        let earliest = Calendar.current.date(byAdding: .day, value: -29, to: Calendar.current.startOfDay(for: now)) ?? now
        return entries.filter { earliest <= $0.date && $0.date <= now }
    }
}
