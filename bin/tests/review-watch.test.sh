#!/usr/bin/env bash
# Tests for the decisions of bin/review-watch: is it watched, did the author move, are all of Greg's comments closed.
# Fixture PRs only, no network and no tuios.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
REVIEW_WATCH_DIR="$TMP" /usr/bin/python3 -B - "$HERE/../review-watch" <<'PY'
import copy, importlib.machinery, importlib.util, sys
loader = importlib.machinery.SourceFileLoader("rw", sys.argv[1])
rw = importlib.util.module_from_spec(importlib.util.spec_from_loader("rw", loader)); loader.exec_module(rw)
ME, HIM = "greg", "author"
who = lambda l: {"login": l}
def say(id, by, at, body="x", **k): return dict({"id": id, "url": "u/" + id, "state": "SUBMITTED", "createdAt": at, "body": body, "author": who(by)}, **k)
def commit(oid, parents=1): return {"commit": {"oid": oid, "messageHeadline": oid, "parents": {"totalCount": parents}}}
def review(id, state, at, sha, body=""): return {"id": id, "url": "u/" + id, "state": state, "submittedAt": at, "body": body, "author": who(ME), "commit": {"oid": sha}}
def thread(id, *cs, by=None): return {"id": id, "isResolved": by is not None, "resolvedBy": who(by) if by else None, "path": "a.ts", "line": 4, "originalLine": 4, "comments": {"nodes": list(cs)}}
def pr(threads=(), reviews=None, commits=("c1",), comments=(), **k):
    p = {"number": 1, "title": "t", "url": "u", "state": "OPEN", "isDraft": False, "author": who(HIM), "headRefOid": "x",
         "reviews": {"nodes": reviews if reviews is not None else [review("r1", "CHANGES_REQUESTED", "2026-01-02T00:00:00Z", "c1")]},
         "commits": {"nodes": [c if isinstance(c, dict) else commit(c) for c in commits]}, "comments": {"nodes": list(comments)},
         "reviewThreads": {"totalCount": len(threads), "nodes": list(threads)}}
    return dict(p, **k)
G, A = "2026-01-02T00:00:00Z", "2026-01-03T00:00:00Z"
def t(id, *more, by=None): return thread(id, say(id + "g", ME, G), *more, by=by)
def reply(id): return say(id, HIM, A)
n = 0
def eq(got, want, what):
    global n; n += 1
    if got != want: sys.exit("FAIL %s: got %r, want %r" % (what, got, want))
closed = lambda p, v: rw.all_closed(p, ME, v)[0]
fixed, answered = {"verdict": "fixed", "ref": "c2 a.ts:4"}, {"verdict": "answered"}

# all_closed
two = pr([t("T1", reply("a1")), t("T2")])
eq(closed(two, {"T1": answered, "T2": fixed}), True, "answered + fixed")
eq(closed(two, {"T1": answered}), False, "a comment without a verdict is open")
eq(closed(two, {}), False, "no verdicts at all")
eq(closed(two, {"T1": answered, "T2": {"verdict": "fixed"}}), False, "fixed needs a commit")
eq(closed(two, {"T1": fixed, "T2": answered}), False, "answered, but the author never replied")
eq(rw.all_closed(two, ME, {"T1": {"verdict": "disagrees", "note": "n"}, "T2": fixed})[1][0]["disagrees"], True, "a disagreement is open and marked")
eq(closed(two, {"T1": {"verdict": "nothing-asked"}, "T2": fixed}), False, "a thread always asks for something")
eq(closed(pr([t("T1", by=HIM)]), {}), False, "the author resolving a thread does not close it")
eq(closed(pr([t("T1", by=ME)]), {}), True, "Greg resolving it does")
body = pr(reviews=[review("r1", "CHANGES_REQUESTED", G, "c1", "please split it")])
eq(closed(body, {}), False, "a request in the review body counts")
eq(closed(body, {"r1": fixed}), True, "and can be fixed")
eq(closed(pr([t("T1")], reviewThreads={"totalCount": 101, "nodes": [t("T1")]}), {"T1": fixed}), False, "threads not all read")
eq([i["id"] for i in rw.items(pr([thread("T1", say("d", ME, G, state="PENDING")), thread("T2", say("o", "other", G))]), ME)], [], "unsent drafts and other reviewers are not his comments")

# phase
eq(rw.phase(pr(), ME), "watching", "changes requested")
eq(rw.phase(pr(reviews=[]), ME), "unsent", "no review")
eq(rw.phase(pr(reviews=[review("r", "PENDING", None, "c1")]), ME), "unsent", "a draft review")
eq(rw.phase(pr(reviews=[review("r1", "APPROVED", G, "c1"), review("r2", "COMMENTED", A, "c1")]), ME), "over approved", "a comment after the approve")
eq(rw.phase(pr(state="MERGED"), ME), "over merged", "merged")
eq(rw.phase(pr(), ME, A), "over stopped", "stopped after the review")
eq(rw.phase(pr(), ME, "2026-01-01T00:00:00Z"), "watching", "a review after the stop starts it again")

# moved + work_key
eq(rw.moved(pr([t("T1")]), ME), False, "nothing happened")
eq(rw.moved(pr(commits=("c1", "c2")), ME), True, "a push")
eq(rw.moved(pr(commits=("c1", commit("m", 2))), ME), False, "only a merge of the base branch")
eq(rw.moved(pr(commits=("z1",)), ME), True, "a force push")
eq(rw.moved(pr([t("T1", reply("a1"))]), ME), True, "a reply")
eq(rw.moved(pr(comments=[reply("c")]), ME), True, "a comment in the conversation")
eq(rw.moved(pr([t("T1", by=HIM)]), ME), True, "a resolved thread")
eq(rw.moved(pr([t("T1", by=HIM)]), ME, ["T1"]), False, "resolved before this round")
again = pr([t("T1", reply("a1"), say("g2", ME, "2026-01-04T00:00:00Z")), t("T2")], reviews=[review("r1", "COMMENTED", "2026-01-04T00:00:00Z", "c1")])
eq(rw.moved(again, ME), False, "Greg spoke last")
eq(rw.work_key(again, ME), rw.work_key(pr([t("T1", reply("a1")), t("T2")]), ME), "Greg's own reply keeps the key")

# ci + wants_wake
c = lambda name, bucket: {"name": name, "bucket": bucket}
eq(rw.ci([c("build", "pass"), c("review gate", "pending"), c("E2E tests", "pending")]), ("green", ["review gate", "E2E tests"]), "gates after the approve do not block")
eq(rw.ci([c("build", "pending")])[0], "running", "a running check")
eq(rw.ci([c("build", "fail"), c("lint", "pending")]), ("red", ["build"]), "a red check")
eq(rw.wants_wake({}, "k", "green"), True, "never checked")
eq(rw.wants_wake({"checked": {"key": "k", "closed": True, "ci": "green"}}, "k", "green"), False, "the same state twice")
eq(rw.wants_wake({"checked": {"key": "k", "closed": True, "ci": "red"}}, "k", "green"), True, "CI was the last thing missing")
eq(rw.wants_wake({"checked": {"key": "k", "closed": False, "ci": "red"}}, "k", "green"), False, "comments still open, CI alone changes nothing")
print("ok, %d checks" % n)
PY
