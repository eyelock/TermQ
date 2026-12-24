import Foundation

/// The pages about seats visited before and after the one shown. Terminals
/// aren't pages, so they aren't part of it.
struct WheelhousePageHistory {
    private(set) var earlier: [WheelhousePanel] = []
    private(set) var later: [WheelhousePanel] = []
    /// The page last visited.
    private var current: WheelhousePanel?
    private static let limit = 50

    /// Going somewhere new drops what was ahead.
    mutating func visit(_ page: WheelhousePanel) {
        guard page != .terminals, page != current else { return }
        if let current {
            earlier = Array((earlier + [current]).suffix(Self.limit))
            later = []
        }
        current = page
    }

    /// Swaps the page last visited for `page`, as one entry: the same place,
    /// with more said about it.
    mutating func amend(_ page: WheelhousePanel) { current = page }

    mutating func back() -> WheelhousePanel? {
        guard let page = earlier.popLast() else { return nil }
        if let current { later.append(current) }
        current = page
        return page
    }

    mutating func forward() -> WheelhousePanel? {
        guard let page = later.popLast() else { return nil }
        if let current { earlier.append(current) }
        current = page
        return page
    }

    /// Drops every page `gone` says is no longer there, the last visited too.
    mutating func forget(where gone: (WheelhousePanel) -> Bool) {
        earlier.removeAll(where: gone)
        later.removeAll(where: gone)
        if let current, gone(current) { self.current = nil }
    }
}
