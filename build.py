"""Build deployment archives from the frozen, individually maintained sources."""
import argparse
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from contextlib import ExitStack, contextmanager, nullcontext
import errno
import hashlib
import io
import re
import json
import os
from pathlib import Path, PurePosixPath
import struct
from tempfile import TemporaryDirectory
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED, ZIP_STORED

ROOT = Path(__file__).resolve().parent
MANIFEST = ROOT / "manifest.json"
COMPRESS_POLICY = "media-stored-v1"
PRECOMPRESSED_SUFFIXES = (".png", ".jpg", ".jpeg", ".ogg", ".mp3", ".flac", ".webp")
SOURCE_SHA_CACHE = ROOT / "dist" / ".source_sha_cache.json"


class CandidateBusy(ValueError):
    """Another local build is using the exported candidate."""


@contextmanager
def candidate_guard(directory=None):
    """Serialize access to dist/committed, the build outputs and the test mirror."""
    directory = ROOT / "dist" if directory is None else Path(directory)
    directory.mkdir(parents=True, exist_ok=True)
    # Keep the file in place. Kernel locks are released on close or process exit,
    # even if the process dies. Deleting a lock file would allow an inode race.
    with (directory / ".candidate.lock").open("a+b") as handle:
        try:
            if os.name == "nt":
                import msvcrt
                handle.seek(0)
                msvcrt.locking(handle.fileno(), msvcrt.LK_NBLCK, 1)
            else:
                import fcntl
                fcntl.flock(handle.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError as exc:
            if exc.errno not in (errno.EACCES, errno.EAGAIN, errno.EDEADLK):
                raise
            raise CandidateBusy(f"Candidate directory is busy: {directory}. "
                                "Wait for the other build or deployment to finish, then retry.") from exc
        yield


def sha(data):
    return hashlib.sha256(data).hexdigest()


def file_sha(path):
    with path.open("rb") as file:
        return hashlib.file_digest(file, "sha256").hexdigest()


def save_json(path, data):
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def member_key(name):
    name = name.replace("\\", "/").casefold()
    return name.removesuffix(".cnut") + ".nut" if name.endswith(".cnut") else name


def raw_name(info):
    utf8 = info.flag_bits & 0x800
    return info.orig_filename.encode("utf-8" if utf8 else "cp437"), utf8


def name_extra(info):
    """Keep the Unicode spelling override for legacy filenames."""
    extra = info.extra
    while len(extra) >= 4:
        tag, length = struct.unpack_from("<HH", extra)
        if tag == 0x7075:
            return extra[:4 + length]
        extra = extra[4 + length:]
    return b""


class ArchiveMember(ZipInfo):
    """Carry the legacy member-name bytes and encoding bit through zipfile."""

    def __init__(self, name, encoding, extra):
        self.encoding = encoding
        super().__init__(name)
        self.extra = extra

    def _encodeFilenameFlags(self):
        raw, utf8 = self.encoding
        return raw, (self.flag_bits & ~0x800) | utf8


def validate_path(name):
    path = PurePosixPath(name.replace("\\", "/"))
    if path.is_absolute() or ".." in path.parts or ":" in name:
        raise ValueError(f"Unsafe archive member: {name!r}")


def member_compress_type(name):
    return ZIP_STORED if name.casefold().endswith(PRECOMPRESSED_SUFFIXES) else ZIP_DEFLATED


def _load_source_sha_cache():
    if not SOURCE_SHA_CACHE.is_file():
        return {}
    try:
        data = json.loads(SOURCE_SHA_CACHE.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else {}
    except Exception:
        return {}


def _save_source_sha_cache(cache):
    SOURCE_SHA_CACHE.parent.mkdir(parents=True, exist_ok=True)
    tmp = SOURCE_SHA_CACHE.with_suffix(".tmp")
    save_json(tmp, cache)
    tmp.replace(SOURCE_SHA_CACHE)


def inventory(manifest, archive, stack, use_cache=True):
    cache = _load_source_sha_cache() if use_cache else {}
    cache_dirty = False
    to_hash = []
    stats = {}
    for source in manifest["sources"]:
        name = source["name"]
        path = archive / source.get("archive", name)
        st = path.stat()
        stats[name] = (st.st_size, st.st_mtime_ns)
        cached = cache.get(name) if use_cache else None
        if (cached and cached.get("size") == st.st_size
                and cached.get("mtime_ns") == st.st_mtime_ns
                and cached.get("sha256") == source["sha256"]):
            continue
        to_hash.append((name, path, source["sha256"]))

    if to_hash:
        workers = min(4, len(to_hash))
        if workers > 1:
            with ThreadPoolExecutor(max_workers=workers) as pool:
                digests = list(pool.map(lambda item: file_sha(item[1]), to_hash))
        else:
            digests = [file_sha(item[1]) for item in to_hash]
        for (name, _, expected), actual in zip(to_hash, digests):
            if actual != expected:
                raise ValueError(f"Changed source archive: {name}")
            size, mtime_ns = stats[name]
            cache[name] = {"size": size, "mtime_ns": mtime_ns, "sha256": actual}
            cache_dirty = True
        if cache_dirty:
            _save_source_sha_cache(cache)

    sources = {}
    for source in manifest["sources"]:
        name = source["name"]
        path = archive / source.get("archive", name)
        z = stack.enter_context(ZipFile(path))
        seen = set()
        for entry in z.infolist():
            validate_path(entry.filename)
            key = member_key(entry.filename)
            if key in seen:
                raise ValueError(f"Duplicate member {name}:{entry.filename}")
            seen.add(key)
        sources[name] = (source, z)
    return sources


def exclusion_plan(manifest, sources):
    paths = defaultdict(list)
    for name, (_, z) in sources.items():
        for entry in z.infolist():
            if not entry.is_dir():
                paths[member_key(entry.filename)].append((name, entry))
    actual = {path for path, entries in paths.items() if len(entries) > 1}
    if actual != manifest["conflicts"].keys():
        raise ValueError(f"Unaccounted overlapping paths: {actual ^ manifest['conflicts'].keys()}")

    exclusions = set()
    conflict_report = {}
    for path, policy in manifest["conflicts"].items():
        entries = paths[path]
        observed = [name for name, _ in entries]
        if sorted(observed) != sorted(policy["providers"]):
            raise ValueError(f"Changed providers for {path}: {observed}")
        details = {}
        for name, entry in entries:
            details[name] = sha(sources[name][1].read(entry))
            if name in policy["omit"]:
                exclusions.add((name, entry.filename))
        if policy.get("same_bytes") and len(set(details.values())) != 1:
            raise ValueError(f"Identical-copy assumption failed for {path}")
        if policy.get("winner"):
            remaining = [name for name, _ in entries if name not in policy["omit"]]
            winner = max(remaining, key=lambda name: (sources[name][0]["output"] or name).casefold())
            original = max(observed, key=str.casefold)
            if winner != policy["winner"] or details[original] != details[winner]:
                raise ValueError(f"Override order changed for {path}: {original} → {winner}")
        conflict_report[path] = {**policy, "source_member_sha256": details}
    for rule in manifest.get("omissions", []):
        src = rule["source"]
        if src not in sources:
            raise ValueError(f"Unknown omission source: {src}")
        znames = {e.filename for e in sources[src][1].infolist() if not e.is_dir()}
        for member in rule["members"]:
            if member not in znames:
                raise ValueError(f"Omitted member not found in {src}: {member}")
            exclusions.add((src, member))
    return exclusions, conflict_report


def check_managed_sources(manifest, sources, tree=ROOT):
    """Require one editable owner for every script of fully migrated sources."""
    for source_name, (source, archive) in sources.items():
        extensions = tuple(source.get("managed_extensions", ()))
        if not extensions:
            continue
        expected = {e.filename for e in archive.infolist()
                    if not e.is_dir() and e.filename.lower().endswith(extensions)}
        retired = {entry for rule in manifest.get("omissions", ()) if rule["source"] == source_name
                   for entry in rule["members"] if entry.lower().endswith(extensions)}
        expected -= retired
        seen = set()
        for module in manifest["modules"]:
            if module["source"] != source_name:
                continue
            for member in module["members"]:
                if not member.lower().endswith(extensions):
                    continue
                validate_path(member)
                if member in seen or member not in expected:
                    raise ValueError(f"Invalid or duplicate owner: {source_name}:{member}")
                if not (tree / module["directory"] / member).is_file():
                    raise ValueError(f"Missing managed file: {module['directory']}/{member}")
                seen.add(member)
        if seen != expected:
            raise ValueError(f"Unmanaged scripts in {source_name}: {sorted(expected - seen)}")
        stale = set(source.get("migrated_patches", ())).intersection(manifest["patches"])
        if stale:
            raise ValueError(f"Migrated patches still active: {sorted(stale)}")


def module_collisions(manifest, sources, tree=ROOT):
    """Reject module files whose virtual path another ZIP or module also provides."""
    check_managed_sources(manifest, sources, tree)
    replaced = {(m["source"], member_key(name)) for m in manifest["modules"] for name in m["members"]}
    replaced.update((rule["source"], member_key(n)) for rule in manifest.get("omissions", ()) for n in rule["members"])
    providers = defaultdict(list)
    for name, (_, z) in sources.items():
        for entry in z.infolist():
            key = member_key(entry.filename)
            if not entry.is_dir() and (name, key) not in replaced:
                providers[key].append(name)
    owners = {}
    for module in manifest["modules"]:
        base = tree / module["directory"]
        for file in sorted(base.rglob("*")):
            if not file.is_file():
                continue
            name = file.relative_to(base).as_posix()
            validate_path(name)
            key = member_key(name)
            if key in owners:
                raise ValueError(f"Module path {name} in both {owners[key]} and {module['directory']}")
            owners[key] = module["directory"]
            if providers[key]:
                raise ValueError(f"Module path {name} from {module['directory']} "
                                 f"is also provided by {sorted(providers[key])}")
    return len(owners)


def validate_virtual_layout(source, name):
    validate_path(name)
    if source["output"] and name.casefold().startswith(("mod_reforged_core", "mod_reforged_assets")):
        raise ValueError(f"Unexpected reserved Reforged prefix: {name}")


def client_policy(manifest, tree):
    if "local_release" not in manifest:
        return {}
    policy = json.loads((tree / manifest["local_release"]).read_text(encoding="utf-8"))
    for file in policy["excluded_module_files"]:
        validate_path(file)
        if not (tree / file).is_file():
            raise ValueError(f"Missing development-only module: {file}")
    return policy


CLIENT_README_NAME = "必读说明.txt"
CLIENT_FEEDBACK_NAME = "亡灵主宰mod反馈地址.txt"


def _locked_client_dependencies(manifest):
    return {
        f"data/{source['name']}": source["sha256"]
        for source in manifest.get("sources", [])
        if not source.get("output") and not source.get("legacy_only")
    }


def check_client_member(name, data, origin="candidate"):
    """Check actual ZIP payloads, including archives inside future release bundles."""
    key = name.replace("\\", "/").casefold()
    if re.search(r"(^|/)(plan_?b[_./]|frontline_planb_|bgp_rollout/|rollout_bridge\.js|onnxruntime|train[_/]|debug[_/])", key) or \
            key.endswith((".onnx", ".safetensors", ".pt", ".pth", ".bin", ".bat", ".cmd", ".lnk")):
        raise ValueError(f"Backend or development component: {origin}/{name}")
    if key.endswith((".nut", ".js")) and any(x in data for x in (
            b"plan_b_decide", b"shouldQueryPlanB", b"bgpShowPlanBHud", b"bgpHudJson", b"rollout_bridge.js")):
        raise ValueError(f"Remote combat reference: {origin}/{name}")
    if data.startswith(b"PK\x03\x04") or key.endswith(".zip"):
        with ZipFile(io.BytesIO(data)) as nested:
            for entry in nested.infolist():
                if not entry.is_dir():
                    check_client_member(entry.filename, nested.read(entry), f"{origin}/{name}")


def check_client_release(path, tree=ROOT, expected_local_shas=None):
    manifest = json.loads((tree / MANIFEST.name).read_text(encoding="utf-8"))
    policy = client_policy(manifest, tree)
    if not policy:
        raise ValueError(f"Missing local_release policy in {tree / MANIFEST.name}")
    locked_shas = _locked_client_dependencies(manifest)
    expected_local = {}
    if expected_local_shas:
        for name, digest in expected_local_shas.items():
            arcname = name if name.startswith("data/") else f"data/{name}"
            expected_local[arcname] = digest
    with ZipFile(path) as archive:
        names = [entry.filename for entry in archive.infolist() if not entry.is_dir()]
        if sorted(names) != sorted(policy["files"]):
            diff = set(names) ^ set(policy["files"])
            detail = diff if diff else "duplicate entries"
            raise ValueError(f"Release inventory mismatch: {detail}")
        actual_local = {}
        for name in names:
            data = archive.read(name)
            if name in locked_shas:
                # Locked third-party prerequisites (e.g. upstream MSU debug system) are
                # cryptographically pinned to manifest.json instead of heuristic path matching.
                if sha(data) != locked_shas[name]:
                    raise ValueError(f"Locked dependency checksum mismatch: {path}/{name}")
                continue
            check_client_member(name, data, str(path))
            if name in expected_local:
                actual_local[name] = sha(data)
        if expected_local:
            missing = sorted(set(expected_local) - set(actual_local))
            if missing:
                raise ValueError(f"Missing expected local archives in {path}: {missing}")
            mismatched = sorted(
                name for name, digest in expected_local.items()
                if actual_local[name] != digest
            )
            if mismatched:
                raise ValueError(f"Local archive SHA-256 mismatch in {path}: {mismatched}")


def _resolve_first_existing(candidates, label):
    for candidate in candidates:
        if candidate is not None and candidate.is_file():
            return candidate
    searched = ", ".join(str(p) for p in candidates if p is not None)
    raise ValueError(f"Missing {label}; searched: {searched}")


def resolve_client_release_inputs(dist_dir, out_dir, readme=None, feedback=None,
                                  verify_data_dir=None, tree=ROOT, game_root=None):
    """Resolve and verify all source files required by client_release.json."""
    tree = Path(tree)
    game_root = tree.parent if game_root is None else Path(game_root)
    dist_dir = Path(dist_dir)
    out_dir = Path(out_dir)
    manifest = json.loads((tree / MANIFEST.name).read_text(encoding="utf-8"))
    policy = client_policy(manifest, tree)
    if not policy or not policy.get("files") or not policy.get("archive_name"):
        raise ValueError(f"Incomplete local_release policy in {tree / MANIFEST.name}")

    archive_name = policy["archive_name"]
    validate_path(archive_name)
    if Path(archive_name).name != archive_name:
        raise ValueError(f"archive_name must be a plain filename: {archive_name!r}")

    snapshot_dir = game_root / manifest["snapshot"] / "packages"
    standalone_sources = {
        source["name"]: source
        for source in manifest.get("sources", [])
        if not source.get("output") and not source.get("legacy_only")
    }
    local_outputs = set(manifest.get("outputs", []))
    dist_report_path = dist_dir / "deployment.json"
    if not dist_report_path.is_file():
        raise ValueError(f"Missing modular build report: {dist_report_path}")
    try:
        dist_report = json.loads(dist_report_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise ValueError(f"Invalid modular build report: {dist_report_path}") from exc
    if not isinstance(dist_report, dict):
        raise ValueError(f"Invalid modular build report: {dist_report_path}")
    if dist_report.get("profile") != "modular":
        raise ValueError(f"Client release requires a modular dist build, got profile={dist_report.get('profile')!r}")
    if dist_report.get("omitted_modules"):
        raise ValueError(f"Client release cannot use an isolated build omitting modules: {dist_report['omitted_modules']}")
    generated_shas = dist_report.get("generated")
    if not isinstance(generated_shas, dict):
        raise ValueError(f"Invalid modular build report (missing generated checksums): {dist_report_path}")

    resolved = []
    local_shas = {}
    locked_arcnames = set()
    readme_src = None
    for arcname in policy["files"]:
        validate_path(arcname)
        if arcname == CLIENT_README_NAME:
            if readme is not None:
                src = _resolve_first_existing([Path(readme)], "readme source")
            else:
                src = _resolve_first_existing([tree / CLIENT_README_NAME, tree / "Readme.txt"], "readme source")
            readme_src = src
        elif arcname == CLIENT_FEEDBACK_NAME:
            if feedback is not None:
                src = _resolve_first_existing([Path(feedback)], "feedback source")
            else:
                src = _resolve_first_existing([
                    out_dir / CLIENT_FEEDBACK_NAME,
                    game_root / "modpack" / CLIENT_FEEDBACK_NAME,
                    game_root / CLIENT_FEEDBACK_NAME,
                    tree / CLIENT_FEEDBACK_NAME,
                ], "feedback source")
        elif arcname.startswith("data/"):
            filename = arcname.removeprefix("data/")
            if filename in standalone_sources:
                source = standalone_sources[filename]
                src = snapshot_dir / source.get("archive", filename)
                if not src.is_file():
                    raise ValueError(f"Missing locked dependency: {src}")
                if file_sha(src) != source["sha256"]:
                    raise ValueError(f"Locked dependency checksum mismatch: {src}")
                locked_arcnames.add(arcname)
            elif filename in local_outputs:
                src = dist_dir / filename
                if not src.is_file():
                    raise ValueError(f"Missing modular build output: {src}")
                actual_sha = file_sha(src)
                if generated_shas.get(filename) != actual_sha:
                    raise ValueError(f"Modular build output differs from deployment.json: {src}")
                if verify_data_dir is not None:
                    live_path = Path(verify_data_dir) / filename
                    if not live_path.is_file():
                        raise ValueError(f"Missing live data package for parity check: {live_path}")
                    if file_sha(live_path) != actual_sha:
                        raise ValueError(f"Live data package SHA-256 differs from dist: {filename}")
                local_shas[filename] = actual_sha
            else:
                raise ValueError(f"Unmapped data release entry: {arcname}")
        else:
            src = game_root / arcname
            if not src.is_file():
                raise ValueError(f"Missing release file: {src}")
        resolved.append((arcname, src))

    if readme_src is None:
        raise ValueError(f"Release policy is missing {CLIENT_README_NAME!r}")
    return {
        "archive_name": archive_name,
        "resolved": resolved,
        "local_shas": local_shas,
        "locked_arcnames": locked_arcnames,
        "readme_src": readme_src,
    }


def package_client_release(dist_dir=None, out_dir=None, readme=None, feedback=None,
                           verify_data_dir=None, dry_run=False, tree=ROOT, game_root=None):
    """Assemble and verify the pure-client release ZIP and standalone readme."""
    tree = Path(tree)
    game_root = tree.parent if game_root is None else Path(game_root)
    dist_dir = tree / "dist" / "modular" if dist_dir is None else Path(dist_dir)
    out_dir = game_root / "modpack" if out_dir is None else Path(out_dir)

    plan = resolve_client_release_inputs(
        dist_dir=dist_dir,
        out_dir=out_dir,
        readme=readme,
        feedback=feedback,
        verify_data_dir=verify_data_dir,
        tree=tree,
        game_root=game_root,
    )
    archive_name = plan["archive_name"]
    resolved = plan["resolved"]
    local_shas = plan["local_shas"]
    locked_arcnames = plan["locked_arcnames"]
    readme_src = plan["readme_src"]
    target_zip = out_dir / archive_name
    target_readme = out_dir / CLIENT_README_NAME

    # Validate all non-locked payloads before creating or touching out_dir.
    for arcname, src in resolved:
        if arcname in locked_arcnames:
            continue
        check_client_member(arcname, src.read_bytes(), str(src))

    if dry_run:
        print(f"package-client dry-run passed: {archive_name} "
              f"({len(resolved)} files, {len(local_shas)} local ZIPs verified, "
              f"readme={readme_src} -> {target_readme})")
        return {
            "command": "package-client",
            "dry_run": True,
            "archive": target_zip,
            "readme_source": readme_src,
            "readme_out": target_readme,
            "files": [arcname for arcname, _ in resolved],
            "local_sha256": local_shas,
            "archive_sha256": None,
        }

    readme_bytes = readme_src.read_bytes()
    out_dir.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(prefix="package-client-", dir=out_dir) as temp:
        staging = Path(temp)
        staged_zip = staging / archive_name
        with ZipFile(staged_zip, "w", ZIP_DEFLATED) as archive:
            for arcname, src in resolved:
                ct = ZIP_STORED if arcname.casefold().endswith(PRECOMPRESSED_SUFFIXES + (".zip",)) else ZIP_DEFLATED
                if arcname == CLIENT_README_NAME:
                    archive.writestr(arcname, readme_bytes, compress_type=ct)
                else:
                    archive.write(src, arcname=arcname, compress_type=ct)
        check_client_release(staged_zip, tree=tree, expected_local_shas=local_shas)
        staged_readme = staging / CLIENT_README_NAME
        staged_readme.write_bytes(readme_bytes)
        if file_sha(staged_readme) != sha(readme_bytes):
            raise ValueError(f"Staged readme checksum mismatch: {staged_readme}")
        archive_sha = file_sha(staged_zip)
        staged_zip.replace(target_zip)
        staged_readme.replace(target_readme)

    print(f"package-client passed: {target_zip} ({archive_sha[:12]}), "
          f"{len(resolved)} files, {len(local_shas)} local ZIPs verified, readme={target_readme}")
    return {
        "command": "package-client",
        "dry_run": False,
        "archive": target_zip,
        "readme_source": readme_src,
        "readme_out": target_readme,
        "files": [arcname for arcname, _ in resolved],
        "local_sha256": local_shas,
        "archive_sha256": archive_sha,
    }


def collect(manifest, sources, exclusions, profile, individual, disabled, tree=ROOT):
    groups = {name: {} for name in manifest["outputs"] if not individual}
    omissions = {}
    modular = manifest["modules"] if profile == "modular" else []
    patches = [json.loads((tree / name).read_text(encoding="utf-8"))
               for name in manifest["patches"]] if profile == "modular" else []
    replaced = {}
    for module in modular:
        for member in module["members"]:
            replaced[(module["source"], member)] = module
    policy = client_policy(manifest, tree) if modular else {}
    development = set(policy.get("excluded_module_files", ()))
    unused = set(replaced)
    for name, (source, z) in sources.items():
        output = source["output"]
        if source.get("modular_only") and profile != "modular":
            continue
        if not output or (individual and individual != name):
            continue
        entries = groups.setdefault(name if individual else output, {})
        for entry in z.infolist():
            if entry.is_dir():
                continue
            origin = (name, entry.filename)
            if origin in exclusions and not individual:
                continue
            data = z.read(entry)
            if origin in replaced:
                module = replaced[origin]
                unused.discard(origin)
                omissions[f"{name}:{entry.filename}"] = module["directory"]
                continue
            for patch in patches:
                if origin != (patch["source"], patch["member"]):
                    continue
                if sha(data) != patch["before"] or data.count(patch["old"].encode()) != 1:
                    raise ValueError(f"Patch no longer applies: {origin}")
                data = data.replace(patch["old"].encode(), patch["new"].encode())
                if sha(data) != patch["after"]:
                    raise ValueError(f"Unexpected patched bytes: {origin}")
            add_member(entries, entry.filename, raw_name(entry), data, name, name_extra(entry))
    for module in modular:
        if individual and module["source"] != individual:
            continue
        if module["directory"] in disabled:
            continue
        source = sources[module["source"]][0]
        output = module.get("output") or source["output"]
        entries = groups.setdefault(module["source"] if individual else output, {})
        for file in sorted((tree / module["directory"]).rglob("*")):
            if file.is_file() and file.relative_to(tree).as_posix() not in development:
                name = file.relative_to(tree / module["directory"]).as_posix()
                add_member(entries, name, (name.encode("utf-8"), 0 if name.isascii() else 0x800),
                           file.read_bytes(), module["directory"])
    if unused and not individual:
        raise ValueError(f"Replacement source members missing: {sorted(unused)}")
    if policy:
        for output, members in groups.items():
            for name, _, payload, _, _ in members.values():
                check_client_member(name, payload, output)
    return groups, omissions


def add_member(entries, name, encoding, data, origin, extra=b""):
    validate_path(name)
    key = member_key(name)
    if key in entries:
        raise ValueError(f"Duplicate output path: {name} from {origin} and {entries[key][3]}")
    entries[key] = (name, encoding, data, origin, extra)


def verify_archive(path, entries):
    with ZipFile(path) as z:
        infos = z.infolist()
        if any(e.is_dir() for e in infos):
            raise ValueError(f"Unexpected directory entry in {path.name}")
        actual = {member_key(e.filename): e for e in infos}
        if len(infos) != len(entries) or actual.keys() != entries.keys():
            raise ValueError(f"Unexpected member list in {path.name}")
        for key, (name, encoding, data, origin, extra) in entries.items():
            entry = actual[key]
            # ZipFile.read() checks CRC32 on every entry in addition to exact byte equality.
            if (entry.filename != name or raw_name(entry) != encoding
                    or name_extra(entry) != extra or z.read(entry) != data):
                raise ValueError(f"Output differs: {path.name}:{name} from {origin}")


def _pack_and_verify(staging_path, entries):
    with ZipFile(staging_path, "w", ZIP_DEFLATED) as z:
        for key in sorted(entries):
            path, encoding, data, _, extra = entries[key]
            ct = member_compress_type(path)
            z.writestr(ArchiveMember(path, encoding, extra), data, compress_type=ct)
    verify_archive(staging_path, entries)
    return file_sha(staging_path)


def _load_prev_report(target):
    path = target / "deployment.json"
    if not path.is_file():
        return None
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except Exception:
        return None


def publish(target, groups, report, full=False):
    target.mkdir(parents=True, exist_ok=True)
    prev = None if full else _load_prev_report(target)
    can_reuse_base = (
        prev is not None
        and prev.get("profile") == report["profile"]
        and prev.get("omitted_modules") == report["omitted_modules"]
        and prev.get("compress_policy") == report["compress_policy"]
    )

    reusable_candidates = []
    dirty = {}
    for name, entries in groups.items():
        prev_sha = prev.get("generated", {}).get(name) if can_reuse_base else None
        if (can_reuse_base
                and prev_sha
                and prev.get("members", {}).get(name) == report["members"][name]
                and (target / name).is_file()):
            reusable_candidates.append((name, prev_sha))
        else:
            dirty[name] = entries

    generated = {}
    reused = []
    if reusable_candidates:
        workers = min(4, len(reusable_candidates))
        with ThreadPoolExecutor(max_workers=workers) as pool:
            actual_shas = list(pool.map(lambda item: file_sha(target / item[0]), reusable_candidates))
        for (name, prev_sha), actual_sha in zip(reusable_candidates, actual_shas):
            if actual_sha == prev_sha:
                generated[name] = prev_sha
                reused.append(name)
            else:
                dirty[name] = groups[name]

    rebuilt = sorted(dirty)
    if dirty:
        with TemporaryDirectory(prefix="build-", dir=target.parent) as temp:
            staging = Path(temp)
            workers = min(4, len(dirty))
            if workers > 1:
                with ThreadPoolExecutor(max_workers=workers) as pool:
                    futs = {name: pool.submit(_pack_and_verify, staging / name, entries)
                            for name, entries in dirty.items()}
                    for name, fut in futs.items():
                        generated[name] = fut.result()
            else:
                for name, entries in dirty.items():
                    generated[name] = _pack_and_verify(staging / name, entries)
            for name in dirty:
                (staging / name).replace(target / name)

    report["generated"] = {name: generated[name] for name in groups}
    save_json(target / "deployment.json", report)
    return rebuilt, sorted(reused)


def run_build(command="build", profile="repack", group=None, individual=None,
              omit_module=(), full=False, tree=ROOT, origin=None):
    """Build from `tree`; `origin` records what that tree is, so deploy.py knows what it installs."""
    manifest = json.loads((tree / MANIFEST.name).read_text(encoding="utf-8"))
    disabled = set(omit_module)
    optional = {m["directory"] for m in manifest["modules"] if m["directory"].startswith("integration/")}
    if disabled and (profile != "modular" or disabled - optional):
        raise ValueError("--omit-module requires a modular profile and an integration module directory")
    archive = ROOT.parent / manifest["snapshot"] / "packages"
    target = ROOT / "dist" / profile
    use_cache = (command != "audit") and (not full)
    with ExitStack() as stack:
        sources = inventory(manifest, archive, stack, use_cache=use_cache)
        for name, (source, _) in sources.items():
            validate_virtual_layout(source, source["output"] or name)
        exclusions, collisions = exclusion_plan(manifest, sources)
        module_files = module_collisions(manifest, sources, tree)
        if command == "audit":
            for name, (_, z) in sources.items():
                if bad := z.testzip():
                    raise ValueError(f"Bad CRC: {name}:{bad}")
            print(f"Audit passed: {len(sources)} source ZIPs, {len(collisions)} conflict policies, "
                  f"{module_files} module files without path collisions")
            return {"command": "audit", "sources": len(sources), "module_files": module_files}
        if individual and (individual not in sources or not sources[individual][0]["output"]):
            raise ValueError("--individual requires an original bundled ZIP filename")
        groups, omissions = collect(manifest, sources, exclusions, profile, individual, disabled, tree)
        if group:
            if group not in groups:
                raise ValueError(f"Unknown group: {group}")
            groups = {group: groups[group]}
        if group or individual or disabled:
            label = group or ("individual" if individual else "all")
            if disabled:
                label += "-without-" + "-".join(Path(name).name for name in sorted(disabled))
            target = target / "isolated" / label
        if command == "verify":
            workers = min(4, len(groups))
            if workers > 1:
                with ThreadPoolExecutor(max_workers=workers) as pool:
                    futs = [pool.submit(verify_archive, target / name, entries)
                            for name, entries in groups.items()]
                    for fut in futs:
                        fut.result()
            else:
                for name, entries in groups.items():
                    verify_archive(target / name, entries)
            print(f"verify passed: {len(groups)} outputs, {sum(map(len, groups.values()))} members")
            return {"command": "verify", "outputs": len(groups)}
        report = {
            "profile": profile,
            "origin": origin or {"working_tree": True},
            "compress_policy": COMPRESS_POLICY,
            "omitted_modules": sorted(disabled),
            "standalone": {s["name"]: s["sha256"] for s in manifest["sources"] if not s["output"]},
            "conflicts": collisions,
            "replaced": omissions,
            "members": {name: {v[0]: {"sha256": sha(v[2]), "source": v[3],
                                     "name_bytes": v[1][0].hex(), "utf8": bool(v[1][1])}
                               for v in entries.values()} for name, entries in groups.items()},
        }
        rebuilt, reused = publish(target, groups, report, full=full)
        detail = f" [rebuilt: {', '.join(rebuilt)}]" if rebuilt and reused else ""
        print(f"build passed: {len(groups)} outputs (rebuilt {len(rebuilt)}, reused {len(reused)}), "
              f"{sum(map(len, groups.values()))} members{detail}")
        return {"command": "build", "rebuilt": rebuilt, "reused": reused, "target": target}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=("audit", "build", "verify", "package-client"))
    parser.add_argument("--profile", choices=("repack", "modular"), default=None)
    selection = parser.add_mutually_exclusive_group()
    selection.add_argument("--group", help="Output ZIP filename")
    selection.add_argument("--individual", help="Original bundled ZIP filename")
    parser.add_argument("--omit-module", action="append", default=[],
                        help="Omit a local module when building an isolated modular configuration")
    parser.add_argument("--full", action="store_true",
                        help="Force uncached source hashing and full rebuild of every output ZIP")
    parser.add_argument("--dist", help="Modular dist directory for package-client (default: mod_src/dist/modular)")
    parser.add_argument("--out-dir", help="Output directory for package-client (default: ../modpack)")
    parser.add_argument("--readme", help="Override source readme path for package-client")
    parser.add_argument("--feedback", help="Override feedback text file path for package-client")
    parser.add_argument("--verify-data-dir",
                        help="Optional live data directory to verify 4 zz_local_*.zip SHA-256 parity")
    parser.add_argument("--dry-run", action="store_true",
                        help="Validate package-client inputs and payloads without writing outputs")
    args = parser.parse_args()
    package_flags = any((args.dist, args.out_dir, args.readme, args.feedback, args.verify_data_dir, args.dry_run))
    if args.command == "package-client":
        if args.group or args.individual or args.omit_module or args.full or args.profile == "repack":
            parser.error("package-client does not accept build/repack selection flags")
        dist_path = ROOT / "dist" / "modular" if args.dist is None else Path(args.dist).resolve()
        out_path = ROOT.parent / "modpack" if args.out_dir is None else Path(args.out_dir).resolve()
        dist_root = (ROOT / "dist").resolve()
        needs_lock = (dist_path == dist_root) or (dist_root in dist_path.parents)
        try:
            with candidate_guard() if needs_lock else nullcontext():
                package_client_release(
                    dist_dir=dist_path,
                    out_dir=out_path,
                    readme=args.readme,
                    feedback=args.feedback,
                    verify_data_dir=args.verify_data_dir,
                    dry_run=args.dry_run,
                    tree=ROOT,
                    game_root=ROOT.parent,
                )
        except CandidateBusy as exc:
            raise SystemExit(f"ERROR: {exc}") from exc
        return
    if package_flags:
        parser.error("package-client options require command 'package-client'")
    profile = args.profile or "repack"
    try:
        with nullcontext() if args.command == "audit" else candidate_guard():
            run_build(command=args.command, profile=profile, group=args.group,
                      individual=args.individual, omit_module=args.omit_module, full=args.full)
    except CandidateBusy as exc:
        raise SystemExit(f"ERROR: {exc}") from exc
    except ValueError as exc:
        if "--omit-module" in str(exc) or "--individual" in str(exc) or "Unknown group" in str(exc):
            parser.error(str(exc))
        raise


if __name__ == "__main__":
    main()
