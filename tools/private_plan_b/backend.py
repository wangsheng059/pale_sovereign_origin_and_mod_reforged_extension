"""Own exactly one loopback server. Never shut down a pre-existing service."""
import contextlib
import http.client
import json
import os
import subprocess
import time
from pathlib import Path
from audit import AI

PORT = 18765
CANDIDATE_PORT = 18766
PROTOCOL = "gen88.round6.v1"


def request(path, method="GET", *, port=PORT):
    conn = http.client.HTTPConnection("127.0.0.1", port, timeout=3.5)
    try:
        conn.request(method, path)
        reply = conn.getresponse()
        if reply.status != 200:
            raise ValueError(f"{path}: {reply.status}")
        payload = json.loads(reply.read())
        if not isinstance(payload, dict):
            raise ValueError("Unexpected server reply")
        return payload
    finally:
        conn.close()


def valid(info):
    return (isinstance(info.get("pid"), int) and isinstance(info.get("caps"), list)
            and info.get("ep") and all(info.get(k) for k in ("ok", "rust_ready", "ranker_ready", "enemy_bc_loaded"))
            and info.get("protocol_version") == PROTOCOL and not info.get("wide_budget")
            and {"flight1", "faction1"} <= set(info.get("caps", [])))


@contextlib.contextmanager
def server(require_new=False, *, candidate=None, audit=None):
    if candidate is not None and not require_new:
        raise ValueError("A candidate must own a fresh test server")
    port = CANDIDATE_PORT if candidate is not None else PORT
    executable = Path(candidate).resolve(strict=True) if candidate is not None else AI / "plan_b_server.exe"
    try:
        info = request("/health", port=port)
    except ConnectionRefusedError:
        info = None
    if info is not None:
        if require_new:
            raise RuntimeError("Test requires an unused private port")
        if not valid(info):
            raise RuntimeError("Another server has an incompatible version or budget")
        yield info
        return
    runtime = Path(os.environ["APPDATA"]) / "Python/Python312/site-packages/onnxruntime/capi/onnxruntime.dll"
    env = dict(os.environ, RAYON_NUM_THREADS="32", ORT_TRT_CACHE_DIR=str(AI / ".trt_cache"))
    env.pop("BB_AUDIT_4TABLE_LOG", None)
    if runtime.is_file():
        env["ORT_DYLIB_PATH"] = str(runtime)
    else:
        env.pop("ORT_DYLIB_PATH", None)
    args = [executable, "--host", "127.0.0.1", "--port", str(port), "--standard-budget"]
    if candidate is not None:
        args.extend(["--model", AI / "gen88_afterstate.onnx", "--head", AI / "gen88_afterstate_head.bin",
                     "--enemy-bc", AI / "enemy_bc_v6.1.bin"])
    if audit is not None:
        if candidate is None:
            raise ValueError("Only isolated servers can capture test traffic")
        for flag, suffix in [("--dump-live-diff", ".boards.jsonl"), ("--audit-4table", ".audit.jsonl")]:
            dest = audit.with_suffix(suffix)
            if dest.exists():
                raise FileExistsError(dest)
            args.extend([flag, dest])
    logs = AI / "private_logs"
    logs.mkdir(exist_ok=True)
    log_name = "candidate.log" if candidate is not None else "server.log"
    with (logs / log_name).open("ab") as log:
        proc = subprocess.Popen(args, cwd=AI, stdin=subprocess.DEVNULL, stdout=log,
                                stderr=log, env=env, creationflags=subprocess.CREATE_NO_WINDOW)
        try:
            for _ in range(240):
                if proc.poll() is not None:
                    raise RuntimeError(f"Server exited: {proc.returncode}. See {log.name}")
                try:
                    info = request("/health", port=port)
                except OSError:
                    time.sleep(.25)
                    continue
                if info.get("pid") != proc.pid or not valid(info):
                    raise RuntimeError("Wrong server or incompatible model")
                yield info
                return
            raise TimeoutError("Plan B startup timed out")
        finally:
            if proc.poll() is None:
                try:
                    if request("/health", port=port).get("pid") == proc.pid:
                        request("/shutdown", "POST", port=port)
                except (OSError, ValueError, http.client.HTTPException):
                    pass
                try:
                    proc.wait(timeout=6)
                except subprocess.TimeoutExpired:
                    proc.terminate()
                    proc.wait(timeout=10)


if __name__ == "__main__":
    with server() as status:
        print(status)
