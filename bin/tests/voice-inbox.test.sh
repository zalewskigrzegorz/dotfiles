#!/usr/bin/env bash
# Tests for bin/voice-inbox against a fake Slack List and a fake ORCH home: no network, no tuios.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
VOICE_INBOX_DIR="$TMP" WORK_SLACK_VOICE_LIST=F1 /usr/bin/python3 -B - "$HERE/../voice-inbox" <<'PY'
import contextlib, importlib.machinery, importlib.util, io, json, os, sys
loader = importlib.machinery.SourceFileLoader("vi", sys.argv[1])
vi = importlib.util.module_from_spec(importlib.util.spec_from_loader("vi", loader)); loader.exec_module(vi)
STATE = os.path.join(vi.DIR, "state.json")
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
rows, clock, fault, woken, orch, asleep, made = {}, [1000000], [None], [], [None], [False], [0]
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
    for c in body["cells"]: put(c["row_id"], [c])
def wake(st, n):
    if orch[0]: raise RuntimeError(orch[0])
    woken.append(n)
vi.api, vi.wake, vi.dark, vi.time.time = api, wake, lambda: asleep[0], lambda: clock[0]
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
orch[0] = "ORCH home waits on a prompt"
eq((later(), later(), val("P1", "number")), ([], [], 3), "numbered, waits for ORCH home")
orch[0] = "tuios queue: failed"; eq(later(), [], "a failed queue is not marked as passed on")
orch[0] = None; eq((later(), later()), ([3], []), "and goes once when it works")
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
print("ok, %d checks" % checks)
PY
