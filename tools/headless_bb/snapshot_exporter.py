"""Export bit-exact Round-1 tactical battle snapshots from BattleBrothers.exe.

Spawns canonical Noble20 Fair Mirror seeds and AI_7_Champion vs Noble20 seeds,
verifies SYNC_AUDIT (mismatches=0, bbfOn=0) on mirror battles, serializes the
complete hex grid (with exact C++ neighbor links), every placed unit's live
BaseProperties/CurrentProperties, equipped + backpack items, perks, status
effects, active skills, and AI agent properties, then immediately advances to
the next seed without fighting the battle (~2-3s per seed).
"""

import argparse
import hashlib
import json
import pathlib
import re
import struct
import subprocess
import time
import zipfile

ROOT = pathlib.Path(r"D:\Battle Brothers V1.5.2.3")
LOG_PATH = pathlib.Path(r"C:\Users\61014\Documents\Battle Brothers\log.html")
SAVE_DIR = pathlib.Path(r"C:\Users\61014\Documents\Battle Brothers\savegames")
CONFIG_PATH = SAVE_DIR.parent / "config.cfg"
TMP_ZIP = ROOT / "data" / "zzz_tmp_headless_snap.zip"
OUT_DIR = pathlib.Path(__file__).resolve().parent / "data"


def hash_saves():
    out = {}
    for p in SAVE_DIR.glob("*.sav"):
        if not p.name.startswith("MSU#"):
            out[p.name] = hashlib.sha256(p.read_bytes()).hexdigest()
    return out


def restore_bytes(path: pathlib.Path, data):
    if data is None:
        path.unlink(missing_ok=True)
    elif not path.exists() or path.read_bytes() != data:
        path.write_bytes(data)


def patch_config_low_res(orig_bytes, width=1024, height=768):
    if orig_bytes is None or len(orig_bytes) < 60:
        return None
    ver = struct.unpack_from("<I", orig_bytes, 0)[0]
    cur_w, cur_h, cur_bpp = struct.unpack_from("<III", orig_bytes, 10)
    if ver != 15 or not (640 <= cur_w <= 7680 and 480 <= cur_h <= 4320 and cur_bpp in (16, 24, 32)):
        return None
    buf = bytearray(orig_bytes)
    struct.pack_into("<II", buf, 10, int(width), int(height))
    buf[54] = 0
    buf[55] = 0
    buf[56] = 1
    return bytes(buf)


def kill_game():
    subprocess.run(["taskkill", "/F", "/IM", "BattleBrothers.exe"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    subprocess.run(["taskkill", "/F", "/IM", "bb-launcher-gog.exe"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def build_fast_ui_js():
    return r'''"use strict";
(function () {
    if (typeof Constants !== "undefined") Constants.SCREEN_FADE_IN_OUT_DELAY = 0;
    if (typeof LoadingScreen !== "undefined") {
        LoadingScreen.prototype.show = function (_data) {
            this.mFadeInOutDelay = 0; this.mIsVisible = true;
            if (this.mContainer !== null) this.mContainer.removeClass("display-none").addClass("display-block").css({ opacity: 1 });
            var self = this;
            setTimeout(function () { self.notifyBackendScreenAnimating(); self.notifyBackendScreenShown(); }, 0);
        };
        LoadingScreen.prototype.hide = function () {
            this.mFadeInOutDelay = 0; this.mIsVisible = false;
            if (this.mContainer !== null) this.mContainer.removeClass("display-block").addClass("display-none").css({ opacity: 0 });
            var self = this;
            setTimeout(function () { self.notifyBackendScreenAnimating(); self.notifyBackendScreenHidden(); }, 0);
        };
    }
    if (typeof TacticalCombatResultScreen !== "undefined") {
        TacticalCombatResultScreen.prototype.show = function (_data) {
            if (this.mDataSource !== null && typeof this.mDataSource.loadFromData === "function") {
                try { this.mDataSource.loadFromData(_data); } catch (e) {}
            }
            var self = this;
            if (this.mContainer !== null) this.mContainer.removeClass("display-none").addClass("display-block").css({ opacity: 1 });
            setTimeout(function () { self.notifyBackendOnAnimating(); self.mIsVisible = true; self.notifyBackendOnShown(); }, 0);
        };
        TacticalCombatResultScreen.prototype.hide = function () {
            var self = this;
            setTimeout(function () {
                self.notifyBackendOnAnimating(); self.mIsVisible = false;
                if (self.mContainer !== null) self.mContainer.removeClass("display-block").addClass("display-none").css({ opacity: 0 });
                self.notifyBackendOnHidden();
            }, 0);
        };
    }
})();
'''


SQUIRREL_EXPORTER = r'''
::HeadlessSnap <- {
    SaveStem = "__SAVE_STEM__",
    TargetFile = null,
    Stage = 0,
    Queue = [],
    CurIdx = 0,
    CurSpec = null,
    ActiveSeed = null,
    CombatActive = false,
    Dumped = false,
    LeavingResult = false,
    ReloadReady = false,
    Done = false,
    PaleWasActive = null,
    LosProbed = false
};

local mod = ::Hooks.register("mod_headless_snap_tmp", "1.0.0", "TmpHeadlessSnap");
mod.queue(">mod_reforged", ">mod_autopilot_new", ">mod_local_rules", ">mod_pale_sovereign", function() {
    ::Hooks.registerJS("ui/mods/zzz_headless_fast_ui.js");
    local H = ::HeadlessSnap;

    local function logH(msg) {
        ::logInfo("[HBSNAP] " + msg);
    }

    local function jEsc(s) {
        if (s == null) return "";
        local str = "" + s;
        local out = "";
        for (local i = 0; i < str.len(); ++i) {
            local ch = str[i];
            if (ch == 34) out += "\\\"";
            else if (ch == 92) out += "\\\\";
            else if (ch == 10) out += "\\n";
            else if (ch == 13) continue;
            else if (ch == 9) out += " ";
            else if (ch == 60) out += "(";
            else if (ch == 62) out += ")";
            else if (ch == 38) out += "+";
            else if (ch >= 32) out += ch.tochar();
        }
        return out;
    }

    local toJson = null;
    toJson = function(val) {
        local t = typeof val;
        if (val == null) return "null";
        if (t == "bool") return val ? "true" : "false";
        if (t == "integer") return "" + val;
        if (t == "float") {
            local r = ::Math.round(val * 10000.0) / 10000.0;
            return "" + r;
        }
        if (t == "string") return "\"" + jEsc(val) + "\"";
        if (t == "array") {
            local parts = "";
            for (local i = 0; i < val.len(); ++i) {
                if (i > 0) parts += ",";
                parts += toJson(val[i]);
            }
            return "[" + parts + "]";
        }
        if (t == "table") {
            local parts = "";
            local first = true;
            foreach (k, v in val) {
                if (!first) parts += ",";
                first = false;
                parts += "\"" + jEsc("" + k) + "\":" + toJson(v);
            }
            return "{" + parts + "}";
        }
        return "\"" + jEsc("" + val) + "\"";
    }

    local function emitJsonRecord(key, obj) {
        local raw = toJson(obj);
        local chunkLen = 1800;
        local total = ((raw.len() + chunkLen - 1) / chunkLen).tointeger();
        if (total < 1) total = 1;
        for (local i = 0; i < total; ++i) {
            local st = i * chunkLen;
            local ed = ::Math.min(raw.len(), st + chunkLen);
            logH("DATA " + key + " " + (i + 1) + "/" + total + " " + raw.slice(st, ed));
        }
    }

    local function disableBBFusionForBench() {
        try {
            // Pure in-memory disable only: NEVER call ModSettings.getSetting(...).set(false),
            // which persists to MSU#mod_msu#ModSettings.sav and pollutes normal gameplay.
            if ("BBFusion" in ::getroottable()) {
                if ("Diablo" in ::BBFusion) {
                    if ("MSU" in ::BBFusion.Diablo && "EnableRandomStats" in ::BBFusion.Diablo.MSU)
                        ::BBFusion.Diablo.MSU.EnableRandomStats = false;
                    if ("__ApplyMSUSettings" in ::BBFusion.Diablo && !("_BenchApplyWrapped" in ::BBFusion.Diablo)) {
                        local origApply = ::BBFusion.Diablo.__ApplyMSUSettings;
                        ::BBFusion.Diablo._BenchApplyWrapped <- true;
                        ::BBFusion.Diablo.__ApplyMSUSettings = function(_phase = "early") {
                            origApply(_phase);
                            if ("MSU" in ::BBFusion.Diablo && "EnableRandomStats" in ::BBFusion.Diablo.MSU)
                                ::BBFusion.Diablo.MSU.EnableRandomStats = false;
                        };
                    }
                }
                if ("Config" in ::BBFusion) {
                    if ("EnableWeapons" in ::BBFusion.Config) ::BBFusion.Config.EnableWeapons = false;
                    if ("EnableArmor" in ::BBFusion.Config) ::BBFusion.Config.EnableArmor = false;
                }
                if ("IsEligible" in ::BBFusion && !("_BenchEligWrapped" in ::BBFusion)) {
                    ::BBFusion._BenchEligWrapped <- true;
                    ::BBFusion.IsEligible = function(_item) { return false; };
                }
            }
        } catch (e) {}
    }
    disableBBFusionForBench();

    local function troop(t, name, fallback) {
        if (name in t) return t[name];
        return t[fallback];
    }

    local function addTroops(arr, tr, n, isChamp = false) {
        for (local i = 0; i < n; ++i) arr.push({ Troop = tr, IsChamp = isChamp });
    }

    local function campTroops(name) {
        local t = ::Const.World.Spawn.Troops;
        local arr = [];
        if (name == "Noble17") {
            addTroops(arr, troop(t, "RF_FootmanHeavy", "Footman"), 4, false);
            addTroops(arr, t.Footman, 1, false);
            addTroops(arr, troop(t, "RF_BillmanHeavy", "Billman"), 3, false);
            addTroops(arr, t.Billman, 1, false);
            addTroops(arr, troop(t, "RF_ArbalesterHeavy", "Arbalester"), 3, false);
            addTroops(arr, troop(t, "RF_ManAtArms", "Greatsword"), 1, false);
            addTroops(arr, troop(t, "Greatsword", "Footman"), 1, false);
            addTroops(arr, troop(t, "RF_Marshal", "StandardBearer"), 1, false);
            addTroops(arr, troop(t, "Knight", "Greatsword"), 1, true);
            addTroops(arr, troop(t, "RF_Squire", "Footman"), 1, false);
        } else if (name == "Ancient15") {
            addTroops(arr, troop(t, "RF_SkeletonMediumElite", "SkeletonMedium"), 2, false);
            addTroops(arr, troop(t, "SkeletonMedium", "SkeletonLight"), 1, false);
            addTroops(arr, troop(t, "SkeletonLight", "SkeletonMedium"), 1, false);
            addTroops(arr, troop(t, "RF_SkeletonMediumElitePolearm", "SkeletonMediumPolearm"), 1, false);
            addTroops(arr, troop(t, "SkeletonMediumPolearm", "SkeletonMedium"), 2, false);
            addTroops(arr, troop(t, "SkeletonHeavy", "SkeletonMedium"), 2, false);
            addTroops(arr, troop(t, "RF_SkeletonHeavyElite", "SkeletonHeavy"), 1, false);
            addTroops(arr, troop(t, "RF_SkeletonDecanus", "SkeletonMedium"), 1, false);
            addTroops(arr, troop(t, "RF_SkeletonLegatus", "RF_SkeletonCenturion"), 1, true);
            addTroops(arr, troop(t, "SkeletonPriest", "SkeletonMedium"), 1, false);
            addTroops(arr, troop(t, "RF_SkeletonHeavyEliteBodyguard", "RF_SkeletonHeavyElite"), 2, false);
        } else if (name == "Ancient16") {
            addTroops(arr, troop(t, "RF_SkeletonMediumElite", "SkeletonMedium"), 2, false);
            addTroops(arr, troop(t, "SkeletonMedium", "SkeletonLight"), 1, false);
            addTroops(arr, troop(t, "SkeletonLight", "SkeletonMedium"), 2, false);
            addTroops(arr, troop(t, "RF_SkeletonMediumElitePolearm", "SkeletonMediumPolearm"), 1, false);
            addTroops(arr, troop(t, "SkeletonMediumPolearm", "SkeletonMedium"), 2, false);
            addTroops(arr, troop(t, "SkeletonHeavy", "SkeletonMedium"), 2, false);
            addTroops(arr, troop(t, "RF_SkeletonHeavyElite", "SkeletonHeavy"), 1, false);
            addTroops(arr, troop(t, "RF_SkeletonDecanus", "SkeletonMedium"), 1, false);
            addTroops(arr, troop(t, "RF_SkeletonLegatus", "RF_SkeletonCenturion"), 1, true);
            addTroops(arr, troop(t, "SkeletonPriest", "SkeletonMedium"), 1, false);
            addTroops(arr, troop(t, "RF_SkeletonHeavyEliteBodyguard", "RF_SkeletonHeavyElite"), 2, false);
        } else if (name == "Necro18") {
            addTroops(arr, t.Necromancer, 1, true);
            addTroops(arr, troop(t, "RF_ZombieHeroBodyguard", "RF_ZombieHero"), 1, false);
            addTroops(arr, troop(t, "ZombieKnightBodyguard", "ZombieKnight"), 1, false);
            addTroops(arr, troop(t, "RF_ZombieHero", "ZombieKnight"), 2, false);
            addTroops(arr, troop(t, "ZombieKnight", "ZombieYeoman"), 3, false);
            addTroops(arr, t.ZombieYeoman, 3, false);
            addTroops(arr, t.Zombie, 2, false);
            addTroops(arr, troop(t, "Ghost", "Zombie"), 2, false);
            addTroops(arr, troop(t, "RF_Hollenhund", "ZombieYeoman"), 2, false);
            addTroops(arr, troop(t, "RF_Banshee", "Ghost"), 1, true);
        } else if (name == "Nomad20") {
            addTroops(arr, troop(t, "NomadOutlaw", "NomadCutthroat"), 7, false);
            addTroops(arr, troop(t, "NomadArcher", "NomadSlinger"), 6, false);
            addTroops(arr, troop(t, "NomadLeader", "NomadOutlaw"), 1, true);
            addTroops(arr, troop(t, "Executioner", "NomadLeader"), 1, true);
            addTroops(arr, troop(t, "Executioner", "NomadLeader"), 1, false);
            addTroops(arr, troop(t, "DesertDevil", "NomadLeader"), 1, true);
            addTroops(arr, troop(t, "DesertDevil", "NomadLeader"), 1, false);
            addTroops(arr, troop(t, "DesertStalker", "NomadArcher"), 1, true);
            addTroops(arr, troop(t, "DesertStalker", "NomadArcher"), 1, false);
        } else if (name == "Noble18") {
            addTroops(arr, troop(t, "RF_FootmanHeavy", "Footman"), 5, false);
            addTroops(arr, t.Footman, 1, false);
            addTroops(arr, troop(t, "RF_BillmanHeavy", "Billman"), 3, false);
            addTroops(arr, t.Billman, 1, false);
            addTroops(arr, troop(t, "RF_ArbalesterHeavy", "Arbalester"), 3, false);
            addTroops(arr, troop(t, "RF_ManAtArms", "Greatsword"), 1, false);
            addTroops(arr, troop(t, "Greatsword", "Footman"), 1, false);
            addTroops(arr, troop(t, "RF_Marshal", "StandardBearer"), 1, false);
            addTroops(arr, troop(t, "Knight", "Greatsword"), 1, true);
            addTroops(arr, troop(t, "RF_Squire", "Footman"), 1, false);
        } else if (name == "Necro20") {
            addTroops(arr, t.Necromancer, 1, true);
            addTroops(arr, troop(t, "RF_ZombieHeroBodyguard", "RF_ZombieHero"), 1, false);
            addTroops(arr, troop(t, "ZombieKnightBodyguard", "ZombieKnight"), 1, false);
            addTroops(arr, troop(t, "RF_ZombieHero", "ZombieKnight"), 2, false);
            addTroops(arr, troop(t, "ZombieKnight", "ZombieYeoman"), 4, false);
            addTroops(arr, t.ZombieYeoman, 4, false);
            addTroops(arr, t.Zombie, 2, false);
            addTroops(arr, troop(t, "Ghost", "Zombie"), 2, false);
            addTroops(arr, troop(t, "RF_Hollenhund", "ZombieYeoman"), 2, false);
            addTroops(arr, troop(t, "RF_Banshee", "Ghost"), 1, true);
        } else if (name == "Orc16") {
            addTroops(arr, troop(t, "OrcWarlord", "OrcWarrior"), 1, true);
            addTroops(arr, t.OrcWarrior, 1, true);
            addTroops(arr, t.OrcWarrior, 5, false);
            addTroops(arr, troop(t, "OrcBerserker", "OrcYoung"), 4, false);
            addTroops(arr, t.OrcYoung, 5, false);
        } else if (name == "Goblin22") {
            addTroops(arr, troop(t, "GoblinOverseer", "GoblinAmbusher"), 1, true);
            addTroops(arr, t.GoblinShaman, 1, false);
            addTroops(arr, t.GoblinSkirmisher, 4, true);
            addTroops(arr, t.GoblinSkirmisher, 6, false);
            addTroops(arr, t.GoblinAmbusher, 3, true);
            addTroops(arr, t.GoblinAmbusher, 5, false);
            addTroops(arr, troop(t, "GoblinWolfrider", "GoblinSkirmisher"), 2, false);
        } else if (name == "Nomad22") {
            addTroops(arr, troop(t, "NomadOutlaw", "NomadCutthroat"), 8, false);
            addTroops(arr, troop(t, "NomadArcher", "NomadSlinger"), 6, false);
            addTroops(arr, troop(t, "NomadLeader", "NomadOutlaw"), 1, true);
            addTroops(arr, troop(t, "Executioner", "NomadLeader"), 2, true);
            addTroops(arr, troop(t, "Executioner", "NomadLeader"), 1, false);
            addTroops(arr, troop(t, "DesertDevil", "NomadLeader"), 1, true);
            addTroops(arr, troop(t, "DesertDevil", "NomadLeader"), 1, false);
            addTroops(arr, troop(t, "DesertStalker", "NomadArcher"), 1, true);
            addTroops(arr, troop(t, "DesertStalker", "NomadArcher"), 1, false);
        } else if (name == "Noble20") {
            addTroops(arr, troop(t, "RF_FootmanHeavy", "Footman"), 6, false);
            addTroops(arr, t.Footman, 1, false);
            addTroops(arr, troop(t, "RF_BillmanHeavy", "Billman"), 4, false);
            addTroops(arr, t.Billman, 1, false);
            addTroops(arr, troop(t, "RF_ArbalesterHeavy", "Arbalester"), 3, false);
            addTroops(arr, troop(t, "RF_ManAtArms", "Greatsword"), 1, false);
            addTroops(arr, troop(t, "Greatsword", "Footman"), 1, true);
            addTroops(arr, troop(t, "RF_Marshal", "StandardBearer"), 1, false);
            addTroops(arr, troop(t, "Knight", "Greatsword"), 1, true);
            addTroops(arr, troop(t, "RF_Squire", "Footman"), 1, false);
        } else if (name == "Ancient18") {
            addTroops(arr, troop(t, "RF_SkeletonMediumElite", "SkeletonMedium"), 2, false);
            addTroops(arr, troop(t, "SkeletonMedium", "SkeletonLight"), 2, false);
            addTroops(arr, troop(t, "SkeletonLight", "SkeletonMedium"), 3, false);
            addTroops(arr, troop(t, "RF_SkeletonMediumElitePolearm", "SkeletonMediumPolearm"), 1, false);
            addTroops(arr, troop(t, "SkeletonMediumPolearm", "SkeletonMedium"), 2, false);
            addTroops(arr, troop(t, "SkeletonHeavy", "SkeletonMedium"), 2, false);
            addTroops(arr, troop(t, "RF_SkeletonHeavyElite", "SkeletonHeavy"), 1, true);
            addTroops(arr, troop(t, "RF_SkeletonDecanus", "SkeletonMedium"), 1, false);
            addTroops(arr, troop(t, "RF_SkeletonLegatus", "RF_SkeletonCenturion"), 1, true);
            addTroops(arr, troop(t, "SkeletonPriest", "SkeletonMedium"), 1, false);
            addTroops(arr, troop(t, "RF_SkeletonHeavyEliteBodyguard", "RF_SkeletonHeavyElite"), 2, false);
        } else if (name == "Necro22") {
            addTroops(arr, t.Necromancer, 1, true);
            addTroops(arr, troop(t, "RF_ZombieHeroBodyguard", "RF_ZombieHero"), 1, false);
            addTroops(arr, troop(t, "ZombieKnightBodyguard", "ZombieKnight"), 1, false);
            addTroops(arr, troop(t, "RF_ZombieHero", "ZombieKnight"), 1, true);
            addTroops(arr, troop(t, "RF_ZombieHero", "ZombieKnight"), 2, false);
            addTroops(arr, troop(t, "ZombieKnight", "ZombieYeoman"), 4, false);
            addTroops(arr, t.ZombieYeoman, 5, false);
            addTroops(arr, t.Zombie, 2, false);
            addTroops(arr, troop(t, "Ghost", "Zombie"), 2, false);
            addTroops(arr, troop(t, "RF_Hollenhund", "ZombieYeoman"), 2, false);
            addTroops(arr, troop(t, "RF_Banshee", "Ghost"), 1, true);
        } else if (name == "Orc18") {
            addTroops(arr, troop(t, "OrcWarlord", "OrcWarrior"), 1, true);
            addTroops(arr, t.OrcWarrior, 2, true);
            addTroops(arr, t.OrcWarrior, 6, false);
            addTroops(arr, troop(t, "OrcBerserker", "OrcYoung"), 4, false);
            addTroops(arr, t.OrcYoung, 5, false);
        } else if (name == "Goblin24") {
            addTroops(arr, troop(t, "GoblinOverseer", "GoblinAmbusher"), 1, true);
            addTroops(arr, t.GoblinShaman, 1, true);
            addTroops(arr, t.GoblinSkirmisher, 4, true);
            addTroops(arr, t.GoblinSkirmisher, 7, false);
            addTroops(arr, t.GoblinAmbusher, 3, true);
            addTroops(arr, t.GoblinAmbusher, 6, false);
            addTroops(arr, troop(t, "GoblinWolfrider", "GoblinSkirmisher"), 2, false);
        } else if (name == "Barbarian16") {
            addTroops(arr, troop(t, "BarbarianChampion", "BarbarianMarauder"), 2, true);
            addTroops(arr, troop(t, "BarbarianChampion", "BarbarianMarauder"), 2, false);
            addTroops(arr, troop(t, "BarbarianDrummer", "BarbarianThrall"), 1, false);
            addTroops(arr, troop(t, "BarbarianBeastmaster", "BarbarianThrall"), 1, false);
            addTroops(arr, troop(t, "BarbarianUnholdFrost", "BarbarianUnhold"), 1, false);
            addTroops(arr, troop(t, "BarbarianMarauder", "BarbarianThrall"), 4, false);
            addTroops(arr, troop(t, "BarbarianThrall", "BarbarianMarauder"), 5, false);
        } else if (name == "Southern18") {
            addTroops(arr, troop(t, "Officer", "Conscript"), 1, true);
            addTroops(arr, troop(t, "Assassin", "Conscript"), 1, true);
            addTroops(arr, troop(t, "Assassin", "Conscript"), 1, false);
            addTroops(arr, troop(t, "Gunner", "NomadArcher"), 3, false);
            addTroops(arr, troop(t, "Mortar", "Gunner"), 1, false);
            addTroops(arr, troop(t, "Engineer", "Conscript"), 2, false);
            addTroops(arr, troop(t, "Conscript", "NomadOutlaw"), 6, false);
            addTroops(arr, troop(t, "ConscriptPolearm", "Conscript"), 3, false);
        } else if (name == "Noble19") {
            // Gen 71 upgraded Noble camp: Noble17 + 1 RF_FootmanHeavy + 1 RF_BillmanHeavy (19 enemies, 1 Champ)
            addTroops(arr, troop(t, "RF_FootmanHeavy", "Footman"), 5, false);
            addTroops(arr, t.Footman, 1, false);
            addTroops(arr, troop(t, "RF_BillmanHeavy", "Billman"), 4, false);
            addTroops(arr, t.Billman, 1, false);
            addTroops(arr, troop(t, "RF_ArbalesterHeavy", "Arbalester"), 3, false);
            addTroops(arr, troop(t, "RF_ManAtArms", "Greatsword"), 1, false);
            addTroops(arr, troop(t, "Greatsword", "Footman"), 1, false);
            addTroops(arr, troop(t, "RF_Marshal", "StandardBearer"), 1, false);
            addTroops(arr, troop(t, "Knight", "Greatsword"), 1, true);
            addTroops(arr, troop(t, "RF_Squire", "Footman"), 1, false);
        } else if (name == "Orc17") {
            // Gen 71 upgraded Orc camp: Orc16 + 1 Champion OrcWarrior (17 enemies, 3 Champs)
            addTroops(arr, troop(t, "OrcWarlord", "OrcWarrior"), 1, true);
            addTroops(arr, t.OrcWarrior, 2, true);
            addTroops(arr, t.OrcWarrior, 5, false);
            addTroops(arr, troop(t, "OrcBerserker", "OrcYoung"), 4, false);
            addTroops(arr, t.OrcYoung, 5, false);
        } else if (name == "Necro19") {
            // Gen 71 upgraded Necro camp: Necro18 + 1 ZombieKnight (19 enemies, 2 Champs)
            addTroops(arr, t.Necromancer, 1, true);
            addTroops(arr, troop(t, "RF_ZombieHeroBodyguard", "RF_ZombieHero"), 1, false);
            addTroops(arr, troop(t, "ZombieKnightBodyguard", "ZombieKnight"), 1, false);
            addTroops(arr, troop(t, "RF_ZombieHero", "ZombieKnight"), 2, false);
            addTroops(arr, troop(t, "ZombieKnight", "ZombieYeoman"), 4, false);
            addTroops(arr, t.ZombieYeoman, 3, false);
            addTroops(arr, t.Zombie, 2, false);
            addTroops(arr, troop(t, "Ghost", "Zombie"), 2, false);
            addTroops(arr, troop(t, "RF_Hollenhund", "ZombieYeoman"), 2, false);
            addTroops(arr, troop(t, "RF_Banshee", "Ghost"), 1, true);
        } else if (name == "Barbarian18") {
            // Gen 71 upgraded Barbarian camp: Barbarian16 + 2 Champion Chosen (18 enemies, 4 Champs)
            addTroops(arr, troop(t, "BarbarianChampion", "BarbarianMarauder"), 4, true);
            addTroops(arr, troop(t, "BarbarianChampion", "BarbarianMarauder"), 2, false);
            addTroops(arr, troop(t, "BarbarianDrummer", "BarbarianThrall"), 1, false);
            addTroops(arr, troop(t, "BarbarianBeastmaster", "BarbarianThrall"), 1, false);
            addTroops(arr, troop(t, "BarbarianUnholdFrost", "BarbarianUnhold"), 1, false);
            addTroops(arr, troop(t, "BarbarianMarauder", "BarbarianThrall"), 4, false);
            addTroops(arr, troop(t, "BarbarianThrall", "BarbarianMarauder"), 5, false);
        } else if (name == "Southern19") {
            // Gen 71 upgraded Southern camp: Southern18 + 1 Champion Officer (19 enemies, 3 Champs)
            addTroops(arr, troop(t, "Officer", "Conscript"), 2, true);
            addTroops(arr, troop(t, "Assassin", "Conscript"), 1, true);
            addTroops(arr, troop(t, "Assassin", "Conscript"), 1, false);
            addTroops(arr, troop(t, "Gunner", "NomadArcher"), 3, false);
            addTroops(arr, troop(t, "Mortar", "Gunner"), 1, false);
            addTroops(arr, troop(t, "Engineer", "Conscript"), 2, false);
            addTroops(arr, troop(t, "Conscript", "NomadOutlaw"), 6, false);
            addTroops(arr, troop(t, "ConscriptPolearm", "Conscript"), 3, false);
        } else if (name == "Necro_S") {
            // Gen 72 Track C Early Small Camp: calibrated for Day-2 7-bro roster (~50-65% win band)
            addTroops(arr, t.Zombie, 18, false);
            addTroops(arr, t.ZombieYeoman, 4, false);
            addTroops(arr, troop(t, "Ghost", "Zombie"), 1, false);
        } else if (name == "Barbarian_S") {
            addTroops(arr, troop(t, "BarbarianThrall", "BarbarianMarauder"), 9, false);
        } else if (name == "Goblin_S") {
            addTroops(arr, t.GoblinSkirmisher, 4, false);
            addTroops(arr, t.GoblinAmbusher, 2, false);
        } else if (name == "Nomad_S") {
            addTroops(arr, troop(t, "NomadCutthroat", "NomadOutlaw"), 8, false);
            addTroops(arr, troop(t, "NomadSlinger", "NomadArcher"), 2, false);
        } else if (name == "Ancient_S") {
            addTroops(arr, troop(t, "SkeletonLight", "SkeletonMedium"), 6, false);
            addTroops(arr, troop(t, "SkeletonMedium", "SkeletonLight"), 1, false);
        } else if (name == "Orc_S") {
            addTroops(arr, t.OrcYoung, 6, false);
        } else if (name == "Noble_S") {
            addTroops(arr, t.Footman, 3, false);
            addTroops(arr, t.Billman, 1, false);
            addTroops(arr, t.Arbalester, 1, false);
        } else if (name == "Southern_S") {
            addTroops(arr, troop(t, "Conscript", "NomadOutlaw"), 3, false);
            addTroops(arr, troop(t, "ConscriptPolearm", "Conscript"), 1, false);
        } else if (name == "Beasts_Unhold6") {
            addTroops(arr, troop(t, "Unhold", "BarbarianUnhold"), 4, false);
            addTroops(arr, troop(t, "UnholdFrost", "Unhold"), 1, true);
            addTroops(arr, troop(t, "UnholdFrost", "Unhold"), 1, false);
        } else if (name == "Beasts_Spider16") {
            addTroops(arr, troop(t, "Spider", "Direwolf"), 2, true);
            addTroops(arr, troop(t, "Spider", "Direwolf"), 14, false);
        }
        return arr;
    }

    local function copyItemFields(src, dst) {
        local skip = { InstanceID = true, Container = true, LastEquippedByFaction = true };
        foreach (k, v in src.m) {
            if (k in skip) continue;
            try {
                local tv = typeof v;
                if (tv == "integer" || tv == "float" || tv == "bool" || tv == "string") {
                    if (k in dst.m) dst.m[k] = v;
                    else dst.m[k] <- v;
                }
            } catch (e) {}
        }
        foreach (ik in [
            "RegularDamage", "RegularDamageMax", "ArmorDamageMult", "DirectDamageMult",
            "ChanceToHitHead", "AdditionalAccuracy", "ShieldDamage", "StaminaModifier",
            "ConditionMax", "Condition", "MeleeDefense", "RangedDefense",
            "FatigueOnSkillUse", "ActionPointCost", "Vision", "RangeMin", "RangeMax",
            "Ammo", "AmmoMax", "ConditionModifier", "ResolveModifier",
            "Variant", "Name", "Elem_NameRolled", "Reach"
        ]) {
            try {
                local v = src.m[ik];
                local tv = typeof v;
                if (tv == "integer" || tv == "float" || tv == "bool" || tv == "string") {
                    try { dst.m[ik] = v; } catch (eSet) { dst.m[ik] <- v; }
                }
            } catch (eGet) {}
        }
    }

    local function cloneItemExact(src) {
        if (src == null) return null;
        local scr = null;
        try { scr = ::IO.scriptFilenameByHash(src.ClassNameHash); } catch (e) { scr = null; }
        if (scr == null || scr == "") return null;
        local dst = null;
        try { dst = ::new(scr); } catch (e) { return null; }
        if (dst == null) return null;
        copyItemFields(src, dst);
        try {
            local uSrc = null;
            if ("getUpgrade" in src) uSrc = src.getUpgrade();
            else { try { uSrc = src.m.Upgrade; } catch (eU) { uSrc = null; } }
            if (uSrc != null) {
                local uScr = ::IO.scriptFilenameByHash(uSrc.ClassNameHash);
                if (uScr != null && uScr != "") {
                    local uDst = ::new(uScr);
                    if (uDst != null) {
                        copyItemFields(uSrc, uDst);
                        dst.setUpgrade(uDst);
                        copyItemFields(uSrc, uDst);
                    }
                }
            }
        } catch (e) {}
        try {
            local uArr = null;
            try { uArr = src.m.Upgrades; } catch (eUA) { uArr = null; }
            if (uArr != null && typeof uArr == "array") {
                foreach (ui, uSrc in uArr) {
                    if (uSrc == null) continue;
                    local uScr = ::IO.scriptFilenameByHash(uSrc.ClassNameHash);
                    if (uScr != null && uScr != "") {
                        local uDst = ::new(uScr);
                        if (uDst != null) {
                            copyItemFields(uSrc, uDst);
                            if ("setUpgrade" in dst) dst.setUpgrade(uDst);
                            copyItemFields(uSrc, uDst);
                        }
                    }
                }
            }
        } catch (e) {}
        try { dst.updateVariant(); } catch (e) {}
        copyItemFields(src, dst);
        return dst;
    }

    local function syncMirrorActor(p, e) {
        try { p.m.BaseProperties = clone e.m.BaseProperties; } catch (err) {}
        try { p.m.XP = e.m.XP; } catch (err) {}
        disableBBFusionForBench();
        try {
            local pItems = p.getItems();
            local eItems = e.getItems();
            foreach (sl in [
                ::Const.ItemSlot.Mainhand, ::Const.ItemSlot.Offhand,
                ::Const.ItemSlot.Body, ::Const.ItemSlot.Head,
                ::Const.ItemSlot.Accessory, ::Const.ItemSlot.Ammo
            ]) {
                local oldIt = pItems.getItemAtSlot(sl);
                if (oldIt != null) pItems.unequip(oldIt);
            }
            foreach (bg in clone pItems.getAllItemsAtSlot(::Const.ItemSlot.Bag)) {
                if (bg != null) pItems.removeFromBag(bg);
            }
            foreach (sl in [
                ::Const.ItemSlot.Mainhand, ::Const.ItemSlot.Offhand,
                ::Const.ItemSlot.Body, ::Const.ItemSlot.Head,
                ::Const.ItemSlot.Accessory, ::Const.ItemSlot.Ammo
            ]) {
                local srcIt = eItems.getItemAtSlot(sl);
                if (srcIt != null) {
                    local cp = cloneItemExact(srcIt);
                    if (cp != null) {
                        pItems.equip(cp);
                        copyItemFields(srcIt, cp);
                    }
                }
            }
            foreach (bg in eItems.getAllItemsAtSlot(::Const.ItemSlot.Bag)) {
                if (bg != null) {
                    local cp = cloneItemExact(bg);
                    if (cp != null) {
                        pItems.addToBag(cp);
                        copyItemFields(bg, cp);
                    }
                }
            }
        } catch (err) {}

        try {
            local pSk = p.getSkills();
            local eSk = e.getSkills();
            local eHas = {};
            foreach (sk in eSk.m.Skills) {
                if (sk == null || sk.isGarbage()) continue;
                local sid = sk.getID();
                eHas[sid] <- sk;
                if (sk.isType(::Const.SkillType.Perk) || sk.isType(::Const.SkillType.Trait)
                    || sk.isType(::Const.SkillType.Racial) || sk.isType(::Const.SkillType.StatusEffect)) {
                    if (!pSk.hasSkill(sid)) {
                        local scr = ::IO.scriptFilenameByHash(sk.ClassNameHash);
                        if (scr != null && scr != "") {
                            local ns = ::new(scr);
                            if (ns != null) pSk.add(ns);
                        }
                    }
                }
            }
            foreach (sk in clone pSk.m.Skills) {
                if (sk == null || sk.isGarbage()) continue;
                if ((sk.isType(::Const.SkillType.Perk) || sk.isType(::Const.SkillType.Trait) || sk.isType(::Const.SkillType.StatusEffect))
                    && !sk.isType(::Const.SkillType.Special) && !sk.isType(::Const.SkillType.Background)) {
                    if (!(sk.getID() in eHas)) pSk.remove(sk);
                }
            }
        } catch (err) {}

        try {
            p.getSkills().update();
            e.getSkills().update();
            foreach (pair in [[::Const.BodyPart.Head, ::Const.ItemSlot.Head], [::Const.BodyPart.Body, ::Const.ItemSlot.Body]]) {
                local diff = e.getArmor(pair[0]) - p.getArmor(pair[0]);
                if (diff != 0) {
                    local pc = p.getItems().getItemAtSlot(pair[1]);
                    if (pc != null && typeof pc != "integer") {
                        pc.m.ConditionMax = ::Math.max(0, pc.m.ConditionMax + diff);
                        pc.m.Condition = ::Math.max(0, pc.m.Condition + diff);
                    } else {
                        p.m.BaseProperties.ArmorMax[pair[0]] = ::Math.max(0, p.m.BaseProperties.ArmorMax[pair[0]] + diff);
                        p.m.BaseProperties.Armor[pair[0]] = ::Math.max(0, p.m.BaseProperties.Armor[pair[0]] + diff);
                    }
                }
            }
            p.getSkills().update();
            p.setHitpoints(e.getHitpoints());
            p.setActionPoints(e.getActionPoints());
            try { p.setFatigue(e.getFatigue()); } catch (eFat) {}
            p.m.MoraleState = e.m.MoraleState;
        } catch (err) {}
    }

    local function mirrorPositions(pList, eList, authenticGap = false) {
        local mapSize = ::Tactical.getMapSize();
        local nav = ::Tactical.getNavigator();
        local n = ::Math.min(pList.len(), eList.len());
        if (n <= 0) return;

        local parkTiles = [];
        for (local x = 0; x <= 3 && parkTiles.len() < n; ++x) {
            for (local y = 0; y < mapSize.Y && parkTiles.len() < n; ++y) {
                local t = ::Tactical.getTileSquare(x, y);
                if (t != null && t.IsEmpty) parkTiles.push(t);
            }
        }
        for (local i = 0; i < n && i < parkTiles.len(); ++i) {
            local p = pList[i];
            if (p.isPlacedOnMap() && parkTiles[i].IsEmpty) {
                parkTiles[i].clear();
                nav.teleport(p, parkTiles[i], null, null, false, 0.0);
            }
        }

        if (authenticGap) {
            // Compact Enemy occupied columns onto standard Vanilla DeploymentType.Line columns `X = 19, 20, 21...`
            // and mirror Player onto `32 - X = 13, 12, 11...` for exact 6-hex default frontline distance!
            local targetFrontX = ::Math.max(19, (mapSize.X / 2) + 3);
            local colSet = {};
            local cols = [];
            local eOrder = [];
            for (local i = 0; i < n; ++i) {
                if (eList[i].isPlacedOnMap()) {
                    local ex = eList[i].getTile().SquareCoords.X;
                    local ey = eList[i].getTile().SquareCoords.Y;
                    if (!(ex in colSet)) { colSet[ex] <- true; cols.push(ex); }
                    eOrder.push({ Idx = i, X = ex, Y = ey });
                }
            }
            cols.sort();
            local colMap = {};
            for (local cIdx = 0; cIdx < cols.len(); ++cIdx) {
                colMap[cols[cIdx]] <- ::Math.min(mapSize.X - 3, targetFrontX + cIdx);
            }
            eOrder.sort(function(a, b) { return a.X <=> b.X; });
            foreach (it in eOrder) {
                local e = eList[it.Idx];
                local nx = colMap[it.X];
                if (nx != it.X) {
                    local dest = ::Tactical.getTileSquare(nx, it.Y);
                    if (dest != null && dest.IsEmpty) {
                        dest.clear();
                        nav.teleport(e, dest, null, null, false, 0.0);
                    }
                }
            }
            local mirrorSumAuth = mapSize.X;
            for (local i = 0; i < n; ++i) {
                local p = pList[i], e = eList[i];
                if (!p.isPlacedOnMap() || !e.isPlacedOnMap()) continue;
                local et = e.getTile();
                local mx = ::Math.max(2, ::Math.min(mapSize.X - 3, mirrorSumAuth - et.SquareCoords.X));
                local my = ::Math.max(2, ::Math.min(mapSize.Y - 3, et.SquareCoords.Y));
                local dest = ::Tactical.getTileSquare(mx, my);
                if (dest != null && dest.IsEmpty) {
                    dest.clear();
                    nav.teleport(p, dest, null, null, false, 0.0);
                    continue;
                }
                local placed = false;
                for (local rad = 1; rad <= 4 && !placed; ++rad) {
                    for (local dx = -rad; dx <= rad && !placed; ++dx) {
                        for (local dy = -rad; dy <= rad && !placed; ++dy) {
                            local cx = mx + dx, cy = my + dy;
                            if (cx < 2 || cx >= mapSize.X - 2 || cy < 2 || cy >= mapSize.Y - 2) continue;
                            local ct = ::Tactical.getTileSquare(cx, cy);
                            if (ct != null && ct.IsEmpty) {
                                ct.clear();
                                nav.teleport(p, ct, null, null, false, 0.0);
                                placed = true;
                            }
                        }
                    }
                }
            }
            return;
        }

        local eMinX = 999, eMaxX = -1;
        for (local i = 0; i < n; ++i) {
            if (eList[i].isPlacedOnMap()) {
                local ex = eList[i].getTile().SquareCoords.X;
                if (ex < eMinX) eMinX = ex;
                if (ex > eMaxX) eMaxX = ex;
            }
        }
        local targetMinX = ::Math.max(19, (mapSize.X / 2) + 3);
        local shiftX = (eMinX < targetMinX) ? ::Math.min(targetMinX - eMinX, (mapSize.X - 3) - eMaxX) : 0;
        if (shiftX > 0) {
            local eOrder = [];
            for (local i = 0; i < n; ++i) {
                if (eList[i].isPlacedOnMap())
                    eOrder.push({ Idx = i, X = eList[i].getTile().SquareCoords.X, Y = eList[i].getTile().SquareCoords.Y });
            }
            eOrder.sort(function(a, b) { return b.X <=> a.X; });
            foreach (it in eOrder) {
                local e = eList[it.Idx];
                local nx = ::Math.min(mapSize.X - 3, it.X + shiftX);
                local dest = ::Tactical.getTileSquare(nx, it.Y);
                if (dest != null && dest.IsEmpty) {
                    dest.clear();
                    nav.teleport(e, dest, null, null, false, 0.0);
                }
            }
        }
        local mirrorSumX = ((mapSize.X - 2) % 2 == 0) ? (mapSize.X - 2) : (mapSize.X - 1);
        for (local i = 0; i < n; ++i) {
            local p = pList[i];
            local e = eList[i];
            if (!p.isPlacedOnMap() || !e.isPlacedOnMap()) continue;
            local et = e.getTile();
            local mx = ::Math.max(2, ::Math.min(mapSize.X - 3, mirrorSumX - et.SquareCoords.X));
            local my = ::Math.max(2, ::Math.min(mapSize.Y - 3, et.SquareCoords.Y));
            local dest = ::Tactical.getTileSquare(mx, my);
            if (dest != null && dest.IsEmpty) {
                dest.clear();
                nav.teleport(p, dest, null, null, false, 0.0);
                continue;
            }
            local placed = false;
            for (local rad = 1; rad <= 4 && !placed; ++rad) {
                for (local dx = -rad; dx <= rad && !placed; ++dx) {
                    for (local dy = -rad; dy <= rad && !placed; ++dy) {
                        local cx = mx + dx, cy = my + dy;
                        if (cx < 2 || cx >= mapSize.X - 2 || cy < 2 || cy >= mapSize.Y - 2) continue;
                        local ct = ::Tactical.getTileSquare(cx, cy);
                        if (ct != null && ct.IsEmpty) {
                            ct.clear();
                            nav.teleport(p, ct, null, null, false, 0.0);
                            placed = true;
                        }
                    }
                }
            }
        }
    }

    local function serializeItem(it) {
        if (it == null) return null;
        local d = {
            id = "", script = "", name = "", slot = -1, blockedSlot = -1,
            isMelee = false, isRanged = false, is2H = false, isShield = false, isTool = false,
            isThrow = false, isBow = false, isXbow = false, isFirearm = false,
            wepTypes = [],
            cond = 0, condMax = 0, stamMod = 0,
            dmgMin = 0, dmgMax = 0, armMult = 1.0, dirMult = 0.25,
            headChance = 0, accAdd = 0, shieldDmg = 0,
            mdef = 0, rdef = 0, rMin = 1, rMax = 1,
            ammo = 0, ammoMax = 0, ammoType = -1, isLoaded = true,
            reach = 0, val = 0
        };
        try { d.id = it.getID(); } catch (e) {}
        try { d.script = ::IO.scriptFilenameByHash(it.ClassNameHash); } catch (e) {}
        try { d.name = it.getName(); } catch (e) {}
        try { d.slot = it.getSlotType(); } catch (e) {}
        try { d.blockedSlot = it.getBlockedSlotType(); } catch (e) {}
        try { d.isMelee = it.isItemType(::Const.Items.ItemType.MeleeWeapon); } catch (e) {}
        try { d.isRanged = it.isItemType(::Const.Items.ItemType.RangedWeapon); } catch (e) {}
        try { d.is2H = it.isItemType(::Const.Items.ItemType.TwoHanded); } catch (e) {}
        try { d.isShield = it.isItemType(::Const.Items.ItemType.Shield); } catch (e) {}
        try { d.isTool = it.isItemType(::Const.Items.ItemType.Tool); } catch (e) {}
        try { d.isThrow = it.isWeaponType(::Const.Items.WeaponType.Throwing) || (d.isRanged && it.isItemType(::Const.Items.ItemType.Ammo)); } catch (e) {}
        try { d.isBow = it.isWeaponType(::Const.Items.WeaponType.Bow); } catch (e) {}
        try { d.isXbow = it.isWeaponType(::Const.Items.WeaponType.Crossbow); } catch (e) {}
        try { d.isFirearm = it.isWeaponType(::Const.Items.WeaponType.Firearm); } catch (e) {}
        foreach (wn in ["Axe", "Bow", "Cleaver", "Crossbow", "Dagger", "Firearm", "Flail", "Hammer", "Mace", "Musical", "Polearm", "Sling", "Spear", "Staff", "Sword", "Throwing"]) {
            try {
                if ((wn in ::Const.Items.WeaponType) && it.isWeaponType(::Const.Items.WeaponType[wn]))
                    d.wepTypes.push(wn);
            } catch (e) {}
        }
        try { d.cond = it.getCondition().tointeger(); } catch (e) { try { d.cond = it.m.Condition.tointeger(); } catch (e2) {} }
        try { d.condMax = it.getConditionMax().tointeger(); } catch (e) { try { d.condMax = it.m.ConditionMax.tointeger(); } catch (e2) {} }
        try { d.stamMod = it.getStaminaModifier(); } catch (e) { try { d.stamMod = it.m.StaminaModifier; } catch (e2) {} }
        try { d.dmgMin = it.m.RegularDamage; d.dmgMax = it.m.RegularDamageMax; } catch (e) {}
        try { d.armMult = it.m.ArmorDamageMult; } catch (e) {}
        try { d.dirMult = it.m.DirectDamageMult; } catch (e) {}
        try { d.headChance = it.m.ChanceToHitHead; } catch (e) {}
        try { d.accAdd = it.m.AdditionalAccuracy; } catch (e) {}
        try { d.shieldDmg = it.m.ShieldDamage; } catch (e) {}
        try { d.mdef = it.getMeleeDefense(); } catch (e) { try { d.mdef = it.m.MeleeDefense; } catch (e2) {} }
        try { d.rdef = it.getRangedDefense(); } catch (e) { try { d.rdef = it.m.RangedDefense; } catch (e2) {} }
        try { d.rMin = it.getRangeMin(); } catch (e) { try { d.rMin = it.m.RangeMin; } catch (e2) {} }
        try { d.rMax = it.getRangeMax(); } catch (e) { try { d.rMax = it.m.RangeMax; } catch (e2) {} }
        try { d.ammo = it.getAmmo(); d.ammoMax = it.getAmmoMax(); } catch (e) {}
        try { d.ammoType = it.getAmmoType(); } catch (e) {}
        try { if ("isLoaded" in it) d.isLoaded = it.isLoaded(); } catch (e) {}
        try { d.reach = it.getReach(); } catch (e) { try { d.reach = it.m.Reach; } catch (e2) {} }
        try { d.val = it.getValue(); } catch (e) {}
        return d;
    }

    local function serializeSkill(sk) {
        local s = {
            id = sk.getID(),
            cls = sk.ClassName,
            ap = 0, fat = 0, bFat = -1, fMult = 1.0, fatAdj = 0, minR = 0, maxR = 1, maxLvl = 1,
            isAtk = false, isRanged = false, isAOE = false,
            isWep = false, isTargeted = true,
            dirMult = 0.0, hitBonus = 0, hitPerTile = 0,
            shieldRel = true, swRel = true, spwRel = true, ignRip = false,
            freeUses = 0, remUses = -1, scourge = false, used = false
        };
        try { s.isAtk = sk.isAttack(); } catch (e) {}
        try { s.isRanged = sk.isRanged(); } catch (e) {}
        try { s.isAOE = sk.isAOE(); } catch (e) {}
        try { s.isTargeted = sk.isTargeted(); } catch (e) {}
        try { s.ap = sk.getActionPointCost(); } catch (e) {}
        try { s.fat = sk.getFatigueCost(); } catch (e) {}
        try { s.bFat = sk.m.FatigueCost; } catch (e) {}
        try { s.fMult = sk.m.FatigueCostMult; } catch (e) {}
        try { s.fatAdj = sk.getContainer().getActor().getCurrentProperties().FatigueOnSkillUse; } catch (e) {}
        try { s.minR = sk.getMinRange(); } catch (e) {}
        try { s.maxR = sk.getMaxRange(); } catch (e) {}
        try { s.maxLvl = sk.getMaxLevelDifference(); } catch (e) {}
        try { s.isWep = sk.m.IsWeaponSkill; } catch (e) {}
        try { s.dirMult = sk.m.DirectDamageMult; } catch (e) {}
        try { s.hitBonus = sk.m.HitChanceBonus; } catch (e) {}
        try { s.hitPerTile = sk.m.HitChanceAdditionalWithEachTile; } catch (e) {}
        try { s.shieldRel = sk.m.IsShieldRelevant; } catch (e) {}
        try { s.swRel = sk.m.IsShieldwallRelevant; } catch (e) {}
        try { s.spwRel = sk.isSpearwallRelevant(); } catch (e) {}
        try { s.ignRip = sk.isIgnoringRiposte(); } catch (e) {}
        try { s.freeUses = sk.getFreeUses() - sk.m.FreeUsed; } catch (e) {}
        try { s.remUses = sk.m.RemainingUses; } catch (e) {}
        try { s.scourge = sk.m.Scourge; } catch (e) {}
        if (s.id == "actives.pale_weaken")
            s.used = sk.m.Used;
        return s;
    }

    local function serializeActor(a, origAgentCls = "") {
        local cp = a.getCurrentProperties();
        local bp = a.m.BaseProperties;
        local t = a.getTile();
        local itm = a.getItems();
        local skc = a.getSkills();

        local flags = [];
        foreach (fl in ["undead", "skeleton", "zombie_minion", "goblin", "orc", "human", "ghoul", "vampire", "ghost", "PaleRaised", "bgp_necro_minion", "bgp_eternal_guard", "PaleFormationSummon"]) {
            try { if (a.getFlags().has(fl)) flags.push(fl); } catch (e) {}
        }
        local isChief = false;
        local isPaleUndead = false;
        local isSoulbound = false;
        local paleLeader = 0;
        local paleLimitBreak = 0;
        try {
            if ("PaleSovereign" in ::getroottable()) {
                local S = ::PaleSovereign;
                isChief = S.isChief(a);
                isPaleUndead = S.isUndead(a);
                if ("isSoulbound" in S) isSoulbound = S.isSoulbound(a);
                if ("leaderAura" in S && isPaleUndead) paleLeader = S.leaderAura(a);
                if ("limitBreaks" in S && isPaleUndead) paleLimitBreak = S.limitBreaks(a);
            }
        } catch (e) {}
        if (isChief) flags.push("isChief");
        if (isPaleUndead) flags.push("pale_perm_undead");
        if (isSoulbound) flags.push("pale_soulbound");

        local lvVal = 1;
        try { lvVal = a.getLevel(); } catch (e) {}

        local perks = [];
        local effects = [];
        local actives = [];
        foreach (sk in skc.m.Skills) {
            if (sk == null || sk.isGarbage()) continue;
            local sid = sk.getID();
            if (sk.isActive()) {
                if (!sk.isHidden())
                    actives.push(serializeSkill(sk));
            } else if (sk.isType(::Const.SkillType.Perk)) {
                perks.push(sid);
            } else if (sk.isType(::Const.SkillType.StatusEffect) || sk.isType(::Const.SkillType.Racial) || sk.isType(::Const.SkillType.Trait)) {
                effects.push(sid);
            }
        }

        local wkTurns = 0, wkPenalty = 0, preyT = 0;
        local wk = skc.getSkillByID("effects.pale_weaken");
        if (wk != null) { wkTurns = wk.m.Turns; wkPenalty = wk.m.Penalty; }
        local prey = skc.getSkillByID("effects.pale_prey");
        if (prey != null) preyT = prey.m.Turns;

        local bagArr = [];
        if (itm != null) {
            foreach (bi in itm.getAllItemsAtSlot(::Const.ItemSlot.Bag)) {
                if (bi != null) bagArr.push(serializeItem(bi));
            }
        }

        local ag = a.getAIAgent();
        local agCls = origAgentCls != "" ? origAgentCls : (ag != null ? ag.ClassName : "player_agent");
        local agProps = {
            cls = agCls,
            flankMult = 1.0,
            multiOppMult = 1.0,
            formMult = 1.0,
            defMult = 1.0,
            preferWait = false,
            preferCareful = false,
            rangedTgtMult = 1.0
        };
        if (ag != null && "m" in ag && "Properties" in ag.m) {
            local ap = ag.m.Properties;
            try { agProps.flankMult = ap.EngageFlankingMult; } catch (e) {}
            try { agProps.multiOppMult = ap.EngageTargetMultipleOpponentsMult; } catch (e) {}
            try { agProps.formMult = ap.OverallFormationMult; } catch (e) {}
            try { agProps.defMult = ap.OverallDefensivenessMult; } catch (e) {}
            try { agProps.preferWait = ap.PreferWait; } catch (e) {}
            try { agProps.preferCareful = ap.PreferCarefulEngage; } catch (e) {}
            try { agProps.rangedTgtMult = ap.EngageTargetArmedWithRangedWeaponMult; } catch (e) {}
        }

        local apCosts = [];
        local fatCosts = [];
        try { foreach (v in a.m.ActionPointCosts) apCosts.push(v); } catch (e) { try { foreach (v in a.getActionPointCosts()) apCosts.push(v); } catch (e2) {} }
        try { foreach (v in a.m.FatigueCosts) fatCosts.push(v); } catch (e) { try { foreach (v in a.getFatigueCosts()) fatCosts.push(v); } catch (e2) {} }

        local fatRecVal = 15, visionVal = 7, idealRangeVal = 1, lvlAPVal = 1, lvlFatVal = 4, maxTravVal = 1, maxMoraleVal = 4, xpVal = 200;
        try { fatRecVal = cp.getFatigueRecoveryRate(); } catch (e) { try { fatRecVal = ::Math.floor(cp.FatigueRecoveryRate * cp.FatigueRecoveryRateMult); } catch (e2) {} }
        try { visionVal = cp.getVision(); } catch (e) {}
        try { idealRangeVal = a.getIdealRange(); } catch (e) {}
        try { lvlAPVal = a.m.LevelActionPointCost; } catch (e) { try { lvlAPVal = a.getLevelActionPointCost(); } catch (e2) {} }
        try { lvlFatVal = a.m.LevelFatigueCost; } catch (e) { try { lvlFatVal = a.getLevelFatigueCost(); } catch (e2) {} }
        try { maxTravVal = a.m.MaxTraversibleLevels; } catch (e) { try { maxTravVal = a.getMaxTraversibleLevels(); } catch (e2) {} }
        try { maxMoraleVal = a.m.MaxMoraleState; } catch (e) {}
        try { xpVal = a.getXPValue(); } catch (e) {}

        local reachVal = 2, offRI = 0, defRI = 0, bonusRA = 0, affReach = true;
        local surrB = 5, surrD = 0;
        local dirMeleeAdd = 0.0, dirRangedAdd = 0.0;
        try { reachVal = cp.getReach(); } catch (e) {}
        try { offRI = cp.OffensiveReachIgnore; } catch (e) {}
        try { defRI = cp.DefensiveReachIgnore; } catch (e) {}
        try { bonusRA = cp.BonusPerReachAdvantage; } catch (e) {}
        try { affReach = cp.IsAffectedByReach; } catch (e) {}
        try { surrB = cp.SurroundedBonus * cp.SurroundedBonusMult; } catch (e) {}
        try { surrD = cp.SurroundedDefense; } catch (e) {}
        try { dirMeleeAdd = cp.DamageDirectMeleeAdd; } catch (e) {}
        try { dirRangedAdd = cp.DamageDirectRangedAdd; } catch (e) {}

        local slotIdx = -1;
        try { if ("MirrorSlot" in a.m) slotIdx = a.m.MirrorSlot; else slotIdx = a.getPlaceInFormation(); } catch (e) {}

        local nimbleChance = 1.0;
        local nmbSk = skc.getSkillByID("perk.nimble");
        if (nmbSk != null) {
            try { nimbleChance = nmbSk.getChance(); } catch (e) { nimbleChance = 0.45; }
        }

        local willVal = 0;
        try { willVal = ::BGP.Necro.getWill(a); } catch (e) {}
        local isVis = true;
        try { isVis = (t != null && t.IsVisibleForPlayer && !a.isHiddenToPlayer()); } catch (e) {}

        return {
            id = a.getID(),
            vis = isVis,
            slot = slotIdx,
            faction = a.getFaction(),
            side = a.isAlliedWith(::Const.Faction.Player) ? "P" : "E",
            name = a.getName(),
            cls = a.ClassName,
            x = t != null ? t.SquareCoords.X : -1,
            y = t != null ? t.SquareCoords.Y : -1,
            xp = xpVal,
            morale = a.getMoraleState(),
            maxMorale = maxMoraleVal,
            hp = a.getHitpoints(),
            hpMax = a.getHitpointsMax(),
            ap = a.getActionPoints(),
            apMax = a.getActionPointsMax(),
            fat = a.getFatigue(),
            fatMax = a.getFatigueMax(),
            fatRec = fatRecVal,
            vision = visionVal,
            idealRange = idealRangeVal,
            apCosts = apCosts,
            fatCosts = fatCosts,
            lvlAP = lvlAPVal,
            lvlFat = lvlFatVal,
            maxTravLvl = maxTravVal,
            flags = flags,
            level = lvVal,
            paleLeader = paleLeader,
            paleLimitBreak = paleLimitBreak,
            will = willVal,
            nimbleMult = nimbleChance,
            baseProps = {
                msk = bp.MeleeSkill, rsk = bp.RangedSkill,
                mdef = bp.MeleeDefense, rdef = bp.RangedDefense,
                brav = bp.Bravery, init = bp.Initiative,
                headArm = bp.Armor[::Const.BodyPart.Head],
                bodyArm = bp.Armor[::Const.BodyPart.Body],
                headArmMax = bp.ArmorMax[::Const.BodyPart.Head],
                bodyArmMax = bp.ArmorMax[::Const.BodyPart.Body]
            },
            props = {
                msk = cp.getMeleeSkill(), rsk = cp.getRangedSkill(),
                mdef = cp.getMeleeDefense(), rdef = cp.getRangedDefense(),
                brav = cp.getBravery(), init = a.getInitiative(),
                dmgMin = cp.DamageRegularMin, dmgMax = cp.DamageRegularMax,
                dmgRegMult = cp.DamageRegularMult, dmgArmMult = cp.DamageArmorMult,
                dmgTotMult = cp.DamageTotalMult, meleeMult = cp.MeleeDamageMult, rangedMult = cp.RangedDamageMult,
                dirMult = cp.DamageDirectMult, dirAdd = cp.DamageDirectAdd,
                dirMeleeAdd = dirMeleeAdd, dirRangedAdd = dirRangedAdd,
                headChance = cp.getHitchance(::Const.BodyPart.Head),
                headMult = cp.DamageAgainstMult[::Const.BodyPart.Head],
                fatDealtMult = cp.FatigueDealtPerHitMult,
                reach = reachVal, offRI = offRI, defRI = defRI, bonusRA = bonusRA, affReach = affReach,
                surrBonus = surrB, surrDef = surrD,
                recvTot = cp.DamageReceivedTotalMult, recvReg = cp.DamageReceivedRegularMult,
                recvArm = cp.DamageReceivedArmorMult, recvMelee = cp.DamageReceivedMeleeMult, recvRanged = cp.DamageReceivedRangedMult,
                rerollDef = cp.RerollDefenseChance,
                immStun = cp.IsImmuneToStun, immRoot = cp.IsImmuneToRoot,
                immKB = cp.IsImmuneToKnockBackAndGrab, immDisarm = cp.IsImmuneToDisarm,
                immBleed = cp.IsImmuneToBleeding, immDaze = cp.IsImmuneToDaze,
                resAny = cp.IsResistantToAnyStatuses, resPhys = cp.IsResistantToPhysicalStatuses,
                affDying = cp.IsAffectedByDyingAllies, affFleeing = cp.IsAffectedByFleeingAllies,
                tgtAttr = cp.TargetAttractionMult, specShield = cp.IsSpecializedInShields
            },
            items = {
                main = itm != null ? serializeItem(itm.getItemAtSlot(::Const.ItemSlot.Mainhand)) : null,
                off = itm != null ? serializeItem(itm.getItemAtSlot(::Const.ItemSlot.Offhand)) : null,
                body = itm != null ? serializeItem(itm.getItemAtSlot(::Const.ItemSlot.Body)) : null,
                head = itm != null ? serializeItem(itm.getItemAtSlot(::Const.ItemSlot.Head)) : null,
                ammo = itm != null ? serializeItem(itm.getItemAtSlot(::Const.ItemSlot.Ammo)) : null,
                acc = itm != null ? serializeItem(itm.getItemAtSlot(::Const.ItemSlot.Accessory)) : null,
                bag = bagArr
            },
            perks = perks,
            effects = effects,
            round = ::Time.getRound(),
            wkTurns = wkTurns, wkPenalty = wkPenalty, preyT = preyT,
            paleCombat = ("BGP" in ::getroottable() && "Autopilot" in ::BGP
                && "capturePaleCombatState" in ::BGP.Autopilot.Frontline)
                ? ::BGP.Autopilot.Frontline.capturePaleCombatState(a) : {},
            skills = actives,
            agent = agProps
        };
    }

    local function serializeMap() {
        local sz = ::Tactical.getMapSize();
        local tiles = [];
        for (local x = 0; x < sz.X; ++x) {
            for (local y = 0; y < sz.Y; ++y) {
                local t = ::Tactical.getTileSquare(x, y);
                if (t == null) continue;
                local nb = [];
                for (local d = 0; d < 6; ++d) {
                    if (t.hasNextTile(d)) {
                        local nt = t.getNextTile(d);
                        nb.push([nt.SquareCoords.X, nt.SquareCoords.Y]);
                    } else {
                        nb.push([-1, -1]);
                    }
                }
                local blocked = (!t.IsEmpty && !t.IsOccupiedByActor);
                local blocksLos = false;
                try { blocksLos = !t.IsTransparent; } catch (e) { blocksLos = blocked && t.Level >= 2; }
                local hidesEnt = false;
                try { hidesEnt = t.IsHidingEntity; } catch (e) {}
                tiles.push([
                    x, y, t.Level, t.Type,
                    t.IsBadTerrain ? 1 : 0,
                    blocked ? 1 : 0,
                    blocksLos ? 1 : 0,
                    nb,
                    hidesEnt ? 1 : 0
                ]);
            }
        }
        local nightNow = (H.CurSpec != null && ("Night" in H.CurSpec) && H.CurSpec.Night);
        try { if (!::World.getTime().IsDaytime) nightNow = true; } catch (e) {}
        return { width = sz.X, height = sz.Y, isNight = nightNow, tiles = tiles };
    }

    local function serializeTemplatesIfNeeded() {
        // Capture summon & Lich King templates once when PaleSovereign is active on a valid empty tile
        local templates = {};
        try {
            if (!("PaleSovereign" in ::getroottable())) return templates;
            local S = ::PaleSovereign;
            local sz = ::Tactical.getMapSize();
            local testTile = null;
            for (local x = 1; x < sz.X - 1 && testTile == null; ++x) {
                for (local y = 1; y < sz.Y - 1 && testTile == null; ++y) {
                    local tt = ::Tactical.getTileSquare(x, y);
                    if (tt != null && tt.IsEmpty) testTile = tt;
                }
            }
            if (testTile == null) return templates;

            // Find Chief Mentor
            local chief = null;
            foreach (b in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player)) {
                if (b != null && !::MSU.isNull(b) && b.isAlive() && S.isChief(b)) { chief = b; break; }
            }
            if (chief != null) {
                local pet = S.mainPet();
                if (pet != null && "m" in pet) {
                    // Spawn temporary Lich King via pet item script / entity if possible, or read pet fields
                    local petInfo = {};
                    foreach (k, v in pet.m) {
                        local tv = typeof v;
                        if (tv == "integer" || tv == "float" || tv == "bool" || tv == "string")
                            petInfo[k] <- v;
                    }
                    templates.mainPetItem <- petInfo;
                }
                // Spawn temporary zombie, skeleton, and companion on testTile to snapshot exact runtime stats, then remove silently!
                foreach (pair in [
                    ["zombie", "actives.pale_summon_zombie", 6],
                    ["skeleton", "actives.pale_summon_skeleton", 2],
                    ["lich", "actives.unleash_companion", 1]
                ]) {
                    local sk = chief.getSkills().getSkillByID(pair[1]);
                    if (sk != null && testTile.IsEmpty) {
                        local origAP = chief.getActionPoints();
                        local origFat = chief.getFatigue();
                        local freeUsedBefore = -1;
                        try { freeUsedBefore = sk.m.FreeUsed; } catch (e) { freeUsedBefore = -1; }
                        local usedBefore = false;
                        try { usedBefore = sk.m.Used; } catch (e) { usedBefore = false; }
                        local poolArr = [];
                        local rollCount = pair[2];
                        for (local rIdx = 0; rIdx < rollCount; ++rIdx) {
                            if (!testTile.IsEmpty) testTile.clear();
                            local preIds = {};
                            foreach (u in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.PlayerAnimals))
                                if (u != null && !::MSU.isNull(u)) preIds[u.getID()] <- true;
                            if (pair[0] != "lich") {
                                try { sk.m.FreeUsed = 0; } catch (e) {}
                                try { sk.m.Used = false; } catch (e) {}
                            }
                            try {
                                sk.onUse(chief, testTile);
                            } catch (eUse) {}
                            foreach (u in clone ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.PlayerAnimals)) {
                                if (u != null && !::MSU.isNull(u) && !(u.getID() in preIds)) {
                                    u.getSkills().update();
                                    local serU = serializeActor(u, u.getAIAgent() != null ? u.getAIAgent().ClassName : "");
                                    poolArr.push(serU);
                                    try { u.removeFromMap(); } catch (eRem) { try { u.killSilently(); } catch (eK) {} }
                                }
                            }
                            testTile.clear();
                            chief.setActionPoints(origAP);
                            chief.setFatigue(origFat);
                        }
                        if (poolArr.len() > 0) {
                            templates[pair[0]] <- poolArr[0];
                            if (poolArr.len() > 1) templates[pair[0] + "_pool"] <- poolArr;
                        }
                        if (freeUsedBefore >= 0) { try { sk.m.FreeUsed = freeUsedBefore; } catch (e) {} }
                        try { sk.m.Used = usedBefore; } catch (e) {}
                        if (pair[0] == "lich" && pet != null) {
                            try { if ("Entity" in pet.m) pet.m.Entity = null; } catch (e) {}
                            try { if ("IsDeployed" in pet.m) pet.m.IsDeployed = false; } catch (e) {}
                        }
                    }
                }
                // Also capture non-Chief companion pets (e.g. armored warhound Drake, dreadwolf Throatripper)
                foreach (b in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player)) {
                    if (b == null || ::MSU.isNull(b) || !b.isAlive() || S.isChief(b)) continue;
                    local unl = b.getSkills().getSkillByID("actives.unleash_companion");
                    local acc = b.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
                    if (unl == null || acc == null || !testTile.IsEmpty) continue;
                    local accId = "";
                    try { accId = acc.getID(); } catch (e) {}
                    local tKey = (accId.find("wolf") != null) ? "dreadwolf" : "warhound";
                    if (tKey in templates) continue;
                    local preIds = {};
                    foreach (u in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.PlayerAnimals))
                        if (u != null && !::MSU.isNull(u)) preIds[u.getID()] <- true;
                    local origAP = b.getActionPoints();
                    local origFat = b.getFatigue();
                    try { unl.onUse(b, testTile); } catch (eUse) {}
                    foreach (u in clone ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.PlayerAnimals)) {
                        if (u != null && !::MSU.isNull(u) && !(u.getID() in preIds)) {
                            u.getSkills().update();
                            templates[tKey] <- serializeActor(u, u.getAIAgent() != null ? u.getAIAgent().ClassName : "");
                            try { u.removeFromMap(); } catch (eRem) { try { u.killSilently(); } catch (eK) {} }
                        }
                    }
                    testTile.clear();
                    b.setActionPoints(origAP);
                    b.setFatigue(origFat);
                }
            }
        } catch (e) {
            logH("TMPL_ERR " + e);
        }
        return templates;
    }

    local function performMirrorSetupAndDump() {
        H.Dumped = true;
        local spec = H.CurSpec;
        if (spec.Kind == "mirror") {
            // Remove any non-mirror save brothers / pets before Round 1 snapshot (exact match to ai_mirror_bench.py)
            foreach (fac in [::Const.Faction.Player, ::Const.Faction.PlayerAnimals]) {
                foreach (a in clone ::Tactical.Entities.getInstancesOfFaction(fac)) {
                    if (a == null || ::MSU.isNull(a)) continue;
                    if ("MirrorSide" in a.m) continue;
                    try { if (a.isPlacedOnMap()) a.removeFromMap(); } catch (err) {}
                    try { ::Tactical.TurnSequenceBar.removeEntity(a); } catch (err) {}
                }
            }

            local pBySlot = {}, eBySlot = {};
            local origAgents = {};
            foreach (a in clone ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Enemy)) {
                if (a == null || ::MSU.isNull(a) || !a.isAlive()) continue;
                if (!("MirrorSlot" in a.m) || !("MirrorSide" in a.m)) continue;
                local ag = a.getAIAgent();
                origAgents[a.getID()] <- (ag != null ? ag.ClassName : "military_melee_agent");
                if (a.m.MirrorSide == "P") pBySlot[a.m.MirrorSlot] <- a;
                else if (a.m.MirrorSide == "E") eBySlot[a.m.MirrorSlot] <- a;
            }

            local pList = [], eList = [];
            for (local s = 0; s < 32; ++s) {
                if ((s in pBySlot) && (s in eBySlot)) {
                    local p = pBySlot[s], e = eBySlot[s];
                    p.setFaction(::Const.Faction.Player);
                    pList.push(p);
                    eList.push(e);
                }
            }
            local nPair = pList.len();
            local useAuthGap = ("AuthenticGap" in spec) && spec.AuthenticGap;
            mirrorPositions(pList, eList, useAuthGap);
            for (local i = 0; i < nPair; ++i) syncMirrorActor(pList[i], eList[i]);
            for (local i = 0; i < nPair; ++i) {
                try { eList[i].m.CurrentProperties = clone eList[i].m.BaseProperties; } catch (err) {}
                try { pList[i].m.CurrentProperties = clone pList[i].m.BaseProperties; } catch (err) {}
            }
            for (local pass = 0; pass < 2; ++pass) {
                foreach (e in eList) { try { e.getSkills().update(); } catch (err) {} }
                foreach (p in pList) { try { p.getSkills().update(); } catch (err) {} }
            }
            foreach (p in pList) { try { p.updateVisibilityForFaction(); } catch (err) {} }
            foreach (e in eList) { try { e.updateVisibilityForFaction(); } catch (err) {} }
            for (local i = 0; i < nPair; ++i) {
                try {
                    pList[i].setHitpoints(eList[i].getHitpoints());
                    pList[i].setActionPoints(eList[i].getActionPoints());
                    pList[i].setFatigue(eList[i].getFatigue());
                    pList[i].m.MoraleState = eList[i].m.MoraleState;
                } catch (err) {}
            }

            // Verify SYNC_AUDIT mismatches == 0
            local mismatches = 0;
            for (local i = 0; i < nPair; ++i) {
                local p = pList[i], e = eList[i];
                local cp = p.getCurrentProperties(), ce = e.getCurrentProperties();
                if (p.getHitpoints() != e.getHitpoints()
                    || p.getArmor(::Const.BodyPart.Head) != e.getArmor(::Const.BodyPart.Head)
                    || p.getArmor(::Const.BodyPart.Body) != e.getArmor(::Const.BodyPart.Body)
                    || cp.getMeleeSkill() != ce.getMeleeSkill()
                    || cp.getRangedSkill() != ce.getRangedSkill()
                    || cp.getMeleeDefense() != ce.getMeleeDefense()
                    || cp.getRangedDefense() != ce.getRangedDefense()
                    || p.getInitiative() != e.getInitiative()
                    || cp.getBravery() != ce.getBravery()
                    || p.getFatigueMax() != e.getFatigueMax())
                    ++mismatches;
            }
            logH("MIRROR_SYNC camp=" + spec.Camp + " seed=" + spec.Seed + " terrain=" + spec.TerrainLabel + " p=" + pList.len() + " e=" + eList.len() + " mismatches=" + mismatches);

            local actors = [];
            for (local i = 0; i < nPair; ++i) {
                local eCls = eList[i].getAIAgent() != null ? eList[i].getAIAgent().ClassName : "military_melee_agent";
                actors.push(serializeActor(pList[i], eCls));
            }
            foreach (e in eList) {
                local eCls = e.getAIAgent() != null ? e.getAIAgent().ClassName : "military_melee_agent";
                actors.push(serializeActor(e, eCls));
            }
            local key = "mirror_" + spec.Camp + "_s" + spec.Seed + "_" + spec.TerrainLabel;
            emitJsonRecord(key, {
                key = key,
                kind = "mirror",
                camp = spec.Camp,
                seed = spec.Seed,
                trial = spec.Trial,
                terrain = spec.TerrainLabel,
                mismatches = mismatches,
                map = serializeMap(),
                actors = actors
            });
        } else {
            // Champion or Scourge save vs Noble20: serialize live actors FIRST before spawning temporary templates!
            local actors = [];
            foreach (fac in [::Const.Faction.Player, ::Const.Faction.PlayerAnimals, ::Const.Faction.Enemy]) {
                foreach (a in ::Tactical.Entities.getInstancesOfFaction(fac)) {
                    if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !a.isPlacedOnMap()) continue;
                    local agCls = a.getAIAgent() != null ? a.getAIAgent().ClassName : "";
                    actors.push(serializeActor(a, agCls));
                }
            }
            local corpsePool = 0;
            local oathVal = 0;
            try {
                if ("PaleSovereign" in ::getroottable() && ::PaleSovereign.isActive()) {
                    corpsePool = ::PaleSovereign.get("Reserve");
                    oathVal = ::PaleSovereign.oath();
                }
            } catch (e) {}
            local tmpl = (spec.Trial == 1) ? serializeTemplatesIfNeeded() : {};
            local gTag = ("GhostBranch" in spec && spec.GhostBranch != "") ? ("_" + spec.GhostBranch) : "";
            local key = spec.Kind + "_" + spec.Camp + gTag + "_s" + spec.Seed + "_" + spec.TerrainLabel;
            emitJsonRecord(key, {
                key = key,
                kind = spec.Kind,
                save = H.SaveStem,
                oath = oathVal,
                camp = spec.Camp,
                seed = spec.Seed,
                trial = spec.Trial,
                terrain = spec.TerrainLabel,
                corpsePool = corpsePool,
                templates = tmpl,
                map = serializeMap(),
                actors = actors
            });
        }

        // One-shot empirical probe of C++ `Tile.hasLineOfSightTo(targetTile, maxDist)` on elevated ground
        if (!H.LosProbed) {
            try {
                local szP = ::Tactical.getMapSize();
                for (local xh = 4; xh < szP.X - 4 && !H.LosProbed; ++xh) {
                    for (local yh = 4; yh < szP.Y - 4 && !H.LosProbed; ++yh) {
                        local th = ::Tactical.getTileSquare(xh, yh);
                        if (th == null || th.Level < 2 || !th.IsTransparent) continue;
                        for (local xl = 4; xl < szP.X - 4 && !H.LosProbed; ++xl) {
                            for (local yl = 4; yl < szP.Y - 4 && !H.LosProbed; ++yl) {
                                local tl = ::Tactical.getTileSquare(xl, yl);
                                if (tl == null || tl.Level > 0 || !tl.IsTransparent) continue;
                                local dP = th.getDistanceTo(tl);
                                if (dP == 6 && th.hasLineOfSightTo(tl, 6)) {
                                    H.LosProbed = true;
                                    logH("LOS_PROBE d=" + dP + " lH=" + th.Level + " lL=" + tl.Level
                                        + " los_v5=" + th.hasLineOfSightTo(tl, 5)
                                        + " los_v6=" + th.hasLineOfSightTo(tl, 6));
                                }
                            }
                        }
                    }
                }
            } catch (eProbe) {}
        }

        // Immediately terminate tactical combat cleanly (multi-pass for Goblin Wolfrider dismounted riders!)
        for (local pass = 0; pass < 3; ++pass) {
            foreach (a in clone ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Enemy)) {
                if (a != null && !::MSU.isNull(a) && a.isAlive() && !a.isDying() && a.isPlacedOnMap())
                    a.kill(null, null, ::Const.FatalityType.None, true);
            }
        }
    }

    local function buildQueue() {
        return [__QUEUE_ITEMS__];
    }

    local function launchCurrent(worldState) {
        local spec = H.Queue[H.CurIdx];
        H.CurSpec = spec;
        H.ActiveSeed = spec.Seed;
        H.CombatActive = true;
        H.Dumped = false;
        H.LeavingResult = false;
        disableBBFusionForBench();
        local isNightSpec = ("Night" in spec) && spec.Night;
        try { ::World.getTime().IsDaytime = !isNightSpec; } catch (eTime) {}

        if (spec.Kind == "mirror") {
            try {
                if ("PaleSovereign" in ::getroottable()) {
                    if (H.PaleWasActive == null) H.PaleWasActive = ::PaleSovereign.isActive;
                    ::PaleSovereign.isActive = function() { return false; };
                    ::PaleSovereign.Battle = null;
                }
            } catch (e) {}

            local props = worldState.getLocalCombatProperties(worldState.getPlayer().getPos());
            props.CombatID = "Snap_Mirror_" + spec.Camp + "_" + spec.Seed;
            if ("MapSeed" in spec && spec.MapSeed != 0) {
                try { props.MapSeed = spec.MapSeed; } catch (eMS) { props.MapSeed <- spec.MapSeed; }
            }
            props.IsAutoAssigningBases = false;
            props.IsAttackingLocation = false;
            props.LocationTemplate = null;
            props.TerrainTemplate = spec.Terrain;
            props.Entities = [];
            ::Math.seedRandom(H.ActiveSeed);
            local et = campTroops(spec.Camp);
            local pt = campTroops(spec.Camp);
            foreach (sideSpec in [{ Tag = "E", Troops = et }, { Tag = "P", Troops = pt }]) {
                foreach (idx, item in sideSpec.Troops) {
                    local e = clone item.Troop;
                    e.Faction <- ::Const.Faction.Enemy;
                    e.Variant <- 0;
                    local wantChamp = item.IsChamp;
                    local slotIdx = idx;
                    local sTag = sideSpec.Tag;
                    e.Callback <- function(_entity, _tag) {
                        try {
                            _entity.m.MirrorSlot <- slotIdx;
                            _entity.m.MirrorSide <- sTag;
                            if (wantChamp && !_entity.getSkills().hasSkill("racial.champion"))
                                _entity.makeMiniboss();
                        } catch (err) {}
                    };
                    props.Entities.push(e);
                }
            }
            worldState.startScriptedCombat(props, false, false, false);
        } else {
            // Restore PaleSovereign for AI_7_Champion / V180_Ghost_Test!
            try {
                if ("PaleSovereign" in ::getroottable() && H.PaleWasActive != null)
                    ::PaleSovereign.isActive = H.PaleWasActive;
            } catch (e) {}

            // Optional in-memory Ghost branch ascension slice (savegame on disk stays 100% read-only; reloaded next trial!)
            if ("GhostBranch" in spec && spec.GhostBranch != null && spec.GhostBranch != "") {
                try {
                    if ("PaleSovereign" in ::getroottable() && ::PaleSovereign.isActive()) {
                        local S = ::PaleSovereign;
                        local targetBr = spec.GhostBranch;
                        local ghostBro = null;
                        foreach (bro in ::World.getPlayerRoster().getAll()) {
                            if (bro == null || !bro.isAlive()) continue;
                            local bg = S.getUndeadBackground(bro);
                            if (bg != null && bg.m.PaleGhost) {
                                ghostBro = bro;
                                if (bg.m.PaleTier == 1) break;
                            }
                        }
                        if (ghostBro != null && (targetBr in S.TierBranches)) {
                            local prevFree = S.FreeTier;
                            S.FreeTier = true;
                            try {
                                local bgNow = S.getUndeadBackground(ghostBro);
                                local wantTier = S.TierBranches[targetBr].Tier;
                                if (bgNow != null && bgNow.m.PaleTier == 1 && wantTier == 3) {
                                    local midBr = targetBr == "mourning_banshee" ? "wailing_wraith"
                                        : (targetBr == "nether_reaper" ? "soul_reaver" : "frost_shade");
                                    S.tierPromote(ghostBro, midBr);
                                }
                                bgNow = S.getUndeadBackground(ghostBro);
                                if (bgNow != null && bgNow.m.PaleBranch != targetBr && bgNow.m.PaleTier < wantTier) {
                                    S.tierPromote(ghostBro, targetBr);
                                }
                            } catch (eGP) { logH("GHOST_PROMO_WARN " + eGP); }
                            S.FreeTier = prevFree;
                        }
                    }
                } catch (eGB) { logH("GHOST_SLICE_WARN " + eGB); }
            }

            local effCamp = spec.Camp;
            if ("AutoScaleGhost" in spec && spec.AutoScaleGhost) {
                try {
                    local pBros = ::World.getPlayerRoster().getAll();
                    local nPlaced = 0;
                    local sumLv = 0;
                    foreach (b0 in pBros) {
                        if (b0 != null && b0.isAlive() && b0.getPlaceInFormation() < 18) {
                            ++nPlaced;
                            sumLv += b0.getLevel();
                        }
                    }
                    local avgLv = nPlaced > 0 ? (sumLv.tofloat() / nPlaced.tofloat()) : 1.0;
                    if (nPlaced <= 9 || avgLv < 8.5) {
                        if (effCamp == "Nomad20") effCamp = "Nomad_S";
                        else if (effCamp == "Barbarian18") effCamp = "Barbarian_S";
                        else if (effCamp == "Ancient16") effCamp = "Ancient_S";
                    }
                    logH("GHOST_ROSTER nPlaced=" + nPlaced + " avgLv=" + avgLv + " camp=" + spec.Camp + "->" + effCamp);
                } catch (eAS) {}
            }

            local props = worldState.getLocalCombatProperties(worldState.getPlayer().getPos());
            props.CombatID = "Snap_" + spec.Kind + "_" + spec.Camp + "_" + spec.Seed;
            if ("MapSeed" in spec && spec.MapSeed != 0) {
                try { props.MapSeed = spec.MapSeed; } catch (eMS2) { props.MapSeed <- spec.MapSeed; }
            }
            props.IsAutoAssigningBases = false;
            props.TerrainTemplate = spec.Terrain;
            if ("Loc" in spec && spec.Loc != null && spec.Loc != "") {
                props.IsAttackingLocation = true;
                props.LocationTemplate = clone ::Const.Tactical.LocationTemplate;
                props.LocationTemplate.Template[0] = spec.Loc;
                props.LocationTemplate.Fortification = ("Fort" in spec && spec.Fort == "palisade")
                    ? ::Const.Tactical.FortificationType.Palisade
                    : ::Const.Tactical.FortificationType.None;
                props.LocationTemplate.CutDownTrees = true;
                props.LocationTemplate.OwnedByFaction = ::Const.Faction.Enemy;
            } else {
                props.IsAttackingLocation = false;
                props.LocationTemplate = null;
            }
            props.Entities = [];
            ::Math.seedRandom(H.ActiveSeed);
            foreach (item in campTroops(effCamp)) {
                local e = clone item.Troop;
                e.Faction <- ::Const.Faction.Enemy;
                e.Variant <- 0;
                local wantChamp = item.IsChamp;
                e.Callback <- function(_entity, _tag) {
                    try {
                        if (wantChamp && !_entity.getSkills().hasSkill("racial.champion"))
                            _entity.makeMiniboss();
                    } catch (err) {}
                };
                props.Entities.push(e);
            }
            worldState.startScriptedCombat(props, false, false, false);
        }
    }

    mod.hook("scripts/scenarios/world/pale_sovereign_scenario", function(q) {
        q.onCombatFinished = @(__original) function() { return true; };
    });

    mod.hook("scripts/states/main_menu_state", function(q) {
        q.onInit = @(__original) function() {
            __original();
            local self = this;
            ::Time.scheduleEvent(::TimeUnit.Real, 250, function(_tag) {
                local targetFile = null;
                foreach (meta in ::PersistenceManager.queryStorages()) {
                    local fn = meta.getFileName();
                    if (fn == H.SaveStem || fn == H.SaveStem + ".sav") {
                        targetFile = fn;
                        break;
                    }
                }
                if (targetFile == null) { logH("ERR_SAVE_NOT_FOUND"); logH("ALL_DONE"); return; }
                H.TargetFile = targetFile;
                H.Stage = 1;
                self.campaign_menu_module_onLoadPressed(targetFile);
            }, null);
        };
    });

    mod.hook("scripts/states/world_state", function(q) {
        q.autosave = @(__original) function() {};
        q.saveCampaign = @(__original) function(_f, _l = null) {};
        q.showGameFinishScreen = @(__original) function(_v) {};
        q.onDeserialize = @(__original) function(_in) {
            __original(_in);
            if (H.Stage == 4) H.ReloadReady = true;
        };
        q.onUpdate = @(__original) function() {
            __original();
            if (H.Done || H.CombatActive) return;
            if (this.m.WorldScreen == null || !this.m.WorldScreen.isVisible() || this.m.WorldScreen.isAnimating()) return;
            if (::LoadingScreen != null && (::LoadingScreen.isVisible() || ::LoadingScreen.isAnimating())) return;
            if (("State" in ::Tactical) && ::Tactical.State != null) return;
            if (this.m.CombatProperties != null) return;
            try { if (::MSU.Serialization.IsLoading) return; } catch (e) {}

            if (H.Stage == 1) {
                H.Stage = 2;
                H.Queue = buildQueue();
                H.CurIdx = 0;
                logH("SNAP_START count=" + H.Queue.len());
                launchCurrent(this);
            } else if (H.Stage == 3) {
                ++H.CurIdx;
                if (H.CurIdx >= H.Queue.len()) {
                    H.Done = true;
                    logH("ALL_DONE");
                    return;
                }
                H.Stage = 4;
                H.ReloadReady = false;
                this.loadCampaign(H.TargetFile);
            } else if (H.Stage == 4 && H.ReloadReady) {
                H.Stage = 2;
                H.ReloadReady = false;
                launchCurrent(this);
            }
        };
    });

    mod.hook("scripts/states/tactical_state", function(q) {
        q.isBattleEnded = @(__original) function() {
            if (H.CombatActive && !H.Dumped) return false;
            return __original();
        };
        q.initMap = @(__original) function() {
            local customMS = (H.CombatActive && H.CurSpec != null && ("MapSeed" in H.CurSpec) && H.CurSpec.MapSeed != 0) ? H.CurSpec.MapSeed : 0;
            local origRfSeed = null;
            if (customMS != 0) {
                try { this.m.StrategicProperties.MapSeed = customMS; } catch (eMS) {}
                try {
                    if ("Reforged" in ::getroottable() && "Math" in ::Reforged && "seedRandom" in ::Reforged.Math) {
                        origRfSeed = ::Reforged.Math.seedRandom;
                        ::Reforged.Math.seedRandom = function(...) { ::Math.seedRandom(customMS); };
                    }
                } catch (eRf) {}
                ::Math.seedRandom(customMS);
            } else if (H.CombatActive && H.ActiveSeed != null) {
                ::Math.seedRandom(H.ActiveSeed);
            }
            try {
                __original();
            } catch (errInit) {
                if (origRfSeed != null) ::Reforged.Math.seedRandom = origRfSeed;
                throw errInit;
            }
            if (origRfSeed != null) ::Reforged.Math.seedRandom = origRfSeed;
            if (H.CombatActive && H.ActiveSeed != null) ::Math.seedRandom(H.ActiveSeed + 10007);
        };
        q.onUpdate = @(__original) function() {
            __original();
            if (!H.CombatActive || this.isInLoadingScreen()) return;
            if (this.isBattleEnded()) {
                if (!H.LeavingResult && this.m.TacticalCombatResultScreen != null && this.m.TacticalCombatResultScreen.isVisible()) {
                    H.LeavingResult = true;
                    this.tactical_combat_result_screen_onLeavePressed();
                }
                return;
            }
            local active = ::Tactical.TurnSequenceBar.getActiveEntity();
            if (!H.Dumped && active != null) {
                performMirrorSetupAndDump();
            } else if (H.Dumped) {
                foreach (a in clone ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Enemy)) {
                    if (a != null && !::MSU.isNull(a) && a.isAlive() && !a.isDying() && a.isPlacedOnMap())
                        a.kill(null, null, ::Const.FatalityType.None, true);
                }
            }
        };
        q.onFinish = @(__original) function() {
            __original();
            if (H.CombatActive) { H.CombatActive = false; H.Stage = 3; }
        };
    });
});
'''


def build_queue_sq(seeds):
    items = []
    # 1. Exact Noble20 Mirror seeds (matching ai_mirror_bench.py: plains!)
    for idx, s in enumerate(seeds, 1):
        items.append(
            f'{{ Kind = "mirror", Camp = "Noble20", Trial = {idx}, Seed = {int(s)}, '
            f'Terrain = "tactical.plains", TerrainLabel = "plains" }}'
        )
    # 2. Exact AI_7_Champion vs Noble20 seeds (matching ai_bench_runner.py: odd=plains, even=hills!)
    for idx, s in enumerate(seeds, 1):
        terr = "tactical.plains" if (idx % 2 == 1) else "tactical.hills"
        lbl = "plains" if (idx % 2 == 1) else "hills"
        items.append(
            f'{{ Kind = "champ", Camp = "Noble20", Trial = {idx}, Seed = {int(s)}, '
            f'Terrain = "{terr}", TerrainLabel = "{lbl}" }}'
        )
    return ", ".join(items)


def parse_snapshots_from_log(raw_html: str):
    chunks = {}
    totals = {}
    errors = []
    syncs = []
    rows = raw_html.split('<div class="row')
    for row in rows[1:]:
        plain = re.sub(r"<[^>]+>", "", '<div class="row' + row)
        plain = plain.replace("&quot;", '"').replace("&amp;", "&").replace("&lt;", "<").replace("&gt;", ">")
        if "Script Error" in plain or "critical exception" in plain.lower() or "Failed to load script file" in plain:
            errors.append(" ".join(plain.split())[:280])
        m_sync = re.search(r"\[HBSNAP\] MIRROR_SYNC (.*)", plain)
        if m_sync:
            syncs.append(m_sync.group(1).strip())
        m_probe = re.search(r"\[HBSNAP\] LOS_PROBE (.*)", plain)
        if m_probe:
            syncs.append("LOS_PROBE " + m_probe.group(1).strip())
        m_data = re.search(r"\[HBSNAP\] DATA (\S+) (\d+)/(\d+) (.*)", plain)
        if m_data:
            key = m_data.group(1)
            seq = int(m_data.group(2))
            tot = int(m_data.group(3))
            payload = m_data.group(4).rstrip("\r\n")
            totals[key] = tot
            chunks.setdefault(key, {})[seq] = payload

    snapshots = {}
    for key, tot in totals.items():
        part_map = chunks.get(key, {})
        if len(part_map) != tot:
            raise RuntimeError(f"Incomplete snapshot {key}: got {len(part_map)}/{tot} chunks")
        joined = "".join(part_map[i] for i in range(1, tot + 1))
        snapshots[key] = json.loads(joined)
    return snapshots, syncs, errors


def _run_chunk(queue_sq_str, save_stem):
    nut_code = (
        SQUIRREL_EXPORTER
        .replace("__SAVE_STEM__", save_stem)
        .replace("__QUEUE_ITEMS__", queue_sq_str)
    )
    with zipfile.ZipFile(TMP_ZIP, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("scripts/!mods_preload/zzz_tmp_headless_snap.nut", nut_code.encode("utf-8"))
        zf.writestr("ui/mods/zzz_headless_fast_ui.js", build_fast_ui_js().encode("utf-8"))

    if LOG_PATH.exists():
        try:
            LOG_PATH.unlink()
        except OSError:
            pass

    launch_cmd = [str(ROOT / "bb-launcher-gog.exe"), "-kaesetoast", "-nosound"]
    launch_cwd = str(ROOT)

    subprocess.Popen(launch_cmd, cwd=launch_cwd)
    t0 = time.time()
    last_cap = t0
    seen_keys = set()
    while time.time() - t0 < 900:
        time.sleep(1.0)
        if LOG_PATH.exists():
            raw = LOG_PATH.read_text("utf-8", errors="replace")
            for m in re.finditer(r"\[HBSNAP\] DATA (\S+) 1/", raw):
                k = m.group(1)
                if k not in seen_keys:
                    seen_keys.add(k)
                    last_cap = time.time()
                    print(f"  captured snapshot: {k} ({time.time() - t0:.1f}s)", flush=True)
            if "[HBSNAP] ALL_DONE" in raw or ("zzz_tmp_headless_snap" in raw and "Failed to load script file" in raw) or "Script Error" in raw:
                break
        if time.time() - last_cap > 120:
            print(f"  [HBSNAP] stall watchdog triggered after {time.time() - last_cap:.1f}s idle", flush=True)
            break
    time.sleep(0.8)
    kill_game()
    time.sleep(2.0)
    if not LOG_PATH.exists():
        raise RuntimeError("log.html was not created!")
    return parse_snapshots_from_log(LOG_PATH.read_text("utf-8", errors="replace"))


def _camp_terrain_spec(camp: str, idx: int):
    if camp in ("Noble17", "Noble18", "Noble19", "Noble20", "Orc16", "Orc17", "Orc18"):
        terr = "tactical.plains" if (idx % 2 == 1) else "tactical.hills"
        lbl = "plains" if (idx % 2 == 1) else "hills"
        return terr, "", "", lbl
    if camp in ("Nomad20", "Nomad22", "Nomad24", "Southern18", "Southern19", "Southern20"):
        terr = "tactical.desert" if (idx % 2 == 1) else "tactical.hills_desert"
        lbl = "desert" if (idx % 2 == 1) else "hills_desert"
        return terr, "", "", lbl
    if camp in ("Barbarian16", "Barbarian18", "Beasts_Unhold6"):
        terr = "tactical.snow" if (idx % 2 == 1) else "tactical.hills_snow"
        lbl = "snow" if (idx % 2 == 1) else "hills_snow"
        return terr, "", "", lbl
    if camp == "Beasts_Spider16":
        terr = "tactical.forest" if (idx % 2 == 1) else "tactical.plains"
        lbl = "forest" if (idx % 2 == 1) else "plains"
        return terr, "", "", lbl
    if camp in ("Goblin22", "Goblin24"):
        # Rotate plains / mountain_camp / hills / mountain_camp so both Holdout and Train test open + Palisade!
        m = ((idx - 1) % 4) + 1
        if m == 1:
            return "tactical.plains", "", "", "plains"
        if m == 3:
            return "tactical.hills", "", "", "hills"
        return "tactical.mountain", "tactical.goblin_camp", "palisade", "mountain_camp"
    if camp in ("Necro_S", "Ancient_S"):
        m = ((idx - 1) % 4) + 1
        if m == 1:
            return "tactical.plains", "", "", "plains"
        if m == 2:
            return "tactical.tundra", "", "", "tundra"
        if m == 3:
            return "tactical.hills", "", "", "hills"
        return "tactical.forest", "", "", "forest"
    if camp == "Barbarian_S":
        m = ((idx - 1) % 4) + 1
        if m == 1:
            return "tactical.snow", "", "", "snow"
        if m == 2:
            return "tactical.hills_snow", "", "", "hills_snow"
        if m == 3:
            return "tactical.tundra", "", "", "tundra"
        return "tactical.hills_snow", "", "", "hills_snow"
    if camp in ("Goblin_S", "Orc_S", "Noble_S"):
        m = ((idx - 1) % 4) + 1
        if m == 1:
            return "tactical.plains", "", "", "plains"
        if m == 2:
            return "tactical.hills", "", "", "hills"
        if m == 3:
            return "tactical.forest", "", "", "forest"
        return "tactical.hills", "", "", "hills"
    if camp in ("Nomad_S", "Southern_S"):
        terr = "tactical.desert" if (idx % 2 == 1) else "tactical.hills_desert"
        lbl = "desert" if (idx % 2 == 1) else "hills_desert"
        return terr, "", "", lbl
    return "tactical.plains", "", "", "plains"


def export_snapshots(
    seeds,
    champ_save="AI_7_Champion",
    scourge_save="AI_7_Scourge",
    out_file=None,
    camps=None,
    include_mirror=True,
    mirror_camps=None,
    merge_base=None,
):
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    if out_file is None:
        out_file = OUT_DIR / "snapshots_multi_v2.json"
    if camps is None:
        camps = ["Noble17", "Orc16", "Necro18", "Ancient15", "Goblin22", "Nomad20", "Barbarian16", "Southern18"]
    if mirror_camps is None:
        mirror_camps = ["Noble17", "Nomad20", "Barbarian16"]

    save_hashes_before = hash_saves()
    orig_cfg = CONFIG_PATH.read_bytes() if CONFIG_PATH.exists() else None
    msu_path = SAVE_DIR / "MSU#mod_msu#ModSettings.sav"
    orig_msu = msu_path.read_bytes() if msu_path.exists() else None
    msu_upd_path = SAVE_DIR / "MSU#mod_msu#StoredModUpdates.sav"
    orig_msu_upd = msu_upd_path.read_bytes() if msu_upd_path.exists() else None
    kill_game()
    time.sleep(1.0)

    champ_items = []
    if include_mirror:
        for mcamp in mirror_camps:
            for idx, s in enumerate(seeds, 1):
                champ_items.append(
                    f'{{ Kind = "mirror", Camp = "{mcamp}", Trial = {idx}, Seed = {int(s)}, '
                    f'Terrain = "tactical.plains", TerrainLabel = "plains" }}'
                )
    t_counter = 0
    for camp in camps:
        for idx, s in enumerate(seeds, 1):
            t_counter += 1
            terr, loc, fort, lbl = _camp_terrain_spec(camp, idx)
            champ_items.append(
                f'{{ Kind = "champ", Camp = "{camp}", Trial = {t_counter}, Seed = {int(s)}, '
                f'Terrain = "{terr}", Loc = "{loc}", Fort = "{fort}", TerrainLabel = "{lbl}" }}'
            )

    scourge_items = []
    t_counter = 0
    for camp in camps:
        for idx, s in enumerate(seeds, 1):
            t_counter += 1
            terr, loc, fort, lbl = _camp_terrain_spec(camp, idx)
            scourge_items.append(
                f'{{ Kind = "scourge", Camp = "{camp}", Trial = {t_counter}, Seed = {int(s)}, '
                f'Terrain = "{terr}", Loc = "{loc}", Fort = "{fort}", TerrainLabel = "{lbl}" }}'
            )

    snapshots = {}
    syncs = []
    errors = []
    if merge_base is not None and pathlib.Path(merge_base).exists():
        base_json = json.loads(pathlib.Path(merge_base).read_text("utf-8"))
        snapshots.update(base_json.get("snapshots", {}))
        syncs.extend(base_json.get("sync_audits", []))
    try:
        patched_cfg = patch_config_low_res(orig_cfg)
        if patched_cfg is not None:
            CONFIG_PATH.write_bytes(patched_cfg)

        batch_sz = 10
        run_plan = []
        for st in range(0, len(champ_items), batch_sz):
            run_plan.append((champ_save, champ_items[st:st + batch_sz]))
        for st in range(0, len(scourge_items), batch_sz):
            run_plan.append((scourge_save, scourge_items[st:st + batch_sz]))

        for b_idx, (sv_stem, batch) in enumerate(run_plan, 1):
            print(
                f"--- Snapshot batch {b_idx}/{len(run_plan)} (save='{sv_stem}', {len(batch)} seeds) ---",
                flush=True,
            )
            sn, sy, er = _run_chunk(", ".join(batch), sv_stem)
            snapshots.update(sn)
            syncs.extend(sy)
            errors.extend(er)
            time.sleep(2.5)
    finally:
        kill_game()
        TMP_ZIP.unlink(missing_ok=True)
        restore_bytes(CONFIG_PATH, orig_cfg)
        if orig_msu is not None:
            restore_bytes(msu_path, orig_msu)
        if orig_msu_upd is not None:
            restore_bytes(msu_upd_path, orig_msu_upd)
        save_hashes_after = hash_saves()
        assert save_hashes_before == save_hashes_after, "Savegame hash changed!"

    # Propagate Trial-1 templates across all trials of the same kind (`champ` / `scourge` / `player1`) so every snapshot is self-contained
    shared_templates = {}
    for k, snap in snapshots.items():
        kd = snap.get("kind")
        if kd in ("champ", "scourge", "player1") and snap.get("templates"):
            shared_templates[kd] = snap["templates"]
    for k, snap in snapshots.items():
        kd = snap.get("kind")
        if kd in shared_templates and not snap.get("templates"):
            snap["templates"] = shared_templates[kd]

    payload = {
        "version": "2.0",
        "champ_save": champ_save,
        "scourge_save": scourge_save,
        "seeds": [int(s) for s in seeds],
        "count": len(snapshots),
        "sync_audits": syncs,
        "snapshots": snapshots,
    }
    out_file.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")
    print(f"Exported {len(snapshots)} snapshots to {out_file} ({out_file.stat().st_size / 1024:.1f} KB)")
    print(f"Script errors: {len(errors)}; Mirror SYNC_AUDITs: {len(syncs)}")
    for s in syncs:
        print(f"  SYNC: {s}")
    if errors:
        for e in errors[:5]:
            print(f"  ERR: {e}")
    return out_file, errors


def _map_geometry_md5(snap: dict) -> str:
    """Compute canonical MD5 of static terrain elevation + tile types + static obstacles."""
    tiles = snap["map"]["tiles"]
    canon = [[int(r[0]), int(r[1]), int(r[2]), int(r[3]), int(r[4]), int(r[5]), int(r[6])] for r in tiles]
    canon.sort()
    return hashlib.md5(json.dumps(canon, separators=(",", ":")).encode("utf-8")).hexdigest()


def export_blind_gen65(
    champ_save="AI_7_Champion",
    scourge_save="AI_7_Scourge",
    out_file=None,
    train_snap_file=None,
):
    """Export sealed zero-overlap Gen 65 blind test set (44 snapshots: 8 camps + mirrors + night/hills/palisade)."""
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    if out_file is None:
        out_file = OUT_DIR / "snapshots_blind_gen65.json"
    if train_snap_file is None:
        train_snap_file = OUT_DIR / "snapshots_multi_v2.json"

    camps = ["Noble17", "Orc16", "Necro18", "Ancient15", "Goblin22", "Nomad20", "Barbarian16", "Southern18"]
    mirror_camps = ["Noble17", "Nomad20", "Barbarian16"]
    blind_seeds = [2101, 2202]

    save_hashes_before = hash_saves()
    orig_cfg = CONFIG_PATH.read_bytes() if CONFIG_PATH.exists() else None
    msu_path = SAVE_DIR / "MSU#mod_msu#ModSettings.sav"
    orig_msu = msu_path.read_bytes() if msu_path.exists() else None
    msu_upd_path = SAVE_DIR / "MSU#mod_msu#StoredModUpdates.sav"
    orig_msu_upd = msu_upd_path.read_bytes() if msu_upd_path.exists() else None
    kill_game()
    time.sleep(1.0)

    def _mk_map_seed(tag_str: str) -> int:
        v = int(hashlib.sha256(tag_str.encode("utf-8")).hexdigest()[:8], 16) & 0x7FFFFFFF
        return max(100003, v)

    champ_items = []
    # 1. 3 Mirror camps x 2 seeds (with authentic 6-hex frontline spacing + hills on s2202)
    for mcamp in mirror_camps:
        for idx, s in enumerate(blind_seeds, 1):
            terr = "tactical.plains" if idx == 1 else ("tactical.hills_desert" if mcamp == "Nomad20" else "tactical.hills")
            lbl = "plains" if idx == 1 else ("hills_desert" if mcamp == "Nomad20" else "hills")
            ms = _mk_map_seed(f"blind65:mirror:{mcamp}:{s}:{lbl}")
            champ_items.append(
                f'{{ Kind = "mirror", Camp = "{mcamp}", Trial = {idx}, Seed = {int(s)}, MapSeed = {ms}, '
                f'AuthenticGap = true, Night = false, Terrain = "{terr}", TerrainLabel = "{lbl}" }}'
            )

    # 2. 8 Champion camps x 2 seeds (Trial=1 ensures templates are captured!)
    t_counter = 0
    for camp in camps:
        for idx, s in enumerate(blind_seeds, 1):
            t_counter += 1
            terr, loc, fort, lbl = _camp_terrain_spec(camp, idx)
            ms = _mk_map_seed(f"blind65:champ:{camp}:{s}:{lbl}")
            champ_items.append(
                f'{{ Kind = "champ", Camp = "{camp}", Trial = {t_counter}, Seed = {int(s)}, MapSeed = {ms}, '
                f'Night = false, Terrain = "{terr}", Loc = "{loc}", Fort = "{fort}", TerrainLabel = "{lbl}" }}'
            )

    # 3. Dedicated Night (-2 vision) & Hills-Occlusion specials on Champion / Mirror (seed 2303)
    for spec_d in [
        ("champ", "Nomad20", 2303, "tactical.hills_desert", "", "", "night_hills_desert", True, False),
        ("champ", "Goblin22", 2303, "tactical.mountain", "tactical.goblin_camp", "palisade", "night_mountain_camp", True, False),
        ("mirror", "Noble17", 2303, "tactical.hills", "", "", "night_hills", True, True),
        ("mirror", "Nomad20", 2303, "tactical.hills_desert", "", "", "hills_desert_occl", False, True),
    ]:
        kd, cp_n, sd, tr, lc, ft, lb, ng, ag = spec_d
        t_counter += 1
        ms = _mk_map_seed(f"blind65:{kd}:{cp_n}:{sd}:{lb}")
        champ_items.append(
            f'{{ Kind = "{kd}", Camp = "{cp_n}", Trial = {t_counter}, Seed = {sd}, MapSeed = {ms}, '
            f'AuthenticGap = {"true" if ag else "false"}, Night = {"true" if ng else "false"}, '
            f'Terrain = "{tr}", Loc = "{lc}", Fort = "{ft}", TerrainLabel = "{lb}" }}'
        )

    # 4. 8 Scourge camps x 2 seeds + 2 Night Scourge specials (Trial=1 captures Scourge templates!)
    scourge_items = []
    t_counter = 0
    for camp in camps:
        for idx, s in enumerate(blind_seeds, 1):
            t_counter += 1
            terr, loc, fort, lbl = _camp_terrain_spec(camp, idx)
            ms = _mk_map_seed(f"blind65:scourge:{camp}:{s}:{lbl}")
            scourge_items.append(
                f'{{ Kind = "scourge", Camp = "{camp}", Trial = {t_counter}, Seed = {int(s)}, MapSeed = {ms}, '
                f'Night = false, Terrain = "{terr}", Loc = "{loc}", Fort = "{fort}", TerrainLabel = "{lbl}" }}'
            )
    for cp_n, tr, lb in [
        ("Ancient15", "tactical.hills", "night_hills"),
        ("Necro18", "tactical.forest", "night_forest"),
    ]:
        t_counter += 1
        ms = _mk_map_seed(f"blind65:scourge:{cp_n}:2303:{lb}")
        scourge_items.append(
            f'{{ Kind = "scourge", Camp = "{cp_n}", Trial = {t_counter}, Seed = 2303, MapSeed = {ms}, '
            f'Night = true, Terrain = "{tr}", Loc = "", Fort = "", TerrainLabel = "{lb}" }}'
        )

    snapshots = {}
    syncs = []
    errors = []
    old_log = LOG_PATH.read_bytes() if LOG_PATH.exists() else None
    try:
        patched_cfg = patch_config_low_res(orig_cfg)
        if patched_cfg is not None:
            CONFIG_PATH.write_bytes(patched_cfg)

        batch_sz = 9
        run_plan = []
        for st in range(0, len(champ_items), batch_sz):
            run_plan.append((champ_save, champ_items[st : st + batch_sz]))
        for st in range(0, len(scourge_items), batch_sz):
            run_plan.append((scourge_save, scourge_items[st : st + batch_sz]))

        for b_idx, (sv_stem, batch) in enumerate(run_plan, 1):
            print(f"--- Blind65 Snapshot batch {b_idx}/{len(run_plan)} (save='{sv_stem}', {len(batch)} items) ---", flush=True)
            sn, sy, er = _run_chunk(", ".join(batch), sv_stem)
            snapshots.update(sn)
            syncs.extend(sy)
            errors.extend(er)
            time.sleep(2.0)
    finally:
        kill_game()
        TMP_ZIP.unlink(missing_ok=True)
        restore_bytes(LOG_PATH, old_log)
        restore_bytes(CONFIG_PATH, orig_cfg)
        if orig_msu is not None:
            restore_bytes(msu_path, orig_msu)
        if orig_msu_upd is not None:
            restore_bytes(msu_upd_path, orig_msu_upd)
        save_hashes_after = hash_saves()
        assert save_hashes_before == save_hashes_after, "Savegame hash changed during blind snapshot export!"

    shared_templates = {}
    for k, snap in snapshots.items():
        kd = snap.get("kind")
        if kd in ("champ", "scourge") and snap.get("templates"):
            shared_templates[kd] = snap["templates"]
    for k, snap in snapshots.items():
        kd = snap.get("kind")
        if kd in shared_templates and not snap.get("templates"):
            snap["templates"] = shared_templates[kd]

    # Mandatory Zero-Overlap Map MD5 Assertion vs Train+Holdout (`snapshots_multi_v2.json`)!
    train_md5s = set()
    if pathlib.Path(train_snap_file).exists():
        tr_data = json.loads(pathlib.Path(train_snap_file).read_text("utf-8"))
        train_md5s = {_map_geometry_md5(s) for s in tr_data.get("snapshots", {}).values()}
    blind_md5s = {_map_geometry_md5(s) for s in snapshots.values()}
    overlap = blind_md5s & train_md5s
    assert len(overlap) == 0, f"FATAL: Blind map MD5 overlap with Train/Holdout: {overlap}"
    night_cnt = sum(1 for s in snapshots.values() if s.get("map", {}).get("isNight"))
    bush_tiles_tot = sum(sum(int(r[8]) for r in s["map"]["tiles"] if len(r) > 8) for s in snapshots.values())

    payload = {
        "version": "2.1_blind_gen65",
        "sealed_blind": True,
        "champ_save": champ_save,
        "scourge_save": scourge_save,
        "seeds": [2101, 2202, 2303],
        "count": len(snapshots),
        "unique_map_md5_count": len(blind_md5s),
        "train_overlap_md5_count": len(overlap),
        "night_snapshot_count": night_cnt,
        "total_hiding_bush_tiles": bush_tiles_tot,
        "sync_audits": syncs,
        "snapshots": snapshots,
    }
    out_file.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")
    print(
        f"Exported {len(snapshots)} SEALED BLIND snapshots to {out_file} "
        f"(unique_maps={len(blind_md5s)}, train_overlap={len(overlap)}, night={night_cnt}, bush_tiles={bush_tiles_tot})"
    )
    print(f"Script errors: {len(errors)}; Syncs & Probes: {len(syncs)}")
    for s in syncs:
        print(f"  LOG: {s}")
    if errors:
        for e in errors[:5]:
            print(f"  ERR: {e}")
    assert len(errors) == 0, f"Script errors during blind export: {errors[:3]}"
    return out_file, errors


def export_blind_gen66(
    champ_save="AI_7_Champion",
    scourge_save="AI_7_Scourge",
    out_file=None,
    train_snap_file=None,
    prev_blind_file=None,
):
    """Export sealed zero-overlap Gen 66 blind test set (42 snapshots: formal 2 mirrors + 8 Champ + 8 Scourge + night/hills/palisade)."""
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    if out_file is None:
        out_file = OUT_DIR / "snapshots_blind_gen66.json"
    if train_snap_file is None:
        train_snap_file = OUT_DIR / "snapshots_multi_v2.json"
    if prev_blind_file is None:
        prev_blind_file = OUT_DIR / "snapshots_blind_gen65.json"

    camps = ["Noble17", "Orc16", "Necro18", "Ancient15", "Goblin22", "Nomad20", "Barbarian16", "Southern18"]
    mirror_camps = ["Noble17", "Nomad20"]
    blind_seeds = [3101, 3202]

    save_hashes_before = hash_saves()
    orig_cfg = CONFIG_PATH.read_bytes() if CONFIG_PATH.exists() else None
    msu_path = SAVE_DIR / "MSU#mod_msu#ModSettings.sav"
    orig_msu = msu_path.read_bytes() if msu_path.exists() else None
    msu_upd_path = SAVE_DIR / "MSU#mod_msu#StoredModUpdates.sav"
    orig_msu_upd = msu_upd_path.read_bytes() if msu_upd_path.exists() else None
    kill_game()
    time.sleep(1.0)

    def _mk_map_seed(tag_str: str) -> int:
        v = int(hashlib.sha256(tag_str.encode("utf-8")).hexdigest()[:8], 16) & 0x7FFFFFFF
        return max(100003, v)

    champ_items = []
    # 1. Formal 2 Mirror camps (Noble17, Nomad20) x 2 seeds (authentic 6-hex frontline spacing + hills on s3202)
    for mcamp in mirror_camps:
        for idx, s in enumerate(blind_seeds, 1):
            terr = "tactical.plains" if idx == 1 else ("tactical.hills_desert" if mcamp == "Nomad20" else "tactical.hills")
            lbl = "plains" if idx == 1 else ("hills_desert" if mcamp == "Nomad20" else "hills")
            ms = _mk_map_seed(f"blind66:mirror:{mcamp}:{s}:{lbl}")
            champ_items.append(
                f'{{ Kind = "mirror", Camp = "{mcamp}", Trial = {idx}, Seed = {int(s)}, MapSeed = {ms}, '
                f'AuthenticGap = true, Night = false, Terrain = "{terr}", TerrainLabel = "{lbl}" }}'
            )

    # 2. 8 Champion camps x 2 seeds (Trial=1 captures templates!)
    t_counter = 0
    for camp in camps:
        for idx, s in enumerate(blind_seeds, 1):
            t_counter += 1
            terr, loc, fort, lbl = _camp_terrain_spec(camp, idx)
            ms = _mk_map_seed(f"blind66:champ:{camp}:{s}:{lbl}")
            champ_items.append(
                f'{{ Kind = "champ", Camp = "{camp}", Trial = {t_counter}, Seed = {int(s)}, MapSeed = {ms}, '
                f'Night = false, Terrain = "{terr}", Loc = "{loc}", Fort = "{fort}", TerrainLabel = "{lbl}" }}'
            )

    # 3. Dedicated Night (-2 vision) & Hills-Occlusion specials on Champion / Mirror (seed 3303)
    for spec_d in [
        ("champ", "Nomad20", 3303, "tactical.hills_desert", "", "", "night_hills_desert", True, False),
        ("champ", "Goblin22", 3303, "tactical.mountain", "tactical.goblin_camp", "palisade", "night_mountain_camp", True, False),
        ("mirror", "Noble17", 3303, "tactical.hills", "", "", "night_hills", True, True),
        ("mirror", "Nomad20", 3303, "tactical.hills_desert", "", "", "hills_desert_occl", False, True),
    ]:
        kd, cp_n, sd, tr, lc, ft, lb, ng, ag = spec_d
        t_counter += 1
        ms = _mk_map_seed(f"blind66:{kd}:{cp_n}:{sd}:{lb}")
        champ_items.append(
            f'{{ Kind = "{kd}", Camp = "{cp_n}", Trial = {t_counter}, Seed = {sd}, MapSeed = {ms}, '
            f'AuthenticGap = {"true" if ag else "false"}, Night = {"true" if ng else "false"}, '
            f'Terrain = "{tr}", Loc = "{lc}", Fort = "{ft}", TerrainLabel = "{lb}" }}'
        )

    # 4. 8 Scourge camps x 2 seeds + 2 Night Scourge specials (Trial=1 captures Scourge templates!)
    scourge_items = []
    t_counter = 0
    for camp in camps:
        for idx, s in enumerate(blind_seeds, 1):
            t_counter += 1
            terr, loc, fort, lbl = _camp_terrain_spec(camp, idx)
            ms = _mk_map_seed(f"blind66:scourge:{camp}:{s}:{lbl}")
            scourge_items.append(
                f'{{ Kind = "scourge", Camp = "{camp}", Trial = {t_counter}, Seed = {int(s)}, MapSeed = {ms}, '
                f'Night = false, Terrain = "{terr}", Loc = "{loc}", Fort = "{fort}", TerrainLabel = "{lbl}" }}'
            )
    for cp_n, tr, lb in [
        ("Ancient15", "tactical.hills", "night_hills"),
        ("Necro18", "tactical.forest", "night_forest"),
    ]:
        t_counter += 1
        ms = _mk_map_seed(f"blind66:scourge:{cp_n}:3303:{lb}")
        scourge_items.append(
            f'{{ Kind = "scourge", Camp = "{cp_n}", Trial = {t_counter}, Seed = 3303, MapSeed = {ms}, '
            f'Night = true, Terrain = "{tr}", Loc = "", Fort = "", TerrainLabel = "{lb}" }}'
        )

    snapshots = {}
    syncs = []
    errors = []
    old_log = LOG_PATH.read_bytes() if LOG_PATH.exists() else None
    try:
        patched_cfg = patch_config_low_res(orig_cfg)
        if patched_cfg is not None:
            CONFIG_PATH.write_bytes(patched_cfg)

        batch_sz = 9
        run_plan = []
        for st in range(0, len(champ_items), batch_sz):
            run_plan.append((champ_save, champ_items[st : st + batch_sz]))
        for st in range(0, len(scourge_items), batch_sz):
            run_plan.append((scourge_save, scourge_items[st : st + batch_sz]))

        for b_idx, (sv_stem, batch) in enumerate(run_plan, 1):
            print(f"--- Blind66 Snapshot batch {b_idx}/{len(run_plan)} (save='{sv_stem}', {len(batch)} items) ---", flush=True)
            sn, sy, er = _run_chunk(", ".join(batch), sv_stem)
            snapshots.update(sn)
            syncs.extend(sy)
            errors.extend(er)
            time.sleep(2.0)
    finally:
        kill_game()
        TMP_ZIP.unlink(missing_ok=True)
        restore_bytes(LOG_PATH, old_log)
        restore_bytes(CONFIG_PATH, orig_cfg)
        if orig_msu is not None:
            restore_bytes(msu_path, orig_msu)
        if orig_msu_upd is not None:
            restore_bytes(msu_upd_path, orig_msu_upd)
        save_hashes_after = hash_saves()
        assert save_hashes_before == save_hashes_after, "Savegame hash changed during blind66 snapshot export!"

    shared_templates = {}
    for k, snap in snapshots.items():
        kd = snap.get("kind")
        if kd in ("champ", "scourge") and snap.get("templates"):
            shared_templates[kd] = snap["templates"]
    for k, snap in snapshots.items():
        kd = snap.get("kind")
        if kd in shared_templates and not snap.get("templates"):
            snap["templates"] = shared_templates[kd]

    # Mandatory Zero-Overlap Map MD5 Assertion vs Train+Holdout AND Gen 65 Blind Set!
    train_md5s = set()
    if pathlib.Path(train_snap_file).exists():
        tr_data = json.loads(pathlib.Path(train_snap_file).read_text("utf-8"))
        train_md5s = {_map_geometry_md5(s) for s in tr_data.get("snapshots", {}).values()}
    prev_blind_md5s = set()
    if pathlib.Path(prev_blind_file).exists():
        pb_data = json.loads(pathlib.Path(prev_blind_file).read_text("utf-8"))
        prev_blind_md5s = {_map_geometry_md5(s) for s in pb_data.get("snapshots", {}).values()}
    blind_md5s = {_map_geometry_md5(s) for s in snapshots.values()}
    overlap_tr = blind_md5s & train_md5s
    overlap_pb = blind_md5s & prev_blind_md5s
    assert len(overlap_tr) == 0, f"FATAL: Blind66 map MD5 overlap with Train/Holdout: {overlap_tr}"
    assert len(overlap_pb) == 0, f"FATAL: Blind66 map MD5 overlap with Blind65: {overlap_pb}"
    night_cnt = sum(1 for s in snapshots.values() if s.get("map", {}).get("isNight"))
    bush_tiles_tot = sum(sum(int(r[8]) for r in s["map"]["tiles"] if len(r) > 8) for s in snapshots.values())

    payload = {
        "version": "2.2_blind_gen66",
        "sealed_blind": True,
        "champ_save": champ_save,
        "scourge_save": scourge_save,
        "seeds": [3101, 3202, 3303],
        "count": len(snapshots),
        "unique_map_md5_count": len(blind_md5s),
        "train_overlap_md5_count": len(overlap_tr),
        "blind65_overlap_md5_count": len(overlap_pb),
        "night_snapshot_count": night_cnt,
        "total_hiding_bush_tiles": bush_tiles_tot,
        "sync_audits": syncs,
        "snapshots": snapshots,
    }
    out_file.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")
    print(
        f"Exported {len(snapshots)} SEALED BLIND GEN66 snapshots to {out_file} "
        f"(unique_maps={len(blind_md5s)}, train_overlap={len(overlap_tr)}, blind65_overlap={len(overlap_pb)}, night={night_cnt}, bush_tiles={bush_tiles_tot})"
    )
    print(f"Script errors: {len(errors)}; Syncs & Probes: {len(syncs)}")
    for s in syncs:
        print(f"  LOG: {s}")
    if errors:
        for e in errors[:5]:
            print(f"  ERR: {e}")
    assert len(errors) == 0, f"Script errors during blind66 export: {errors[:3]}"
    return out_file, errors


def export_blind_gen67(
    champ_save="AI_7_Champion",
    scourge_save="AI_7_Scourge",
    out_file=None,
    train_snap_file=None,
    prev_blind_files=None,
    gen_num=67,
    seed_base=4101,
    camps=None,
    mirror_camps=None,
):
    """Export sealed zero-overlap Gen 67+ blind test set (42 snapshots: formal 2 mirrors + 8 Champ + 8 Scourge + night/hills/palisade)."""
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    if out_file is None:
        out_file = OUT_DIR / f"snapshots_blind_gen{gen_num}.json"
    if train_snap_file is None:
        train_snap_file = OUT_DIR / ("snapshots_multi_v3.json" if gen_num >= 71 else "snapshots_multi_v2.json")
    if prev_blind_files is None:
        prev_blind_files = (
            [p for p in sorted(OUT_DIR.glob("snapshots_blind_gen*.json")) if p.resolve() != out_file.resolve()]
            + [
                OUT_DIR / "snapshots_multi_v2.json",
                OUT_DIR / "snapshots_multi_v3.json",
                OUT_DIR / "snapshots_early_v1.json",
                OUT_DIR / "snapshots_player1_v1.json",
                OUT_DIR / "snapshots_player1_v2.json",
                OUT_DIR / "snapshots_track_d.json",
                OUT_DIR / "snapshots_living_track_b_v1.json",
            ]
        )

    if camps is None:
        if gen_num >= 71:
            camps = ["Noble19", "Orc17", "Necro19", "Ancient16", "Goblin22", "Nomad20", "Barbarian18", "Southern19"]
        else:
            camps = ["Noble17", "Orc16", "Necro18", "Ancient15", "Goblin22", "Nomad20", "Barbarian16", "Southern18"]
    if mirror_camps is None:
        mirror_camps = ["Noble19", "Nomad20"] if gen_num >= 71 else ["Noble17", "Nomad20"]
    noble_c = mirror_camps[0]
    anc_c = "Ancient16" if "Ancient16" in camps else "Ancient15"
    nec_c = "Necro19" if "Necro19" in camps else "Necro18"
    s1, s2, s3 = seed_base, seed_base + 101, seed_base + 202
    blind_seeds = [s1, s2]
    tag_p = f"blind{gen_num}"

    save_hashes_before = hash_saves()
    orig_cfg = CONFIG_PATH.read_bytes() if CONFIG_PATH.exists() else None
    msu_path = SAVE_DIR / "MSU#mod_msu#ModSettings.sav"
    orig_msu = msu_path.read_bytes() if msu_path.exists() else None
    msu_upd_path = SAVE_DIR / "MSU#mod_msu#StoredModUpdates.sav"
    orig_msu_upd = msu_upd_path.read_bytes() if msu_upd_path.exists() else None
    kill_game()
    time.sleep(1.0)

    def _mk_map_seed(tag_str: str) -> int:
        v = int(hashlib.sha256(tag_str.encode("utf-8")).hexdigest()[:8], 16) & 0x7FFFFFFF
        return max(100003, v)

    champ_items = []
    for mcamp in mirror_camps:
        for idx, s in enumerate(blind_seeds, 1):
            terr = "tactical.plains" if idx == 1 else ("tactical.hills_desert" if mcamp == "Nomad20" else "tactical.hills")
            lbl = "plains" if idx == 1 else ("hills_desert" if mcamp == "Nomad20" else "hills")
            ms = _mk_map_seed(f"{tag_p}:mirror:{mcamp}:{s}:{lbl}")
            champ_items.append(
                f'{{ Kind = "mirror", Camp = "{mcamp}", Trial = {idx}, Seed = {int(s)}, MapSeed = {ms}, '
                f'AuthenticGap = true, Night = false, Terrain = "{terr}", TerrainLabel = "{lbl}" }}'
            )

    t_counter = 0
    for camp in camps:
        for idx, s in enumerate(blind_seeds, 1):
            t_counter += 1
            terr, loc, fort, lbl = _camp_terrain_spec(camp, idx)
            ms = _mk_map_seed(f"{tag_p}:champ:{camp}:{s}:{lbl}")
            champ_items.append(
                f'{{ Kind = "champ", Camp = "{camp}", Trial = {t_counter}, Seed = {int(s)}, MapSeed = {ms}, '
                f'Night = false, Terrain = "{terr}", Loc = "{loc}", Fort = "{fort}", TerrainLabel = "{lbl}" }}'
            )

    for spec_d in [
        ("champ", "Nomad20", s3, "tactical.hills_desert", "", "", "night_hills_desert", True, False),
        ("champ", "Goblin22", s3, "tactical.mountain", "tactical.goblin_camp", "palisade", "night_mountain_camp", True, False),
        ("mirror", noble_c, s3, "tactical.hills", "", "", "night_hills", True, True),
        ("mirror", "Nomad20", s3, "tactical.hills_desert", "", "", "hills_desert_occl", False, True),
    ]:
        kd, cp_n, sd, tr, lc, ft, lb, ng, ag = spec_d
        t_counter += 1
        ms = _mk_map_seed(f"{tag_p}:{kd}:{cp_n}:{sd}:{lb}")
        champ_items.append(
            f'{{ Kind = "{kd}", Camp = "{cp_n}", Trial = {t_counter}, Seed = {sd}, MapSeed = {ms}, '
            f'AuthenticGap = {"true" if ag else "false"}, Night = {"true" if ng else "false"}, '
            f'Terrain = "{tr}", Loc = "{lc}", Fort = "{ft}", TerrainLabel = "{lb}" }}'
        )

    scourge_items = []
    t_counter = 0
    for camp in camps:
        for idx, s in enumerate(blind_seeds, 1):
            t_counter += 1
            terr, loc, fort, lbl = _camp_terrain_spec(camp, idx)
            ms = _mk_map_seed(f"{tag_p}:scourge:{camp}:{s}:{lbl}")
            scourge_items.append(
                f'{{ Kind = "scourge", Camp = "{camp}", Trial = {t_counter}, Seed = {int(s)}, MapSeed = {ms}, '
                f'Night = false, Terrain = "{terr}", Loc = "{loc}", Fort = "{fort}", TerrainLabel = "{lbl}" }}'
            )
    for cp_n, tr, lb in [
        (anc_c, "tactical.hills", "night_hills"),
        (nec_c, "tactical.forest", "night_forest"),
    ]:
        t_counter += 1
        ms = _mk_map_seed(f"{tag_p}:scourge:{cp_n}:{s3}:{lb}")
        scourge_items.append(
            f'{{ Kind = "scourge", Camp = "{cp_n}", Trial = {t_counter}, Seed = {s3}, MapSeed = {ms}, '
            f'Night = true, Terrain = "{tr}", Loc = "", Fort = "", TerrainLabel = "{lb}" }}'
        )

    snapshots = {}
    syncs = []
    errors = []
    old_log = LOG_PATH.read_bytes() if LOG_PATH.exists() else None
    try:
        patched_cfg = patch_config_low_res(orig_cfg)
        if patched_cfg is not None:
            CONFIG_PATH.write_bytes(patched_cfg)

        batch_sz = 24
        run_plan = []
        for st in range(0, len(champ_items), batch_sz):
            run_plan.append((champ_save, champ_items[st : st + batch_sz]))
        for st in range(0, len(scourge_items), batch_sz):
            run_plan.append((scourge_save, scourge_items[st : st + batch_sz]))

        for b_idx, (sv_stem, batch) in enumerate(run_plan, 1):
            print(f"--- Blind{gen_num} Snapshot batch {b_idx}/{len(run_plan)} (save='{sv_stem}', {len(batch)} items) ---", flush=True)
            sn, sy, er = _run_chunk(", ".join(batch), sv_stem)
            snapshots.update(sn)
            syncs.extend(sy)
            errors.extend(er)
            time.sleep(2.0)
    finally:
        kill_game()
        TMP_ZIP.unlink(missing_ok=True)
        restore_bytes(LOG_PATH, old_log)
        restore_bytes(CONFIG_PATH, orig_cfg)
        if orig_msu is not None:
            restore_bytes(msu_path, orig_msu)
        if orig_msu_upd is not None:
            restore_bytes(msu_upd_path, orig_msu_upd)
        save_hashes_after = hash_saves()
        assert save_hashes_before == save_hashes_after, "Savegame hash changed during blind67 snapshot export!"

    shared_templates = {}
    for k, snap in snapshots.items():
        kd = snap.get("kind")
        if kd in ("champ", "scourge") and snap.get("templates"):
            shared_templates[kd] = snap["templates"]
    for k, snap in snapshots.items():
        kd = snap.get("kind")
        if kd in shared_templates and not snap.get("templates"):
            snap["templates"] = shared_templates[kd]

    # Mandatory Zero-Overlap Map MD5 Assertion vs Train+Holdout AND ALL prior blind sets (Blind65 + Blind66)!
    prior_md5s = set()
    for pf in [pathlib.Path(train_snap_file)] + [pathlib.Path(x) for x in prev_blind_files]:
        if pf.exists():
            d_p = json.loads(pf.read_text("utf-8"))
            prior_md5s |= {_map_geometry_md5(s) for s in d_p.get("snapshots", {}).values()}
    blind_md5s = {_map_geometry_md5(s) for s in snapshots.values()}
    overlap = blind_md5s & prior_md5s
    assert len(overlap) == 0, f"FATAL: Blind67 map MD5 overlap with prior datasets: {overlap}"
    night_cnt = sum(1 for s in snapshots.values() if s.get("map", {}).get("isNight"))
    bush_tiles_tot = sum(sum(int(r[8]) for r in s["map"]["tiles"] if len(r) > 8) for s in snapshots.values())

    payload = {
        "version": f"2.3_blind_gen{gen_num}",
        "sealed_blind": True,
        "champ_save": champ_save,
        "scourge_save": scourge_save,
        "seeds": [s1, s2, s3],
        "count": len(snapshots),
        "unique_map_md5_count": len(blind_md5s),
        "prior_overlap_md5_count": len(overlap),
        "night_snapshot_count": night_cnt,
        "total_hiding_bush_tiles": bush_tiles_tot,
        "sync_audits": syncs,
        "snapshots": snapshots,
    }
    out_file.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")
    print(
        f"Exported {len(snapshots)} SEALED BLIND GEN{gen_num} snapshots to {out_file} "
        f"(unique_maps={len(blind_md5s)}, prior_overlap={len(overlap)}, night={night_cnt}, bush_tiles={bush_tiles_tot})"
    )
    print(f"Script errors: {len(errors)}; Syncs & Probes: {len(syncs)}")
    for s in syncs:
        print(f"  LOG: {s}")
    if errors:
        for e in errors[:5]:
            print(f"  ERR: {e}")
    assert len(errors) == 0, f"Script errors during blind{gen_num} export: {errors[:3]}"
    return out_file, errors


def export_player_snapshots(
    save_stem: str,
    seeds,
    out_file: pathlib.Path,
    camps=None,
    kind_label: str = "player1",
    night_seeds=None,
):
    """Export read-only tactical snapshots for a single external player save (with strict SHA-256 save integrity check)."""
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    if camps is None:
        camps = ["Noble17", "Orc16", "Necro18", "Ancient15", "Goblin22", "Nomad20", "Barbarian16", "Southern18"]

    save_hashes_before = hash_saves()
    orig_cfg = CONFIG_PATH.read_bytes() if CONFIG_PATH.exists() else None
    msu_path = SAVE_DIR / "MSU#mod_msu#ModSettings.sav"
    orig_msu = msu_path.read_bytes() if msu_path.exists() else None
    msu_upd_path = SAVE_DIR / "MSU#mod_msu#StoredModUpdates.sav"
    orig_msu_upd = msu_upd_path.read_bytes() if msu_upd_path.exists() else None
    old_log = LOG_PATH.read_bytes() if LOG_PATH.exists() else None
    kill_game()
    time.sleep(1.0)

    def _mk_map_seed(tag_str: str) -> int:
        v = int(hashlib.sha256(tag_str.encode("utf-8")).hexdigest()[:8], 16) & 0x7FFFFFFF
        return max(100003, v)

    items = []
    t_counter = 0
    for camp in camps:
        for idx, s in enumerate(seeds, 1):
            t_counter += 1
            terr, loc, fort, lbl = _camp_terrain_spec(camp, idx)
            ms = _mk_map_seed(f"{kind_label}:{camp}:{s}:{lbl}")
            items.append(
                f'{{ Kind = "{kind_label}", Camp = "{camp}", Trial = {t_counter}, Seed = {int(s)}, MapSeed = {ms}, '
                f'Night = false, Terrain = "{terr}", Loc = "{loc}", Fort = "{fort}", TerrainLabel = "{lbl}" }}'
            )
    if night_seeds:
        for ns in night_seeds:
            for cp_n, tr, lc, ft, lb in [
                ("Nomad20", "tactical.hills_desert", "", "", "night_hills_desert"),
                ("Goblin22", "tactical.mountain", "tactical.goblin_camp", "palisade", "night_mountain_camp"),
            ]:
                t_counter += 1
                ms = _mk_map_seed(f"{kind_label}:{cp_n}:{ns}:{lb}")
                items.append(
                    f'{{ Kind = "{kind_label}", Camp = "{cp_n}", Trial = {t_counter}, Seed = {int(ns)}, MapSeed = {ms}, '
                    f'Night = true, Terrain = "{tr}", Loc = "{lc}", Fort = "{ft}", TerrainLabel = "{lb}" }}'
                )

    snapshots = {}
    syncs = []
    errors = []
    try:
        patched_cfg = patch_config_low_res(orig_cfg)
        if patched_cfg is not None:
            CONFIG_PATH.write_bytes(patched_cfg)

        batch_sz = 24
        run_plan = [items[st : st + batch_sz] for st in range(0, len(items), batch_sz)]
        for b_idx, batch in enumerate(run_plan, 1):
            print(
                f"--- Player Snapshot batch {b_idx}/{len(run_plan)} (save='{save_stem}', {len(batch)} seeds) ---",
                flush=True,
            )
            sn, sy, er = _run_chunk(", ".join(batch), save_stem)
            snapshots.update(sn)
            syncs.extend(sy)
            errors.extend(er)
            time.sleep(2.0)
    finally:
        kill_game()
        TMP_ZIP.unlink(missing_ok=True)
        restore_bytes(LOG_PATH, old_log)
        restore_bytes(CONFIG_PATH, orig_cfg)
        if orig_msu is not None:
            restore_bytes(msu_path, orig_msu)
        if orig_msu_upd is not None:
            restore_bytes(msu_upd_path, orig_msu_upd)
        save_hashes_after = hash_saves()
        assert save_hashes_before == save_hashes_after, "FATAL: Savegame hash changed during player snapshot export!"

    # Propagate Trial-1 templates across all snapshots of this kind
    shared_tmpl = None
    for snap in snapshots.values():
        if snap.get("templates"):
            shared_tmpl = snap["templates"]
            break
    if shared_tmpl:
        for snap in snapshots.values():
            if not snap.get("templates"):
                snap["templates"] = shared_tmpl

    uniq_md5s = {_map_geometry_md5(s) for s in snapshots.values()}
    night_cnt = sum(1 for s in snapshots.values() if s.get("map", {}).get("isNight"))
    payload = {
        "version": "2.4_player_ext",
        "player_save": save_stem,
        "kind": kind_label,
        "seeds": [int(s) for s in seeds],
        "night_seeds": [int(s) for s in (night_seeds or [])],
        "count": len(snapshots),
        "unique_map_md5_count": len(uniq_md5s),
        "night_snapshot_count": night_cnt,
        "sync_audits": syncs,
        "snapshots": snapshots,
    }
    out_file.parent.mkdir(parents=True, exist_ok=True)
    out_file.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")
    print(f"Exported {len(snapshots)} player snapshots to {out_file} (unique_maps={len(uniq_md5s)}, night={night_cnt}, errors={len(errors)})", flush=True)
    if errors:
        for e in errors[:5]:
            print(f"  ERR: {e}", flush=True)
    assert len(errors) == 0, f"Script errors during player snapshot export: {errors[:3]}"
    return out_file, errors


def export_blind_gen82_ghost(
    save_stem: str = "V180_Ghost_Test",
    out_file: pathlib.Path | None = None,
    seed_base: int = 19101,
):
    """Export 6 sealed zero-overlap Ghost + 6 upgraded-branch slices from read-only `V180_Ghost_Test.sav`."""
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    if out_file is None:
        out_file = OUT_DIR / "snapshots_blind_gen82_ghost.json"

    s1, s2 = seed_base, seed_base + 101
    ghost_slices = [
        ("Nomad20", s1, "wailing_wraith", 1),
        ("Barbarian18", s1, "soul_reaver", 1),
        ("Ancient16", s1, "frost_shade", 1),
        ("Nomad20", s2, "mourning_banshee", 2),
        ("Barbarian18", s2, "nether_reaper", 2),
        ("Ancient16", s2, "void_walker", 2),
    ]

    save_hashes_before = hash_saves()
    orig_cfg = CONFIG_PATH.read_bytes() if CONFIG_PATH.exists() else None
    msu_path = SAVE_DIR / "MSU#mod_msu#ModSettings.sav"
    orig_msu = msu_path.read_bytes() if msu_path.exists() else None
    msu_upd_path = SAVE_DIR / "MSU#mod_msu#StoredModUpdates.sav"
    orig_msu_upd = msu_upd_path.read_bytes() if msu_upd_path.exists() else None
    old_log = LOG_PATH.read_bytes() if LOG_PATH.exists() else None
    kill_game()
    time.sleep(1.0)

    def _mk_map_seed(tag_str: str) -> int:
        v = int(hashlib.sha256(tag_str.encode("utf-8")).hexdigest()[:8], 16) & 0x7FFFFFFF
        return max(100003, v)

    items = []
    for t_idx, (camp, sd, g_branch, idx) in enumerate(ghost_slices, 1):
        terr, loc, fort, lbl = _camp_terrain_spec(camp, idx)
        ms = _mk_map_seed(f"blind82_ghost:{camp}:{g_branch}:{sd}:{lbl}")
        items.append(
            f'{{ Kind = "ghost", Camp = "{camp}", GhostBranch = "{g_branch}", AutoScaleGhost = true, '
            f'Trial = {t_idx}, Seed = {int(sd)}, MapSeed = {ms}, Night = false, '
            f'Terrain = "{terr}", Loc = "{loc}", Fort = "{fort}", TerrainLabel = "{lbl}" }}'
        )

    snapshots = {}
    syncs = []
    errors = []
    try:
        patched_cfg = patch_config_low_res(orig_cfg)
        if patched_cfg is not None:
            CONFIG_PATH.write_bytes(patched_cfg)
        print(f"--- Blind82 Ghost Snapshot batch (save='{save_stem}', {len(items)} slices) ---", flush=True)
        sn, sy, er = _run_chunk(", ".join(items), save_stem)
        snapshots.update(sn)
        syncs.extend(sy)
        errors.extend(er)
    finally:
        kill_game()
        TMP_ZIP.unlink(missing_ok=True)
        restore_bytes(LOG_PATH, old_log)
        restore_bytes(CONFIG_PATH, orig_cfg)
        if orig_msu is not None:
            restore_bytes(msu_path, orig_msu)
        if orig_msu_upd is not None:
            restore_bytes(msu_upd_path, orig_msu_upd)
        save_hashes_after = hash_saves()
        assert save_hashes_before == save_hashes_after, "FATAL: Savegame hash changed during Blind82 Ghost export!"

    shared_tmpl = None
    for snap in snapshots.values():
        if snap.get("templates"):
            shared_tmpl = snap["templates"]
            break
    if shared_tmpl:
        for snap in snapshots.values():
            if not snap.get("templates"):
                snap["templates"] = shared_tmpl

    prior_md5s = set()
    prior_files = 0
    for pf in sorted(OUT_DIR.glob("snapshots_*.json")):
        if pf.resolve() == out_file.resolve():
            continue
        d_p = json.loads(pf.read_text("utf-8"))
        prior_md5s |= {_map_geometry_md5(s) for s in d_p.get("snapshots", {}).values()}
        prior_files += 1
    new_md5s = {_map_geometry_md5(s) for s in snapshots.values()}
    ov = new_md5s & prior_md5s
    assert len(ov) == 0, f"FATAL: Blind82 Ghost map MD5 overlap with prior datasets: {ov}"
    assert len(snapshots) == 6, f"Expected 6 Blind82 Ghost slices, got {len(snapshots)}"

    payload = {
        "version": "2.4_blind_gen82_ghost",
        "sealed_blind": True,
        "player_save": save_stem,
        "seeds": [s1, s2],
        "count": len(snapshots),
        "checked_prior_files": prior_files,
        "unique_map_md5_count": len(new_md5s),
        "prior_overlap_md5_count": len(ov),
        "sync_audits": syncs,
        "snapshots": snapshots,
    }
    out_file.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")
    print(
        f"Exported {len(snapshots)} SEALED BLIND82 GHOST slices to {out_file} "
        f"(checked_prior_files={prior_files}, unique_maps={len(new_md5s)}, prior_overlap={len(ov)}, errors={len(errors)})",
        flush=True,
    )
    assert len(errors) == 0, f"Script errors during Blind82 Ghost export: {errors[:3]}"
    return out_file, errors


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--blind-gen65", action="store_true", help="Export zero-overlap sealed Gen 65 blind snapshot set")
    ap.add_argument("--blind-gen66", action="store_true", help="Export zero-overlap sealed Gen 66 blind snapshot set")
    ap.add_argument("--blind-gen67", action="store_true", help="Export zero-overlap sealed Gen 67 blind snapshot set")
    ap.add_argument("--blind-gen68", action="store_true", help="Export zero-overlap sealed Gen 68 blind snapshot set")
    ap.add_argument("--blind-gen69", action="store_true", help="Export zero-overlap sealed Gen 69 blind snapshot set")
    ap.add_argument("--blind-gen70", action="store_true", help="Export zero-overlap sealed Gen 70 blind snapshot set")
    ap.add_argument("--blind-gen71", action="store_true", help="Export zero-overlap sealed Gen 71 blind snapshot set (upgraded 8 camps)")
    ap.add_argument("--blind-gen72", action="store_true", help="Export zero-overlap sealed Gen 72 blind snapshot set (upgraded 8 camps)")
    ap.add_argument("--blind-gen73", action="store_true", help="Export zero-overlap sealed Gen 73 blind snapshot set (upgraded 8 camps)")
    ap.add_argument("--blind-gen74", action="store_true", help="Export zero-overlap sealed Gen 74 blind snapshot set (upgraded 8 camps)")
    ap.add_argument("--blind-gen75", action="store_true", help="Export zero-overlap sealed Gen 75 blind snapshot set (upgraded 8 camps)")
    ap.add_argument("--blind-gen76", action="store_true", help="Export zero-overlap sealed Gen 76 blind snapshot set (upgraded 8 camps)")
    ap.add_argument("--blind-gen77", action="store_true", help="Export zero-overlap sealed Gen 77 blind snapshot set (upgraded 8 camps)")
    ap.add_argument("--blind-gen78", action="store_true", help="Export zero-overlap sealed Gen 78 blind snapshot set (upgraded 8 camps)")
    ap.add_argument("--blind-gen79", action="store_true", help="Export zero-overlap sealed Gen 79 blind snapshot set (upgraded 8 camps, seed_base=16101)")
    ap.add_argument("--blind-gen80", action="store_true", help="Export zero-overlap sealed Gen 80 blind snapshot set (upgraded 8 camps, seed_base=17101)")
    ap.add_argument("--blind-gen81", action="store_true", help="Export zero-overlap sealed Gen 81 blind snapshot set (upgraded 8 camps, seed_base=18101)")
    ap.add_argument("--blind-gen82", action="store_true", help="Export zero-overlap sealed Gen 82 blind snapshot set (upgraded 8 camps, seed_base=19101)")
    ap.add_argument("--blind-gen82-ghost", action="store_true", help="Export 6 sealed Ghost + 6 upgraded-branch slices from read-only V180_Ghost_Test.sav")
    ap.add_argument("--player-save", default="", help="Export read-only snapshots for a single external player save stem")
    ap.add_argument("--player-kind", default="player1", help="Snapshot kind tag for --player-save")
    ap.add_argument("--night-seeds", default="", help="Optional comma-separated night special seeds for --player-save")
    ap.add_argument("--check-overlap", action="store_true", help="Assert zero map MD5 overlap vs all existing datasets in data/ for --player-save")
    ap.add_argument("--seeds", default="101,202,303,404,505,606,707,808,909,1010")
    ap.add_argument("--camps", default="Noble17,Orc16,Necro18,Ancient15,Goblin22,Nomad20,Barbarian16,Southern18")
    ap.add_argument("--mirror-camps", default="Noble17,Nomad20,Barbarian16")
    ap.add_argument("--no-mirror", action="store_true")
    ap.add_argument("--merge-base", default="")
    ap.add_argument("--out", default="")
    ap.add_argument("--champ-save", default="AI_7_Champion")
    ap.add_argument("--scourge-save", default="AI_7_Scourge")
    args = ap.parse_args()
    out_f = pathlib.Path(args.out) if args.out else None
    if args.player_save:
        seeds = [int(x.strip()) for x in args.seeds.split(",") if x.strip()]
        night_seeds = [int(x.strip()) for x in args.night_seeds.split(",") if x.strip()]
        camps = [x.strip() for x in args.camps.split(",") if x.strip()]
        target_out = out_f if out_f is not None else (OUT_DIR / f"snapshots_{args.player_kind}_v1.json")
        out_p, _ = export_player_snapshots(args.player_save, seeds, target_out, camps=camps, kind_label=args.player_kind, night_seeds=night_seeds)
        if args.check_overlap:
            new_d = json.loads(out_p.read_text("utf-8"))
            new_md5s = {_map_geometry_md5(s) for s in new_d.get("snapshots", {}).values()}
            prior_md5s = set()
            for pf in sorted(OUT_DIR.glob("snapshots_*.json")):
                if pf.resolve() == out_p.resolve():
                    continue
                d_p = json.loads(pf.read_text("utf-8"))
                prior_md5s |= {_map_geometry_md5(s) for s in d_p.get("snapshots", {}).values()}
            ov = new_md5s & prior_md5s
            print(f"Player zero-overlap check vs {len(list(OUT_DIR.glob('snapshots_*.json')))-1} prior sets: unique={len(new_md5s)}, overlap={len(ov)}", flush=True)
            assert len(ov) == 0, f"FATAL: Player blind map MD5 overlap with prior datasets: {ov}"
        return
    if args.blind_gen65:
        export_blind_gen65(champ_save=args.champ_save, scourge_save=args.scourge_save, out_file=out_f)
        return
    if args.blind_gen66:
        export_blind_gen66(champ_save=args.champ_save, scourge_save=args.scourge_save, out_file=out_f)
        return
    if args.blind_gen67:
        export_blind_gen67(champ_save=args.champ_save, scourge_save=args.scourge_save, out_file=out_f, gen_num=67, seed_base=4101)
        return
    if args.blind_gen68:
        export_blind_gen67(champ_save=args.champ_save, scourge_save=args.scourge_save, out_file=out_f, gen_num=68, seed_base=5101)
        return
    if args.blind_gen69:
        export_blind_gen67(champ_save=args.champ_save, scourge_save=args.scourge_save, out_file=out_f, gen_num=69, seed_base=6101)
        return
    if args.blind_gen70:
        export_blind_gen67(champ_save=args.champ_save, scourge_save=args.scourge_save, out_file=out_f, gen_num=70, seed_base=7101)
        return
    if args.blind_gen71:
        export_blind_gen67(champ_save=args.champ_save, scourge_save=args.scourge_save, out_file=out_f, gen_num=71, seed_base=8101)
        return
    if args.blind_gen72:
        export_blind_gen67(champ_save=args.champ_save, scourge_save=args.scourge_save, out_file=out_f, gen_num=72, seed_base=9101)
        return
    if args.blind_gen73:
        export_blind_gen67(champ_save=args.champ_save, scourge_save=args.scourge_save, out_file=out_f, gen_num=73, seed_base=10101)
        return
    if args.blind_gen74:
        export_blind_gen67(champ_save=args.champ_save, scourge_save=args.scourge_save, out_file=out_f, gen_num=74, seed_base=11101)
        return
    if args.blind_gen75:
        export_blind_gen67(champ_save=args.champ_save, scourge_save=args.scourge_save, out_file=out_f, gen_num=75, seed_base=12101)
        return
    if args.blind_gen76:
        export_blind_gen67(champ_save=args.champ_save, scourge_save=args.scourge_save, out_file=out_f, gen_num=76, seed_base=13101)
        return
    if args.blind_gen77:
        export_blind_gen67(champ_save=args.champ_save, scourge_save=args.scourge_save, out_file=out_f, gen_num=77, seed_base=14101)
        return
    if args.blind_gen78:
        export_blind_gen67(champ_save=args.champ_save, scourge_save=args.scourge_save, out_file=out_f, gen_num=78, seed_base=15101)
        return
    if args.blind_gen79:
        export_blind_gen67(champ_save=args.champ_save, scourge_save=args.scourge_save, out_file=out_f, gen_num=79, seed_base=16101)
        return
    if args.blind_gen80:
        export_blind_gen67(champ_save=args.champ_save, scourge_save=args.scourge_save, out_file=out_f, gen_num=80, seed_base=17101)
        return
    if args.blind_gen81:
        export_blind_gen67(champ_save=args.champ_save, scourge_save=args.scourge_save, out_file=out_f, gen_num=81, seed_base=18101)
        return
    if args.blind_gen82:
        export_blind_gen67(champ_save=args.champ_save, scourge_save=args.scourge_save, out_file=out_f, gen_num=82, seed_base=19101)
        return
    if args.blind_gen82_ghost:
        export_blind_gen82_ghost(save_stem="V180_Ghost_Test", out_file=out_f, seed_base=19101)
        return
    seeds = [int(x.strip()) for x in args.seeds.split(",") if x.strip()]
    camps = [x.strip() for x in args.camps.split(",") if x.strip()]
    mirror_camps = [x.strip() for x in args.mirror_camps.split(",") if x.strip()]
    merge_b = pathlib.Path(args.merge_base) if args.merge_base else None
    export_snapshots(
        seeds,
        champ_save=args.champ_save,
        scourge_save=args.scourge_save,
        out_file=out_f,
        camps=camps,
        include_mirror=(not args.no_mirror),
        mirror_camps=mirror_camps,
        merge_base=merge_b,
    )


if __name__ == "__main__":
    main()
