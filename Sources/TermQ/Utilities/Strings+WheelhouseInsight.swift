import Foundation
import TermQShared

// MARK: - Wheelhouse activity and seat memory

extension Strings {
    enum WheelhouseInsight {
        static var terminals: String { localized("wheelhouse.insight.terminals") }
        static var activity: String { localized("wheelhouse.insight.activity") }
        static var memory: String { localized("wheelhouse.insight.memory") }
        static var memories: String { localized("wheelhouse.insight.memories") }
        static var allSeats: String { localized("wheelhouse.insight.all.seats") }
        static func readAt(_ time: String) -> String { localized("wheelhouse.insight.read.at %@", time) }
        static var reading: String { localized("wheelhouse.insight.reading") }
        static var back: String { localized("wheelhouse.insight.back") }
        static var forward: String { localized("wheelhouse.insight.forward") }
        static var nothingFound: String { localized("wheelhouse.insight.nothing.found") }
        static var allDays: String { localized("wheelhouse.insight.all.days") }
        static func range(_ first: Int, _ last: Int, of all: Int) -> String {
            localized("wheelhouse.insight.range %ld %ld %ld", first, last, all)
        }
        static var resetZoom: String { localized("wheelhouse.insight.reset.zoom") }
        static var zoomHint: String { localized("wheelhouse.insight.zoom.hint") }
        static var costWithStarted: String { localized("wheelhouse.insight.cost.with.started") }
        static var total: String { localized("wheelhouse.insight.total") }
        static var latestChange: String { localized("wheelhouse.insight.latest.change") }
        static func shownOf(_ shown: Int, _ total: Int) -> String {
            localized("wheelhouse.insight.shown.of %ld %ld", shown, total)
        }
        static var wheelhouseMemoryFailed: String { localized("wheelhouse.insight.wheelhouse.memory.failed") }
        static var readAgain: String { localized("wheelhouse.insight.read.again") }

        static func window(_ window: YnrWindow) -> String {
            switch window {
            case .today: return localized("wheelhouse.insight.window.today")
            case .week: return localized("wheelhouse.insight.window.week")
            case .month: return localized("wheelhouse.insight.window.month")
            }
        }

        // MARK: Activity

        static var openNow: String { localized("wheelhouse.insight.open.now") }
        static var sessions: String { localized("wheelhouse.insight.sessions") }
        static var sessionTime: String { localized("wheelhouse.insight.session.time") }
        static var cost: String { localized("wheelhouse.insight.cost") }
        static func costReported(_ seats: Int, of all: Int) -> String {
            localized("wheelhouse.insight.cost.reported %ld %ld", seats, all)
        }
        static var notReported: String { localized("wheelhouse.insight.not.reported") }
        static var worthALook: String { localized("wheelhouse.insight.worth.a.look") }
        static var nothingStandsOut: String { localized("wheelhouse.insight.nothing.stands.out") }
        static func latestAt(_ time: String) -> String { localized("wheelhouse.insight.latest.at %@", time) }
        static func showAll(_ count: Int) -> String { localized("wheelhouse.insight.show.all %ld", count) }
        static var showFewer: String { localized("wheelhouse.insight.show.fewer") }
        static var started: String { localized("wheelhouse.insight.started") }
        static var seat: String { localized("wheelhouse.insight.seat") }
        static var startedBy: String { localized("wheelhouse.insight.started.by") }
        static var result: String { localized("wheelhouse.insight.result") }
        static var length: String { localized("wheelhouse.insight.length") }
        static var sessionsBySeat: String { localized("wheelhouse.insight.sessions.by.seat") }

        static func state(_ state: YnrSessionState) -> String {
            switch state {
            case .open: return localized("wheelhouse.insight.state.open")
            case .ended: return localized("wheelhouse.insight.state.ended")
            case .failed: return localized("wheelhouse.insight.state.failed")
            case .stopped: return localized("wheelhouse.insight.state.stopped")
            case .killed: return localized("wheelhouse.insight.state.killed")
            case .didNotStart: return localized("wheelhouse.insight.state.did.not.start")
            case .noEndRecorded: return localized("wheelhouse.insight.state.no.end")
            }
        }

        /// What a session that didn't finish means for the person reading.
        static func advice(_ state: YnrSessionState) -> String? {
            switch state {
            case .stopped: return localized("wheelhouse.insight.advice.stopped")
            case .killed: return localized("wheelhouse.insight.advice.killed")
            case .failed: return localized("wheelhouse.insight.advice.failed")
            case .open, .ended, .didNotStart, .noEndRecorded: return nil
            }
        }

        static func askSeat(_ seat: String) -> String { localized("wheelhouse.insight.ask.seat %@", seat) }
        static var askSeatHelp: String { localized("wheelhouse.insight.ask.seat.help") }

        // MARK: One seat's activity

        static var whereTimeWent: String { localized("wheelhouse.insight.where.time.went") }
        static var model: String { localized("wheelhouse.insight.model") }
        static var tools: String { localized("wheelhouse.insight.tools") }
        static var waitingForYou: String { localized("wheelhouse.insight.waiting.for.you") }
        static var idle: String { localized("wheelhouse.insight.idle") }
        static var modelRequests: String { localized("wheelhouse.insight.model.requests") }
        static var tokensIn: String { localized("wheelhouse.insight.tokens.in") }
        static var tokensOut: String { localized("wheelhouse.insight.tokens.out") }
        static var noBreakdown: String { localized("wheelhouse.insight.no.breakdown") }
        static var noBreakdownHelp: String { localized("wheelhouse.insight.no.breakdown.help") }
        static var whatHappened: String { localized("wheelhouse.insight.what.happened") }
        static func exitCode(_ code: Int) -> String { localized("wheelhouse.insight.exit.code %ld", code) }
        static var sessionStarted: String { localized("wheelhouse.insight.event.started") }
        static var sessionFinished: String { localized("wheelhouse.insight.event.finished") }
        static func startedSeat(_ seat: String) -> String {
            localized("wheelhouse.insight.event.started.seat %@", seat)
        }
        static func usedSkill(_ name: String) -> String { localized("wheelhouse.insight.event.skill %@", name) }
        static func tookItem(_ item: String) -> String { localized("wheelhouse.insight.event.took %@", item) }
        static func releasedItem(_ item: String) -> String { localized("wheelhouse.insight.event.released %@", item) }
        static func closedItem(_ item: String) -> String { localized("wheelhouse.insight.event.closed %@", item) }
        static func toolsFailed(_ count: Int) -> String {
            localized("wheelhouse.insight.event.tools.failed %ld", count)
        }
        static func waited(_ tool: String, _ time: String) -> String {
            localized("wheelhouse.insight.event.waited %@ %@", tool, time)
        }

        // MARK: Empty and failed

        static var installYnr: String { localized("wheelhouse.insight.install.ynr") }
        static var installYnrMessage: String { localized("wheelhouse.insight.install.ynr.message") }
        static var updateYnr: String { localized("wheelhouse.insight.update.ynr") }
        static var updateYnrMessage: String { localized("wheelhouse.insight.update.ynr.message") }
        static var activityFailed: String { localized("wheelhouse.insight.activity.failed") }
        static var noSessions: String { localized("wheelhouse.insight.no.sessions") }
        static var noSessionsMessage: String { localized("wheelhouse.insight.no.sessions.message") }
        static var installYnm: String { localized("wheelhouse.insight.install.ynm") }
        static var installYnmMessage: String { localized("wheelhouse.insight.install.ynm.message") }
        static var memoryFailed: String { localized("wheelhouse.insight.memory.failed") }
        static func noMemories(_ seat: String) -> String { localized("wheelhouse.insight.no.memories %@", seat) }
        static func noMemoriesMessage(_ seat: String) -> String {
            localized("wheelhouse.insight.no.memories.message %@", seat)
        }

        // MARK: Memory

        static func remembers(_ seat: String) -> String { localized("wheelhouse.insight.remembers %@", seat) }
        static var everything: String { localized("wheelhouse.insight.everything") }
        static var atStartView: String { localized("wheelhouse.insight.start.view") }
        static var blockSize: String { localized("wheelhouse.insight.start.block.size") }
        static func size(_ size: SeatMemorySize) -> String {
            switch size {
            case .small: return localized("wheelhouse.insight.start.size.small")
            case .medium: return localized("wheelhouse.insight.start.size.medium")
            case .large: return localized("wheelhouse.insight.start.size.large")
            }
        }
        static func sizeInUse(_ size: String) -> String {
            localized("wheelhouse.insight.start.size.in.use %@", size)
        }
        static func charactersUsed(_ used: Int, of limit: Int) -> String {
            localized("wheelhouse.insight.start.characters %ld %ld", used, limit)
        }
        static func leftOut(_ count: Int) -> String { localized("wheelhouse.insight.start.left.out %ld", count) }
        static func unread(_ count: Int) -> String { localized("wheelhouse.insight.start.unread %ld", count) }
        static var nothingAtStart: String { localized("wheelhouse.insight.start.nothing") }
        static var startNoHook: String { localized("wheelhouse.insight.start.no.hook") }
        static var startNeedsShell: String { localized("wheelhouse.insight.start.needs.shell") }
        static var startNeedsNewerYnm: String { localized("wheelhouse.insight.start.needs.newer.ynm") }
        static var startFailed: String { localized("wheelhouse.insight.start.failed") }

        static func fault(_ fault: SeatStartFault, seat: String) -> String {
            switch fault {
            case .noNamespace: return localized("wheelhouse.insight.start.fault.no.namespace %@", seat)
            case .severalHooks: return localized("wheelhouse.insight.start.fault.several.hooks %@", seat)
            case .noneOfOwn: return localized("wheelhouse.insight.start.fault.none.of.own %@", seat)
            case .otherSeats: return localized("wheelhouse.insight.start.fault.other.seats %@", seat)
            }
        }

        static func group(_ owner: SeatMemoryNames.Owner, seat: String, count: Int) -> String {
            switch owner {
            case .ownSeat: return localized("wheelhouse.insight.start.group.own %@ %ld", seat, count)
            case .shared: return localized("wheelhouse.insight.start.group.shared %ld", count)
            case .human: return localized("wheelhouse.insight.start.group.human %ld", count)
            case .otherSeat: return localized("wheelhouse.insight.start.group.other %ld", count)
            }
        }
        static var allTypes: String { localized("wheelhouse.insight.all.types") }
        static var noMatches: String { localized("wheelhouse.insight.no.matches") }
        static var weightLeft: String { localized("wheelhouse.insight.weight.left") }
        static var weightLeftHelp: String { localized("wheelhouse.insight.weight.left.help") }
        static var type: String { localized("wheelhouse.insight.type") }
        static var importance: String { localized("wheelhouse.insight.importance") }
        static var written: String { localized("wheelhouse.insight.written") }
        static var changed: String { localized("wheelhouse.insight.changed") }
        static var versions: String { localized("wheelhouse.insight.versions") }
        static var tags: String { localized("wheelhouse.insight.tags") }
        static var atStart: String { localized("wheelhouse.insight.at.start") }
        static var loaded: String { localized("wheelhouse.insight.loaded") }
        static var loadedPinned: String { localized("wheelhouse.insight.loaded.pinned") }
        static var notLoaded: String { localized("wheelhouse.insight.not.loaded") }

        static func kind(_ kind: SeatMemoryKind) -> String {
            switch kind {
            case .working: return localized("wheelhouse.insight.kind.working")
            case .episodic: return localized("wheelhouse.insight.kind.episodic")
            case .semantic: return localized("wheelhouse.insight.kind.semantic")
            case .procedural: return localized("wheelhouse.insight.kind.procedural")
            case .reflective: return localized("wheelhouse.insight.kind.reflective")
            case .reference: return localized("wheelhouse.insight.kind.reference")
            case .other(let raw): return raw.capitalized
            }
        }

        static func kindPurpose(_ kind: SeatMemoryKind) -> String? {
            switch kind {
            case .working: return localized("wheelhouse.insight.kind.working.purpose")
            case .episodic: return localized("wheelhouse.insight.kind.episodic.purpose")
            case .semantic: return localized("wheelhouse.insight.kind.semantic.purpose")
            case .procedural: return localized("wheelhouse.insight.kind.procedural.purpose")
            case .reflective: return localized("wheelhouse.insight.kind.reflective.purpose")
            case .reference: return localized("wheelhouse.insight.kind.reference.purpose")
            case .other: return nil
            }
        }
    }
}
