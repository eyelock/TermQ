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
}
