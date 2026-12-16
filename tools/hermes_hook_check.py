# 案 11 の確認（補助。tools/test_hermes_hook.sh から呼ぶ。引数が要るので test_*.py の名前にはしない）：ビルドした実行ファイルの --hermes-hook に JSON を流し込む。
# 必ず試験用の合図の通り道（DESKPET_SIGNAL_NAME=jp.ryo.deskpet.probe.<uuid>）と一時の保存先（DESKPET_SUPPORT_DIR）を付ける。
# 使い方: python3 -I tools/hermes_hook_check.py <作業ツリー> <一時フォルダ>
# 監督の道具 tools/sigcheck（作業ツリーの 1 つ上の tools/）があれば同時に使う。無ければその 1 件だけ飛ばす
# （本物の通り道に漏れていないことは、聞き役 tools/sig_listen.swift が本物の名前にも耳を当てて確かめる）
import json, os, subprocess, sys, time, uuid, pathlib

tree = pathlib.Path(sys.argv[1]); tmp = pathlib.Path(sys.argv[2]); tmp.mkdir(parents=True, exist_ok=True)
exe = tree / "build/deskpet.app/Contents/MacOS/deskpet"
name = "jp.ryo.deskpet.probe." + str(uuid.uuid4())
support = tmp / "support"; support.mkdir(exist_ok=True)
state = support / "hermes-sessions.json"
env = {**os.environ, "DESKPET_SIGNAL_NAME": name, "DESKPET_SUPPORT_DIR": str(support)}
ok = ng = 0
def check(label, cond, extra=""):
    global ok, ng
    if cond: ok += 1; print("OK", label)
    else: ng += 1; print("NG", label, extra)

# 聞き役（届いた合図を出す）。sigcheck は監督の道具（通り道が本物と分かれているか）
sub = subprocess.run(["swiftc", "-O", str(tree / "tools/sig_listen.swift"), "-o", str(tmp / "sig_listen")], capture_output=True, text=True)
assert sub.returncode == 0, sub.stderr
listen = subprocess.Popen([str(tmp / "sig_listen"), name, "40"], stdout=subprocess.PIPE, text=True, bufsize=1)
assert listen.stdout.readline().strip() == "ready"
sigcheck_exe = tree.parent / "tools/sigcheck"
sigcheck = None
if sigcheck_exe.exists():
    sigcheck = subprocess.Popen([str(sigcheck_exe), name], stdout=subprocess.PIPE, text=True)
    assert sigcheck.stdout.readline().strip() == "ready"

def fp(s):                     # HermesHookLogic.fingerprint と同じ FNV-1a 32 ビット
    h = 2166136261
    for b in s.encode(): h = ((h ^ b) * 16777619) & 0xFFFFFFFF
    return "%08x" % h

def run(payload, stdin_bytes=None, extra_env=None, timeout=5):
    data = stdin_bytes if stdin_bytes is not None else json.dumps(payload).encode()
    t = time.monotonic()
    p = subprocess.run([str(exe), "--hermes-hook"], input=data, capture_output=True, env={**env, **(extra_env or {})}, timeout=timeout)
    return p.returncode, p.stdout, p.stderr, time.monotonic() - t

def table(): return json.loads(state.read_text())["sessions"] if state.exists() else {}
def seed(sessions): state.write_text(json.dumps({"v": 1, "sessions": sessions}))
def doc(event, sid="sess_abc123", profile="default", extra=None, tool="terminal"):
    return {"hook_event_name": event, "tool_name": tool if "tool" in event else None, "tool_input": {"command": "ls"} if "tool" in event else None,
            "session_id": sid, "cwd": "/tmp", "profile": profile, "extra": extra if extra is not None else {"task_id": "t1", "tool_call_id": "c1", "duration_ms": 12}}
SESSION = "hermes:default:sess_abc123"
def done_extra(**kw): return {"completed": True, "failed": False, "interrupted": False, "turn_exit_reason": "text_response", "model": "m", "platform": "cli", **kw}

# a. post_tool_call → 作業中
rc, out, err, dt = run(doc("post_tool_call"))
check("a post_tool_call: 終了コード 0・出力なし・1 秒以内", rc == 0 and out == b"" and err == b"" and dt < 1.0, (rc, out, err, dt))
print(f"   所要 {dt:.3f} 秒")
check("a 覚えに最初の作業中の時刻が入る", SESSION in table() and table()[SESSION]["first"] <= table()[SESSION]["last"])
# b. すぐ終わった → 解除（完了ではない）
rc, out, err, dt = run(doc("on_session_end", extra=done_extra()))
check("b 短い返事の終わり: 0・出力なし・1 秒以内", rc == 0 and out == b"" and err == b"" and dt < 1.0, (rc, out, err, dt))
check("b 終わったら覚えが消える", SESSION not in table())
# c. 30 秒以上の作業 → 完了
now = time.time()
seed({SESSION: {"first": now - 60, "last": now - 5}})
rc, out, err, dt = run(doc("on_session_end", extra=done_extra()))
check("c 60 秒の作業の終わり: 0・出力なし・1 秒以内", rc == 0 and out == b"" and err == b"" and dt < 1.0, (rc, out, err, dt))
# d. 失敗・中断は、長くても解除
for label, extra in [("失敗", done_extra(completed=False, failed=True)), ("中断", done_extra(completed=False, interrupted=True)), ("完了していない", {"completed": False}), ("印なし", {})]:
    seed({SESSION: {"first": now - 600, "last": now - 5}})
    rc, out, err, dt = run(doc("on_session_end", extra=extra))
    check(f"d 長い作業でも {label} は 0・出力なし（解除）", rc == 0 and out == b"" and err == b"", (rc, out, err))
# e. 対象外・読めない入力 → 何もしない（合図は届かない）
rc, out, err, dt = run(doc("pre_tool_call"));            check("e pre_tool_call は何もしない（0・出力なし）", rc == 0 and out == b"" and err == b"" and dt < 1.0)
rc, out, err, dt = run(doc("on_session_start"));         check("e on_session_start は何もしない", rc == 0 and out == b"" and err == b"")
rc, out, err, dt = run(None, b"{ broken");                check("e 壊れた JSON", rc == 0 and out == b"" and err == b"" and dt < 1.0)
rc, out, err, dt = run(None, b"");                        check("e 空の入力", rc == 0 and out == b"" and err == b"" and dt < 1.0)
rc, out, err, dt = run(None, bytes(range(256)) * 50);     check("e バイナリ", rc == 0 and out == b"" and err == b"" and dt < 1.0)
rc, out, err, dt = run(None, b"[1,2,3]");                 check("e JSON の配列", rc == 0 and out == b"" and err == b"")
big = json.dumps({**doc("post_tool_call", sid="big"), "extra": {"result": "x" * 3_000_000}}).encode()
rc, out, err, dt = run(None, big);                        check("e 3MB の入力でも 0・出力なし・1 秒以内（作業中は届く）", rc == 0 and out == b"" and err == b"" and dt < 1.0, (rc, dt))
huge = b"{" + b"a" * (9 * 1024 * 1024)
rc, out, err, dt = run(None, huge, timeout=8);            check("e 9MB の読めない入力でも 0・出力なし・1 秒以内", rc == 0 and out == b"" and err == b"" and dt < 1.0, (rc, dt))
# f. 入力が閉じられない（Hermes が止まった場合）→ 待ちきらずに 0（書き込み側を開けたまま）
t = time.monotonic()
p = subprocess.Popen([str(exe), "--hermes-hook"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env)
while p.poll() is None and time.monotonic() - t < 3: time.sleep(0.02)
dt = time.monotonic() - t; rc = p.returncode
check("f 入力が閉じられなくても 1 秒以内に 0 で終わる", rc == 0 and dt < 1.0, (rc, dt))
print(f"   所要 {dt:.3f} 秒")
if p.poll() is None: p.kill()
rc = subprocess.run([str(exe), "--hermes-hook"], stdin=subprocess.DEVNULL, capture_output=True, env=env, timeout=5).returncode
check("f stdin が /dev/null でも 0", rc == 0)
# g. 保存先を使えない・覚えが壊れている → 作業中は届き、終わりは解除、0
rc, out, err, dt = run(doc("post_tool_call", sid="nostore"), extra_env={"DESKPET_SUPPORT_DIR": "/dev/null/x"})
check("g 保存先が使えなくても 0・出力なし", rc == 0 and out == b"" and err == b"")
state.write_text("{{{ こわれた")
rc, out, err, dt = run(doc("post_tool_call", sid="afterbroken"))
check("g 覚えが壊れていても 0・出力なし・作り直す", rc == 0 and out == b"" and "hermes:default:afterbroken" in table() and (support / "hermes-sessions.json.broken").exists())
# h. 1 日たった覚えは消える
seed({"hermes:default:old": {"first": now - 200000, "last": now - 200000}, "hermes:default:fresh": {"first": now - 10, "last": now - 10}})
run(doc("post_tool_call", sid="trigger"))
check("h 1 日以上前の覚えは消え、新しいものは残る", "hermes:default:old" not in table() and "hermes:default:fresh" in table() and "hermes:default:trigger" in table(), table().keys())
# i. 同時に呼ばれても覚えが壊れない（8 本を同時に）
seed({})
procs = [subprocess.Popen([str(exe), "--hermes-hook"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env) for _ in range(8)]
for i, p in enumerate(procs): p.stdin.write(json.dumps(doc("post_tool_call", sid=f"par{i}")).encode()); p.stdin.close()
codes = [p.wait(timeout=5) for p in procs]
check("i 8 本を同時に呼んでも全部 0 で、覚えは 8 件そろう", codes == [0] * 8 and len(table()) == 8, (codes, len(table())))
# j. プロファイルが違えば別のセッション・変な ID も安全な名前になる
seed({})
run(doc("post_tool_call", sid="s", profile="henrietta")); run(doc("post_tool_call", sid="s", profile="umi"))
run(doc("post_tool_call", sid="../../etc/x y", profile="a b"))
check("j プロファイルごとに別・安全な名前", sorted(table()) == sorted([f"hermes:a_b-{fp('a b')}:.._.._etc_x_y-{fp('../../etc/x y')}", "hermes:henrietta:s", "hermes:umi:s"]), sorted(table()))
run(doc("post_tool_call", sid="a b")); run(doc("post_tool_call", sid="a/b")); run(doc("post_tool_call", sid="a_b"))
check("j a b・a/b・a_b は別のセッション（整形で同じにならない）", {"hermes:default:a_b", f"hermes:default:a_b-{fp('a b')}", f"hermes:default:a_b-{fp('a/b')}"} <= set(table()), sorted(table()))
seed({"hermes:henrietta:s": {"first": now - 100, "last": now - 1}})
run(doc("on_session_end", sid="s", profile="henrietta", extra=done_extra()))

# 届いた合図を集計する
time.sleep(4.2)
if sigcheck is not None:
    sc = sigcheck.stdout.read()
    check("sigcheck: 試験用の通り道に届き、本物には届かない（got: probe）", "got: probe" in sc and "real" not in sc, sc)
else:
    print("SKIP sigcheck（監督の道具が無い。聞き役の確認だけで進める）")
listen.terminate()
lines = [l.strip() for l in listen.stdout.read().splitlines() if l.strip() and l.strip() != "end"]
print("   届いた合図:", len(lines), "件")
for l in lines: print("   ", l)
check("本物の通り道には、この試験の合図（hermes: のセッション）が 1 件も漏れていない", not any(l.startswith("REAL:") and "hermes:" in l for l in lines), [l for l in lines if l.startswith("REAL:")])
def got(kind, session=None, text=None):
    return any(l.split("|", 2)[0] == kind and (session is None or l.split("|", 2)[1] == session) and (text is None or l.split("|", 2)[2] == text) for l in lines)
check("a 作業中が届く（セッション名 hermes:default:sess_abc123）", got("work", SESSION, ""))
check("b 短い終わりは idle（done は来ない）が届く", got("idle", SESSION, ""))
check("c 60 秒の作業の終わりは done「Hermes の作業が終わりました。おつかれさまです。」", got("done", SESSION, "Hermes の作業が終わりました。おつかれさまです。"))
check("c 別プロファイルは文に名前が入る", got("done", "hermes:henrietta:s", "Hermes（henrietta）の作業が終わりました。おつかれさまです。"))
check("d 失敗・中断・印なしは done が来ない（done は上の 2 件だけ）", sum(1 for l in lines if l.startswith("done|")) == 2, lines)
check("d 失敗・中断・印なしは idle が届く（4 件）+ b の 1 件", sum(1 for l in lines if l == f"idle|{SESSION}|") == 5, sum(1 for l in lines if l == f"idle|{SESSION}|"))
check("e 対象外・壊れた入力では合図が出ない（pre_tool_call のセッションは無い）", not any("pre" in l for l in lines))
check("e 3MB の入力の作業中は届く", got("work", "hermes:default:big", ""))
check("g 保存先が使えなくても作業中は届く", got("work", "hermes:default:nostore", ""))
print(f"ok={ok} ng={ng}")
sys.exit(0 if ng == 0 else 1)
