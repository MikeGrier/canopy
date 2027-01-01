# Copyright (c) Michael Grier.

# A queue for independent traces and families. Families take the free slots up to their member
# count, leaving one for a pending single trace when possible; checkpoints keep their worker count.
function Get-Mr2NextJob($queue, $running, [int]$jobs) {
    $used = 0
    foreach ($job in $running.Values) { $used += $job.Item.Slots }
    $free = $jobs - $used
    if ($free -le 0) { return $null }
    $singlePending = $false
    foreach ($item in $queue) {
        if (-not $item.Members) { $singlePending = $true; break }
    }
    for ($i = 0; $i -lt $queue.Count; $i++) {
        $item = $queue[$i]
        if ($item.Members) {
            $limit = [Math]::Min($item.Slots, $free)
            if ($singlePending -and $free -gt 1) { $limit = [Math]::Min($limit, $free - 1) }
            if ($item.CheckpointWorkers) {
                if ($item.CheckpointWorkers -gt $free) { continue }
                $limit = $item.CheckpointWorkers
            } elseif ($jobs -gt 1 -and $item.Members.Count -ge 8 -and $item.Depth -ge 1000 -and $free -lt 2) {
                # A deep, many-way family started on one worker cannot grow when other checks end.
                # Let a fitting single pass it; it can take the released slots once they exist.
                continue
            }
        } else {
            $limit = 1
        }
        if ($limit -lt 1) { continue }
        $queue.RemoveAt($i)
        $item.Slots = $limit
        return $item
    }
    return $null
}
