import Foundation

enum GitURLHelper {
    /// Returns a browser-openable URL for a git source reference.
    ///
    /// The source may or may not carry a scheme — ynh has reported both over
    /// time — so every form is accepted: `host/org/repo`, `http(s)://host/org/repo`,
    /// `ssh://git@host[:port]/org/repo`, `git://…` and scp-style `[user@]host:org/repo`,
    /// each optionally ending in `.git` or `/`. Local paths and `file://` return nil.
    static func browserURL(for source: String, path: String? = nil) -> URL? {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.hasPrefix("/"), !trimmed.hasPrefix("."), !trimmed.hasPrefix("~") else { return nil }

        var hostAndPath: String
        let hasScheme: Bool
        if let range = trimmed.range(of: "://") {
            let scheme = trimmed[..<range.lowerBound].lowercased()
            guard ["http", "https", "ssh", "git", "git+ssh"].contains(scheme) else { return nil }
            hostAndPath = String(trimmed[range.upperBound...])
            hasScheme = true
        } else {
            hostAndPath = trimmed
            hasScheme = false
        }

        // Split off the authority (everything before the first `/`).
        let slash = hostAndPath.firstIndex(of: "/") ?? hostAndPath.endIndex
        var authority = String(hostAndPath[..<slash])
        var rest = String(hostAndPath[slash...])
        if let at = authority.lastIndex(of: "@") {
            authority = String(authority[authority.index(after: at)...])
        }
        if let colon = authority.firstIndex(of: ":") {
            let afterColon = String(authority[authority.index(after: colon)...])
            authority = String(authority[..<colon])
            if !hasScheme {
                // scp-style `host:org/repo` → `host/org/repo`
                rest = "/" + afterColon + rest
            }
            // With a scheme, `host:port` — the port is dropped for the browser link.
        }

        hostAndPath = authority + rest
        while true {
            if hostAndPath.hasSuffix("/") {
                hostAndPath.removeLast()
            } else if hostAndPath.hasSuffix(".git") {
                hostAndPath.removeLast(4)
            } else {
                break
            }
        }
        guard !authority.isEmpty, !hostAndPath.isEmpty else { return nil }
        var urlString = "https://\(hostAndPath)"
        if let path, !path.isEmpty {
            urlString += "/tree/HEAD/\(path)"
        }
        return URL(string: urlString)
    }

    /// Strips the scheme and host from a git URL, returning `org/repo`.
    ///
    /// Accepts both `host/org/repo` and `https://host/org/repo` forms.
    static func shortURL(_ url: String) -> String {
        guard !url.hasPrefix("/"), !url.hasPrefix(".") else { return url }
        var stripped = url
        if let range = stripped.range(of: "://") { stripped = String(stripped[range.upperBound...]) }
        let parts = stripped.split(separator: "/", maxSplits: 1)
        return parts.count == 2 ? String(parts[1]) : stripped
    }

    /// Extracts the GitHub (or generic git host) org/owner from a URL.
    ///
    /// Accepts `https://github.com/org/repo` and `github.com/org/repo` forms.
    /// Returns `nil` if the URL has fewer than two path components after the host.
    static func repoOwner(_ url: String) -> String? {
        var stripped = url
        if let range = stripped.range(of: "://") { stripped = String(stripped[range.upperBound...]) }
        guard let hostSlash = stripped.firstIndex(of: "/") else { return nil }
        let afterHost = String(stripped[stripped.index(after: hostSlash)...])
        if let orgSlash = afterHost.firstIndex(of: "/") {
            let org = String(afterHost[..<orgSlash])
            return org.isEmpty ? nil : org
        }
        return nil
    }
}
