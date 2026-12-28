# Copyright (c) Michael Grier.
# Probes of the record log's reader: each breaks one rule of how a line is parsed, and the client
# property that rests on it must fail.
# tools/run-probes.ps1 describes the fields and how a mutant stays current.
@{
    Mutants = @(
        @{
            Name      = 'unterminated-line-reads-ok'
            Base      = 'RecordLog'
            Kind      = 'PROPERTIES'
            Property  = 'TornTailRecognized'
            Def       = 'Lines'
            Old = @'
                               ELSE Result(<<>>, "torn", k - 1)
'@
            New = @'
                               ELSE Result(<<>>, "ok", k - 1)
'@
        }
    )
}