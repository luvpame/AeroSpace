@testable import AppBundle
import Common
import Testing

@MainActor
@Suite(.serializedGlobally)
struct TrailingReconciliationDecisionTest {
    @Test func focusFollowsMouseNeverSchedules() {
        for required in [TrailingReconciliationRequirement.required, .notRequired] {
            for pending in [true, false] {
                for sessionRequires in [true, false] {
                    #expect(!shouldScheduleTrailingReconciliation(
                        isFocusFollowsMouse: true,
                        trailingReconciliation: required,
                        reconciliationWasPending: pending,
                        sessionRequiresTrailingReconciliation: sessionRequires,
                    ))
                }
            }
        }
    }

    @Test func readOnlyCommandWithoutSideEffectsSkipsScan() {
        #expect(!shouldScheduleTrailingReconciliation(
            isFocusFollowsMouse: false,
            trailingReconciliation: .notRequired,
            reconciliationWasPending: false,
            sessionRequiresTrailingReconciliation: false,
        ))
    }

    @Test func readOnlyCommandWithPendingScanSchedules() {
        #expect(shouldScheduleTrailingReconciliation(
            isFocusFollowsMouse: false,
            trailingReconciliation: .notRequired,
            reconciliationWasPending: true,
            sessionRequiresTrailingReconciliation: false,
        ))
    }

    @Test func readOnlyCommandThatRanUserCallbacksSchedules() {
        // A list command may be the first session to observe an external focus change; the
        // focus-changed user callbacks then execute arbitrary commands inside the list session.
        #expect(shouldScheduleTrailingReconciliation(
            isFocusFollowsMouse: false,
            trailingReconciliation: .notRequired,
            reconciliationWasPending: false,
            sessionRequiresTrailingReconciliation: true,
        ))
    }

    @Test func mutatingCommandAlwaysSchedules() {
        for pending in [true, false] {
            for sessionRequires in [true, false] {
                #expect(shouldScheduleTrailingReconciliation(
                    isFocusFollowsMouse: false,
                    trailingReconciliation: .required,
                    reconciliationWasPending: pending,
                    sessionRequiresTrailingReconciliation: sessionRequires,
                ))
            }
        }
    }
}
