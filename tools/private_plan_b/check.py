"""Verify the installed private mirror, public install and release boundaries."""
import argparse
import sys
from zipfile import ZipFile
from audit import GAME, ROOT, RULES, PROFILE, digest, installed
from client import assemble
from mirror import LIVE, TEST, ADDON
from backend import server
sys.path.insert(0, str(ROOT / "tools/cavalry_tests"))
import check_install
import build


def verify(folder, menu):
    active, source = installed()
    data = folder / "data"
    assert {p.name for p in data.glob("*.zip")} == set(active) | {ADDON}
    changed, addon = assemble(active[RULES])
    for name in active:
        if name != RULES and digest(data / name) != source["packages"][name]:
            raise ValueError(f"Mirror mismatch: {name}")
    with ZipFile(active[RULES]) as public, ZipFile(data / RULES) as private, ZipFile(data / ADDON) as extension:
        assert private.testzip() is None and extension.testzip() is None
        assert set(private.namelist()) == set(public.namelist())
        assert set(extension.namelist()) == set(addon)
        assert not set(addon).intersection(public.namelist())
        for name in public.namelist():
            expected = changed[name].encode("utf8") if name in changed else public.read(name)
            assert private.read(name) == expected, name
        for name, contents in addon.items():
            assert extension.read(name) == contents.encode("utf8"), name
    print("Public", len(active), "private", len(active)+1, "patched", len(changed), "addon", len(addon))
    archive = GAME / "modpack" / PROFILE["archive_name"]
    if archive.is_file():
        build.check_client_release(archive)
        print("Existing share verified", digest(archive))
    if menu:
        with server(require_new=True) as health:
            print("Engine", health["ep"], "budget", health["hard_cap_ms"])
            runner = check_install.runner
            original = runner.ROOT
            try:
                runner.ROOT = folder
                runner.use_game(folder, ROOT / "tools/cavalry_tests")
                check_install.launch_menu()
            finally:
                runner.ROOT = original
                runner.use_game(original, ROOT / "tools/cavalry_tests")
        assert installed()[1] == source


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--test", action="store_true")
    parser.add_argument("--menu", action="store_true")
    args = parser.parse_args()
    verify(TEST if args.test else LIVE, args.menu)
