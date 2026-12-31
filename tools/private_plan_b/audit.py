"""Read-only release boundary and private engine preflight."""
import hashlib
import json
from pathlib import Path
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[2]
GAME = ROOT.parent
HERE = Path(__file__).resolve().parent
AI = GAME / "plan_b_ai"
RULES = "zz_local_rules.zip"
PROFILE = json.loads((ROOT / "client_release.json").read_bytes())


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def installed():
    snapshot = GAME / json.loads((ROOT / "manifest.json").read_bytes())["snapshot"]
    expected = json.loads((snapshot / "active.json").read_bytes())
    source = json.loads((snapshot / "active_source.json").read_bytes())
    paths = {f.name: f for f in (GAME / "data").glob("*.zip")}
    if expected != source["packages"] or expected.keys() != paths.keys():
        raise ValueError("Installation changed or an extra mod was detected")
    for name, path in paths.items():
        if digest(path) != expected[name]:
            raise ValueError("Install verification failed: " + name)
        with ZipFile(path) as z:
            if any(private(member) for member in z.namelist()):
                raise ValueError("Private code in public package: " + name)
    if any(private(path) for path in PROFILE["files"]):
        raise ValueError("Release manifest contains private files")
    for name in ("plan_b_server.exe", "gen88_afterstate.onnx", "gen88_afterstate_head.bin",
                 "enemy_bc_v6.1.bin", "onnxruntime.dll"):
        if not (AI / name).is_file():
            raise FileNotFoundError(AI / name)
    return paths, source


def private(name):
    return any(tag in name.lower() for tag in ("planb_", "plan_b", "bgp_rollout/", "rollout_bridge", "private_plan"))


if __name__ == "__main__":
    paths, source = installed()
    print(source["origin"], len(paths), "clean public packages")
    print("Server", digest(AI / "plan_b_server.exe"))
