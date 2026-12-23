import CoreML
import Foundation

func footprint() -> (now: Double, peak: Double) {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    _ = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    return (Double(info.phys_footprint) / 1e6, Double(info.ledger_phys_footprint_peak) / 1e6)
}

func seconds(_ duration: Duration) -> String { String(format: "%.3f s", duration / .seconds(1)) }

func configuration(_ units: MLComputeUnits, function: String? = nil) -> MLModelConfiguration {
    let configuration = MLModelConfiguration()
    configuration.computeUnits = units
    configuration.functionName = function
    return configuration
}

func placement(_ url: URL, _ units: MLComputeUnits, function: String) async throws -> String {
    let plan = try await MLComputePlan.load(contentsOf: url, configuration: configuration(units, function: function))
    guard case .program(let program) = plan.modelStructure, let main = program.functions[function] else { return "unknown" }
    var counts: [String: Int] = [:]
    for operation in main.block.operations {
        guard let usage = plan.deviceUsage(for: operation) else { continue }
        let name = switch usage.preferred {
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .neuralEngine: "Neural Engine"
        @unknown default: "other"
        }
        counts[name, default: 0] += 1
    }
    return counts.sorted { $0.key < $1.key }.map { "\($0.value) on \($0.key)" }.joined(separator: ", ")
}

