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
