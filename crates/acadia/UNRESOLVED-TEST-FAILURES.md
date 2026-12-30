# Unresolved Test Failures

## 2026-12-23 18:47:08 -05:00 -- MemFs directory-only crash traces

With `ACADIA_REQUIRE_TLC=1`, the feature-enabled Acadia suite rejects seven existing MemFs
durability traces at their crash event. The traces contain directory creation, file and directory
syncs, and a crash; none contains a truncate. The rejection reproduces in isolation for
`tests::conformance::mem_an_unnamed_chain_is_lost_from_its_first_unsynced_link`.

The affected tests are `tests::conformance::mem_an_unnamed_chain_is_lost_from_its_first_unsynced_link`,
`tests::conformance::mem_syncing_a_directory_does_not_make_its_own_name_durable`,
`tests::mem_model::mem_model_double_name_after_a_one_parent_sync`,
`tests::mem_model::mem_model_a_rename_over_a_directory_keeps_its_old_contents_until_named`,
`tests::mem_model::mem_model_moved_directory_does_not_name_its_unnamed_child`,
`tests::mem_model::mem_model_carried_snapshots_and_unnamed_children`, and
`tests::mem_model::mem_model_normal_write_sync_and_removal_traces`.

## 2026-12-27 16:31:12 -05:00 -- Notify waits time out under a loaded feature-enabled run

In the feature-enabled Acadia suite (`--features model-trace,test-support`), two notify tests failed
on a ten-second wall-clock wait while the suite's TLC trace validations were running alongside them:
`coord::shared::state::exclusion::notify::tests::dropping_notices_inside_a_selected_batch_does_not_cancel_its_rings`
(the `started` receive in `src/tests.rs` returned `Timeout`) and
`coord::shared::state::exclusion::notify::tests::a_panicking_retired_vfs_does_not_stop_the_poller`
("the shared poller stopped: Timeout"). Both passed when rerun on their own. The waits are real-time
bounds, so host load alone can exceed them; whether a slow poller start is also involved is not
established.

## 2026-12-30 16:46:08 -05:00 -- A sampled MemFs trace rejected at a plain crash

In the feature-enabled Acadia library suite with `ACADIA_REQUIRE_TLC=1`, the automatic 1% sample
selected a trace from `tests::mem_delta_sync::mem_a_tracked_directory_sync_agrees_with_reconciling_every_entry`
(137 events: directory creations and syncs, file writes, appends and syncs, removals, one move and
30 crashes), and TLC rejected it at its first plain `Crash` event, the 36th, which reports a path
absent and a file whose data is `3300000000000000`. The seven directory-only crash traces recorded
above also fail at a plain `Crash` in the same run. The trace records no lock creation. Whether
this is the same defect as those seven is not established; the test fails only when the sample
selects that trace.
