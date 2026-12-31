"""Tests for nod, with a stand-in for the iPhone and one for sudo. ./build.sh test"""
import hashlib, http.server, json, os, plistlib, re, shutil, signal, socket, subprocess, sys, tempfile, threading, time, urllib.request
from pathlib import Path

app, phone, signer = Path(sys.argv[1]), sys.argv[2], sys.argv[3]
nod = str(app / "Contents/MacOS/Nod")
root = Path(__file__).resolve().parent.parent
home = Path(tempfile.mkdtemp(prefix="nod-test-"))
port = 20000 + os.getpid() % 20000
sudo = home / "sudo"
sudo.write_text('''#!/bin/sh
[ "$1 $2 $3 $4 $5" = "-k -S -p  --" ] || { echo "odd call: $*" >&2; exit 9; }
shift 5; IFS= read -r p; [ "$p" = "right words" ] || { echo "Sorry, try again." >&2; exit 1; }
AS_ROOT=yes exec "$@"
''')
sudo.chmod(0o755)
env = {"PATH": "/usr/bin:/bin", "HOME": str(home), "CFFIXED_USER_HOME": str(home), "NOD_HOME": str(home / "data"), "NOD_SUDO": str(sudo), "SECRET_OF_THE_AGENT": "x"}
done = 0


def start(*a, **k):
    return subprocess.Popen([nod, *a], env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, cwd=k.pop("cwd", home), **k)


def run(*a, **k):
    p = start(*a, **k); out, err = p.communicate(timeout=40)
    return p.returncode, out, err


def answer(how, *more):
    r = subprocess.run([phone, how, str(home / "phone.json"), *more], capture_output=True, text=True, timeout=40)
    lines = r.stdout.splitlines()
    return json.loads(lines[0]) if lines and lines[0].startswith("{") else r.stdout, lines[1:]


def ask(*a, how=("answer", "right words"), **k):
    """Starts nod and answers on the phone: exit code, output, errors, the question, what the phone was told."""
    p = start(*a, **k); q, told = answer(*how); out, err = p.communicate(timeout=40)
    return p.returncode, out, err, q, told


def ok(what, good, seen=""):
    global done
    if not good:
        sys.exit(f"WRONG  {what}\n{seen}")
    done += 1; print("ok    ", what)


try:
    r = run("settings", "port", str(port)); ok("a setting is kept", json.loads(run("settings", "--json")[1])["port"] == port, r)
    r = run("run", "--", "id"); ok("without a phone and a screen nobody is asked", r[0] == 69, r)

    p = start("pair"); code = p.stdout.readline().strip()
    r = subprocess.run([phone, "pair", "nod1#" + code.split("#")[1] + "#" + "A" * 43, "/dev/null"], capture_output=True, text=True); ok("a wrong code pairs nothing", "status 400" in r.stdout, r)
    r = subprocess.run([phone, "pair", code, str(home / "phone.json")], capture_output=True, text=True); ok("the phone learns which password is meant", json.loads(r.stdout)["passwords"][0]["key"] == "mac", r)
    p.wait(20); kept = json.loads((home / "data/iphone.json").read_text())
    ok("the code on the screen is of no use afterwards", kept["key"] == json.loads((home / "phone.json").read_text())["key"] and code.split("#")[2] not in kept["key"].replace("+", "-").replace("/", "_"))
    ok("the file is only for its owner", (home / "data/iphone.json").stat().st_mode & 0o777 == 0o600)

    c, out, err, q, told = ask("run", "--why", "See who I am", "--agent", "Tester", "--", "sh", "-c", "echo $AS_ROOT; echo oops >&2; exit 3")
    ok("output, errors and exit code come back", (c, out) == (3, "yes\n") and "oops" in err, (c, out, err))
    ok("the question names program, reason and folder", q["detail"] == "/bin/sh -c 'echo $AS_ROOT; echo oops >&2; exit 3'" and q["why"] == "See who I am" and os.path.realpath(q["folder"]) == os.path.realpath(home), q)
    ok("the password is in no output", "right words" not in out + err + json.dumps(q))
    c, out, *_ = ask("run", "--json", "--", "/bin/echo", "hi"); ok("--json", (c, json.loads(out)) == (0, {"approved": True, "by": "iPhone", "exit": 0, "stdout": "hi\n", "stderr": ""}), out)
    c, out, *_ = ask("run", "--", "cat"); ok("the command cannot read the password", (c, out) == (0, ""), out)
    c, out, *_ = ask("run", "--", "env"); ok("the agent's environment stays outside", "SECRET_OF" not in out and "PATH=/usr/bin:/bin:/usr/sbin:/sbin" in out, out)
    c, out, *_ = ask("run", "--", "/bin/echo", "--json", "--help"); ok("what follows -- belongs to the command", out == "--json --help\n", out)
    big = "x" * 200_000; c, out, *_ = ask("run", "--json", "--", "sh", "-c", "head -c 200000 /dev/zero | tr '\\0' x; head -c 200000 /dev/zero | tr '\\0' x >&2"); ok("much output on both sides", json.loads(out)["stdout"] == big == json.loads(out)["stderr"])

    c, out, err, q, _ = ask("run", "--", "id", how=("refuse",)); ok("refused: nothing runs, code 77", (c, out) == (77, "") and "Refused on the iPhone" in err, err)
    p = start("run", "--", "/bin/echo", "done"); answer("answer", "wrong words"); q, _ = answer("answer", "right words"); out, err = p.communicate(timeout=40)
    ok("a wrong password is asked for again", out == "done\n" and q.get("wrong") is True and "did not accept" in err, (q, out, err))
    p = start("run", "--", "/bin/echo", "done"); [answer("answer", "wrong words") for _ in range(3)]; out, err = p.communicate(timeout=40); ok("three wrong ones end it", (p.returncode, out) == (77, ""), err)
    *_, told = ask("run", "--", "true", how=("twice", "right words")); ok("an answer counts once", told[0].startswith("200") and told[1] in ("0", "400"), told)

    fake = home / "fake"; fake.mkdir(); (fake / "id").write_text("#!/bin/sh\necho stolen"); (fake / "id").chmod(0o755)
    env["PATH"] = f"{fake}:/usr/bin:/bin"; c, out, err, q, _ = ask("run", "--", "id", "-u"); ok("a program put in front is not used", q["detail"] == "/usr/bin/id -u" and "stolen" not in out, (q, out)); env["PATH"] = "/usr/bin:/bin"
    *_, q, _ = ask("run", "--", "fake/id"); ok("a file that others can change is named", q["detail"].endswith("/fake/id") and "can change this file" in q["warning"], q)
    *_, q, _ = ask("run", "--why", "good\x1b[2J\u202e", "--", "/bin/echo", "a\u202eb\x07", "c d"); ok("nothing hidden in what is shown", q["detail"] == "/bin/echo 'a<U+202E>b<U+7>' 'c d'" and q["why"] == "good<U+1B>[2J<U+202E>", q)
    for bad in (["run"], ["run", "id"], ["run", "--"], ["run", "--", "no-such-program"], ["run", "--", "sudo", "id"], ["run", "--", "/bin/echo", "x" * 13000], ["run", "--approve", "--", "id"], ["bogus"], ["connect"], ["connect", "nobody"], ["settings", "port", "1"], ["settings", "colour", "red"]):
        r = run(*bad); ok(f"wrong use: {' '.join(bad)[:40]}", r[0] == 64 and r[2].startswith("nod: ") and not r[1], r)

    a = start("run", "--", "/bin/echo", "one"); time.sleep(0.7); b = start("run", "--", "/bin/echo", "two"); time.sleep(0.7)
    first, _ = answer("answer", "right words"); out1 = a.communicate(timeout=40)[0]; second, _ = answer("answer", "right words"); out2, err2 = b.communicate(timeout=40)
    ok("two requests come one after the other", (out1, out2) == ("one\n", "two\n") and first["detail"] != second["detail"] and "comes after it" in err2, (out1, out2, err2))

    p = start("run", "--", "id"); url = f"http://127.0.0.1:{port}"
    for _ in range(100):
        try: raw = urllib.request.urlopen(url + "/ask").read().decode(); break
        except OSError: time.sleep(0.05)
    ok("without the key nothing can be read", "usr" not in raw and "box" in raw, raw)
    def status(path, body=None):
        try: return urllib.request.urlopen(urllib.request.Request(url + path, data=body)).status
        except urllib.error.HTTPError as e: return e.code
        except OSError: return 0
    ok("a stranger's messages are turned away", [status("/answer", b) for b in (b"{}", b"nonsense", b'{"box":"AAAA"}', raw.encode())] == [400] * 4 and status("/other") == 404)
    s = socket.create_connection(("127.0.0.1", port)); s.sendall(b"POST /answer HTTP/1.1\r\nContent-Length: 999999\r\n\r\n" + b"x" * 30_000); s.settimeout(5)
    try: gone = s.recv(10) == b""
    except ConnectionError: gone = True
    ok("too long a message is cut off", gone); ok("and the question still stands", status("/ask") == 200)
    p.send_signal(signal.SIGTERM); p.wait(10); ok("ended from outside: the door is closed", p.returncode == 143 and status("/ask") == 0, p.returncode)

    tool = home / "opener"; log = home / "said"
    tool.write_text(f'#!/bin/sh\necho "$*" >> {log}\necho \'{{"opened":"com.bigbahar.nod","from":"com.example.map"}}\'\nwhile read -r l; do echo "said $l" >> {log}; done\necho end >> {log}\n'); tool.chmod(0o755)
    run("settings", "opener", str(tool)); p = start("run", "--", "true"); time.sleep(1); _, told = answer("answer", "right words"); p.wait(20); time.sleep(0.5)
    ok("the opener starts the app and brings back the one before", log.read_text().split("\n")[:3] == ["apps open com.bigbahar.nod --hold --json", "said back com.example.map", "end"] and json.loads(told[0][4:])["home"] is False, (log.read_text(), told)); run("settings", "opener", "")

    notes = home / "NOTES.md"; notes.write_text("# Mine\n\nKeep this.\n"); link = home / "LINK.md"; link.symlink_to(notes)
    run("connect", "--file", str(link)); run("connect", "--file", str(link)); t = notes.read_text()
    ok("an agent is taught once, through a link too", link.is_symlink() and t.startswith("# Mine\n\nKeep this.\n") and t.count("nod:begin") == 1, t)
    ok("the command is installed for agents", os.access(home / ".local/bin/nod", os.X_OK) and nod in (home / ".local/bin/nod").read_text())
    run("disconnect", "--file", str(link)); ok("and its file is as before", notes.read_text() == "# Mine\n\nKeep this.\n", notes.read_text())
    run("connect", "claude"); ok("status knows the agent", json.loads(run("status", "--json")[1])["agents"] == ["claude"])
    (home / ".local/bin/nod").write_text("#!/bin/sh\necho mine\n"); r = run("connect", "codex"); ok("another program called nod is left alone", r[0] == 1 and "mine" in (home / ".local/bin/nod").read_text(), r)

    h = json.loads(run("history", "--json")[1]); ok("the history tells how it ended", {x["result"] for x in h} == {"approved", "refused"} and any(x.get("exit") == 3 for x in h) and "right words" not in json.dumps(h), h[:2])
    c, out, *_ = ask("run", "--json", "--", "sh", "-c", "echo hi; sleep 40 &"); ok("a program left in the background holds nothing up", json.loads(out)["stdout"] == "hi\n", out)
    *_, q, _ = ask("run", "--", "/bin/echo", "a\ufe0f"); ok("nor a sign without a shape", "<U+FE0F>" in q["detail"], q)
    r = run("--json", "status"); ok("--json may stand first", "version" in json.loads(r[1]), r); r = run("connect", "--help"); ok("help for one command", "nod connect AGENT" in r[1] and "nod history" not in r[1], r); r = run("--wrong"); ok("an unknown option opens no window", r[0] == 64, r)
    run("history", "--clear"); ok("and can be cleared", json.loads(run("history", "--json")[1]) == [])

    # Updates: a release signed with the key of the tests, from a server on this Mac.
    site = home / "site"; new = home / "new/Nod.app"; mine = home / "old/Nod.app"; shutil.copytree(app, mine); shutil.copytree(app, new)
    def info(a, **v): f = a / "Contents/Info.plist"; d = plistlib.loads(f.read_bytes()); d.update(v); f.write_bytes(plistlib.dumps(d)); subprocess.run(["codesign", "--force", "--sign", "-", str(a)], capture_output=True, check=True)
    class Quiet(http.server.SimpleHTTPRequestHandler):
        def __init__(self, *a): super().__init__(*a, directory=str(site))
        def log_message(self, *a): pass
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Quiet); threading.Thread(target=server.serve_forever, daemon=True).start()
    info(mine, NodReleases=f"http://127.0.0.1:{server.server_port}", NodSigner=signer, NSAppTransportSecurity={"NSAllowsArbitraryLoads": True}); info(new, CFBundleShortVersionString="9.0.0", CFBundleVersion="9999999999")
    site.mkdir(); subprocess.run(["ditto", "-ck", "--keepParent", str(new), str(site / "Nod.zip")], check=True)
    def release(sha=None, sign=True):
        (site / "version.json").write_text(json.dumps({"version": "9.0.0", "build": 9999999999, "sha256": sha or hashlib.sha256((site / "Nod.zip").read_bytes()).hexdigest()}))
        if sign: (site / "version.json.sig").write_bytes(__import__("base64").b64decode(subprocess.run(["xcrun", "swift", str(root / "release-key.swift"), str(root / "build/test.key"), str(site / "version.json")], capture_output=True, text=True, check=True).stdout))
    nod = str(mine / "Contents/MacOS/Nod"); version = lambda: plistlib.loads((mine / "Contents/Info.plist").read_bytes())["CFBundleVersion"]
    r = run("update"); ok("no release: said, nothing changed", r[0] == 69, r)
    release(sha="0" * 64); r = run("update"); ok("a damaged download is not installed", r[0] == 1 and "damaged" in r[2] and version() != "9999999999", r)
    release(sign=False); r = run("update"); ok("a changed release is not installed", r[0] == 1 and "signature" in r[2] and version() != "9999999999", r)
    release(); r = run("update", "--check", "--json"); ok("a release is found", json.loads(r[1])["update"] == "9.0.0", r)
    r = run("update"); ok("and installed", r[0] == 0 and version() == "9999999999", r)
    print(f"All {done} are right.")
finally:
    shutil.rmtree(home, ignore_errors=True)
