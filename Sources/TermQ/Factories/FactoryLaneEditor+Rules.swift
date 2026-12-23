import SwiftUI

extension FactoryLaneEditor {
    // MARK: - Sandbox

    @ViewBuilder
    var sandbox: some View {
        FactoryCard(title: Strings.Factories.fieldName("executor")) {
            choice(
                model.field("run.executor") == nil ? "executor" : "run.executor",
                plain(["docker", "ecs", "k8s-job", "ci-inline", "process"]))
            combo("run.image", [])
        }
        FactoryCard(title: Strings.Factories.fieldName("run.env"), hint: Strings.Factories.variablesHint) {
            tokens("run.env", model.sources.variables)
        }
        FactoryCard(title: Strings.Factories.fieldName("run.egress.allow"), hint: Strings.Factories.hostsHint) {
            tokens("run.egress.allow", ["github.com", "proxy.golang.org", "sum.golang.org", "registry.npmjs.org"])
        }
        DisclosureGroup(Strings.Factories.advanced) {
            VStack(alignment: .leading, spacing: 14) {
                helped("run.ynh.base", Strings.Factories.helpBase)
                choice("run.ynh.sandbox", plain(["srt"]))
                note(Strings.Factories.helpSandbox)
                choice("run.command.image_user", yesNo)
                note(Strings.Factories.helpImageUser)
            }
            .padding(.top, 10)
        }
    }

    var yesNo: [(value: String, title: String)] {
        [("true", Strings.Factories.yes), ("false", Strings.Factories.no)]
    }

    /// A list with what it is for under it.
    private func listed(_ name: String, _ help: String?, _ options: [String]) -> some View {
        row(Strings.Factories.fieldName(name)) {
            tokens(name, options)
            if let help { note(help) }
        }
    }

    // MARK: - Limits

    @ViewBuilder
    var limits: some View {
        FactoryCard(title: Strings.Factories.howMuch) {
            combo("attempts", ["1", "2", "3", "5"])
            combo("stop.max_open_proposals", ["1", "2", "3", "5"])
            combo("run.ynh.budgets.max_turns", ["10", "20", "40", "80"])
            combo("run.ynh.budgets.max_tokens", ["500000", "1000000", "3000000"])
            combo("run.ynh.budgets.max_wall", ["10m", "20m", "45m", "2h"])
        }
        FactoryCard(title: Strings.Factories.fieldName("pr.allowed_paths"), hint: Strings.Factories.pathsHint) {
            tokens("pr.allowed_paths", ["**/*.md", "Docs/**", "**/*.go", "**/*.swift", "**/*.ts"])
        }
        FactoryCard(title: Strings.Factories.fieldName("pr.protected_paths")) {
            tokens("pr.protected_paths", ["Makefile", "**/testdata/**", "infra/**"])
        }
        DisclosureGroup(Strings.Factories.advanced) {
            VStack(alignment: .leading, spacing: 14) {
                listed("pr.append_only_paths", Strings.Factories.helpAppendOnly, ["CHANGELOG.md", "migrations/**"])
                listed("pr.review_paths", Strings.Factories.helpReviewPaths, [".github/**", "Makefile"])
                combo("stop.yield_floor", ["0.25", "0.5", "0.75"])
                note(Strings.Factories.helpYield)
                combo("stop.min_sample", ["10", "20", "50"])
                note(Strings.Factories.helpMinSample)
                combo("retention", ["7d", "30d", "90d"])
                note(Strings.Factories.helpRetention)
                combo("no_ci_after", ["0s", "15m", "30m", "1h"])
                note(Strings.Factories.helpNoCi)
                combo("stop.review_time_ceiling", ["1d", "3d", "7d"])
                combo("stop.escaped_defects", ["0", "1", "3"])
                note(Strings.Factories.helpNotYet)
            }
            .padding(.top, 10)
        }
    }

    // MARK: - Outcomes

    /// The events a lane reacts to and what it can do about each.
    static let events = [
        "converged", "ci_failed", "changes_requested", "no_ci", "outcome.budget", "outcome.stuck", "outcome.error",
        "outcome.tamper",
    ]

    static func reactions(for event: String, adopts: Bool) -> [(value: String, title: String)] {
        // As a saved value is shown, so a reopened lane matches its choice.
        offered(for: event, adopts: adopts).map { (FactoryValue.typed($0.value).inline, $0.title) }
    }

    private static func offered(for event: String, adopts: Bool) -> [(value: String, title: String)] {
        let escalate = (value: "escalate", title: Strings.Factories.reactEscalate)
        switch event {
        case "converged":
            return adopts
                ? [("push_commit", Strings.Factories.reactPush), escalate]
                : [("open_pr", Strings.Factories.reactOpenPr), escalate]
        case "no_ci": return [escalate]
        case "ci_failed":
            return [
                escalate, ("{retry: 1, then: escalate}", Strings.Factories.reactRetryOnce),
                ("{retry: 2, then: escalate}", Strings.Factories.reactRetryTwice),
                ("{resume_with: ci_output, max: 2, then: escalate}", Strings.Factories.reactCiOutput),
            ]
        case "changes_requested":
            return [
                escalate, ("{max: 2, resume_with: review_comments}", Strings.Factories.reactComments),
                ("{retry: 1, then: escalate}", Strings.Factories.reactRetryOnce),
            ]
        default: return [escalate, ("{retry: 1, then: escalate}", Strings.Factories.reactRetryOnce)]
        }
    }

    @ViewBuilder
    var outcomes: some View {
        FactoryCard(title: Strings.Factories.sectionOutcomes, hint: Strings.Factories.outcomesHint) {
            ForEach(Self.events, id: \.self) { event in
                choice("when.\(event)", Self.reactions(for: event, adopts: model.adopts))
            }
        }
        if !model.adopts {
            FactoryCard(title: Strings.Factories.pullRequests) {
                choice("pr.draft", [("true", Strings.Actions.draft), ("false", Strings.Factories.ready)])
            }
        }
        DisclosureGroup(Strings.Factories.advanced) {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(["outcome.operator_error", "outcome.aborted"], id: \.self) { event in
                    choice("when.\(event)", Self.reactions(for: event, adopts: model.adopts))
                }
                note(Strings.Factories.helpLabels)
                ForEach(["on_claim", "on_propose", "on_review", "on_escalate", "on_done"], id: \.self) { event in
                    listed("labels.\(event).add", nil, knownLabels)
                    listed("labels.\(event).remove", nil, knownLabels)
                }
            }
            .padding(.top, 10)
        }
    }
}
