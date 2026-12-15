@testable import AppBundle
import Common
import Testing

@MainActor
@Suite(.serializedGlobally)
struct ReconciliationEpochsTest {
    @Test func nothingScheduledIsNotPending() {
        let epochs = ReconciliationEpochs()
        #expect(!epochs.scanIsPending)
    }

    @Test func scheduleThenCompleteIsNotPending() {
        var epochs = ReconciliationEpochs()
        let epoch = epochs.scheduleScan()
        #expect(epochs.scanIsPending)
        epochs.markScanCompleted(epoch: epoch)
        #expect(!epochs.scanIsPending)
    }

    @Test func staleCompletionNeverClearsNewerPendingState() {
        // The critical interleaving: scan A is scheduled, then scan B is scheduled (replacing A),
        // then stale scan A completes. B's pending state must survive.
        var epochs = ReconciliationEpochs()
        let a = epochs.scheduleScan()
        let b = epochs.scheduleScan()
        epochs.markScanCompleted(epoch: a)
        #expect(epochs.scanIsPending)
        epochs.markScanCompleted(epoch: b)
        #expect(!epochs.scanIsPending)
    }

    @Test func cancellationStyleSequence() {
        // Scan A is scheduled but canceled (never marked completed). Scan B is scheduled as its
        // replacement and completes. Nothing must be left pending.
        var epochs = ReconciliationEpochs()
        _ = epochs.scheduleScan() // A: scheduled, then canceled -> no completion
        let b = epochs.scheduleScan()
        epochs.markScanCompleted(epoch: b)
        #expect(!epochs.scanIsPending)
    }

    @Test func canceledNewerScanStaysPending() {
        // Scan A completes, then scan B is scheduled but canceled: reconciliation is still owed.
        var epochs = ReconciliationEpochs()
        let a = epochs.scheduleScan()
        epochs.markScanCompleted(epoch: a)
        #expect(!epochs.scanIsPending)
        _ = epochs.scheduleScan() // B: canceled, never completes
        #expect(epochs.scanIsPending)
    }

    @Test func outOfOrderCompletions() {
        var epochs = ReconciliationEpochs()
        let a = epochs.scheduleScan()
        let b = epochs.scheduleScan()
        epochs.markScanCompleted(epoch: b)
        #expect(!epochs.scanIsPending)
        epochs.markScanCompleted(epoch: a) // stale completion must not corrupt the state
        #expect(!epochs.scanIsPending)
    }
}
