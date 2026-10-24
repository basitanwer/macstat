/// Parses `nettop -L 1 -n -x -J bytes_in,bytes_out` output: a `,bytes_in,bytes_out,` header, then each process
/// (`name.pid,in,out,`) followed by its connections (`tcp4 192.0.2.1:57136<->198.51.100.7:443,in,out,`).
///
/// The format is undocumented, so anything unexpected rejects the whole output rather than guessing.
public enum NettopParser {
    public struct Connection: Sendable, Equatable {
        /// Protocol and both endpoints, e.g. `tcp4 192.0.2.1:57136<->198.51.100.7:443`.
        public var endpoints: String
        public var bytesIn: UInt64
        public var bytesOut: UInt64
    }

    public struct Process: Sendable, Equatable {
        /// As nettop prints it: the executable name, cut to 15 characters.
        public var name: String
        public var pid: Int32
        /// Duplicate endpoints within a process (several `udp4 *:*<->*:*`) are added together.
        public var connections: [Connection]
    }

    public static let header = ",bytes_in,bytes_out,"

    /// `nil` when the output doesn't look like the format above.
    public static func parse(_ output: String) -> [Process]? {
        var lines = output.split(whereSeparator: \.isNewline).map(String.init)[...]
        guard lines.first == header else { return nil }
        lines = lines.dropFirst()

        var processes: [Process] = []
        for line in lines {
            guard let (label, bytesIn, bytesOut) = fields(line) else { return nil }
            if label.contains("<->") {
                guard !processes.isEmpty else { return nil }
                // Listening sockets have no counts.
                let connection = Connection(endpoints: label, bytesIn: bytesIn ?? 0, bytesOut: bytesOut ?? 0)
                if let index = processes[processes.count - 1].connections.firstIndex(where: { $0.endpoints == label }) {
                    processes[processes.count - 1].connections[index].bytesIn += connection.bytesIn
                    processes[processes.count - 1].connections[index].bytesOut += connection.bytesOut
                } else {
                    processes[processes.count - 1].connections.append(connection)
                }
            } else {
                // Names can contain dots and spaces ("Spotify Helper.3004", "2.1.310.88567"): the pid follows the last dot.
                guard let dot = label.lastIndex(of: "."), let pid = Int32(label[label.index(after: dot)...]), pid >= 0 else { return nil }
                processes.append(Process(name: String(label[..<dot]), pid: pid, connections: []))
            }
        }
        return processes
    }

    /// Splits `label,in,out,` from the right, so a comma inside the label can't shift the numbers.
    /// Empty counts are `nil`; a count that isn't a number makes the line invalid.
    private static func fields(_ line: String) -> (label: String, bytesIn: UInt64?, bytesOut: UInt64?)? {
        let parts = line.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count >= 4, parts[parts.count - 1].isEmpty else { return nil }
        func count(_ field: Substring) -> UInt64?? {
            field.isEmpty ? .some(nil) : UInt64(field).map { .some($0) }
        }
        guard let bytesIn = count(parts[parts.count - 3]), let bytesOut = count(parts[parts.count - 2]) else { return nil }
        let label = parts[..<(parts.count - 3)].joined(separator: ",")
        guard !label.isEmpty else { return nil }
        return (label, bytesIn, bytesOut)
    }
}
