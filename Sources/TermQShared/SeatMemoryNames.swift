import Foundation

/// The names ynm keeps memories under. A seat's notes are in `seat/<seat>`, or
/// in `wheelhouse/<wheelhouse>/seat/<seat>`; a Wheelhouse may hold either while
/// it moves from one to the other. Only this type knows both forms.
public enum SeatMemoryNames {
    /// Whose a memory is, as one seat sees it.
    public enum Owner: Equatable, Sendable, CaseIterable {
        case ownSeat
        case shared
        case human
        case otherSeat
    }

    private static let seats = "seat"
    private static let wheelhouses = "wheelhouse"

    /// Where `seat` keeps its notes. `wheelhouse` is the Wheelhouse's name;
    /// without one only the short form can be told.
    public static func places(forSeat seat: String, wheelhouse: String?) -> [String] {
        allSeatPlaces(wheelhouse: wheelhouse).map { "\($0)/\(seat)" }
    }

    /// Where every seat's notes are, under one.
    public static func allSeatPlaces(wheelhouse: String?) -> [String] {
        [seats] + (wheelhouse.map { ["\(wheelhouses)/\($0)/\(seats)"] } ?? [])
    }

    /// The seat a namespace belongs to, and its Wheelhouse when the name says.
    /// Nil when it is no seat's.
    public static func seat(of namespace: String) -> (wheelhouse: String?, seat: String)? {
        let parts = namespace.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        if parts.count >= 2, parts[0] == seats { return (nil, parts[1]) }
        if parts.count >= 4, parts[0] == wheelhouses, parts[2] == seats { return (parts[1], parts[3]) }
        return nil
    }

    /// Whether `namespace` is where `seat` keeps its notes. A seat of the same
    /// name in another Wheelhouse is another seat.
    public static func isPlace(_ namespace: String, ofSeat seat: String, wheelhouse: String?) -> Bool {
        guard let found = Self.seat(of: namespace), found.seat == seat else { return false }
        return found.wheelhouse == nil || found.wheelhouse == wheelhouse
    }

    public static func owner(of namespace: String, seat: String, wheelhouse: String?) -> Owner {
        if Self.seat(of: namespace) != nil {
            return isPlace(namespace, ofSeat: seat, wheelhouse: wheelhouse) ? .ownSeat : .otherSeat
        }
        let parts = namespace.split(separator: "/").map(String.init)
        // `user/<id>`, and `wheelhouse/<wheelhouse>/human/<name>`.
        let isHuman =
            ["user", "human"].contains(parts.first ?? "")
            || (parts.count >= 3 && parts[0] == wheelhouses && parts[2] == "human")
        return isHuman ? .human : .shared
    }
}
