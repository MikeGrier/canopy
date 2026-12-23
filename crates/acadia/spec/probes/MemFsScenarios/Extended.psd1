# Copyright (c) Michael Grier.
@{
    Mutants = @(
        @{
            Name = 'append-does-not-update-live-data'
            Base = 'MemFsScenarios-AppendCrash'
            Kind = 'INVARIANTS'
            Property = 'ScenarioExpected'
            Overrides = @{ Control = '"append-skips-data"' }
        }
        @{
            Name = 'truncate-does-not-zero-grow'
            Base = 'MemFsScenarios-TruncateCrash'
            Kind = 'INVARIANTS'
            Property = 'ScenarioExpected'
            Overrides = @{ Control = '"truncate-skips-zero-growth"' }
        }
        @{
            Name = 'copy-shares-its-source-inode'
            Base = 'MemFsScenarios-CopyRename'
            Kind = 'INVARIANTS'
            Property = 'ScenarioExpected'
            Overrides = @{ Control = '"copy-aliases-source"' }
        }
        @{
            Name = 'publication-does-not-persist-data'
            Base = 'MemFsScenarios-PublicationCrash'
            Kind = 'INVARIANTS'
            Property = 'ScenarioExpected'
            Overrides = @{ Control = '"publish-skips-durable-data"' }
        }
        @{
            Name = 'root-file-sync-retains-durable-descendants'
            Base = 'MemFsScenarios-RootSync'
            Kind = 'INVARIANTS'
            Property = 'ScenarioExpected'
            Overrides = @{ Control = '"root-fsync-keeps-descendants"' }
        }
    )
}
