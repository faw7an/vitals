import Foundation

/// Apple's own "Maximum Capacity" percentage (the number System Settings and System Information show).
///
/// It is not in the IORegistry. powerd computes it and hands it out through
/// `IOPSCopyPowerSourcesInfoPrecise`, which only entitled Apple binaries may call (an ordinary process
/// gets `kIOReturnNotPrivileged`). `pmset` is entitled and prints the value, so we read it from there.
/// It changes over weeks, so callers should cache it and re-read rarely.
enum BatteryHealthReader {
    static let key = "Maximum Capacity Percent"

    /// Runs `pmset -g batt -xml` and returns the reported percentage, or nil if it is unavailable.
    static func read(timeout: TimeInterval = 3) -> Int? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-g", "batt", "-xml"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }

        // The output is a few KB, so reading to the end cannot deadlock; the watchdog covers a hang.
        let watchdog = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: watchdog)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        watchdog.cancel()
        guard process.terminationStatus == 0 else { return nil }
        return parse(data)
    }

    /// Finds the percentage anywhere in the property list, so a change in nesting does not break it.
    static func parse(_ xml: Data) -> Int? {
        guard let plist = try? PropertyListSerialization.propertyList(from: xml, options: [], format: nil)
        else { return nil }
        return find(in: plist)
    }

    private static func find(in value: Any) -> Int? {
        if let dictionary = value as? [String: Any] {
            if let percent = dictionary[key] as? Int, (1...100).contains(percent) { return percent }
            for nested in dictionary.values { if let found = find(in: nested) { return found } }
        } else if let array = value as? [Any] {
            for nested in array { if let found = find(in: nested) { return found } }
        }
        return nil
    }
}
