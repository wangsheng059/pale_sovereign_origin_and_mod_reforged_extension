"""Read individual RGB frames from the existing OBS 27.2 Game Capture source for J trials.

The caller passes the isolated game window, never a monitor. No OBS profile, audio
device, streaming server, recording, frontend or production game is opened.
"""
import ctypes as C
from ctypes import wintypes as W
import os
import sys
from pathlib import Path
import threading
import time
import re
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
DEST = ROOT / "dist/faction_refs"
OBS = Path(os.environ.get("BB_J_OBS", "D:/obs-studio")).resolve()
BIN = OBS / "bin/64bit"
U, P, S, B, I = C.c_uint32, C.c_void_p, C.c_char_p, C.c_bool, C.c_int


class VideoInfo(C.Structure):
    _fields_ = [("graphics_module", S)] + [(name, U) for name in (
        "fps_num", "fps_den", "width", "height", "out_width", "out_height", "format", "adapter"
    )] + [("gpu", B), ("color", I), ("range", I), ("scale", I)]


class VideoFrame(C.Structure):
    _fields_ = [("data", P * 8), ("linesize", U * 8), ("timestamp", C.c_uint64)]


FrameCallback = C.CFUNCTYPE(None, P, C.POINTER(VideoFrame))


def target(handle):
    w = W.HWND(handle)
    api = C.windll.user32
    pid = W.DWORD()
    api.GetWindowThreadProcessId(w, C.byref(pid))
    kernel = C.windll.kernel32
    kernel.OpenProcess.restype = W.HANDLE
    process = kernel.OpenProcess(0x1000, False, pid)
    if not process:
        raise ValueError("No candidate instance")
    try:
        name = C.create_unicode_buffer(4096)
        count = W.DWORD(4096)
        if not kernel.QueryFullProcessImageNameW(W.HANDLE(process), 0, name, C.byref(count)):
            raise ValueError("No candidate path")
        exe = Path(name.value).resolve()
        if exe.name.lower() != "bb-launcher-gog.exe" or not exe.is_relative_to((ROOT / "dist/candidate_game").resolve()):
            raise ValueError("Expected only the isolated candidate launcher")
    finally:
        kernel.CloseHandle(W.HANDLE(process))
    title, cls = C.create_unicode_buffer(512), C.create_unicode_buffer(128)
    api.GetWindowTextW(w, title, 512)
    api.GetClassNameW(w, cls, 128)
    if not title.value.lower().startswith("battle brothers") or cls.value != "SFML_Window":
        raise ValueError("Not the isolated Battle Brothers window")
    return ":".join(x.replace("#", "#22").replace(":", "#3A") for x in
                    (title.value, cls.value, exe.name)).encode("utf8")


def start():
    if C.sizeof(P) != 8:
        raise ValueError("OBS 27.2 requires 64-bit capture helper")
    os.chdir(BIN)
    dll_path = os.add_dll_directory(str(BIN))
    obs = C.CDLL(str(BIN / "obs.dll"))
    obs.dllpath = dll_path
    for f, r, *args in [
        ("get_version_string", S), ("startup", B, S, S, P), ("shutdown", None),
        ("reset_video", I, P), ("open_module", I, P, S, S), ("init_module", B, P),
        ("data_create", P), ("data_set_string", None, P, S, S), ("data_set_int", None, P, S, C.c_int64),
        ("data_set_bool", None, P, S, B), ("data_release", None, P),
        ("source_create", P, S, S, P, P), ("source_release", None, P),
        ("source_get_width", U, P), ("source_get_height", U, P),
        ("set_output_source", None, U, P), ("add_raw_video_callback", None, P, FrameCallback, P),
        ("remove_raw_video_callback", None, FrameCallback, P),
    ]:
        func = getattr(obs, "obs_" + f)
        func.argtypes, func.restype = args, r
    if not obs.obs_get_version_string().startswith(b"27.2."):
        raise ValueError("Requires the tested OBS 27.2 runtime")
    cache = ROOT / "dist/field_study/obs_local"
    cache.mkdir(exist_ok=True, parents=True)
    if not obs.obs_startup(b"en-US", cache.as_posix().encode(), None):
        raise RuntimeError("OBS startup")
    # Use RGBA. OBS 27 can skip writing the staged BGRA output texture at 1:1.
    video = VideoInfo(b"libobs-d3d11", 15, 1, 1920, 1080, 1920, 1080, 6, 0, False, 3, 2, 1)
    result = obs.obs_reset_video(C.byref(video))
    if result:
        raise RuntimeError(f"OBS video init {result}")
    module = P()
    result = obs.obs_open_module(C.byref(module), (OBS / "obs-plugins/64bit/win-capture.dll").as_posix().encode(),
                                 (OBS / "data/obs-plugins/win-capture").as_posix().encode())
    if result or not obs.obs_init_module(module):
        raise RuntimeError(f"Game Capture plugin init {result}")
    return obs


def run(handle):
    window = target(handle)
    obs = start()
    data = obs.obs_data_create()
    obs.obs_data_set_string(data, b"capture_mode", b"window")
    obs.obs_data_set_string(data, b"window", window)
    obs.obs_data_set_int(data, b"priority", 1)
    obs.obs_data_set_bool(data, b"capture_cursor", False)
    obs.obs_data_set_bool(data, b"capture_overlays", False)
    obs.obs_data_set_bool(data, b"limit_framerate", True)
    obs.obs_data_set_bool(data, b"sli_compatibility", True)
    source = obs.obs_source_create(b"game_capture", b"J trial", data, None)
    obs.obs_data_release(data)
    if not source:
        raise RuntimeError("No Game Capture source")
    obs.obs_set_output_source(0, source)
    request, ready = threading.Event(), threading.Event()
    frame = []
    counters = [0, 0, 0]

    @FrameCallback
    def receive(_, video):
        counters[0] += 1
        if request.is_set():
            v = video.contents
            stride = v.linesize[0]
            counters[1] = stride
            counters[2] += 1
            if 7680 <= stride < 16384 and v.data[0]:
                frame[:] = [C.string_at(v.data[0], stride * 1080), stride, v.timestamp]
                request.clear()
                ready.set()

    obs.obs_add_raw_video_callback(None, receive, None)
    try:
        print("OBS Game Capture ready", flush=True)
        for line in sys.stdin:
            name = line.strip()
            if name == "close":
                break
            if not re.fullmatch(r"g17[456][a-zA-Z0-9]*_[a-zA-Z0-9_]+", name):
                raise ValueError("Unexpected trial frame name")
            if target(handle) != window:
                raise ValueError("Candidate identity changed")
            deadline = time.monotonic() + 2.5
            stats = None
            while time.monotonic() < deadline:
                size = obs.obs_source_get_width(source), obs.obs_source_get_height(source)
                if size != (1920, 1080):
                    time.sleep(.08)
                    continue
                ready.clear()
                request.set()
                if not ready.wait(.4):
                    continue
                pixels, pitch, stamp = frame
                # Lossless channel reordering only. No filtering, resizing or graphics edits.
                rgb = Image.frombytes("RGB", size, pixels, "raw", "RGBX", pitch, 1)
                lo, hi = rgb.getextrema()[1]
                stats = (rgb.getextrema(), stamp)
                if hi - lo < 50:
                    continue
                file = DEST / (name + ".png")
                tmp = file.with_suffix(".part")
                rgb.save(tmp, format="PNG", compress_level=2)
                tmp.replace(file)
                print("Captured", name, size, stamp, flush=True)
                break
            else:
                print("No frame", name, size, counters, stats, flush=True)
    finally:
        obs.obs_remove_raw_video_callback(receive, None)
        obs.obs_set_output_source(0, None)
        obs.obs_source_release(source)
        obs.obs_shutdown()


if __name__ == "__main__":
    if len(sys.argv) == 2 and sys.argv[1] == "--check":
        api = start()
        time.sleep(.4)
        api.obs_shutdown()
        print("OBS plugin available")
    else:
        run(int(sys.argv[1]))
