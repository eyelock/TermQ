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
        static var next: String { localized("factories.ui.next") }
        static var sectionTickets: String { localized("factories.ui.section.tickets") }
        static var sectionAgent: String { localized("factories.ui.section.agent") }
        static var sectionSandbox: String { localized("factories.ui.section.sandbox") }
        static var sectionOutcomes: String { localized("factories.ui.section.outcomes") }
        static var sectionSummary: String { localized("factories.ui.section.summary") }
        static var advanced: String { localized("factories.ui.advanced") }
        static var add: String { localized("factories.ui.add") }
        static var choose: String { localized("factories.ui.choose") }
        static var notSet: String { localized("factories.ui.notSet") }
        static var kindTitle: String { localized("factories.ui.kind.title") }
        static var kindOriginate: String { localized("factories.ui.kind.originate") }
        static var kindAdopt: String { localized("factories.ui.kind.adopt") }
        static var repository: String { localized("factories.ui.repository") }
        static var openOnly: String { localized("factories.ui.openOnly") }
        static var withLabels: String { localized("factories.ui.withLabels") }
        static var label: String { localized("factories.ui.label") }
        static var harnessNoRepository: String { localized("factories.ui.harness.repositoryMissing") }
        static var howTitle: String { localized("factories.ui.how.title") }
        static var howFocus: String { localized("factories.ui.how.focus") }
        static var howPrompt: String { localized("factories.ui.how.prompt") }
        static var howTicket: String { localized("factories.ui.how.ticket") }
        static var prompt: String { localized("factories.ui.prompt") }
        static var promptName: String { localized("factories.ui.prompt.name") }
        static var promptNameHint: String { localized("factories.ui.prompt.name.hint") }
        static var promptNeedsHarness: String { localized("factories.ui.prompt.needsHarness") }
        static var modelTitle: String { localized("factories.ui.model.title") }
        static var variablesHint: String { localized("factories.ui.variables.hint") }
        static var hostsHint: String { localized("factories.ui.hosts.hint") }
        static var howMuch: String { localized("factories.ui.howMuch") }
        static var pathsHint: String { localized("factories.ui.paths.hint") }
        static var outcomesHint: String { localized("factories.ui.outcomes.hint") }
        static var reactOpenPr: String { localized("factories.ui.react.openPr") }
        static var reactEscalate: String { localized("factories.ui.react.escalate") }
        static var reactRetryOnce: String { localized("factories.ui.react.retryOnce") }
        static var reactRetryTwice: String { localized("factories.ui.react.retryTwice") }
        static var reactCiOutput: String { localized("factories.ui.react.ciOutput") }
        static var reactComments: String { localized("factories.ui.react.comments") }
        static var kindOriginateHint: String { localized("factories.ui.kind.originate.hint") }
        static var kindAdoptHint: String { localized("factories.ui.kind.adopt.hint") }
        static var addCondition: String { localized("factories.ui.search.add.condition") }
        static var ruleHint: String { localized("factories.ui.rule.hint") }
        static var conditionNotDraft: String { localized("factories.ui.rule.notDraft") }
        static var conditionNotFork: String { localized("factories.ui.rule.notFork") }
        static var conditionCiFailed: String { localized("factories.ui.rule.ciFailed") }
        static var conditionWithoutLabel: String { localized("factories.ui.rule.without") }
        static var conditionWithLabel: String { localized("factories.ui.rule.with") }
        static var openSearch: String { localized("factories.ui.search.open") }
        static var noLabels: String { localized("factories.ui.labels.none") }
        static var reactPush: String { localized("factories.ui.react.push") }
        static func harnessById(_ value: String) -> String { localized("factories.ui.harness.byId %@", value) }
        static func harnessInImage(_ value: String) -> String { localized("factories.ui.harness.inImage %@", value) }
        static var harnessShownFromFactory: String { localized("factories.ui.harness.fromFactory") }
        static func harnessFolder(_ value: String) -> String { localized("factories.ui.harness.folder %@", value) }
        static func copyFrom(_ value: String) -> String { localized("factories.ui.harness.copyFrom %@", value) }
        static var copyTo: String { localized("factories.ui.harness.copyTo") }
        static var copyOutside: String { localized("factories.ui.harness.copyOutside") }
        static var inRepository: String { localized("factories.ui.harness.inRepository") }
        static var yoursCopied: String { localized("factories.ui.harness.yoursCopied") }
        static var yoursInImage: String { localized("factories.ui.harness.yoursInImage") }
        static var noneFound: String { localized("factories.ui.harness.noneFound") }
        static var search: String { localized("factories.ui.harness.search") }
        static func focusCount(_ value: Int) -> String { localized("factories.ui.harness.focuses %lld", value) }
        static var none: String { localized("factories.ui.none") }
        static var profileOverrides: String { localized("factories.ui.profile.overrides") }
        static func focusMissing(_ value: String) -> String { localized("factories.ui.focus.missing %@", value) }
        static var vendorsDefault: String { localized("factories.ui.vendor.default") }
        static var yes: String { localized("factories.ui.yes") }
        static var no: String { localized("factories.ui.no") }
        static var addCheck: String { localized("factories.ui.checks.add") }
        static var helpHarness: String { localized("factories.ui.help.harness") }
        static var helpAutoApprove: String { localized("factories.ui.help.autoApprove") }
        static var helpTelemetry: String { localized("factories.ui.help.telemetry") }
        static var helpArgv: String { localized("factories.ui.help.argv") }
        static var helpCommandImage: String { localized("factories.ui.help.commandImage") }
        static var helpResultFile: String { localized("factories.ui.help.resultFile") }
        static var helpVendors: String { localized("factories.ui.help.vendors") }
        static var helpSensors: String { localized("factories.ui.help.sensors") }
        static var helpBase: String { localized("factories.ui.help.base") }
        static var helpSandbox: String { localized("factories.ui.help.sandbox") }
        static var helpImageUser: String { localized("factories.ui.help.imageUser") }
        static var helpAppendOnly: String { localized("factories.ui.help.appendOnly") }
        static var helpReviewPaths: String { localized("factories.ui.help.reviewPaths") }
        static var helpYield: String { localized("factories.ui.help.yield") }
        static var helpMinSample: String { localized("factories.ui.help.minSample") }
        static var helpRetention: String { localized("factories.ui.help.retention") }
        static var helpNoCi: String { localized("factories.ui.help.noCi") }
        static var helpNotYet: String { localized("factories.ui.help.notYet") }
        static var helpLabels: String { localized("factories.ui.help.labels") }
        static var inWords: String { localized("factories.ui.summary.inWords") }
        static var asYaml: String { localized("factories.ui.summary.asYaml") }
        static var yamlHint: String { localized("factories.ui.summary.yamlHint") }
        static var copy: String { localized("factories.ui.copy") }
        static var harnessNotFound: String { localized("factories.ui.harness.notFound") }
        static var validate: String { localized("factories.ui.validate") }
        static var helpModel: String { localized("factories.ui.help.model") }
        static var checkTitle: String { localized("factories.ui.check.title") }
        static var checkYnfPassed: String { localized("factories.ui.check.ynfPassed") }
        static var checkRuleUnbalanced: String { localized("factories.ui.check.rule.unbalanced") }
        static func checkRuleUnknown(_ value: String) -> String {
            localized("factories.ui.check.rule.unknown %@", value)
        }
        static var checkPrompt: String { localized("factories.ui.check.prompt") }
        static var checkHarness: String { localized("factories.ui.check.harness") }
        static func checkProfile(_ value: String) -> String { localized("factories.ui.check.profile %@", value) }
        static var checkNoSearch: String { localized("factories.ui.check.search.none") }
        static var checkSearchNoRepository: String { localized("factories.ui.check.search.repoMissing") }
        static func checkRepository(_ value: String) -> String {
            localized("factories.ui.check.search.repository %@", value)
        }
        static var checkSearchNotRun: String { localized("factories.ui.check.search.notRun") }
        static func checkMatches(_ value: Int) -> String { localized("factories.ui.check.search.matches %lld", value) }
        static func checkVariables(_ value: String) -> String { localized("factories.ui.check.variables %@", value) }
        static var checkNotRun: String { localized("factories.ui.check.notRun") }
        static var summaryWill: String { localized("factories.ui.summary.will") }
        static var summaryChanges: String { localized("factories.ui.summary.changes") }
        static var summaryNoChanges: String { localized("factories.ui.summary.noChanges") }
        static var summaryRemoved: String { localized("factories.ui.summary.removed") }
        static var summaryCommit: String { localized("factories.ui.summary.commit") }
        static var editNoYnh: String { localized("factories.ui.ynhMissing") }
        static func inherited(_ title: String) -> String { localized("factories.ui.inherited %@", title) }
        static func harnessWillCopy(_ path: String) -> String { localized("factories.ui.harness.willCopy %@", path) }
        static func summaryNewFocus(_ name: String) -> String { localized("factories.ui.summary.newFocus %@", name) }
        static var ynfRunsThis: String { localized("factories.branch.ynf") }
        static var scratchCopy: String { localized("factories.branch.scratch") }
        static var noConfig: String { localized("factories.config.none") }
        static var ynfConfig: String { localized("factories.config.file") }
        static var loading: String { localized("factories.loading") }
        static var typedTask: String { localized("factories.run.typed") }
        static var retryNote: String { localized("factories.run.retry.note") }
        static var setUp: String { localized("factories.config.setUp") }
        static var setUpHint: String { localized("factories.config.setUp.hint") }
        static var setUpNoRemote: String { localized("factories.config.setUp.noRemote") }
        static func setUpNotPushed(_ branch: String) -> String {
            localized("factories.config.setUp.notPushed %@", branch)
        }
        static var lanesLocal: String { localized("factories.lanes.local") }
        static var takeOver: String { localized("factories.run.takeOver") }
        static var takeOverHelp: String { localized("factories.run.takeOver.help") }
        static func takeOverNoRepository(_ name: String) -> String {
            localized("factories.run.takeOver.noRepository %@", name)
        }
        static var openPullRequest: String { localized("factories.run.open.pr") }
        static var openIssue: String { localized("factories.run.open.issue") }
        static var copyReason: String { localized("factories.run.copy.reason") }
        static var copyLog: String { localized("factories.run.copy.log") }
        static var runNow: String { localized("factories.run.now") }
        static var needsYou: String { localized("factories.tab.needs.you") }
        static var needsYouNone: String { localized("factories.tab.needs.you.none") }
        static var noRuns: String { localized("factories.runs.none") }
        static var showAllRuns: String { localized("factories.runs.show.all") }
        static func runsShowing(_ shown: Int, _ total: Int) -> String {
            localized("factories.runs.showing %lld %lld", shown, total)
        }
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
