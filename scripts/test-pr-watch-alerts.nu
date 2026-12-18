#!/usr/bin/env nu
# Tests for bin/pr-watch-alerts.nu. Run: nu scripts/test-pr-watch-alerts.nu
use std/assert

const WORKPR_NU = (path self "../dot_config/nushell/autoload/workpr.nu")
source $WORKPR_NU
const ALERTS_NU = (path self "../bin/pr-watch-alerts.nu")
source $ALERTS_NU

const NOW = "2026-10-20T13:42:00+02:00"

def snap [--failed: list<string> = [], --pending, --approvers: list<string> = [], --out: int = 0, --green] {
    {green: $green, failed: $failed, failed_urls: ($failed | reduce -f {} {|n, acc| $acc | insert $n $"https://github.com/o/r/actions/runs/1/job/($n | str length)"}), pending: $pending, approvers: $approvers, outstanding: $out}
}

def test_no_baseline [] {
    assert equal (pr-alert diff {} {"1": (snap --failed ["e2e (3)"])} $NOW) {}
    assert equal (pr-alert diff {"1": {outstanding: 0}} {"1": (snap --failed ["e2e (3)"])} $NOW) {}
}

def test_new_fail [] {
    let ev = (pr-alert diff {"7": (snap)} {"7": (snap --failed ["e2e (3)"])} $NOW | get "7")
    assert equal $ev.kind "ci_fail"
    assert equal $ev.text "e2e (3)"
    assert equal $ev.num 7
    assert equal $ev.url "https://github.com/o/r/actions/runs/1/job/7"
    assert equal $ev.ts $NOW
}

def test_second_shard [] {
    let ev = (pr-alert diff {"7": (snap --failed ["e2e (1)"])} {"7": (snap --failed ["e2e (1)" "e2e (3)"])} $NOW | get "7")
    assert equal $ev.kind "ci_fail"
    assert equal $ev.text "e2e (3)"
}

def test_ci_start [] {
    let ev = (pr-alert diff {"7": (snap)} {"7": (snap --pending)} $NOW | get "7")
    assert equal $ev.kind "ci_start"
    assert equal $ev.text ""
}

def test_approval_and_comment_same_poll [] {
    let d = (pr-alert diff {"7": (snap)} {"7": (snap --approvers ["kasia"] --out 2)} $NOW)
    assert equal ($d | columns | length) 1
    assert equal $d."7".kind "approval"
    assert equal $d."7".text "kasia"
}

def test_comment [] {
    let ev = (pr-alert diff {"7": (snap --out 1)} {"7": (snap --out 2)} $NOW | get "7")
    assert equal $ev.kind "comment"
    assert equal $ev.text ""
}

def test_ci_success [] {
    let ev = (pr-alert diff {"7": (snap --pending)} {"7": (snap --green)} $NOW | get "7")
    assert equal $ev.kind "ci_success"
    # a cancelled run or an empty rollup right after a push is not green
    assert equal (pr-alert diff {"7": (snap --pending)} {"7": (snap)} $NOW) {}
    # finished red is a fail, never a success
    assert equal (pr-alert diff {"7": (snap --pending --failed ["a"])} {"7": (snap --failed ["a"])} $NOW) {}
}

def test_repo_keys [] {
    # same number in two repos: two events, num from the snapshot, key carried for the click
    let a = ((snap) | insert num 7)
    let d = (pr-alert diff {"o/a#7": $a, "o/b#7": $a} {"o/a#7": ($a | upsert pending true), "o/b#7": ($a | upsert outstanding 1)} $NOW)
    assert equal ($d | get "o/a#7" | get kind) "ci_start"
    assert equal ($d | get "o/b#7" | get kind) "comment"
    assert equal ($d | get "o/b#7" | get num) 7
    assert equal ($d | get "o/b#7" | get key) "o/b#7"
    # a cache from before the repo keys: nothing matches, nothing rings, nothing crashes
    assert equal (pr-alert diff {"7": (snap)} {"o/a#7": ($a | upsert pending true)} $NOW) {}
}

def test_merge_gate [] {
    assert equal (pr-alert merge-gate "MERGE" false) "blocked"
    assert equal (pr-alert merge-gate "MERGE" true) "MERGE"
    # threads on my own PR are mine to resolve, merge rights or not
    assert equal (pr-alert merge-gate "resolve" false) "resolve"
    assert equal (pr-alert merge-gate "fix CI" false) "fix CI"
}

def test_closed_pr [] {
    assert equal (pr-alert diff {"7": (snap)} {} $NOW) {}
}

def test_merge_priority [] {
    let fail = {ts: "2026-10-20T13:00:00+02:00", num: 7, kind: "ci_fail", text: "e2e padł", url: "u"}
    let start = {ts: $NOW, num: 7, kind: "ci_start", text: "CI ruszyło", url: "u"}
    assert equal (pr-alert merge {"7": $fail} {"7": $start})."7".kind "ci_fail"
    let c1 = {ts: "2026-10-20T13:00:00+02:00", num: 7, kind: "comment", text: "komentarz", url: "u"}
    let c2 = ($c1 | upsert ts $NOW)
    assert equal (pr-alert merge {"7": $c1} {"7": $c2})."7".ts $NOW
    let other = ($start | upsert num 8)
    assert equal (pr-alert merge {"7": $fail} {"8": $other} | columns | sort) ["7" "8"]
}

def test_sound [] {
    let evs = {"7": {kind: "comment"}, "8": {kind: "ci_fail"}}
    assert equal (pr-alert sound $evs) "ci_fail"
    assert equal (pr-alert sound {}) ""
}

def test_snapshot [] {
    let pr = {
        statusCheckRollup: [
            {__typename: "CheckRun", name: "e2e (3)", status: "COMPLETED", conclusion: "FAILURE", detailsUrl: "https://github.com/x/1"}
            {__typename: "CheckRun", name: "build", status: "IN_PROGRESS", conclusion: "", detailsUrl: "https://github.com/x/2"}
            {__typename: "StatusContext", context: "ci/legacy", state: "ERROR", targetUrl: "https://github.com/x/3"}
        ]
        latestReviews: [
            {author: {login: "kasia"}, state: "APPROVED"}
            {author: {login: "bot"}, state: "COMMENTED"}
        ]
    }
    let s = (pr-alert snapshot $pr 3)
    assert equal $s.failed ["e2e (3)" "ci/legacy"]
    assert equal ($s.failed_urls | get "ci/legacy") "https://github.com/x/3"
    assert equal $s.pending true
    assert equal $s.approvers ["kasia"]
    assert equal $s.outstanding 3
    assert equal $s.green false
    let ok = {statusCheckRollup: [{name: "a", status: "COMPLETED", conclusion: "SUCCESS"} {name: "b", status: "COMPLETED", conclusion: "SKIPPED"}]}
    assert equal (pr-alert snapshot $ok 0).green true
    assert equal (pr-alert snapshot {statusCheckRollup: [{name: "a", status: "COMPLETED", conclusion: "CANCELLED"}]} 0).green false
    assert equal (pr-alert snapshot {statusCheckRollup: []} 0).green false
}

def test_rerun [] {
    # a check re-run under one name: only its newest run counts, in any list order (real case: required-checklist FAILURE, CANCELLED x3, SUCCESS)
    let run = {|c, at| {__typename: "CheckRun", name: "req", status: "COMPLETED", conclusion: $c, startedAt: $at}}
    let fail = (do $run "FAILURE" "2026-12-18T13:13:36Z")
    let ok = (do $run "SUCCESS" "2026-12-18T13:15:29Z")
    for rows in [[$fail $ok] [$ok $fail]] {
        let s = (pr-alert snapshot {statusCheckRollup: $rows} 0)
        assert equal $s.failed []
        assert equal $s.green true
        assert equal (work-pr signals {statusCheckRollup: $rows}).failed 0
    }
    # newest fails, an older pass does not hide it
    assert equal (pr-alert snapshot {statusCheckRollup: [$ok ($fail | upsert startedAt "2026-12-18T14:00:00Z")]} 0).failed ["req"]
    # a run with no start yet is queued: newest, so pending, not the old failure
    let queued = {__typename: "CheckRun", name: "req", status: "QUEUED", conclusion: "", startedAt: ""}
    let s = (work-pr signals {statusCheckRollup: [$queued $fail]})
    assert equal [$s.failed $s.pending] [0 1]
    # a status is grouped by context, createdAt shows up as startedAt in gh output; other names stay separate
    let st = {__typename: "StatusContext", context: "ci/x", state: "FAILURE", startedAt: "2026-12-18T13:00:00Z"}
    assert equal (work-pr signals {statusCheckRollup: [$st ($st | upsert state "SUCCESS" | upsert startedAt "2026-12-18T13:05:00Z") ($fail | upsert name "other")]}).failed 1
}

def test_notify_args [] {
    let a = (pr-alert notify-args {"o/r#7": {kind: "ci_fail", text: "e2e (3)", url: "https://x/job/1"}, "o/r#8": {kind: "approval", text: "", url: ""}})
    assert equal $a.0 ["--title" "CI failed: o/r#7" "--id" "pr-watch:o/r#7" "--level" "warning" "--link" "https://x/job/1" "--body" "e2e (3)"]
    assert equal $a.1 ["--title" "Approved: o/r#8" "--id" "pr-watch:o/r#8" "--level" "info" "--link" "https://github.com/o/r/pull/8"]
    # an old bare-number key has no repo: no link rather than a broken one
    assert equal (pr-alert notify-args {"7": {kind: "comment", text: "", url: ""}}).0 ["--title" "New comment: 7" "--id" "pr-watch:7" "--level" "info"]
}

def main [] {
    let tests = [
        [name, run];
        [no_baseline, {|| test_no_baseline }]
        [new_fail, {|| test_new_fail }]
        [second_shard, {|| test_second_shard }]
        [ci_start, {|| test_ci_start }]
        [approval_and_comment_same_poll, {|| test_approval_and_comment_same_poll }]
        [comment, {|| test_comment }]
        [ci_success, {|| test_ci_success }]
        [repo_keys, {|| test_repo_keys }]
        [merge_gate, {|| test_merge_gate }]
        [closed_pr, {|| test_closed_pr }]
        [merge_priority, {|| test_merge_priority }]
        [sound, {|| test_sound }]
        [snapshot, {|| test_snapshot }]
        [rerun, {|| test_rerun }]
        [notify_args, {|| test_notify_args }]
    ]
    for t in $tests {
        do $t.run
        print $"ok ($t.name)"
    }
}
