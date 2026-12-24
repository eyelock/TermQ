import Foundation

/// What fills the Wheelhouse's main panel.
enum WheelhousePanel: Equatable {
    case terminals
    /// Every seat's sessions.
    case activity
    case seat(WheelhouseSeatPage)
    /// One Wheelhouse's page: every seat of it.
    case wheelhouse(root: String, tab: WheelhouseSeatPage.Tab)

    /// Which of the Activity and Memories tabs this is, if either.
    var tab: WheelhouseSeatPage.Tab? {
        switch self {
        case .terminals: return nil
        case .activity: return .activity
        case .seat(let page): return page.tab
        case .wheelhouse(_, let tab): return tab
        }
    }

    /// The one Wheelhouse the page is about, if it is about one.
    var root: String? {
        switch self {
        case .terminals, .activity: return nil
        case .seat(let page): return page.root
        case .wheelhouse(let root, _): return root
        }
    }
}

/// One seat's page: what it did, or what it remembers.
struct WheelhouseSeatPage: Equatable {
    enum Tab: Equatable {
        case activity
        case memory
    }

    /// The Wheelhouse's root and the seat's command.
    let root: String
    let command: String
    var tab: Tab
    /// The session picked on the activity tab.
    var session: String?
    /// When that session started. A session ynr hasn't recorded yet gets
    /// another id once it has, and is found again by this.
    var sessionStart: Date?
}
