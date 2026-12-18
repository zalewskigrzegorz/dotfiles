# pr-watch-alerts.nu — event detection for bin/pr-watch (sourced, not run).
#
# pr-watch keeps a per-PR snapshot in its cache; comparing the previous poll's
# snapshot with this one yields at most ONE event per PR (Greg: "1 PR = 1 event"):
#   ci_fail   a check failed that was not failed before (second shard counts)
#   approval  a new login approved
#   ci_success   checks stopped running and all of them ended green
#   comment   outstanding-comment count grew
#   ci_start  checks went from none pending to some pending
# A PR without a previous snapshot (first run, new PR, pre-alerts cache) yields
# nothing, so nothing rings on stale state. Tests: scripts/test-pr-watch-alerts.nu
# Needs `work-pr newest-checks` from workpr.nu: the caller sources that first (bin/pr-watch, the test).

const PR_ALERT_PRIORITY = {ci_fail: 0, approval: 1, ci_success: 2, comment: 3, ci_start: 4}
const PR_ALERT_TITLE = {ci_fail: "CI failed", approval: "Approved", ci_success: "CI passed", comment: "New comment", ci_start: "CI started"}

# Snapshot fields kept in the pr-watch cache for one `gh pr list` row.
def "pr-alert snapshot" [pr: record, out: int]: nothing -> record {
    let checks = (work-pr newest-checks ($pr | get -o statusCheckRollup | default []))
    let failed_checks = ($checks | where {|c|
        (($c | get -o conclusion | default "") in ["FAILURE" "TIMED_OUT" "STARTUP_FAILURE"]) or (($c | get -o state | default "") in ["FAILURE" "ERROR"])
    })
    let name_of = {|c| $c | get -o name | default ($c | get -o context | default "?") }
    let url_of = {|c| $c | get -o detailsUrl | default ($c | get -o targetUrl | default "") }
    {
        failed: ($failed_checks | each {|c| do $name_of $c } | uniq)
        failed_urls: ($failed_checks | reduce -f {} {|c, acc| $acc | upsert (do $name_of $c) (do $url_of $c) })
        pending: ($checks | any {|c|
            let st = ($c | get -o status | default "")
            (($st != "") and ($st != "COMPLETED")) or (($c | get -o state | default "") in ["PENDING" "EXPECTED"])
        })
        # every check finished clean; cancelled, still running or no checks at all is not green
        green: (($checks | is-not-empty) and ($checks | all {|c|
            (($c | get -o conclusion | default "") in ["SUCCESS" "NEUTRAL" "SKIPPED"]) or (($c | get -o state | default "") == "SUCCESS")
        }))
        approvers: ($pr | get -o latestReviews | default [] | where {|r| ($r | get -o state) == "APPROVED" } | each {|r| $r | get -o author.login | default "?" } | uniq)
        outstanding: $out
    }
}

# GitHub calls a fork PR into someone else's repo MERGEABLE too. Without merge
# rights there is nothing for me to do: reuse the classifier's `blocked` (bucket
# `wait`, not actionable), so it adds nothing to the chip's merge count.
def "pr-alert merge-gate" [action: string, can_merge: bool]: nothing -> string {
    if ($action == "MERGE") and (not $can_merge) { "blocked" } else { $action }
}

# Events between two caches keyed by "owner/repo#num", at most one per PR.
def "pr-alert diff" [prev: record, cur: record, now: string]: nothing -> record {
    $cur | items {|key, c|
        let p = ($prev | get -o $key)
        if ($p == null) or ($p | get -o failed) == null or ($p | get -o pending) == null or ($p | get -o approvers) == null {
            return null
        }
        # keys are "owner/repo#num" now; a bare-number key is the old cache format
        let num = ($c | get -o num | default ($key | split row "#" | last | into int))
        let new_failed = ($c.failed | where {|n| $n not-in $p.failed })
        let new_approvers = ($c.approvers | where {|l| $l not-in $p.approvers })
        let ev = (if ($new_failed | is-not-empty) {
            let n = ($new_failed | first)
            {kind: "ci_fail", text: $n, url: ($c.failed_urls | get -o $n | default "")}
        } else if ($new_approvers | is-not-empty) {
            {kind: "approval", text: ($new_approvers | str join ", "), url: ""}
        } else if $p.pending and (not $c.pending) and ($c | get -o green | default false) {
            {kind: "ci_success", text: "", url: ""}
        } else if $c.outstanding > ($p | get -o outstanding | default 0) {
            {kind: "comment", text: "", url: ""}
        } else if $c.pending and (not $p.pending) {
            {kind: "ci_start", text: "", url: ""}
        } else { null })
        if $ev == null { null } else { {key: $key, ev: ({ts: $now, num: $num, key: $key} | merge $ev)} }
    } | compact | reduce -f {} {|r, acc| $acc | insert $r.key $r.ev }
}

# Fold new events into the unseen ones: a PR keeps one row, the more important
# kind wins, an equal kind is replaced by the newer one.
def "pr-alert merge" [old: record, new: record]: nothing -> record {
    $new | items {|k, v| {k: $k, v: $v} } | reduce -f $old {|r, acc|
        let o = ($acc | get -o $r.k)
        if ($o != null) and (($PR_ALERT_PRIORITY | get $o.kind) < ($PR_ALERT_PRIORITY | get $r.v.kind)) {
            $acc
        } else {
            $acc | upsert $r.k $r.v
        }
    }
}

# The one sound to play for a batch: the most important kind, or "".
def "pr-alert sound" [events: record]: nothing -> string {
    let kinds = ($events | values | get -o kind | default [])
    if ($kinds | is-empty) { return "" }
    $kinds | sort-by {|k| $PR_ALERT_PRIORITY | get $k } | first
}

# `gzyms notify` arguments, one list per event: with no SketchyBar running the
# island shows the alert, so the sound never comes without something to see.
def "pr-alert notify-args" [events: record]: nothing -> list<list<string>> {
    $events | items {|key, e|
        let pr = ($key | split row "#")
        let url = ($e | get -o url | default "")
        let link = (if $url != "" { $url } else if ($pr | length) == 2 { $"https://github.com/($pr.0)/pull/($pr.1)" } else { "" })
        let text = ($e | get -o text | default "")
        (["--title" $"($PR_ALERT_TITLE | get $e.kind): ($key)" "--id" $"pr-watch:($key)" "--level" (if $e.kind == "ci_fail" { "warning" } else { "info" })]
            ++ (if $link != "" { ["--link" $link] } else { [] })
            ++ (if $text != "" { ["--body" $text] } else { [] }))
    }
}
