import Common

/// Tracks pending heavy refresh scans (AX reconciliation) with monotone epochs.
///
/// Heavy scans reconcile AeroSpace's model of the world with what the AX APIs report, and AX
/// notifications are deliberately treated as unreliable, so a scan that was requested must never
/// be silently dropped. A boolean dirty bit is insufficient here: scan A can complete *after*
/// scan B has been scheduled, and clearing a boolean for A would erase B's pending state.
/// Instead, every scheduling allocates a new epoch and a scan completion only completes its own
/// epoch, so a stale completion can never clear newer pending state.
struct ReconciliationEpochs {
    private var newestScheduledEpoch = 0
    private var completedEpoch = 0

    var scanIsPending: Bool { newestScheduledEpoch > completedEpoch }

    /// Allocates and returns the epoch of a scan that is about to be scheduled.
    mutating func scheduleScan() -> Int {
        newestScheduledEpoch += 1
        return newestScheduledEpoch
    }

    /// Marks the scan of the given epoch as successfully completed.
    /// Stale completions (an older epoch completing after a newer scan was already scheduled)
    /// never clear the newer pending state. Never call this for a canceled scan: the scan didn't
    /// happen, so nothing was reconciled.
    mutating func markScanCompleted(epoch: Int) {
        check(epoch <= newestScheduledEpoch)
        completedEpoch = max(completedEpoch, epoch)
    }
}
