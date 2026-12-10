import Foundation
import LocusKit

public extension GeniusLocusKit {
    /// Write a diary entry to the estate addressed by `handle`.
    ///
    /// Used by `EstateDreamingSink` to record the dreaming daemon's per-cycle
    /// summary (NEURONKIT_SPEC § 3.1 step 7). Builds a `DrawerStore` lazily
    /// from the estate's retained `Storage` on first use and caches it per
    /// handle so repeated calls do not re-open schema.
    ///
    /// - Parameters:
    ///   - handle: the estate to write to. Must be open in this kit.
    ///   - entry: the diary entry to store.
    /// - Throws:
    ///   - `GeniusLocusKitError.estateNotOpen` if the handle is stale.
    ///   - Any `LocusKitError` raised by `DrawerStore.addDiaryEntry`.
    func addDiaryEntry(in handle: EstateHandle, _ entry: DiaryEntry) async throws {
        let store = try await ensureDiaryStore(for: handle)
        // Dreaming-daemon diary entries carry no embedding (the daemon emits
        // only text). The storage layer requires a non-empty embeddingModelID;
        // substitute "no-embedding" when the caller left the field empty so
        // autonomous diary writes are not blocked by the model-tagging constraint.
        let stored: DiaryEntry
        if entry.embeddingModelID.isEmpty {
            stored = DiaryEntry(
                id: entry.id,
                agentName: entry.agentName,
                entry: entry.entry,
                topic: entry.topic,
                wing: entry.wing,
                room: entry.room,
                filedAt: entry.filedAt,
                embeddingModelID: "no-embedding",
                tombstonedAt: entry.tombstonedAt,
                removedByBatch: entry.removedByBatch,
                operationalBitmap: entry.operationalBitmap,
                reward: entry.reward,
                rewardProvenance: entry.rewardProvenance
            )
        } else {
            stored = entry
        }
        try await store.addDiaryEntry(stored)
    }

    /// Read diary entries for `agentName` from the estate addressed by `handle`.
    ///
    /// Companion to `addDiaryEntry(in:_:)` for verification in tests and for
    /// monitoring surfaces that need to inspect the dreaming daemon's diary.
    /// Returns the most-recent `lastN` entries (newest first) written by
    /// `agentName`.
    ///
    /// - Parameters:
    ///   - handle: the estate to read from. Must be open in this kit.
    ///   - agentName: the agent whose diary entries to fetch.
    ///   - lastN: maximum number of entries to return (default 10).
    /// - Throws:
    ///   - `GeniusLocusKitError.estateNotOpen` if the handle is stale.
    ///   - Any `LocusKitError` raised by `DrawerStore.readDiary`.
    func readDiaryEntries(
        in handle: EstateHandle,
        agentName: String,
        lastN: Int = 10
    ) async throws -> [DiaryEntry] {
        let store = try await ensureDiaryStore(for: handle)
        return try await store.readDiary(agentName: agentName, lastN: lastN)
    }
}
