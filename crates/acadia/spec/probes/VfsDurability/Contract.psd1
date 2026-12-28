# Copyright (c) Michael Grier.
# Probes of the durability contract: each breaks one rule of how a sync, a crash or a staging path
# behaves, and the property written for it must fail.
# tools/run-probes.ps1 describes the fields and how a mutant stays current.
@{
    Mutants = @(
        @{
            Name      = 'root-sync-keeps-staging-leftover'
            Base      = 'VfsDurability-RootStaging'
            Kind      = 'INVARIANTS'
            Property  = 'TypeOK'
            Def       = 'SyncFile'
            Old = @'
    /\ staging' = IF Parent(p) = 0 THEN [staging EXCEPT ![p] = NoData] ELSE staging
'@
            New = @'
    /\ staging' = staging
'@
        }
        @{
            Name      = 'synced-rename-crash-loses-data'
            Base      = 'VfsDurability-Three'
            Kind      = 'PROPERTIES'
            Property  = 'SyncedRenameSurvives'
            Def       = 'CrashPendingNodes'
            Old = @'
    ELSE IF pending[p] \in {"rename", "rename-write"} /\ synced[p].kind = "data" THEN {File(synced[p])}
'@
            New = @'
    ELSE IF pending[p] \in {"rename", "rename-write"} /\ synced[p].kind = "data" THEN {File(Unknown)}
'@
        }
    )
}