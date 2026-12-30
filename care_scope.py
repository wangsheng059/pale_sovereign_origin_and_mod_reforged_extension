"""Compare the playable registrations and care code in the two real ZIP sets."""
from contextlib import contextmanager, ExitStack
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile
import difflib
import json
import re

REG_MOUNT = re.compile(r'\bregister(?:Flying)?Mount\s*\(\s*"(\w+)"')
REG_PET = re.compile(r'\b(?:NecroPet|N)\.addDef\s*\(\s*"(\w+)"')
PET_MEMBER = re.compile(r"scripts/(?:companions/types/companions_(?!.*_agent\.nut$)|entity/tactical/bgp_pet/bgp_pet_)\w+\.nut$")
MODULES = {
    "living_mount_care.nut": ("living", "pet"),
    "living_mount_food.nut": ("living", "pet"),
    "undead_mount_corpse.nut": ("undead", "coffin"),
}
METHODS = {
    "living": r"dailyLivingMaintenance|healLiving|livingMountDailyFood|getLivingDailyFoodCost|payForDailyCare",
    "pet": r"hourlyPetAndArmorTick|healLivingPetMount|syncPetMountWounds|repairArmor|tackRepairSpeed",
    "undead": r"repairAllUndead|repairUndead|getUndeadRepairRatio|payUndeadMounts|undeadMountQuarterUnits|getUndeadDaily(?:Half|Quarter)Units",
    "coffin": r"repairAllUndead|repairUndead|isBoneRepairActive|collectMountsBy",
}
CARE_FILES = {"mounts_pets.nut", "mounts_coffins.nut", "mounts.nut", "company.nut", "hooks.nut",
              "castle_services.nut", "asset_manager.nut", "necro_ac.nut", "necro_companions_hooks.nut"}


def registrations(text, name):
    mounts = set(REG_MOUNT.findall(text))
    if re.search(r'\.registerMount\s*\(\s*\w+\[0\]', text):
        mounts.update(re.findall(r'\[\s*"(\w+)"\s*,\s*"[^"]*"\s*,\s*\d+\s*,\s*(?:true|false)\s*,', text))
    if re.search(r'\.registerMount\s*\(\s*id\s*,', text):
        for both in re.findall(r'local\s+id\s*=\s*\w+\s*\?\s*"(\w+)"\s*:\s*"(\w+)"', text):
            mounts.update(both)
    pets = {"BGP_" + value for value in REG_PET.findall(text)}
    if name == "flight_pets.nut":
        pets.update(re.findall(r'\bTypeKey\s*=\s*"(\w+)"', text))
    if name == "frontier_pets.nut":
        slots = re.search(r'local\s+slots\s*=\s*\[([^\]]*)\]', text)
        if slots:
            pets.update("BGP_" + value for value in re.findall(r'"(\w+)"', slots[1]))
    return mounts, pets


def care_changes(name, old, new):
    if name in MODULES:
        return set(MODULES[name])
    if name not in CARE_FILES:
        return set()
    # Inspect the enclosing function, not unchanged calls elsewhere in a large script.
    def lines(s):
        fn = ""
        for line in s.splitlines():
            line = line.split("//", 1)[0].strip()
            if re.match(r"(?:[\w.:]+\s*(?:<-|=)\s*(?:@\([^)]*\)\s*)?function\b|(?:mod|S\.Mod)\.hook\()", line):
                fn = line
            if line:
                yield line, fn

    a, b = list(lines(old)), list(lines(new))
    changes = set()
    for tag, i, j, m, n in difflib.SequenceMatcher(None, a, b, autojunk=False).get_opcodes():
        if tag == "equal":
            continue
        for ln, func in a[i:j] + b[m:n]:
            context = func + " " + ln
            for key, rx in METHODS.items():
                if re.search(rx, context):
                    changes.add(key)
            if name == "asset_manager.nut" and re.search(r"Wounds|LastHourUpdated|IsConsumingAssets", context):
                changes.add("pet")
            if name == "mounts_pets.nut" and re.search(r"\bhourChanged\b|LivingCareDayFlag|PetHealHour|embalmedPetSnap", context):
                changes.update(("pet", "living"))
    return changes


def selection(data, desired, delta):
    before_mounts, after_mounts, before_pets, after_pets = set(), set(), set(), set()
    categories, added, removed = set(), set(), set()
    for archive, (paths, _) in delta.items():
        old_path = data / archive
        new_path = desired[archive][0] if archive in desired else None
        with ExitStack() as stack:
            old = stack.enter_context(ZipFile(old_path)) if old_path.is_file() else None
            new = stack.enter_context(ZipFile(new_path)) if new_path and new_path.is_file() else None
            for path in paths:
                if not path.endswith(".nut"):
                    continue
                existed = old and path in old.NameToInfo
                present = new and path in new.NameToInfo
                if PET_MEMBER.fullmatch(path):
                    if present and not existed:
                        added.add(path[:-4])
                    elif existed and not present:
                        removed.add(path[:-4])
                name = path.rsplit("/", 1)[-1]
                a = old.read(path).decode("utf-8-sig", "replace") if existed else ""
                b = new.read(path).decode("utf-8-sig", "replace") if present else ""
                for text, mounts, pets in ((a, before_mounts, before_pets), (b, after_mounts, after_pets)):
                    registered, types = registrations(text, name)
                    mounts.update(registered)
                    pets.update(types)
                categories.update(care_changes(name, a, b))
    group = dict(Mounts=sorted(after_mounts-before_mounts), Pets=sorted(after_pets-before_pets),
                 Scripts=sorted(added-removed), Kinds=sorted(categories))
    return group if any(group.values()) else None


@contextmanager
def bind(suite, tests, scope):
    """Include the chosen identities in the existing g16 script digest."""
    spec = suite.GROUPS["g16"]
    original = spec["file"]
    src = (tests / original).read_text(encoding="utf8")
    marker = "local careScope = null;"
    if src.count(marker) != 1:
        raise ValueError("The candidate does not support targeted g16. Use explicit full g16 for an older commit.")
    content = "local careScope = {" + ",".join(k + "=" + json.dumps(v) for k, v in scope.items()) + "};"
    with TemporaryDirectory(prefix="bb-care-") as tmp:
        path = Path(tmp) / "g16_scoped.nut"
        path.write_text(src.replace(marker, content), encoding="utf8")
        spec["file"] = str(path)
        try:
            yield
        finally:
            spec["file"] = original
