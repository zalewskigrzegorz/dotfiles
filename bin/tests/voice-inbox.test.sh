#!/usr/bin/env bash
# Tests for bin/voice-inbox against a fake Slack List and fake orchestrator windows: no network, no tuios.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
ORCH_STATE="$TMP/orch" VOICE_INBOX_DIR="$TMP" WORK_SLACK_VOICE_LIST=F1 /usr/bin/python3 -B - "$HERE/../voice-inbox" <<'PY'
import contextlib, importlib.machinery, importlib.util, io, json, os, sys, types
loader = importlib.machinery.SourceFileLoader("vi", sys.argv[1])
vi = importlib.util.module_from_spec(importlib.util.spec_from_loader("vi", loader)); loader.exec_module(vi)
STATE = os.path.join(vi.DIR, "state.json")
vi.MAC = True  # the lab has its own part at the end
checks = 0
def eq(got, want, what):
    global checks; checks += 1
    if got != want: sys.exit("FAIL %s: got %r, want %r" % (what, got, want))

# A fake Slack: rows by id, the real wire format, a clock both sides share.
SEL = {"direction": ["do Grega", "do agenta"], "type": ["zgoda", "pytanie", "raport", "polecenie"], "project": ["work", "gzyms", "home", "ogólne"],
       "status": ["czeka", "zgoda", "odmowa", "odpowiedziane", "w toku", "zrobione", "błąd"]}
key = lambda label: label.replace(" ", "_").lower()
SCHEMA = [dict({"id": "C" + f, "name": n, "type": "number" if f == "number" else "select" if f in SEL else "text"},
               **({"options": {"choices": [{"value": key(x), "label": x} for x in SEL[f]]}} if f in SEL else {})) for f, n in vi.COLS.items()]
rows, clock, fault, woken, asleep, made = {}, [1000000], [None], [], [False], [0]
def cell(f, v): return {"column_id": "C" + f, **({"number": [v]} if f == "number" else {"select": [key(v)]} if f in SEL else
                        {"rich_text": [{"type": "rich_text", "elements": [{"type": "rich_text_section", "elements": [{"type": "text", "text": v}]}]}]})}
def put(rid, cells):
    r = rows.setdefault(rid, {"id": rid, "date_created": clock[0], "cells": {}})
    r["cells"].update({c["column_id"]: {k: v for k, v in c.items() if k != "row_id"} for c in cells}); r["updated_timestamp"] = str(clock[0])
def api(method, body):
    f = fault[0]
    if f and f[0] == method.split(".")[-1]:
        fault[0] = None
        if f[1] == "lost": do(method, body)
        raise OSError("timed out") if f[1] != "no" else vi.Rejected("no")
    return do(method, body)
def do(method, body):
    if method.endswith("list"):
        return {"items": [dict(r, fields=list(r["cells"].values())) for r in rows.values()], "list": {"list_metadata": {"schema": SCHEMA}}}
    if method.endswith("create"):
        made[0] += 1; rid = "R%d" % made[0]; put(rid, body["initial_fields"]); return {"item": {"id": rid}}
    if method.endswith("deleteMultiple"):
        for rid in body["ids"]: del rows[rid]
        return {}
    for c in body["cells"]:
        if c["row_id"] not in rows: raise vi.Rejected("no such row")
        put(c["row_id"], [c])
# Fake tuios: the registry (group -> window), the windows, what was typed into them, the mail, the restarts, the caller's pane.
registry, panes, typed, mailed, restarts, me, broken = {"home": "w-home"}, {}, [], [], [], [""], set()
host, expires = [""], []  # the machine the registry names for voice; --expires of every mail
def pane(win, state="idle", **k):
    panes[win] = dict({"window_id": win, "session": win[2:], "state": state, "agent_state_at": clock[0] * 10**9, "unread": 0,
                       "context": {"tokens": 1000}, "agent_session_id": "s-" + win}, **k)
def run(cmd, env=None, timeout=60):
    out, code = "", 0
    if cmd[:2] == ["orch-group", "--window"]: out = registry.get(cmd[2], "")
    elif cmd[:2] == ["orch-group", "--pane"]: out = me[0]
    elif cmd[0].endswith("/orch-group") and cmd[1:] == ["--host", "voice"]: out = host[0]
    elif cmd[:2] == ["tuios", "queue"]:
        if "queue" in broken: code = 1
        else:
            typed.append((cmd[cmd.index("-w") + 1], cmd[-1]))
            if "numer " in cmd[-1]: woken.append(int(cmd[-1].split()[-1]))
    elif cmd[0] == "orch-mail":
        if "mail" in broken: code = 1
        else: mailed.append((cmd[1], cmd[3], cmd[-1])); expires.append(int(cmd[5]) if cmd[4] == "--expires" else 0)
    elif cmd[:3] == ["tuios-orch", "--restart", "voice"]:
        restarts.append(cmd[3:]); panes.pop(registry["voice"], None); registry["voice"] = "w-voice%d" % len(restarts)
        if "start" not in broken: pane(registry["voice"])
    else: sys.exit("unexpected command %r" % (cmd,))
    return vi.subprocess.CompletedProcess(cmd, code, out, "")
pane("w-home")
daemons = []  # which tuios was asked
vi.rw.run, vi.rw.agents = run, lambda st: daemons.append(st.get("socket")) or [dict(a) for a in panes.values()]
vi.api, vi.dark, vi.time.time = api, lambda: asleep[0], lambda: clock[0]
def phone(rid, **f): put(rid, [cell(k, v) for k, v in f.items()])
def later(s=30):
    clock[0] += s; vi.tick()
    got, woken[:] = list(woken), []
    return got
def cli(*a):
    out, sys.argv = io.StringIO(), ["voice-inbox", *a]
    with contextlib.redirect_stdout(out):
        try: vi.main()
        except SystemExit as e: return "EXIT " + str(e.code)
        except (RuntimeError, OSError) as e: return "FAIL " + str(e)
    return out.getvalue().strip()
val = lambda rid, f: vi.List({"rows": {}}).rows[rid][f]
ask = lambda *more, say="Wybierasz zielony czy niebieski?": cli("add", "--project", "home", "--title", "TEST", "--say", say, *more)
consent = lambda n: cli("consent", n)

# a question: our own write wakes nobody, the answer goes once, a second one runs nothing
eq(ask("--type", "pytanie"), "1", "first number")
eq(later(), [], "our own case does not wake")
phone("R1", status="zgoda", comment="Niebieski")  # the wrong status for a question, as the phone really did
eq(later(5), [], "still being written")
eq(later(), [1], "the answer is passed on")
eq(later(), [], "once")
eq(json.loads(cli("show", "1"))["answer"], {"status": "zgoda", "comment": "Niebieski"}, "show has the answer")
eq(consent("1"), "EXIT voice-inbox: NO, not a consent the Mac asked for", "zgoda on a question is no consent")
cli("set", "1", "--status", "w toku"); eq(later(), [], "our status change does not wake")
phone("R1", status="odpowiedziane", comment="Jednak zielony")
eq(later(), [], "a second answer does not wake")
eq((val("R1", "status"), val("R1", "say"), json.loads(cli("show", "1"))["answer"]["comment"]), ("w toku", vi.CLOSED, "Niebieski"), "and Greg hears it is closed")
eq(later(), [], "no loop on our own note")
cli("reply", "1", "--say", "Gotowe."); eq((val("R1", "status"), val("R1", "type"), later()), ("czeka", "raport", []), "the result goes back")
phone("R1", status="zrobione"); eq((later(150), later()), ([], []), "a heard report wakes nobody")

# a question answered at the Mac first
ask("--type", "pytanie"); cli("set", "2", "--status", "zrobione")
phone("R2", status="odpowiedziane", comment="Tak"); eq((later(), val("R2", "status")), ([], "zrobione"), "closed elsewhere stays closed")

# commands from the phone: no number, a taken number, ORCH home off, a failed queue
phone("P1", title="Sprawdź status", direction="do agenta", type="polecenie", project="work", status="czeka")
panes["w-home"]["state"] = "needs_input"
eq((later(), later(), val("P1", "number")), ([], [], 3), "numbered, waits for ORCH home")
pane("w-home"); broken.add("queue"); eq(later(), [], "a failed queue is not marked as passed on")
broken.clear(); eq((later(), later()), ([3], []), "and goes once when it works")
phone("P2", title="Druga", number=3, status="czeka"); eq((later(), val("P2", "number"), val("P1", "number")), ([4], 4, 3), "the phone's own number is replaced")
eq(consent("3"), "EXIT voice-inbox: NO, not a consent the Mac asked for", "a command is never a consent")
phone("P9", title="Bez statusu"); eq(later(), [5], "a case without a status goes too")
phone("P9", comment="Jeszcze coś"); eq((later(), val("P9", "say")), ([], vi.CLOSED), "and can be closed again")
phone("P3"); eq(later(), [], "an empty row waits")
phone("P3", title="Zgoda z telefonu", type="zgoda", status="zgoda", action="Usuń", comment="tak", direction="do agenta")
eq((later(), consent("6")), ([6], "EXIT voice-inbox: NO, not a consent the Mac asked for"), "an action written on the phone is no consent")

# consent: once, 24 h, only the recorded action, only a clear yes
def want(): return ask("--type", "zgoda", "--action", "Dodam etykietę")
n = want(); rid = "R%d" % made[0]
eq(consent(n), "EXIT voice-inbox: NO, no clear yes: it takes the status zgoda and a comment", "no answer yet")
phone(rid, status="zgoda", comment="Tak"); eq(later(), [int(n)], "consent passed on")
eq((json.loads(consent(n))["action"], consent(n)), ("Dodam etykietę", "EXIT voice-inbox: NO, already used or withdrawn"), "works once")
n = want(); rid = "R%d" % made[0]; phone(rid, status="zgoda", comment="Tak"); later(); phone(rid, status="odmowa", comment="Nie")
eq(consent(n), "EXIT voice-inbox: NO, Greg changed the case after his answer", "a later no wins")
eq((later(), consent(n)), ([], "EXIT voice-inbox: NO, already used or withdrawn"), "also after the tick")
n = want(); rid = "R%d" % made[0]; phone(rid, status="zgoda"); eq((later(), later(120)), ([], [int(n)]), "a yes without a comment waits longer")
eq(consent(n), "EXIT voice-inbox: NO, no clear yes: it takes the status zgoda and a comment", "and is not enough")
n = want(); rid = "R%d" % made[0]; clock[0] += vi.DAY; phone(rid, status="zgoda", comment="Tak")
eq((later() + later(), val(rid, "status"), val(rid, "say"), consent(n)), ([], "błąd", vi.EXPIRED, "EXIT voice-inbox: NO, already used or withdrawn"), "expired")
n = want(); rid = "R%d" % made[0]; phone(rid, status="zgoda", comment="Tak"); later(); clock[0] += vi.DAY
eq((consent(n), val(rid, "status")), ("EXIT voice-inbox: NO, expired", "błąd"), "expired between the answer and the action")
n = want(); rid = "R%d" % made[0]; phone(rid, status="zgoda", comment="Tak", action="Usunę wszystko")
eq((later() + later(), val(rid, "status"), val(rid, "say")), ([], "błąd", vi.TAMPERED), "a changed action")
n = want(); rid = "R%d" % made[0]; phone(rid, status="zgoda", comment="Tak"); later(); phone(rid, action="Usunę wszystko")
eq((consent(n), later(), val(rid, "say")), ("EXIT voice-inbox: NO, tampered", [], vi.TAMPERED), "an action changed after the answer")

# Slack and network failures
phone("P4", title="Po awarii", status="czeka"); fault[0] = ("list", "down")
eq((later(), len(later()), later()), ([], 1, []), "a failed read loses nothing")
fault[0] = ("create", "lost"); eq((ask("--type", "pytanie")[:4], later()), ("FAIL", []), "an add whose reply got lost is still ours")
fault[0] = ("create", "no"); ask("--type", "pytanie"); eq(json.load(open(STATE))["creating"], {}, "a refused add leaves nothing")
n = ask("--type", "pytanie"); rid = "R%d" % made[0]
fault[0] = ("update", "lost"); eq((cli("set", n, "--status", "w toku")[:4], later()), ("FAIL", []), "a write whose reply got lost is still ours")

# a closed Mac waking for seconds
phone("P5", title="W nocy", status="czeka"); asleep[0] = True; eq((later(), later()), ([], []), "nothing in a dark wake")
asleep[0] = False; eq((len(later()), later()), (1, []), "once after it opens")

# the daily cleaning
ARCHIVE = os.path.join(vi.DIR, "archive.jsonl")
def archived(): return [json.loads(l)["item"]["id"] for l in open(ARCHIVE)] if os.path.exists(ARCHIVE) else []
rows.clear(); os.remove(STATE); os.path.exists(ARCHIVE) and os.remove(ARCHIVE); made[0] = 0; phone("OLD", title="Stara", number=7, status="zrobione")
later(); eq((cli("show", "7")[:1], ask("--type", "raport"), ask("--type", "pytanie"), ask("--type", "raport")), ("{", "8", "9", "10"), "numbers go on from the list on the first run")
cli("set", "8", "--status", "zrobione"); cli("set", "10", "--status", "błąd")
phone("P1", title="Dla orkiestratora", status="czeka"); eq(later(), [11], "a command"); 
clock[0] += vi.DAY - 100; phone("P1", status="zrobione"); later(); cli("add", "--type", "raport", "--project", "home", "--title", "TEST", "--say", "Świeża."); cli("set", "12", "--status", "zrobione")
asleep[0] = True; later(400); eq((sorted(rows), archived()), (["OLD", "P1", "R1", "R2", "R3", "R4"], []), "never in a dark wake")
asleep[0] = False; os.mkdir(ARCHIVE); later(); eq(sorted(rows), ["OLD", "P1", "R1", "R2", "R3", "R4"], "no archive, no deletion")
os.rmdir(ARCHIVE); fault[0] = ("deleteMultiple", "down"); later(); eq((len(rows), sorted(archived())), (6, ["OLD", "R1"]), "archived first")
later(); eq((sorted(rows), sorted(archived())), (["P1", "R2", "R3", "R4"], ["OLD", "R1"]), "old done cases go once; open, failed, fresh and unhandled ones stay")
eq(oct(os.stat(ARCHIVE).st_mode & 0o777), "0o600", "the archive is private")
cli("set", "11", "--status", "zrobione"); rows["P1"]["updated_timestamp"] = "0"; later(); eq("P1" in rows, True, "at most once a day")
later(vi.DAY); eq(sorted(rows), ["R2", "R3"], "the next day takes the rest")
rows.clear(); phone("P2", title="Nowa", number=8, status="czeka"); eq((later(), val("P2", "number")), ([13], 13), "a cleaned number never comes back")

# what is read aloud
for bad in ("x" * 1501, "Zobacz bin/voice/x", "Zmieniłem plik main.py", "Uruchom `ls`", "https://a.b"):
    eq(ask("--type", "raport", say=bad)[:4], "EXIT", bad[:30])
for bad in ("x" * 401, "Raz. Dwa. Trzy. Cztery."):
    eq((ask("--type", "pytanie", say=bad)[:4], ask("--type", "zgoda", "--action", "Dodam", say=bad)[:4], ask("--type", "zgoda", "--action", bad)[:4]),
       ("EXIT",) * 3, "a question, a consent and its action stay short: " + bad[:30])
eq(ask("--type", "pytanie", say="Raz. Dwa o 14.02 i/lub później. Trzy!").isdigit(), True, "three sentences")
long = "Raz. Dwa. Trzy. Cztery. " + "x" * 1476
n = ask("--type", "raport", say=long); eq((len(long), n.isdigit()), (1500, True), "a report is long")
eq((cli("set", n, "--status", "zrobione", "--say", long), cli("reply", n, "--say", long)), ("", ""), "also when rewritten")
eq((cli("reply", n, "--type", "pytanie", "--say", long)[:4], cli("set", n, "--status", "w toku", "--say", long)), ("EXIT", ""), "the reply decides")
n = ask("--type", "pytanie"); eq(cli("set", n, "--status", "zrobione", "--say", long)[:4], "EXIT", "a question row stays short")
eq(ask("--type", "pytanie", "--action", "x")[:4], "EXIT", "an action needs type zgoda")
eq(ask("--type", "zgoda", "--action", "Usunę ~/tmp/x")[:4], "EXIT", "the action is read aloud too")
phone("P7", title="Zadanie", details="Całe zadanie moimi słowami", direction="do agenta", type="polecenie", project="ogólne", status="czeka")
eq(json.loads(cli("show", str(later()[0])))["details"], "Całe zadanie moimi słowami", "the task itself is in the details")
log = open(os.path.join(vi.DIR, "log")).read()
eq([w for w in ("Niebieski", "Sprawdź", "etykietę") if w in log], [], "no Slack text in the log")
# ── ORCH voice and the guard ──
rows.clear(); os.remove(STATE); made[0] = 0; typed.clear(); mailed.clear()
def new(rid, project="work", **f):
    phone(rid, **dict(dict(title="Zadanie " + rid, details="Zrób " + rid, direction="do agenta", type="polecenie", project=project, status="czeka"), **f))
def got():
    out, typed[:] = [(w, l.split()[-1] if "numer " in l else l) for w, l in typed], []
    return out
def tick(s=30): later(s); return got()
def busy(s):  # the window works all the time and never touches its queue
    for _ in range(s // 30): later()
logged = lambda: open(os.path.join(vi.DIR, "log")).read()
rec = lambda n: next(r for r in json.load(open(STATE))["rows"].values() if r["n"] == n)

new("A1"); eq(tick(), [("w-home", "1")], "ORCH voice never started: ORCH home serves alone")
eq((restarts, cli("set", "1", "--status", "w toku"), cli("pass", "1", "work")[:25]), ([], "", "EXIT voice-inbox: NO, 1 i"), "home took it, nobody else can")

# voice serves; pass sets the status, mails the owner and works once
registry["voice"] = "w-voice"; pane("w-voice"); me[0] = "voice"
new("A2", "work"); new("A3", "gzyms"); new("A4", "ogólne"); new("A5", "home"); eq(tick(), [("w-voice", str(n)) for n in (2, 3, 4, 5)], "every case goes to voice")
eq([cli("pass", str(n))[:4] for n in (2, 3, 4, 5)], ["sent"] * 4, "passed")
eq([m[0] for m in mailed], ["work", "gzyms", "home", "home"], "by the project, a general one to home")
eq((mailed[0][1], "Zrób A2" in mailed[0][2], val("A2", "status")), ("[głos] 2: Zadanie A2", True, "w toku"), "his words and the status")
eq((cli("pass", "2")[:29], len(mailed)), ("EXIT voice-inbox: NO, 2 is wi", 4), "never twice")
new("A6", ""); tick(); eq((cli("pass", "6", "gzyms")[:4], mailed[-1][0]), ("sent", "gzyms"), "voice may choose the group")
new("A7"); tick(); broken.add("mail"); eq(cli("pass", "7")[:4], "FAIL", "a mail that did not go"); broken.clear()
eq((cli("pass", "7")[:4], mailed[-1][1]), ("sent", "[głos] 7: Zadanie A7"), "can be passed again")
me[0] = "work"; new("A8"); tick(); eq(cli("pass", "8")[:4], "EXIT", "another orchestrator cannot take it"); me[0] = "voice"; cli("pass", "8")

# the answer to a question of the owner goes back to the owner, also when voice was restarted meanwhile
cli("reply", "6", "--type", "pytanie", "--say", "Zielony czy niebieski?"); phone("A6", status="odpowiedziane", comment="Zielony"); eq(tick(), [("w-voice", "6")], "the answer")
eq((cli("pass", "6")[:4], mailed[-1][0], mailed[-1][1], "Zielony" in mailed[-1][2]), ("sent", "gzyms", "[głos] 6: answer", True), "to the owner")
# a consent is used up in the same step, and only a real one
def zgoda(comment, status="zgoda"):
    n = cli("add", "--type", "zgoda", "--project", "work", "--title", "Merge", "--say", "Scalić?", "--action", "Scalę zmianę"); phone("R%d" % made[0], status=status, comment=comment); tick(); return n
n = zgoda("Tak, teraz"); clock[0] += 3600; eq((cli("pass", n)[:4], mailed[-1][0], mailed[-1][1], "Scalę zmianę" in mailed[-1][2]), ("sent", "work", "[głos] %s: consent" % n, True), "a consent")
eq((expires[-1], any(expires[:-1])), (rec(int(n))["asked_at"] + vi.DAY, False), "it ends 24 h after the question, not after the yes; no other mail has an end")
eq(cli("consent", n), "EXIT voice-inbox: NO, already used or withdrawn", "is used up")
n = zgoda("Tak"); phone("R%d" % made[0], action="Usunę wszystko"); c = len(mailed); eq((cli("pass", n), len(mailed)), ("EXIT voice-inbox: NO, tampered", c), "a changed action goes nowhere")
n = zgoda("Nie", "odmowa"); eq((cli("pass", n)[:4], mailed[-1][1]), ("sent", "[głos] %s: answer" % n), "a no is only an answer")
n = zgoda("Tak"); broken.add("mail"); cli("pass", n); broken.clear(); eq((cli("pass", n)[:4], mailed[-1][1]), ("sent", "[głos] %s: consent" % n), "a consent whose mail did not go is not lost")

# mail and prompts of the others wake voice, one line each
panes["w-voice"]["unread"] = 2; eq((len(tick()), tick()), (1, []), "mail, said once"); panes["w-voice"]["unread"] = 0; tick()
os.makedirs(os.path.join(os.environ["ORCH_STATE"], "work")); open(os.path.join(os.environ["ORCH_STATE"], "work", "crew.tsv"), "w").write("w-worker\tsonnet\tx\n")
registry["work"] = "w-work"; pane("w-work"); pane("w-worker", "needs_input"); pane("w-other", "needs_input")
eq(tick(), [], "Greg may be answering it himself"); eq([("w-worker" in l, "w-other" in l) for _, l in tick(60)], [(True, False)], "the prompt of a worker of a group with an open case")
eq(tick(), [], "once per prompt"); del panes["w-worker"], panes["w-other"]

# voice off: its case goes to home and voice is started again
new("B1"); tick(); b1 = rec(max(r["n"] for r in json.load(open(STATE))["rows"].values()))["n"]
del panes["w-voice"]; eq((tick(), len(restarts), restarts[-1]), ([("w-home", str(b1))], 1, ["--unattended"]), "voice off: the case moves to home, a restart")
eq(cli("pass", str(b1))[:4], "EXIT", "the old voice cannot pass it any more"); me[0] = "home"
eq((cli("pass", str(b1), "home").count("Zrób B1"), mailed[-1][0] != "home" or "B1" not in mailed[-1][1]), (1, True), "home takes it for itself: printed, not mailed"); me[0] = "voice"
new("B2"); eq(tick()[0][0], "w-voice1", "the new voice serves again"); eq("restart 1 of 3" in logged(), True, "in the log")
cli("pass", str(b1 + 1))

# voice on a prompt: a minute, then a restart; its case is with home meanwhile
later(vi.WELL_S + 60); later(); new("B3"); tick(); panes["w-voice1"].update(state="needs_input", agent_state_at=clock[0] * 10**9)
eq((tick()[0], len(restarts)), (("w-home", str(b1 + 2)), 1), "a prompt: to home at once"); busy(90); eq(len(restarts), 2, "restarted when it stays"); got()
# voice works and works and does not touch its queue
new("B4"); eq(tick()[0][0], "w-voice2", "back to voice"); panes["w-voice2"]["state"] = "working"; busy(180); eq((got(), len(restarts)), ([], 2), "a long turn is fine")
busy(120); eq((got(), len(restarts)), ([("w-home", str(b1 + 3))], 3), "a stuck one is not")
# at rest with a case it forgot: a reminder first
later(vi.WELL_S + 60); later(); new("B5"); tick(); eq((tick(130), tick()), ([("w-voice3", str(b1 + 4))], []), "a reminder, once"); cli("pass", str(b1 + 4))

# a limit of restarts, then only home; one that is well again serves again
broken.add("start"); r0 = len(restarts); del panes["w-voice3"]; mailed.clear(); os.makedirs(os.path.join(os.environ["ORCH_STATE"], "voice", "outbox"))
open(os.path.join(os.environ["ORCH_STATE"], "voice", "outbox", "1"), "w").write("[głos] 5: done\nWynik")
busy(3600); eq((len(restarts) - r0, [m[:2] for m in mailed]), (3, [("home", "[głos] 5: done"), ("home", "[głos] ORCH voice")]), "three tries, then home gets the waiting mail and one note")
new("C1"); eq(tick()[0][0], "w-home", "home serves"); broken.clear(); registry["voice"] = "w-new"; pane("w-new"); new("C2"); eq(tick()[0][0], "w-new", "Greg started a new one"); cli("pass", str(b1 + 6))
# the usage limit: a restart would not help
panes["w-new"]["state"] = "limit_reached"; r0 = len(restarts); new("C3"); eq((tick()[0][0], len(restarts) - r0), ("w-home", 0), "usage limit"); busy(600); eq(len(restarts), r0, "no restart"); pane("w-new"); got()

# mail read and new mail much later: its own time counts, not the first one's
panes["w-new"]["unread"] = 1; tick(); panes["w-new"]["unread"] = 0; tick(); busy(600); panes["w-new"].update(unread=1, state="working"); tick(); tick()
eq(len(restarts), r0, "new mail is not old mail"); panes["w-new"].update(unread=0, state="idle"); tick()

# after a night with the lid closed nothing counts as stuck
new("D1"); tick(); asleep[0] = True; later(8 * 3600); asleep[0] = False; panes["w-new"]["state"] = "working"; tick(); tick(); eq(len(restarts), r0, "a sleep is no stall")
panes["w-new"]["state"] = "idle"; cli("pass", str(b1 + 8)); tick()
# Slack down: voice tries, that is no stall either
new("D2"); tick(); fault[0] = ("list", "down"); cli("pass", str(b1 + 9)); clock[0] += 0
for _ in range(10): later(); fault[0] = ("list", "down"); cli("pass", str(b1 + 9))
eq(len(restarts), r0, "a failed pass is a sign of life"); eq(cli("pass", str(b1 + 9))[:4], "sent", "and goes when Slack is back"); got()

# a full context is cleared in the same window: a new window would lose Greg's respond grant
panes["w-new"]["context"] = {"tokens": vi.FULL + 1}; eq([w + " " + l.split()[0] for w, l in tick()], ["w-new /clear"], "cleared at rest")
panes["w-new"]["context"] = None; eq(tick(), [("w-new", vi.START[True])], "the first prompt a tick later: typed right behind /clear it gets lost")
eq(tick(), [], "once"); panes["w-new"]["context"] = {"tokens": 1000}; tick(700); panes["w-new"]["context"] = {"tokens": vi.FULL + 1}; panes["w-new"]["state"] = "working"; eq(tick(), [], "never in a turn")
eq([w for w in ("Zadanie", "Zrób", "Wynik") if w in logged()], [], "still no Slack text in the log")

# ── which machine serves the list: the Akcja of the row "Wintermute" ──
def restart_all():
    rows.clear(); os.path.exists(STATE) and os.remove(STATE); made[0] = 0; typed.clear(); mailed.clear(); restarts.clear(); fault[0] = None
    registry["voice"] = "w-voice"; pane("w-voice"); me[0] = "voice"
wire = lambda: json.dumps(rows, sort_keys=True)
NO = "FAIL the voice list is served by lab, nothing is done here"

restart_all(); phone("W", title="Wintermute", status="zrobione", details="działa"); new("E1")
eq((tick(), val("E1", "number"), "W" in vi.List({"rows": {}}).rows), ([("w-voice", "1")], 1, False), "a row without a name: the Mac serves, the row is no case")
eq(rows["W"]["cells"].get("Cnumber"), None, "and gets no number"); cli("pass", "1"); later(vi.DAY * 2); later(vi.DAY * 2); eq("W" in rows, True, "nor is it cleaned")
phone("W", action="wintermute"); new("E2"); eq(tick(), [("w-voice", "2")], "its own name, in any case"); cli("pass", "2")
phone("W", title="Zwykła"); phone("W", title="Wintermute", action="lab"); new("E3"); q = ask("--type", "pytanie"); before = wire()
eq(q, NO, "nothing is added"); eq((tick(), tick(), wire() == before), ([], [], True), "a foreign name: no case is read, no row is written")
eq([cli(*c) for c in (("reply", "2", "--say", "Gotowe."), ("set", "2", "--status", "zrobione"), ("consent", "2"))], [NO] * 3, "no command works")
del panes["w-voice"]; tick(); fault[0] = ("list", "down"); tick(); eq((restarts, mailed[2:], wire() == before), ([], [], True), "the guard stands still, also while Slack is down")
eq("served by lab" in cli(), True, "the overview says who"); pane("w-voice")
phone("W2", title="Wintermute", action="Wintermute", status="zrobione"); eq((tick(), tick()), ([], []), "two rows that disagree: nobody"); del rows["W2"]
phone("W", action="Wintermute"); eq((tick(), tick()), ([("w-voice", "3")], []), "the name back: the case goes, once"); cli("pass", "3")
del rows["W"]; new("E4"); eq(tick(), [("w-voice", "4")], "no row: the Mac serves"); cli("pass", "4")
phone("E5", title="Wintermute", details="Sprawdź baterię", status="czeka"); eq(tick(), [("w-voice", "5")], "a command that only has this title is a command")
eq(cli("add", "--type", "zgoda", "--project", "home", "--title", "wintermute", "--say", "Tak?", "--action", "Dodam")[:4], "EXIT", "a consent with this title would name a machine")

# ── the same row says whether Wintermute is awake: what the phone reads out ──
said = lambda rid="W": rows[rid]["cells"]["Cdetails"]["rich_text"][0]["elements"][0]["elements"][0]["text"]
at = lambda: vi.time.strftime("%Y-%m-%d %H:%M", vi.time.localtime(clock[0]))
restart_all(); phone("W", title="Wintermute", action="Wintermute", status="zrobione", details="-"); tick(); t0 = at()
eq(said(), "działa, stan z " + t0, "awake, with the time"); later(300); eq(said(), "działa, stan z " + t0, "not at every tick")
later(300); t1 = at(); eq((said(), t1 != t0), ("działa, stan z " + t1, True), "again after 10 minutes")
asleep[0] = True; fault[0] = ("update", "down"); later(); eq(said(), "działa, stan z " + t1, "no network yet in the short wake")
later(120); eq(said(), "śpi od " + t1, "the next one says it, since the last time it was awake"); before = wire(); later(5 * 3600); eq(wire() == before, True, "once a night")
asleep[0] = False; later(); eq(said(), "działa, stan z " + at(), "awake again: at once")
phone("G1", title="Zadanie", number=1, status="czeka"); clock[0] += 600; fault[0] = ("update", "down")
eq((later(), "timed out" in json.load(open(STATE))["error"]), ([1], True), "a failed write is an error, the case goes anyway"); cli("pass", "1")
phone("W", action="lab"); new("G2"); before = json.dumps(rows["G2"]); later(600)
eq((said(), json.dumps(rows["G2"]) == before), ("działa, stan z " + at(), True), "also while the lab serves the list, and nothing else")
phone("W", action="Wintermute"); phone("W2", title="Wintermute", action="Wintermute", status="zrobione", details="-"); before = said(); later(600)
eq((said(), said("W2")), (before, "-"), "two rows: none is touched"); del rows["W2"]
later(); asleep[0] = True; del rows["W"]; later(); asleep[0] = False; later(600); eq("W" in rows, False, "no row: none is made")

# ── on the lab ──
restart_all(); vi.MAC = False; del registry["home"], panes["w-home"]; new("F1"); before = wire(); del panes["w-voice"]
eq((tick(), tick(), restarts, wire() == before), ([], [], [], True), "no row: the lab does nothing")
phone("W", title="Wintermute", status="zrobione", details="Maca"); eq((tick(), restarts), ([], []), "no name: nothing"); phone("W", action="Wintermute"); eq((tick(), restarts), ([], []), "the Mac's name: nothing")
os.remove(STATE); json.dump({"rows": {}, "creating": {}, "owner": "lab", "voice": {"window": "w-voice", "started": 0, "awake": 0, "tries": 0}}, open(STATE, "w")); eq((tick(), restarts), ([], []), "a state that still says lab: the list is read before the guard moves")
phone("W", action="lab"); busy(90); eq(said(), "Maca", "what Wintermute wrote stays"); eq((len(restarts), got()), (1, [("w-voice1", "1")]), "its own name: voice is started and gets the case, once")
cli("pass", "1"); eq(mailed[-1][0], "work", "and hands it on")
# there is no ORCH home beside it: cases and mail wait for voice
broken.add("start"); del panes["w-voice1"]; mailed.clear(); box = os.path.join(os.environ["ORCH_STATE"], "voice", "outbox"); open(os.path.join(box, "2"), "w").write("[głos] 1: done\nWynik")
new("F2"); busy(3600); eq(([m[:2] for m in mailed], "You serve" in mailed[0][2], os.listdir(box)), ([("home", "[głos] ORCH voice")], False, ["2"]), "given up: home hears it, the mail stays")
eq(got(), [], "nobody else gets the case"); broken.clear(); registry["voice"] = "w-again"; pane("w-again"); tick(); eq(rec(2)["at"], "w-again", "voice is back and gets it")
cli("pass", "2"); panes["w-again"]["context"] = {"tokens": vi.FULL + 1}; busy(30); eq(got()[-1:], [("w-again", "/clear")], "cleared at rest there too")
panes["w-again"]["context"] = None; eq(("g-orch" in vi.START[False], tick()), (False, [("w-again", vi.START[False])]), "no skills there: its rules come with the start")
# a state copied from the Mac names the Mac's daemon and PATH
mac = {"socket": "/tmp/tuios-501/tuios.sock", "path": "/mac/bin"}
os.environ.update(XDG_RUNTIME_DIR="/run/user/7", TUIOS_SOCKET="/run/user/7/tuios/tuios.sock")
eq((vi.env(mac)["XDG_RUNTIME_DIR"], vi.env(mac)["PATH"]), ("/run/user/7", os.environ["PATH"]), "the lab talks to its own daemon")
daemons.clear(); tick(); eq(set(daemons), {"/run/user/7/tuios/tuios.sock"}, "also when it asks who runs")
eq([k for k in ("socket", "path") if k in json.load(open(STATE))], [], "and leaves no trace of it for the way back")
vi.MAC = True; eq((vi.env(mac).get("XDG_RUNTIME_DIR"), vi.env(mac)["PATH"]), (None, "/mac/bin"), "the Mac as before")
del os.environ["XDG_RUNTIME_DIR"], os.environ["TUIOS_SOCKET"]

# show on the Mac while voice lives on the lab: asked there, with the courier's ssh, by Tailscale when home does not answer
phone("W", action="Wintermute"); tick(); local, asked, dead = cli("show", "1"), [], [1]
def ssh(cmd, **k):
    asked.append(cmd)
    if dead[0]: dead[0] -= 1; return vi.subprocess.CompletedProcess(cmd, 255, "", "no route")
    n = int(cmd[-1].split()[-1]); return vi.subprocess.CompletedProcess(cmd, 0 if n == 1 else 1, local if n == 1 else "", "" if n == 1 else "voice-inbox: no case 9 here")
vi.courier.subprocess = types.SimpleNamespace(run=ssh, SubprocessError=vi.subprocess.SubprocessError)
eq((cli("show", "1") == local, asked), (True, []), "voice is here: no ssh"); host[0] = "lab"
eq(cli("show", "1"), local, "the same text from the lab"); eq([a[:len(vi.courier.SSH)] == vi.courier.SSH for a in asked], [True, True], "no forwarded keys")
eq((asked[1][-1], "HostName=100.95.94.121" in asked[0], "HostName=100.95.94.121" in asked[1]), ("Code/dotfiles/bin/voice-inbox show 1", False, True), "home first, then Tailscale")
eq(cli("show", "9"), "FAIL lab: voice-inbox: no case 9 here", "its refusal comes through"); dead[0] = 2; eq(cli("show", "1"), "FAIL lab: no route", "no lab: an error, never an old local copy")

# the lid: only a Mac can say it wakes for a moment
state = ["Capabilities are: CPU Network"]
vi.courier.subprocess = types.SimpleNamespace(run=lambda cmd, **k: vi.subprocess.CompletedProcess(cmd, 0, state[0], ""), DEVNULL=-3)
real, sys.platform = sys.platform, "darwin"; eq(vi.courier.dark(), True, "a dark wake"); state[0] += " Graphics"; eq(vi.courier.dark(), False, "awake")
state[0] = ""; eq(vi.courier.dark(), False, "no answer is no dark wake"); vi.courier.subprocess = None; sys.platform = "linux"; eq(vi.courier.dark(), False, "Linux is not asked"); sys.platform = real
print("ok, %d checks" % checks)
PY
