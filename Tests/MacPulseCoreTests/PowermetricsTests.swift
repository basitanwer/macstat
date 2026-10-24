import Foundation
import Testing
@testable import MacPulseCore

struct PowermetricsParserTests {
    private func record(elapsedNs: Double = 1_014_521_416, processor: [String: Any]?) throws -> Data {
        var plist: [String: Any] = ["elapsed_ns": elapsedNs, "is_delta": true, "hw_model": "Mac14,10"]
        plist["processor"] = processor
        return try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    }

    @Test func parsesProcessorPowerInWatts() throws {
        let data = try record(processor: ["cpu_power": 3497.22, "gpu_power": 298.663, "ane_power": 0.0, "combined_power": 3795.88])
        let sample = try #require(PowermetricsParser.sample(from: data))
        #expect(abs(sample.elapsed - 1.014521416) < 1e-9)
        #expect(sample.watts[.cpu] == 3.49722)
        #expect(sample.watts[.gpu] == 0.298663)
        #expect(sample.watts[.neuralEngine] == 0)
        #expect(sample.watts[.memory] == nil)
    }

    @Test func rejectsRecordsWithoutPowerData() throws {
        #expect(PowermetricsParser.sample(from: try record(processor: nil)) == nil)
        #expect(PowermetricsParser.sample(from: try record(processor: ["clusters": []])) == nil)
        #expect(PowermetricsParser.sample(from: Data("not a plist".utf8)) == nil)
    }

    @Test func ignoresNegativeValues() throws {
        let sample = try #require(PowermetricsParser.sample(from: try record(processor: ["cpu_power": -1.0, "gpu_power": 50.0])))
        #expect(sample.watts[.cpu] == nil)
        #expect(sample.watts[.gpu] == 0.05)
    }

    @Test func splitsNulSeparatedStreamAndKeepsPartialRecord() {
        var buffer = Data("first\u{0}second\u{0}thi".utf8)
        let records = PowermetricsParser.takeRecords(from: &buffer)
        #expect(records.map { String(decoding: $0, as: UTF8.self) } == ["first", "second"])
        #expect(String(decoding: buffer, as: UTF8.self) == "thi")
        buffer.append(Data("rd\u{0}".utf8))
        #expect(PowermetricsParser.takeRecords(from: &buffer).map { String(decoding: $0, as: UTF8.self) } == ["third"])
        #expect(buffer.isEmpty)
    }

    @Test func commandMatchesTheDocumentedSudoRule() throws {
        let doc = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/admin-power.md"), encoding: .utf8)
        let rule = PowermetricsMonitor.command.joined(separator: " ").replacingOccurrences(of: ",", with: "\\,")
        #expect(doc.contains("NOPASSWD: \(rule)'"))
    }
}

struct ChipPowerOverrideTests {
    @Test func privilegedSampleReplacesOnlyItsComponents() {
        let base = ChipPower(
            watts: [.cpu: .unavailable(reason: "frozen"), .gpu: .value(0.1), .neuralEngine: .unavailable(reason: "frozen"),
                    .memory: .unavailable(reason: "frozen")],
            sources: [.gpu: .ioReport]
        )
        let merged = base.overriding(with: PowermetricsSample(elapsed: 1, watts: [.cpu: 2.5, .gpu: 0.2, .neuralEngine: 0]))
        #expect(merged[.cpu] == .value(2.5))
        #expect(merged[.gpu] == .value(0.2))
        #expect(merged.sources[.cpu] == .powermetrics)
        #expect(merged[.memory] == .unavailable(reason: "frozen"))
        #expect(merged.total == nil)
    }
}
