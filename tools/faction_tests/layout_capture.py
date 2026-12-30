"""Synchronize a ready g180 page with one persistent, candidate-only screenshot helper."""
from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
from pathlib import Path
from queue import Empty, Queue
import re
import secrets
import subprocess
from threading import Thread
import time

HERE = Path(__file__).resolve().parent


@contextmanager
def capture_session(frames, timings, errors, source=None):
    # Input is limited to the ordered page keys declared by the local g180 probe.
    contents = (source or HERE / "g180.nut").read_text(encoding="utf8")
    pages = re.findall(r'\["([a-zA-Z0-9_-]+)",', contents.split("local pages=[", 1)[1].split("];", 1)[0])
    if not pages or len(set(pages)) != len(pages):
        raise ValueError("Invalid ordered list of g180 screens")
    url_prefix = "/" + secrets.token_urlsafe(24) + "/"
    replies = Queue()

    class Screen(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def reply(self, code, text):
            body = text.encode("utf8")
            self.send_response(code)
            self.send_header("Access-Control-Allow-Origin", "*")
            self.send_header("Content-Type", "text/plain")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            if not self.path.startswith(url_prefix):
                return self.reply(404, "unknown")
            page = self.path[len(url_prefix):]
            if len(frames) >= len(pages) or page != pages[len(frames)]:
                return self.reply(409, "unexpected frame")
            name = "g180_" + page
            t0 = time.perf_counter()
            try:
                helper.stdin.write(name + "\n")
                helper.stdin.flush()
                line = replies.get(timeout=6)
                if not re.fullmatch("OK " + name + r" [1-9]\d*", line):
                    raise RuntimeError(line or "Frame helper exited")
                item = HERE.parents[1] / "dist" / "faction_refs" / (name + ".png")
                if item.stat().st_size != int(line.split()[-1]):
                    raise ValueError("Incomplete frame")
                frames.append(page)
                timings[page] = round((time.perf_counter() - t0) * 1000)
            except (OSError, Empty, ValueError, RuntimeError) as e:
                errors.append(f"{page}: {e or type(e).__name__}")
                return self.reply(500, "capture failed")
            self.reply(200, page)

    class Listener(HTTPServer):
        def get_request(self):
            client, address = super().get_request()
            client.settimeout(8)
            return client, address

    with Listener(("127.0.0.1", 0), Screen) as http:
        cmd = ["pwsh", "-NoProfile", "-NonInteractive", "-File", str(HERE / "capture_client.ps1"), "-Stream"]
        with subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              text=True, encoding="utf8", errors="replace", creationflags=subprocess.CREATE_NO_WINDOW) as helper:
            def pump():
                for line in helper.stdout:
                    replies.put(line.rstrip())
                replies.put("")

            reader = Thread(target=pump, daemon=True)
            listener = Thread(target=http.serve_forever, args=(.05,), daemon=True)
            reader.start()
            listener.start()
            try:
                yield "http://127.0.0.1:" + str(http.server_port) + url_prefix
            finally:
                http.shutdown()
                listener.join()
                helper.stdin.close()
                try:
                    helper.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    helper.kill()
                    helper.wait()
                reader.join(timeout=1)
    if frames != pages:
        errors.append(f"Expected {len(pages)} ordered screens, got {len(frames)}")


def run_layout(suite, ui, timeout):
    frames, timings, errors = [], {}, []
    previous = suite.build_fast_ui_js
    source = suite.TESTS_DIR / suite.GROUPS["g180"]["file"]
    with capture_session(frames, timings, errors, source) as endpoint:
        script = ui + "\nwindow.cavFrameUrl=" + json.dumps(endpoint) + ";\n" + (HERE / "layout_check.js").read_text(encoding="utf8")
        try:
            suite.build_fast_ui_js = lambda: script
            verdict = suite.run_live_once("g180", timeout, min(115, timeout))
        finally:
            suite.build_fast_ui_js = previous
    expected = [r["page"] for r in verdict.get("pairs", []) if r["scenario"] == "screen_capture"]
    verdict.update(captures=frames, capture_errors=errors, capture_ms=timings)
    if errors or not frames or frames != expected:
        print("Layout capture errors:", errors[:4], len(frames), "frames,", len(expected), "receipts")
        verdict["rc"] = verdict["rc"] or 1
    return verdict
