import Foundation

// MARK: - Factories

extension Strings {
    enum Factories {
        static var empty: String { localized("factories.empty") }
        static var emptyHint: String { localized("factories.empty.hint") }
        static var refreshHelp: String { localized("factories.refresh.help") }
        static var worksOn: String { localized("factories.works.on") }
        static var lanes: String { localized("factories.lanes") }
        static var noLanes: String { localized("factories.lanes.none") }
        static var laneOn: String { localized("factories.lane.on") }
        static var laneOff: String { localized("factories.lane.off") }
        static var tickets: String { localized("factories.lane.tickets") }
        static func every(_ interval: String) -> String { localized("factories.lane.every %@", interval) }
        static func vendorDefault(_ vendor: String) -> String {
            localized("factories.lane.vendor.default %@", vendor)
        }
        static var effort: String { localized("factories.lane.effort") }
        static var allowedVendors: String { localized("factories.lane.vendors.allowed") }
        static var override: String { localized("factories.lane.override") }
        static var runs: String { localized("factories.runs") }
        static var copyRunCommand: String { localized("factories.run.copy") }
        static var retry: String { localized("factories.run.retry") }
        static var retryHelp: String { localized("factories.run.retry.help") }
        static var showLog: String { localized("factories.run.log") }
        static var retryFailed: String { localized("factories.run.retry.failed") }
        static var editLane: String { localized("factories.edit.button") }
        static func editTitle(_ lane: String) -> String { localized("factories.edit.title %@", lane) }
        static var editHint: String { localized("factories.edit.hint") }
        static var addSearch: String { localized("factories.edit.search.add") }
        static var removeSearch: String { localized("factories.edit.search.remove") }
        static var removeLane: String { localized("factories.edit.lane.remove") }
        static func removeLaneConfirm(_ lane: String) -> String {
            localized("factories.edit.lane.remove.confirm %@", lane)
        }
        static var remove: String { localized("factories.edit.remove") }
        static var editNotices: String { localized("factories.edit.notices") }
        static var editInFile: String { localized("factories.edit.inFile") }
        /// The plain name of a lane setting, by the key `lanes.yaml` gives it.
        static func fieldName(_ key: String) -> String {
            // The same setting, wherever the lane keeps it.
            localized("factories.field.\(key == "run.executor" ? "executor" : key)")
        }
        static var ynfRunsThis: String { localized("factories.branch.ynf") }
        static var scratchCopy: String { localized("factories.branch.scratch") }
        static var runNow: String { localized("factories.run.now") }
        static var runSource: String { localized("factories.run.source") }
        static func missingVariables(_ names: String) -> String {
            localized("factories.run.variables.missing %@", names)
        }
        static var editFailed: String { localized("factories.edit.failed") }
        static var editNoYnf: String { localized("factories.edit.no.ynf") }
        static var editStale: String { localized("factories.edit.stale") }
        static var editUnsupported: String { localized("factories.edit.unsupported") }
        static func invalid(_ file: String) -> String { localized("factories.invalid %@", file) }
        static var model: String { localized("factories.lane.model") }
        static var runsIn: String { localized("factories.lane.runs.in") }
        static var environment: String { localized("factories.lane.environment") }
        static var network: String { localized("factories.lane.network") }
        static var networkModelOnly: String { localized("factories.lane.network.model.only") }
        static var attempts: String { localized("factories.lane.attempts") }
        static var openProposals: String { localized("factories.lane.open.proposals") }
        static var budgets: String { localized("factories.lane.budgets") }
        static var pullRequests: String { localized("factories.lane.pull.requests") }
        static var ready: String { localized("factories.lane.pull.requests.ready") }
        static var allowedPaths: String { localized("factories.lane.paths.allowed") }
        static var protectedPaths: String { localized("factories.lane.paths.protected") }
        static var outcomes: String { localized("factories.lane.outcomes") }
        static var labels: String { localized("factories.lane.labels") }
        static var picksUp: String { localized("factories.lane.group.picks.up") }
        static var doesTheWork: String { localized("factories.lane.group.does.the.work") }
        static var limits: String { localized("factories.lane.group.limits") }
        static var happensNext: String { localized("factories.lane.group.happens.next") }
        static var existingPullRequests: String { localized("factories.lane.existing.pull.requests") }
        static func keyWithoutVendor(_ lane: String) -> String {
            localized("factories.issue.key.without.vendor %@", lane)
        }
        static func sameSearch(_ lanes: String) -> String { localized("factories.issue.same.search %@", lanes) }
        static func unreadable(_ file: String) -> String { localized("factories.unreadable %@", file) }
    }
}
