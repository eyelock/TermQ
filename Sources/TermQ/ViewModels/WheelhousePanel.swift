import Foundation

/// What fills the Wheelhouse's main panel.
enum WheelhousePanel: Equatable {
    case terminals
    /// Every seat's sessions.
    case activity
    case seat(WheelhouseSeatPage)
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
