import Foundation

/// The part of a `lanes.yaml` about one lane, as written: `defaults`, which
/// apply to it, and its own block. Text is only cut, never rewritten.
enum FactoryLaneYaml {
    static func excerpt(lane: String, of text: String) -> String {
        let lines = text.components(separatedBy: .newlines)
        guard let lanes = block(from: lines, indent: 0, key: "lanes"), lanes.count > 1,
            let child = lanes.dropFirst().first(where: isContent).map(indent),
            let own = block(from: Array(lanes.dropFirst()), indent: child, key: lane)
        else { return text }
        let defaults = block(from: lines, indent: 0, key: "defaults") ?? []
        return (defaults + [lanes[0]] + own).joined(separator: "\n") + "\n"
    }

    /// The line naming `key` at `level`, and every line under it.
    private static func block(from lines: [String], indent level: Int, key: String) -> [String]? {
        let names = [key, "\"\(key)\"", "'\(key)'"]
        guard
            let start = lines.firstIndex(where: { line in
                let body = line.drop { $0 == " " }
                return indent(line) == level && names.contains { body.hasPrefix($0 + ":") }
            })
        else { return nil }
        var found = [lines[start]]
        for line in lines[(start + 1)...] {
            if isContent(line) && indent(line) <= level { break }
            found.append(line)
        }
        while found.last.map({ !isContent($0) }) == true { found.removeLast() }
        return found
    }

    private static func indent(_ line: String) -> Int {
        line.prefix { $0 == " " }.count
    }

    /// Neither blank nor only a comment.
    private static func isContent(_ line: String) -> Bool {
        let body = line.drop { $0 == " " }
        return !body.isEmpty && !body.hasPrefix("#")
    }
}
