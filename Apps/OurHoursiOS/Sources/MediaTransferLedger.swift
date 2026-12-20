import Foundation

// One import unit and, when paired, one reserved upload unit per selection.
// Binding a video to two records doesn't change the original denominator.
struct MediaTransferLedger {
    private var weights: [String: Double] = [:]
    private var fractions: [String: Double] = [:]
    private var total = 0.0
    private var completed = 0.0
    private var baseline = 0.0
    private var baseUnits = 0.0
    private(set) var fraction = 0.0
    var isEmpty: Bool { weights.isEmpty }
    mutating func reset() { self = Self() }

    func progress(importing: Bool, paired: Bool, finished: Bool = false) -> MediaTransferProgress {
        // Deferred imports stay in the queue but are no longer running.
        let preparing = importing || !paired
        let detail = preparing ? (paired ? OHText("思い出を取り込み・送信中", "正在匯入並傳送回憶")
                                         : OHText("思い出を取り込み中", "正在匯入回憶"))
                               : OHText("iCloudへ送信中", "正在上傳至 iCloud")
        return MediaTransferProgress(phase: preparing ? .importing : .uploading, completedCount: finished ? 1 : 0,
                                     totalCount: 1, currentItemFraction: finished ? 0 : fraction, detailText: detail)
    }

    mutating func reserve(_ token: String, weight: Double = 1) {
        guard weights[token] == nil else { return }
        baseline = fraction
        baseUnits = completed
        weights[token] = weight
        total += weight
    }

    mutating func enqueue(_ id: UUID, paired: Bool) {
        reserve("import:\(id)")
        if paired { reserve("pending:\(id)") }
    }

    mutating func imported(_ id: UUID, uploads: [String]) {
        let pending = "pending:\(id)"
        if !uploads.isEmpty, let weight = weights.removeValue(forKey: pending) {
            total -= weight
            for token in uploads { reserve(token, weight: weight / Double(uploads.count)) }
        } else { update(pending, 1) }
        update("import:\(id)", 1)
    }

    mutating func update(_ token: String, _ value: Double) {
        guard let weight = weights[token], value.isFinite else { return }
        let old = fractions[token, default: 0]
        let next = max(old, min(1, value))
        fractions[token] = next
        completed += weight * (next - old)
        if total > baseUnits {
            fraction = max(fraction, min(0.999, baseline + (1 - baseline) * (completed - baseUnits) / (total - baseUnits)))
        }
    }
}

/// One consumer per upload pass. Only a rescan clears the dirty flag, so an
/// upload result racing the final producer notification cannot swallow it.
@MainActor
final class UploadWake {
    private var dirty = true
    private var closed = false
    private var waiter: CheckedContinuation<Void, Never>?

    func takePending() -> Bool {
        guard !closed && dirty else { return false }
        dirty = false
        return true
    }

    func notify() {
        guard !closed else { return }
        dirty = true
        resumeWaiter()
    }

    func wait() async {
        guard !closed, !dirty, !Task.isCancelled else { return }
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                precondition(waiter == nil)
                waiter = continuation
            }
        } onCancel: {
            Task { @MainActor in self.finish() }
        }
    }

    func finish() {
        closed = true
        resumeWaiter()
    }

    private func resumeWaiter() {
        let pending = waiter
        waiter = nil
        pending?.resume()
    }
}
