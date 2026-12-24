// SPDX-License-Identifier: AGPL-3.0-or-later
// Bounded, opt-in inspection of existing inbound messages. Never retain arbitrary keys or bytes.
import Foundation

extension LocalTelemetryLab {
    struct Inspection {
        enum Policy { case skip, fields, vehicleOnly }
        enum Outcome { case empty, excluded, oversized, binary, otherText, json }
        let outcome: Outcome
        var values: [(Signal, Double)] = []
        /// Schema v3: the message's filtered field names (values stay on the phone).
        var leaves: [Leaf] = []

        static func inspect(_ data: Data, policy: Policy) -> Inspection {
            guard !data.isEmpty else { return Inspection(outcome: .empty) }
            guard policy != .skip else { return Inspection(outcome: .excluded) }
            guard data.count <= LocalTelemetryLab.jsonLimit else { return Inspection(outcome: .oversized) }
            // "Binary" is a hint, not a protocol decoder. No byte snippets, hashes or string dumps.
            guard !data.contains(where: { $0 < 32 && $0 != 9 && $0 != 10 && $0 != 13 }),
                  String(data: data, encoding: .utf8) != nil else { return Inspection(outcome: .binary) }
            let decoder = JSONDecoder()
            decoder.userInfo[Fields.policyKey] = policy
            guard let fields = try? decoder.decode(Fields.self, from: data) else {
                return Inspection(outcome: .otherText)
            }
            let shapes = JSONDecoder()
            shapes.userInfo[Shapes.scopeKey] = policy == .vehicleOnly
            return Inspection(outcome: .json, values: Signal.allCases.compactMap { key in
                guard !fields.ambiguous.contains(key), let value = fields.found[key] else { return nil }
                return (key, value)
            }, leaves: (try? shapes.decode(Shapes.self, from: data))?.leaves ?? [])
        }

        private struct Fields: Decodable {
            // Only these exact paths can be traversed. No traversal through GPS, identity, auth or logs.
            private enum Node: String, CodingKey, CaseIterable {
                case telemetry, vehicle, engine, sensors, data
            }
            static let policyKey = CodingUserInfoKey(rawValue: "LocalTelemetryLab.policy")!
            var found: [Signal: Double] = [:]
            var ambiguous: Set<Signal> = []
            private var remaining = 32

            init(from decoder: Decoder) throws {
                _ = try decoder.container(keyedBy: Node.self)
                let policy = decoder.userInfo[Self.policyKey] as? Policy
                visit(decoder, depth: 0, readFields: policy == .fields)
            }

            private mutating func visit(_ decoder: Decoder, depth: Int, readFields: Bool) {
                guard depth <= 4, remaining > 0 else { return }
                remaining -= 1
                if let node = try? decoder.container(keyedBy: Node.self) {
                    if readFields, let fields = try? decoder.container(keyedBy: Signal.self) {
                        for signal in Signal.allCases where fields.contains(signal) {
                            guard let value = try? fields.decode(Double.self, forKey: signal),
                                  signal.accepts(value) else { continue }
                            if let previous = found[signal], previous != value {
                                ambiguous.insert(signal)
                            }
                            found[signal] = value
                        }
                    }
                    for key in Node.allCases where node.contains(key) {
                        guard let child = try? node.superDecoder(forKey: key) else { continue }
                        // Setup and unknown media need an explicit vehicle section, even under "data".
                        visit(child, depth: depth + 1, readFields: readFields || key != .data)
                    }
                } else if var items = try? decoder.unkeyedContainer() {
                    for _ in 0..<8 {
                        guard !items.isAtEnd, remaining > 0, let child = try? items.superDecoder() else { break }
                        visit(child, depth: depth + 1, readFields: readFields)
                    }
                }
            }
        }
    }
}
