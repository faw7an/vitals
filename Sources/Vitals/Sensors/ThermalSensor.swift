import Foundation

enum ThermalSensor {
    static func read() -> ProcessInfo.ThermalState {
        ProcessInfo.processInfo.thermalState
    }
}
