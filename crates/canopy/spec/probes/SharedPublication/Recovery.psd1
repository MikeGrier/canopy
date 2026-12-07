# Copyright (c) Michael Grier.
# Probes of recovery's work on the documents in the composition.
# tools/run-probes.ps1 describes the fields and how a mutant stays current.
@{
    Mutants = @(
        @{
            Name      = 'record-recovery-skips-the-record-sync'
            Base      = 'SharedPublication-PublicationUnits'
            Kind      = 'INVARIANTS'
            Property  = 'OutcomeIsFixedOnceRecovered'
            Def       = 'RvRecSync'
            Old = @'
    /\ record' = [record EXCEPT ![wdoc].dur = record[wdoc].live]
'@
            New = @'
    /\ record' = record
'@
        }
        @{
            Name     = 'node-removal-clears-every-document'
            Base     = 'SharedPublication-Witness-ANodeRemovalAtAnAbsentDocumentKeepsOtherDocumentsLive'
            Kind     = 'INVARIANTS'
            Property = 'LivePointersHaveTheirNode'
            Def      = 'TxnTargets'
            Old = @'
                                  IF r = wix /\ removeNodes[txnDoc] = NamespaceRoot
                                  THEN FALSE
                                  ELSE nodeLive[d][r]
'@
            New = @'
                                  IF r = wix THEN FALSE ELSE nodeLive[d][r]
'@
        }
    )
}
