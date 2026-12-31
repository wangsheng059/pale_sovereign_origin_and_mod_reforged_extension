"""Private GOG launcher. Refresh only the mirror, then run the installed launcher there."""
import argparse
import contextlib
import html
import http.client
import zipfile
import re
import subprocess
import sys
import time
from audit import AI, GAME, ROOT
from backend import server
from mirror import LIVE, refresh

sys.path.insert(0, str(ROOT / "tools/cavalry_tests"))
from run_suite import get_game_pids, LOG_PATH


def retain_comparisons():
    if not LOG_PATH.is_file():
        return
    rows = re.findall(r"\[PrivatePB\][^<\r\n]*", LOG_PATH.read_text("utf8", errors="replace"))
    if rows:
        logs = AI / "private_logs"
        logs.mkdir(exist_ok=True)
        name = time.strftime("comparison-%Y%m%d-%H%M%S.log")
        (logs / name).write_text("\n".join(html.unescape(r) for r in rows)+"\n", encoding="utf8")


def play(offline=False):
    if get_game_pids():
        raise RuntimeError("请先退出正在运行的游戏。")
    if not offline:
        try:
            refresh()
        except (KeyError, ValueError, OSError, zipfile.BadZipFile) as err:
            print("自用镜像无法更新，将启动正式 Plan A。", err, flush=True)
            offline = True
    with contextlib.ExitStack() as stack:
        if not offline:
            try:
                status = stack.enter_context(server())
                print("Plan B", status["ep"], "PID", status["pid"], flush=True)
            except (RuntimeError, KeyError, ValueError, OSError, http.client.HTTPException) as err:
                print("Plan B 未就绪，将启动正式 Plan A。", err, flush=True)
                offline = True
        game = subprocess.Popen([GAME / "bb-launcher-gog.exe"], cwd=GAME if offline else LIVE)
        game.wait()
        # Some launcher builds return before the child game exits.
        time.sleep(2)
        while get_game_pids():
            time.sleep(2)
        if not offline:
            retain_comparisons()


def install():
    if get_game_pids():
        raise RuntimeError("请先退出正在运行的游戏。")
    refresh()
    launcher = GAME / "启动战场兄弟_私人PlanB.cmd"
    signature = b"@rem Private Plan B launcher"
    if launcher.exists() and not launcher.read_bytes().startswith(signature):
        raise ValueError("Unrecognized launcher, refusing to overwrite it")
    cmd = signature.decode() + '\n@echo off\nchcp 65001 >nul\ncd /d "%~dp0"\n'
    cmd += f'"{sys.executable}" -B -X utf8 "mod_src\\tools\\private_plan_b\\play.py"\nif errorlevel 1 pause\n'
    content = cmd.replace("\n", "\r\n").encode("utf8")
    if launcher.is_symlink():
        raise ValueError("Refusing a linked launcher")
    if not launcher.exists() or launcher.read_bytes() != content:
        launcher.write_bytes(content)
    print(launcher)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--install", action="store_true")
    p.add_argument("--offline", action="store_true")
    args = p.parse_args()
    install() if args.install else play(args.offline)
