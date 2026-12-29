import Foundation

/// A repository as `factory.yaml` names it: `owner/name`, or with its server.
struct FactoryRepositoryName: Equatable, Sendable {
    let host: String
    /// `owner/name`, which is all a search's `repo:` takes.
    let name: String

    init(_ entry: String) {
        let parts = entry.split(separator: "/").map(String.init)
        if parts.count > 2 {
            host = parts.dropLast(2).joined(separator: "/")
            name = parts.suffix(2).joined(separator: "/")
        } else {
            host = "github.com"
            name = entry
        }
    }

    /// The repository a git remote points at; nil when it is a path or unreadable.
    init?(remote: String) {
        var text = remote.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasSuffix("/") { text.removeLast() }
        if text.hasSuffix(".git") { text.removeLast(4) }
        if let url = URL(string: text), let host = url.host, url.scheme != nil {
            self.init(host + url.path)
        } else if let colon = text.firstIndex(of: ":"), !text[..<colon].contains("/") {
            // `git@host:owner/name`
            let host = text[..<colon].split(separator: "@").last.map(String.init) ?? ""
            self.init(host + "/" + text[text.index(after: colon)...])
        } else {
            return nil
        }
        if name.split(separator: "/").count != 2 { return nil }
    }

    func isSame(as other: FactoryRepositoryName) -> Bool {
        host.caseInsensitiveCompare(other.host) == .orderedSame
            && name.caseInsensitiveCompare(other.name) == .orderedSame
    }

    /// The page showing what a search finds, on the repository's own server.
    func searchPage(_ query: String, pullRequests: Bool) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = "/search"
        components.queryItems = [
            .init(name: "q", value: query), .init(name: "type", value: pullRequests ? "pullrequests" : "issues"),
        ]
        return components.url
    }
}
