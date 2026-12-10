# NeuronKit Changelog

## 2026-10-25: test-name-parity-2 (K-149, K-152, R-14): Twin tests under the other port's names, each shown to fail on a broken call.

## 2026-10-29: neuron-hybrid-tuning-error (K-18): NeuronKit's hybrid recall now reports a failed read of the estate's recall tuning or chest-diversity setting instead of quietly using defaults, in both ports (NEURONKIT SPEC and INTERFACE 3.1.6).

## 2026-10-28: neuron-topology-key-case-k594 (K-594, K-327): The stale signals-job reclaim by the governor's periodic sweep is now tested in both ports with matching assertions; no product behaviour changes. NeuronKit SPEC and INTERFACE 3.1.3.

## 2026-10-25: neuron-dreamed-tunnel-docs (R-284): The NeuronKit contract now records the ruled dreamed-tunnel behaviour, where dreaming writes one dreamed co-recall tunnel for a passing pair and revives a retired one under the same id through GeniusLocusKit, marked as intended and not yet implemented; code comments that said a user step revives a tunnel are corrected. NeuronKit SPEC and INTERFACE 3.1.0.

## 2026-10-25: comment-fixes-NeuronKit: NeuronKit's code comments on its recall algorithms, fingerprint blocks and default embedding set were corrected to match what the code does. Comments only.

## 2026-10-25: neuron-contract-major-k648 (K-648): the NeuronKit contract is renumbered to 3.0.0 because callers must now pass render limits when they distil a cluster, a breaking change previously labelled a minor release; nothing else changes. NEURONKIT_SPEC and NEURONKIT_INTERFACE 3.0.0.

## 2026-10-25: cdl-limits-NeuronKit: NeuronKit applies caller render limits in both lenses, with paired conformance and uppercase topology keys; SPEC/INTERFACE 2.6.0.

## 2026-10-24: neuron-think-emit-parity-2 (K-566, S-57): The Rust port now names the estate in its dreaming, graph-centrality, topology and hybrid-recall telemetry the way Swift does, as an uppercase hyphenated id, so both ports' events and metrics carry the same estate text. NEURONKIT SPEC and INTERFACE 2.4.1.

## 2026-10-24: neuron-think-emit-parity (K-524, S-42): NeuronKit Rust sink emits Think with the stored proposal id for pump, pump_on_event and THETA; governor-loop emission removed; twin tests; pair 2.4.0.

## 2026-10-24: neuron-spec-anchors-2: NeuronKit code comments and its specification now cite sections and rules that exist, in place of retired section numbers, and the interface describes scenario profiles as the code builds them. Comments and documents only. NeuronKit SPEC and INTERFACE 2.3.3.

## 2026-10-24: test-migration-NeuronKit: NeuronKit's 39 Rust test programs now run as one program, and a shared lock always resets the monitoring singleton to its default state, even when a test fails. The Rust suite went from minutes to about five seconds, its slowest test from 140 s to under one, with every test name kept. Tests only; no behaviour changed.

## 2026-10-24: neuron-signals-lane (R-271, K-326, K-327, K-594): the Rust autonomic governor now gets its standing-signals queue from GeniusLocusKit instead of opening it through QueueKit and PersistenceKit, so NeuronKit no longer depends on those kits outside its tests. If the queue cannot be opened, the governor keeps the registered signals waiting and tries again on each tick rather than switching to a temporary queue, and its cleanup sweep now returns stale signal jobs to the queue. NEURONKIT SPEC and INTERFACE 2.5.1.

## 2026-10-23: neuron-branch-forwards-now-test (K-425, K-426, K-449): tests now prove that each Rust branch forward passes the caller's `now` through unchanged, in milliseconds; Swift gains twins of the refusal tests; the remaining port divergences carry BUG K-425 and BUG K-426 labels (NEURONKIT_SPEC and NEURONKIT_INTERFACE 2.3.1, units corrected in 2.3.2).

## 2026-10-23: migration-now-seconds-2 (K-433, K-449, R-265): the Rust live migration passes the caller's epoch-millisecond now unchanged to branch derivation, capture, promote and discard, so promoted rows carry the call's instant; GeniusLocusKit and NeuronKit docs and fixtures say milliseconds, and an AriaMcpKit gate through moot_migration_run and moot_migration_confirm pins the stored stamps (COGNITIONKIT_SPEC and COGNITIONKIT_INTERFACE 4.0.7, NEURONKIT_SPEC and NEURONKIT_INTERFACE 2.3.2).

## 2026-10-23: neuron-branch-forwards (K-286, K-434, K-449, R-265): NeuronKit's Rust port gains `derive_branch`, `promote_branch` and `merge_drawers`, forwarding to GeniusLocusKit's branch verbs as the Swift port already did; `now` is epoch milliseconds, the unit of LocusKit `Drawer.filed_at` (NEURONKIT_SPEC and NEURONKIT_INTERFACE 2.3.2).

## 2026-10-22: governor-duty-parity (K-289, K-290): Both NeuronKit governors carry the graph-analytics duty and the HNSW reclaim report; SPEC/INTERFACE 2.2.1.

## 2026-10-23: dreaming-sink-millis (K-277, R-221, R-226): the AriaMcpKit Rust dream runner converts its cycle instant to epoch milliseconds once and hands that to its ALPHA, THETA and OMEGA dreaming sinks, so `mootx01 dream` files diary and proposal rows at the cycle's time instead of January 1970; a read-back test pins it. Code and tests only, no SPEC or INTERFACE change (the NeuronKit half, NEURONKIT_SPEC and NEURONKIT_INTERFACE 2.1.0, landed earlier with a lane line).

## 2026-10-23 (neuron-branch-forwards) Rust branch operations forward to GeniusLocusKit (K-286)

- Rust gains `neuron_kit::branch_ops`: `derive_branch`, `promote_branch` and
  `merge_drawers`, one-call forwards to GeniusLocusKit's
  `glk_derive_branch`, `glk_promote_branch` and `glk_merge_drawers`. Free
  functions take `&mut EstateCoordinator`; `BranchError` passes through
  unchanged. `now` is epoch seconds (`i64`), not milliseconds.
- Tests: `rust/tests/branch_ops_tests.rs` holds the three Rust twins of the
  Swift branch benchmark tests (`BranchBenchmarkTests.swift`) and four
  Rust-only refusal tests (terminal and untracked branches, for `promote_branch`
  and `merge_drawers`). Rust total 630 to 637; Swift 650, unchanged.
- The branch-ops port asymmetry is closed (K-286). SPEC and INTERFACE 2.3.0
  record it. MINOR: additive, no existing signature changed.

## 2026-10-22 (governor-duty-parity) Both governors carry graph analytics and the HNSW reclaim report

- Both governors run the graph-analytics duty and report it. Swift and Rust
  `GovernorReport` both carry `graphAnalyticsFired` / `graph_analytics_fired`
  and `hnswReclaimFired` / `hnsw_reclaim_fired` (K-289, K-290). The cadence
  defaults to 600 000 ms and fires on the first tick.
- Rust gains the host-injected graph-analytics handler
  (`set_graph_analytics_handler`, alias `GraphAnalyticsHandler`) and the
  cadence setter `set_graph_analytics_cadence_ms`. The handler runs
  synchronously on the governor thread with no coordinator lock held; Swift
  runs it as a tracked duty Task.
- SPEC and INTERFACE 2.2.0 record the duties. MINOR: additive, no existing
  signature changed. 2.2.1 re-points the governor source anchors the change
  moved.

## 2026-10-22 (dreaming-sink-millis) Rust estate sinks hold now in epoch milliseconds

- The Rust `EstateDreamingSink` and `EstateMaintenanceSink` hold `now` in
  epoch milliseconds (R-221, K-277). The governor converts its tick instant
  once with `epoch_millis_from_secs` and passes that to each sink construction.
  `retire_tunnel` keeps seconds. Maintenance proposal ids carry the
  millisecond instant; nothing parses them.
- Rust `EstateMaintenanceSink::update_enrichment_status` converts its own
  seconds parameter instead of ignoring it, matching Swift.
- Twin tests read the stored times back and compare the exact value: the
  diary entry in both ports, the proposal `filed_at` in Rust. The Rust
  enrichment audit-stamp test opens its store at an earlier fixed instant.
- Rows written before this change are not repaired; no migration is included.
- SPEC and INTERFACE 2.1.0. Divergence ids applied: BUG K-97 (B-1), K-155
  (ScoredLane asymmetry), K-284 (GLK proposal-row clock, SPEC only), K-285,
  K-286, K-287, K-289 and K-290 (previously untracked notes); the Rust THETA
  retrain row is Confirmed (R-228). The readback tests compare at millisecond
  precision (R-226).

## 2026-10-20 (test-name-parity-2) Swift test named for its Rust twin

- K-152: the Swift `hybridRecallStampsCallerNow` test is renamed
  `hybridRecallStampsRecallSamplesInEpochSeconds`, the camelCase of Rust
  `hybrid_recall_stamps_recall_samples_in_epoch_seconds` (R-14). Same vector;
  no source or contract change.

## 2026-10-20 (neuron-doc-drift) Documentation and logging default aligned

- `NeuronKitLogging.subsystem` defaults to `com.mootx01.kit`.
- README, Package.swift and Cargo.toml descriptions and stale source comments
  corrected; missing kit history added from commit subjects and the SPEC changelog.
- SPEC's three divergence notes cite open defect K-97; SPEC/INTERFACE are
  2.0.5. AGENTS v0.10 closes drift items 10, 11, 12, 14, 15 and 16 and records
  the remaining subsection-citation drift as item 17.

## 2026-10-20 (neuron-rust-parity-2) THETA drift read failure retrains without a baseline

- K-96: the Rust governor's THETA drift gate retrains without moving the
  baseline when the vocabulary anchor does not fit `i64`, as Swift does when
  `vocabAnchor` throws. SPEC/INTERFACE are 2.0.4; AGENTS is v0.9.

## 2026-10-20 (neuron-interface-doc) Interface member-name drift closed

- INTERFACE 2.0.3 corrects lens-result and SolverBandit fields, names the
  lattice helper with its actual visibility, documents the four-member
  dreaming reader and `DreamingDecision.Observation`, and removes the absent
  maintenance-policy field. Decision-type source anchors are corrected.
  AGENTS v0.8 closes doc-drift item 7; SPEC remains 2.0.2. Docs only; no code
  signature or behaviour changed, and other divergence notes remain open.

## 2026-10-20 (neuron-rust-parity-2) THETA drift gate narrowing and test names

- The Rust governor THETA drift gate narrows the vocabulary anchor with
  `i64::try_from`. Four Rust error-metric tests take the snake_case of their
  Swift names (R-14). SPEC/INTERFACE are 2.0.2; AGENTS is v0.7.

## 2026-10-20 (neuron-unused-imports) Two unused LocusKit imports removed

- Swift `BranchOps.swift` and `EstateManifestPolicyStore.swift` import only
  GeniusLocusKit. SPEC/INTERFACE are 2.0.1; AGENTS is v0.6. No behaviour change.

## 2026-10-20 (neuron-rust-parity-2) Error parity and GLK health-duty reads

- Rust growth and THETA retrain seams return Results, matching Swift throws.
  Errors emit auto_reindex_error, scoped_basis_error or theta_retrain_error
  once; degraded modes retain their distinct metrics and retry semantics.
- The Rust performance-health duty takes a GLK coordinator and handle. Scoped
  maintenance reports due work; its governor closure drops coordinator and
  maintenance guards before reading audit events through GLK. Values, cadence,
  watermark, retries and originating-cycle error tags are unchanged.
- SPEC/INTERFACE are 2.0.0 (MAJOR); AGENTS is v0.5. Session ids are opaque,
  equality-only, lowercase hyphenated 8-4-4-4-12. Rust test
  `default_source_stamps_lowercase_hyphenated_uuid` pairs with Swift
  `defaultSourceStampsLowercaseHyphenatedUUID`. K-77 remains open.

## 2026-10-20 (neuron-spec-seams) Bounded housekeeping and value-type access

- SPEC I-1 and B-2 enumerate recall-trace pruning, dreamed-tunnel retirement,
  cycle audit markers and enrichment-status updates: `qidCompleted` on a
  resolved retry, `qidProposed` after an unresolved retry's enrichment proposal.
  Dreaming never creates a Tunnel; maintenance never applies a remediation.
- SPEC I-2 allows read-only LocusKit value types including `Drawer`, `DiaryEntry`,
  `Tunnel` and `KGFact`. The eleven Swift imports reach no verb, SQL or storage
  handle; the unused imports in `BranchOps` and `EstateManifestPolicyStore`
  remain untouched. Rust's direct `DrawerStore` access remains an open BUG.
- Sink doc comments in both ports agree with the bounded housekeeping contract;
  executable code and public signatures are unchanged. SPEC and INTERFACE are
  1.41.0. AGENTS doc-drift items 2 and 3 are closed; item 1 remains open.
- Gauntlet combine: the INTERFACE `pruneRecallTraces` comment names its call
  sites (after the reward sweep; OMEGA step 4) and the `updateEnrichmentStatus`
  comment names `qidCompleted` and `qidProposed`; the `DreamingProposalSink`
  production-adapter paragraph in `DreamingDaemon.swift` also covers the two
  cycle markers (`appendDreamCycleMarker`); the Rust `MaintenanceProposalSink`
  comment says the production adapter writes through `DrawerStore` (an open
  B-1 divergence); the SPEC I-2 Rust divergence note also lists
  `estate_performance_health_duty.rs` (closed by neuron-rust-parity-2).

## 2026-10-20 (telemetry-seconds-parity) Rust recall telemetry uses epoch seconds

- Rust `hybrid_recall` keeps its epoch-millisecond `now` for the recall verb
  and converts to epoch seconds only when stamping its three recall metrics,
  preserving fractional seconds and matching Swift `timeIntervalSince1970`.
- The Rust regression pins all three stamps at `1_000_000.0` seconds for
  `1_000_000_000` milliseconds; the existing Swift caller-time test pins the
  same instant. Swift code and outside readers are unchanged.
- SPEC and INTERFACE are 1.40.1 (PATCH): a stamp-value correction to the
  documented epoch-seconds contract, with no signature change.

## 2026-10-20 (neuron-reduction-room) Swift ReductionCandidate.room is the room display name

- `NeuronKit.ReductionCandidate.from(hit:coarseRank:)` is replaced by
  `from(hit:coarseRank:nodeNames:)`. `room` is the display name looked up by the
  drawer's `parentNodeId` in `nodeNames` (node id to wing and room names, the map
  `GeniusLocusKit.resolveNodeNames` returns); a missing id and an unhydrated hit
  give `""`. Rust `from_hit` already did this, so the ports now agree. This
  closes the `ReductionCandidate.room` item left open by neuron-rust-parity.
- Breaking for CognitionKit Swift: `PreciseRecall`, `ConnectedRecall` and
  `TemporalRecall` call the old signature and move in the CognitionKit lane.
- SPEC and INTERFACE are 1.40.0.

## 2026-10-19 (neuron-rust-parity) Rust catches up to Swift on duty, telemetry and caps

- Rust gains `EstatePerformanceHealthDuty` (`estate_performance_health_duty.rs`),
  the production `PerformanceHealthDuty`. The governor wires it with
  `with_duty`, so the duty now runs in Rust. It reads the audit log through
  `DrawerStore` and emits the `perf_health.*` metrics Swift emits.
- Rust gains `run_cycle_for_kind` on the dreaming cycle (the twin of Swift
  `runCycleForKind`) and emits the `dream.*` telemetry Swift emits for
  auto-reindex, scoped-basis, theta-retrain and HNSW outcomes. The three
  `*_error` metrics have no Rust producer: the Rust seams return `bool`.
- Maintenance `duty_error` is reported through Intellectus in Rust.
- Rust `KG_FACT_GROUP_CAP = 50` bounds the graph-centrality KGFact group, as
  Swift `kgFactGroupCap` does.
- Behaviour change: the Rust maintenance reader stamped ages in epoch
  milliseconds against an epoch-seconds `now`, so decay saw wrong ages. It now
  computes ages with `age_seconds_since`. Rust decay results change on real
  estates.
- Behaviour change: the Rust default dreaming session id is the hyphenated
  UUID, matching Swift. Ids already written to audit markers are not migrated.
- SPEC and INTERFACE are 1.39.0. `ReductionCandidate.room` (CognitionKit) is
  left open.

## 2026-10-19 (caller-supplied dreaming session id and telemetry now)

- Dreaming cycles require a caller-owned `sessionID` / `session_id` in both
  ports and pass it verbatim to start/end audit markers. Swift kind dispatch
  uses it for ALPHA only; Rust probe dispatch forwards it to the cycle.
- The governor injects `sessionIDSource` (Swift) / `with_session_id_source`
  (Rust) beside its clock, with sanctioned outermost real-identity defaults
  and one id-source call per dreaming entry-point invocation.
- BT and learned-preference telemetry require caller time; Rust preference
  score production and governor preference duties forward it. Swift hybrid
  recall takes `now` for metric timestamps; the latency stopwatch stays.
- Internal callers and tests use explicit ids/times; caller-id/time vectors
  cover both ports. SPEC and INTERFACE are 1.38.0 with updated signatures.

## 2026-10-19 (caller-supplied clocks and identities)

- `NodeMotionLens.run` and `anomaly` require `now`; malformed UUID row IDs
  throw `MOOTx01Error.invalidRowID(rowID:)` before an estate read. Valid IDs
  preserve their parsed identity; rejection tests assert the typed error.
- `ScenarioProfile.init` requires caller-supplied `profileID`.
- Swift `DreamingProposalSink.propose(_:now:)` carries ALPHA/THETA cycle time
  through every conformer to `EstateDreamingSink`'s `.think` event timestamp.
  The upstream GLK verb still owns its proposal-row timestamp.
- Rust `AutonomicGovernor::with_clock` injects a shared time source into the
  run loop and maintenance-category closures without constructor changes.
- Retained latency, sleep-deadline and outermost-default clock reads carry
  purpose comments. Deferred session IDs and metric timestamps remain documented.
- The contract updates describe the signatures, clock scope and remaining
  divergences; supplied clock/identity regression tests cover both ports.

## 2026-10-16 (governor stop, both ports) stop and join for the AutonomicGovernor

**Branch:** `worktree-agent-a81025c923f59020b`

A host can stop an estate's governor and confirm that no governor work
survives. The contract is in NEURONKIT_SPEC "Governor stop and join" (1.35.0).

### Rust surface (additive)

- `autonomic_governor::GovernorStop`: `Clone` and `Default`; `new`, `from_flag`,
  `stop`, `is_stopped`, `wait_timeout`. The inter-tick sleep waits on it.
- `autonomic_governor::GovernorThread`: `stop_signal`, `stop`, `is_finished`,
  `join` (idempotent, caches the first result), `stop_and_join`. Dropping the
  handle signals stop.
- `AutonomicGovernor::stop_signal`, `loop_tick_counter`, `spawn`,
  `spawn_with_before_tick`, and `with_stop_flag_tick_and_pool`.

### Swift surface (additive)

- `AutonomicGovernor.requestStop()` and `isStopRequested`, both `nonisolated`.
- `AutonomicGovernor.stop() async`: requests the stop, then awaits `run()` and
  every in-flight duty Task. Idempotent.
- `AutonomicGovernor.inFlightDutyCount`.
- Internal `GovernorStopRegistry`: holds the stop flag, the duty Tasks, and the
  inter-tick sleeper under one lock. After a stop request, `spawnDuty` refuses
  the body and no duty Task starts.

### Behaviour

- A stop never interrupts a tick. The loop exits between ticks.
- A stop wakes the inter-tick sleep at once, in both ports.
- No new duty starts after a stop request. Duties already running are awaited,
  never cancelled.

### Tests

- Swift: `Tests/NeuronKitTests/GovernorStopTests.swift`. Covers run-loop wake,
  no surviving duty, idempotent second stop, claim-finishes, stop-before-run,
  registry refusal, stop from inside a duty, and registry sleep wake.
- Rust: `rust/tests/governor_stop_tests.rs`. Covers the `GovernorStop` primitive,
  loop stop and join, idempotent stop, claim-finishes, stop-before-run, and
  drop-signals-stop. Each test takes its own pool paths.

## 2026-10-15 Comment trim

- Removed history and cross-port narration from Swift and Rust comments;
  executable code unchanged.

## 2026-10-14 Contract/code reconciliation

- Synced SPEC and INTERFACE to both ports at 1.34.0, retaining unmet guarantees
  with Known divergence notes (SPEC 1.34.0).

## 2026-10-13 QID retry isolation

- QID retry skips a corrupt row within the 512-drawer window, with tests in
  both ports.

## 2026-10-07 Quiet-row decay scope

- The decay scan excludes accepted drawers in both ports; decay remains a
  proposal, not an automatic mutation (SPEC 1.33.0).

## 2026-09-30 Recall recipe attribution

- The scored recall lane carries its composing recipe's door into the GLK
  request and trace (SPEC 1.32.0).

## 2026-09-28 Derived-signal and event-time integration

- Integrated wing-scoped derived signals and coordinated model-provider
  admission.
- Event time is row data rather than a recall weight.

## 2026-09-25 Retrain progress spans

- Rust THETA and growth-probe retrains bracket their lock-released work with
  rebuild spans under short locks.

## 2026-09-23 Resource admission contract

- Documented GLK worker/resource admission within scheduling (SPEC 1.31.0).

## 2026-09-19 Governor failure visibility

- Pump and cycle failures reach stderr as well as OSLog.

## 2026-09-18 Logging, platform floor and chest diversity

- Made the Swift logging subsystem host-settable.
- Raised the declared deployment floor to macOS 27 / iOS 27.
- Added the MMR chest-diversity term (SPEC 1.30.0).

## 2026-09-17 Incomplete retrains retain the baseline

- ALPHA/THETA advance the vocabulary baseline only after a completed retrain;
  degraded retrains leave it unchanged for retry (SPEC 1.29.0).

## 2026-09-16 Queued duties and dream-process lifecycle

- Row-debt duties and basis retrains run as QueueKit jobs.
- Documented the operator/script/drain-launched dream process, lease heartbeat
  and bounded row-debt batches (SPEC 1.28.0).

## 2026-09-15 Estate verbs and maintenance integration

- Routed estate access through handle-scoped GLK verbs.
- Connected the three maintenance checks to category-scoped standing signals
  and the maintenance preference (SPEC 1.26.0).
- Removed dense-lane build switches, enforced retraining admission budgets and
  isolated proposal telemetry by estate.

## 2026-09-13 Provenance-gated key insights

- Key-insight excerpts require provenance-admissible metadata; missing metadata
  contributes no excerpt (SPEC 1.24.0).

## 2026-09-07 Whole-record dense gating

- Made whole-record float-index duties and dense-fused reduction opt-in while
  retaining generation reclamation (SPEC 1.23.0).

## 2026-09-06 Distillation and synthesis separation

- Removed adornment input/augmentation from ContextSynthesizer and separated
  the mathematical distillation lens from inline hydration (SPEC 1.22.2).

## 2026-09-04 Preference window and SynapseKit rename

- Bounded Rust preference fitting to the latest 1,000 recall traces, matching
  Swift (SPEC v1.21.0).
- Renamed VectorKit references and dependencies to SynapseKit
  (SPEC 1.20.0).

## 2026-08-25 Key-insight excerpt augmentation

- Adornment text augmented rather than replaced the first-line excerpt, without
  a label (SPEC 1.19.0; augmentation removed in the 2026-09-06 entry above).

## 2026-08-23 Validator ownership

- Moved marker validators and their adapter to AdornmentLib; NeuronKit no longer
  exported the validator type (SPEC 1.18.0).

## 2026-08-20 Reduction geometry and recall tuning

- Replaced the lattice prefix approximation with the pinned QIDClosure-based
  distance signal and activated composite retrieval distance
  (SPEC 1.17.0).
- Integrated reward/selector recall-tuning wires and hard-failing seams.

## 2026-08-19 Query-date windows

- Added deterministic query-date parsing, sliding-window expansion and a
  date-seeking intent scanner in both ports
  (SPEC 1.14.0–1.16.0).
- Added `filed_at` to the Rust reduction conformance literal.

## 2026-08-15 Retrain persistence and shadow swaps

- Persisted the THETA baseline across restarts and released the global
  coordinator lock during daily reindex.
- Wired reindex-as-swap and superseded-generation reclamation in both ports.
- Relocated the production HNSW maintenance adapter to the app layer to restore
  the substrate boundary.

## 2026-08-14 Performance health and HNSW maintenance

- Added the daily performance-health duty seam, watermark and metrics
  (SPEC 1.13.0).
- Added HNSW maintenance seams and dreaming cadence wiring in both ports.
- Gated THETA retraining on vocabulary drift with cross-port regression vectors.

## 2026-08-13 THETA retraining and audit timing

- Added the THETA basis-retrain hook and governor wiring in both ports
  (SPEC 1.12.0).
- Added dream-cycle audit markers and timing derivation over audit events
  (SPEC 1.10.0–1.11.0).

## 2026-08-06 Evidence-scored hybrid recall and synthesis

- Added cue-term reranking and the evidence-bearing scored second lane, with
  lexical fallback when scoring evidence is absent
  (SPEC 1.8.0–1.9.1).
- Ranked synthesis by cue relevance and cached shingles for reranking.

## 2026-07-20 Dependency lock synchronization

- Synchronized the tracked NeuronKit Cargo.lock with the shared CE state.

## 2026-07-16 Diffusion and reduction contracts

- Documented node-motion folds/classification and deterministic reduction
  functions, with the GLK-bound motion entry points marked Swift-only
  (SPEC 1.7.0).

## 2026-07-09 Audit rejection observability

- Defined independent broken-chain and ingress-rejection alert conditions for
  the audit monitor, preserving unconditional rejection (SPEC 1.6.0).

## 2026-07-02 Node motion and bounded pool draining

- Deduplicated mutation moments by full HLC identity.
- Bounded near-realtime pool draining to avoid the over-cap deadlock and
  isolated governor tests from the real user pool.
- Migrated Rust instants to epoch milliseconds.

## 2026-06-29 Feature-extraction privacy and reasoning guards

- HMM feature extraction uses `recordNovel:false` to prevent drawer content
  leaking into the pool.
- Clamped negative preference counts and excluded stopwords before distinctive
  token uppercase checks.
- ALPHA reads active dreamed tunnels so retired tunnels are skipped.

## 2026-06-28 (SECFIX-PUNT-NEURON: Planned hardening) unbounded governor/topology computations

**Branch:** `secfix/punt-neuron`

Three planned security-hardening items implemented across Swift and Rust ports,
bounding previously uncapped computations in the AutonomicGovernor and topology
analysis path.

### Finding 1: Unbounded autonomous graph-centrality scan (DoS / memory)

**Surfaces:** `AutonomicGovernor.graphCentralityScan` (Swift),
`graph_centrality_duty` (Rust, `autonomic_governor.rs`).

**Cap:** `graphCentralityScanNodeCap = 10 000` (Swift) /
`GRAPH_CENTRALITY_SCAN_NODE_CAP: usize = 10_000` (Rust, `pub const`).

Each governor tick calls `graphCentralityScan`, which previously read ALL live
drawers and fed them into the adjacency builder. On an estate with tens of
thousands of drawers the edge-build is O(n²) in the worst case (dense KGFact
groups) and the keystones oracle runs on an unbounded node set.

Fix: filter to live (non-tombstoned) drawers, sort ascending by id (for
determinism, parity with the internal ordering `GraphCentralityAdjacency.build`
uses), and truncate to the first `graphCentralityScanNodeCap` (10 000) before
calling the adjacency builder. Drawers beyond the cap score 0.0 (spec C-16:
correct: identical to "no cache registered for that drawer"). A `logger.warning`
/ `eprintln!` fires once per over-limit scan. Parity: both ports apply the cap
before `build_centrality_graph` / `GraphCentralityAdjacency.build`, producing
the same capped subset from the same estate state.

### Finding 2: Unbounded automatic pool reduction (OOM / stall)

**Surfaces:** `AutonomicGovernor.tick()` pool-reduce block (Swift),
`AutonomicGovernor::tick()` pool-reduce block (Rust, `autonomic_governor.rs`).

**Cap:** `poolReduceFileCap = 500` (Swift private static let) /
`POOL_REDUCE_FILE_CAP: usize = 500` (Rust, `pub const`).

The pool reducer was called unconditionally whenever the cadence elapsed,
regardless of how many files had accumulated in the pool directory. Under high
capture load, hundreds or thousands of files could pile up, causing each reduce
tick to consume unbounded time and memory.

Fix: before advancing `lastPoolReduceFired` / `last_pool_reduce_secs` and
calling the reducer, count the files in the pool directory
(`FileManager.default.contentsOfDirectory` / `std::fs::read_dir(...).count()`).
If the count exceeds `poolReduceFileCap` (500), log a warning and **skip the
reduce without advancing the last-fired timestamp**: so the next tick retries
immediately (near-realtime back-pressure; no file is lost). Normal operation
(≤ 500 files) is unaffected. Parity: both ports apply the same threshold and
the same defer-without-advance logic.

### Finding 3: Unbounded KGFact graph clique (O(2^n) / DoS)

**Surfaces:**
- `NeuronKit.graphTopology` KGFact loop (Swift, `TopologyAnalysis.swift`):
  `kgFactCliqueCap = 50`
- `GraphCentralityAdjacency.build` KGFact loop (Swift, `GraphCentralityProducer.swift`):
  `kgFactGroupCap = 50` (same ceiling, separate constant for the centrality path)
- `graph_topology` KGFact loop (Rust, `topology_analysis.rs`):
  `KGFACT_CLIQUE_CAP: usize = 50` (already `pub const`)

A KGFact subject shared by `n` drawers generates `n*(n-1)/2` edges: O(n²)
per subject. A generic subject shared by hundreds of drawers (e.g., a
common topic or category) causes the adjacency builder to produce thousands of
edges per tick, with potentially exponential downstream impact on the community
detection algorithm.

Fix: after sorting/deduplicating each subject's drawer list, truncate to the
first `kgFactCliqueCap` / `KGFACT_CLIQUE_CAP` (50) drawers before the nested
pair loop. Drawers beyond the cap receive no bond for that subject but remain
in the node set and can still be bonded by tunnels or other subjects. The cap
limits each subject's contribution to at most 50×49/2 = 1 225 edges. A warning
is logged once per over-limit group.

**Determinism fix (Swift only):** the Swift topology path previously used
`Array(Set(drawerIDs))` whose iteration order is insertion-dependent. Changed
to `Array(Set(drawerIDs)).sorted()` (matching the Rust port's
`sort_unstable()` + `dedup()`) so both ports produce the same edge multiset
from the same facts. This also ensures the capped prefix is consistent across
ports.

### Tests added

**Swift** (`NeuronKitTests/GraphCentralityCapTests.swift`):
- `kgFactCliqueCap_is_50`: cap constant value assertion
- `kgFactGroupCap_is_50`: centrality-path constant parity assertion
- `build_caps_kgfact_group_at_50_drawers`: 51 drawers → ≤ 1 225 edges
- `build_does_not_cap_at_limit_boundary`: exactly 50 drawers → exactly 1 225 edges
- `build_excludes_tombstoned_drawers`: tombstoned drawers excluded from node set
- `poolReduce_defers_when_overloaded`: 501-file pool dir → poolReduceFired false
- `poolReduce_fires_normally_with_empty_dir`: empty pool dir → poolReduceFired true
- Constant doc anchor for `graphCentralityScanNodeCap` (private)

**Rust** (`tests/governor_hardening_tests.rs`):
- `kgfact_clique_cap_is_50`: constant value assertion (parity with Swift)
- `pool_reduce_file_cap_is_500`: constant value assertion (parity with Swift)
- `graph_topology_caps_kgfact_group_at_50_drawers`: 51 drawers → ≤ 1 225 kgFact edges
- `graph_topology_does_not_cap_at_limit_boundary`: exactly 50 → exactly 1 225
- `pool_reduce_defers_when_pool_dir_overloaded`: 501-file pool dir → pool_reduce_fired false
- `pool_reduce_fires_normally_with_empty_dir`: empty pool dir → pool_reduce_fired true

### Build / test verification

Swift: `swift build` exit 0, `swift test` exit 0, 501 tests (baseline 493 + 8 new), all passing.

Rust: `cargo build --offline` exit 0, `cargo test --offline` exit 0, all tests passing
(new hardening suite: 6 passing, no warnings from new tests).

## 2026-06-27 Comment and content-needs corrections

- Corrected the ContextSynthesizer bitmap comment and added `.dense` to
  `needsContent`.
- Narrowed the Rust bandit's force-test comment.

## 2026-06-26 Recall-driven dreaming v2

- Added persistent co-recall counts and drain-fed candidate generation instead
  of room-wide all-pairs scanning.
- Wired pending-count ALPHA, the shared REM dispatch table and THETA
  consolidation, BETA pruning/GC and OMEGA tunnel retirement in both ports.
- Reconciled the shipped REM-cycle contract and added stale in-flight job
  recovery (SPEC 1.5.0).

## 2026-06-25 Manifest-backed daemon state and Rust parity

- Persisted daemon policy/state and stable topology fingerprints
  (SPEC 1.2.0).
- Wired the Rust trigger-mode bandit and independent audit-check cadence
  (SPEC 1.3.0).
- Documented recall-driven dreaming v2 and its single per-estate queue stream
  (SPEC 1.4.0–1.4.1).

## 2026-06-24 Vocabulary-growth retraining and synthesis parity

- Added incremental provider counts to trigger vocabulary-growth retraining.
- Matched Rust auto-reindex retry policy and synthesis node-tree resolution
  to Swift.

## 2026-06-22 Rust GLK access and telemetry

- Routed Rust hybrid recall and EstateDreamingSink through GLK.
- Added maintenance-cycle telemetry and matched dreaming cycle-start tags
  to Swift.

## 2026-06-21 Native node identities

- Dreaming groups by `parentNodeId`; maintenance uses node-ID scope keys and
  verifies node invariants.
- Updated consumers after removal of Drawer wing/room bridge accessors.

## 2026-06-20 Governor and diffusion integration

- Adopted the shared governor-to-NeuronKit reorganization, distillation cycle,
  node-motion diffusion and Rust parity work.

## 2026-06-19 Distillation lens and feature extraction

- Added distillation result/depth types, thin wrappers and shared conformance
  tests in both ports.
- Defined the production HMM feature extractor and cross-port extraction rules
  (SPEC 1.1.0).

## 2026-06-18 Query precision

- Added the exact-token precision gate and discrimination scoring in both ports.

## 2026-06-15 Portable composition fixture

- Vendored composition-grid.json into the kit for Swift/Rust consumers,
  removing the tools-directory dependency.

## 2026-06-13 Shared math delegation

- Delegated SolverBandit sampling and shingle similarity to SubstrateML in
  both ports.

## 2026-06-12 Dreaming triggers, enrichment and composition parity

- Added event/hybrid trigger modes, explicit diary rewards and tournament-report
  state.
- Added bounded maintenance reads and the QID-pending retry/terminal workflow
  in both ports.
- Added dense-fused composition, Rust composition parity and shared grid/rank
  vectors.

## 2026-06-11 Bounded reduction pipeline

- Added composable reduction signals, temporal/assembly/association signals
  and narrow-then-hydrate reduction.
- Materialized pure-dense `reduceLate` output.

## 2026-06-10 Multilevel topology detection

- Switched graphTopology and constellations to full multilevel detection in
  both ports, with measured topology expectations.

## 2026-06-09 Topology and substrate-signal lenses

- Relocated topology analysis from GLK to NeuronKit and added lattice-star
  bonding in both ports.
- Added five substrate-signal lenses with shared fidelity vectors.
- Added the Rust SolverBandit implementation.

## 2026-06-08 Trigger-mode learning and proposal telemetry

- Added the Swift Thompson-Beta SolverBandit and dreaming reward observation.
- Emitted a think event when the estate dreaming sink proposes a change.

## 2026-06-06 Self-report telemetry

- Added IntellectusLib self-reporting and serialized telemetry tests to avoid
  process-wide races.
- Raised Swift tools to 6.2 and the deployment floor to 26
  (platform floor raised again on 2026-09-18).

## 2026-06-05 Rust seams and MMR validation

- Added Rust policy-store/reward/fingerprint-block parity and routed the estate
  readers through GLK with a boundary conformance test.
- Validated MMR lambda within [0, 1].

## 2026-06-04 Maintenance adapters and math ownership

- Implemented production maintenance readers/sinks and adapter tests in both
  ports.
- Rewired association-rule and formal-concept-analysis consumers to SubstrateML.

## 2026-06-03 Dreaming estate adapters

- Added co-occurrence building and estate dreaming readers/sinks in both ports,
  with round-trip and integration tests.

## 2026-06-01 Reasoning-lens parity and FDC integration

- Added Swift/Rust structure, topic, preference and prediction lens parity.
- Adopted the LatticeLib rename and FDC-backed EideticLib lookup.

## 2026-05-29 Lattice naming and kit documentation

- Replaced residual MDCC identifiers with lattice terminology in Swift and
  Rust and reconciled kit READMEs to the kit/library split.

## 2026-05-28 Initial ratification checkpoint

- Established the v1.0 ratification/audit-log migration checkpoint and updated
  NeuronKit tests from UnifiedHLC to HLC.
