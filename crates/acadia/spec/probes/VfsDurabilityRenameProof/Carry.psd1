# Copyright (c) Michael Grier.
# Probes of what a directory move carries: the rules are stated in VfsDurability.tla and checked by
# this harness's tree configurations, so each mutant names that module.
# tools/run-probes.ps1 describes the fields and how a mutant stays current.
@{
    Mutants = @(
        @{
            Name      = 'carried-entry-ignores-source-same'
            Base      = 'VfsDurabilityRenameProof-Tree'
            Kind      = 'PROPERTIES'
            Property  = 'RenameCarrySame'
            Module    = 'VfsDurability'
            Def       = 'Move'
            Old = @'
                                THEN p # move.to /\ durable[SourceOf(move, p).old] # Absent
                                     /\ same[SourceOf(move, p).old]
'@
            New = @'
                                THEN p # move.to /\ durable[SourceOf(move, p).old] # Absent
'@
        }
        @{
            Name      = 'carried-entry-keeps-staging-leftover'
            Base      = 'VfsDurabilityRenameProof-TreeStaging'
            Kind      = 'INVARIANTS'
            Property  = 'TypeOK'
            Module    = 'VfsDurability'
            Def       = 'Move'
            Old = @'
    /\ staging' = [p \in Paths |-> IF Placed(move, p) /\ p # move.to /\ durable[SourceOf(move, p).old] # Absent
                                   THEN NoData ELSE staging[p]]
'@
            New = @'
    /\ staging' = staging
'@
        }
    )
}