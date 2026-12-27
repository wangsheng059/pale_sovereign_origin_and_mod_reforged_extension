// Shared runtime harness for the Pale Sovereign Cavalry Test Suite (Section 12 & 12.2).
// Enforces save-protection guardrails, structured log emission, visibility setup,
// async tactical step sequencing, and zero-disk-write in-memory serialization roundtrips.

if (!("CavTest" in ::getroottable()))
{
    ::CavTest <- {
        GroupID = "",
        GroupTitle = "",
        Passed = 0,
        Failed = 0,
        Cases = [],
        Done = false,
        SuiteInstalled = false,
        SuiteDone = false,
        Registry = {},
        Plans = [],
        PlanIndex = 0,
        ExitingWorld = false,
        PendingExitWorld = false,
        ExitHealAttempts = 0,
        OrigWorldGetTime = null,
        OrigMSUValues = null,
        CleanupHooks = [],
        AffixesHooked = false,
        AffixesOrigApply = null,
        AffixesDisabled = false,
        ArenaKeep = {},
        BootSent = false,
        BootReadyAt = 0.0,
        WorldStarted = false,
        CombatActive = false,
        CombatReadyFired = false,
        CombatLeaveSent = false,
        MirrorActive = false,
        CombatOnReady = null,
        CombatOnFinished = null,
        CombatLockEnd = false,
        SaveGuardInstalled = false,
        PrevQuickerSpeed = null,
        SavedAIDelays = null
    };
}
if (!("CavTestTurbo50" in ::getroottable()))
    ::CavTestTurbo50 <- false;

local T = ::CavTest;

T.enableTurbo50 <- function( _ts = null )
{
    ::CavTestTurbo50 <- true;
    try { ::Time.setVirtualSpeed(50.0); } catch (eV0) {}
    if ("Quicker" in ::getroottable() && ::Quicker != null)
    {
        try
        {
            if (this.PrevQuickerSpeed == null)
                this.PrevQuickerSpeed = ::Quicker.TacticalSpeed;
            ::Quicker.TacticalSpeed = 50.0;
            ::Quicker.AppliedTacticalSpeed = 50.0;
            if ("BaseAIDelays" in ::Quicker && ::Quicker.BaseAIDelays != null)
            {
                if (this.SavedAIDelays == null)
                {
                    this.SavedAIDelays = {};
                    foreach (k, v in ::Quicker.BaseAIDelays)
                        if (k in ::Const.AI.Agent)
                            this.SavedAIDelays[k] <- ::Const.AI.Agent[k];
                }
                foreach (k, v in ::Quicker.BaseAIDelays)
                    if (k in ::Const.AI.Agent)
                        ::Const.AI.Agent[k] = ::Math.max(1, ::Math.round(v / 50.0).tointeger());
            }
            if (_ts != null && _ts.m.TacticalScreen != null)
            {
                local tbm = _ts.m.TacticalScreen.getTurnSequenceBarModule();
                if (tbm != null && "quicker_updateSpeeds" in tbm)
                    tbm.quicker_updateSpeeds(8.0);
            }
        }
        catch (eQOn) {}
    }
};

T.disableTurbo50 <- function( _ts = null )
{
    ::CavTestTurbo50 <- false;
    try { ::Time.setVirtualSpeed(1.0); } catch (eV1) {}
    if ("Quicker" in ::getroottable() && ::Quicker != null)
    {
        try
        {
            if (this.PrevQuickerSpeed != null)
            {
                ::Quicker.TacticalSpeed = this.PrevQuickerSpeed;
                this.PrevQuickerSpeed = null;
            }
            if (this.SavedAIDelays != null)
            {
                foreach (k, v in this.SavedAIDelays)
                    if (k in ::Const.AI.Agent)
                        ::Const.AI.Agent[k] = v;
                this.SavedAIDelays = null;
            }
            ::Quicker.AppliedTacticalSpeed = null;
            if ("syncTacticalSpeed" in ::Quicker)
                ::Quicker.syncTacticalSpeed(true, _ts);
        }
        catch (eQOff) {}
    }
};

T.pad2 <- function( _num )
{
    local n = _num.tointeger();
    return n < 10 ? "0" + n : "" + n;
};

T.logGroupStart <- function( _id, _title )
{
    this.GroupID = _id;
    this.GroupTitle = _title;
    this.Passed = 0;
    this.Failed = 0;
    this.Cases = [];
    this.Done = false;
    ::logInfo("[CAV_TEST][GROUP_START] group=" + _id + " title=" + _title);
};

T.logGroupDone <- function( _id )
{
    local total = this.Passed + this.Failed;
    this.Done = true;
    ::logInfo("[CAV_TEST][GROUP_DONE] group=" + _id + " pass=" + this.Passed + " fail=" + this.Failed + " total=" + total);
};

T.pass <- function( _num, _name, _detail = "" )
{
    this.Passed += 1;
    this.Cases.push({ Num = _num, Name = _name, OK = true, Detail = _detail });
    ::logInfo("[CAV_TEST][PASS] #" + this.pad2(_num) + " " + _name + (_detail != "" ? " | " + _detail : ""));
};

T.fail <- function( _num, _name, _detail = "" )
{
    this.Failed += 1;
    this.Cases.push({ Num = _num, Name = _name, OK = false, Detail = _detail });
    ::logInfo("[CAV_TEST][FAIL] #" + this.pad2(_num) + " " + _name + (_detail != "" ? " | " + _detail : ""));
};

T.logPair <- function( _scenario, _kv )
{
    local keys = [];
    foreach (k, v in _kv)
        keys.push(k);
    keys.sort();
    local line = "[CAV_PAIR] scenario=" + _scenario;
    foreach (k in keys)
        line += " " + k + "=" + _kv[k];
    ::logInfo(line);
};

// Create an assertion collector that forbids empty-shell passes (requires >= 1 check).
// Who stands where at the moment a check fails: units are removed before the summary is written.
T.logScene <- function( _msg )
{
    if (this.Arena == null)
        return;
    local out = "";
    try
    {
        foreach (u in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (u == null || ::MSU.isNull(u) || !u.isPlacedOnMap() || u.getTile().SquareCoords.X <= 2)
                continue;
            local at = u.getTile().SquareCoords;
            out += " | " + u.getName() + " f" + u.getFaction() + " @" + (at.X - this.Arena.X) + "," + (at.Y - this.Arena.Y) + " morale=" + u.getMoraleState()
                + " zoc=" + u.isExertingZoneOfControl() + " stun=" + u.getCurrentProperties().IsStunned + " hp=" + u.getHitpoints();
        }
    }
    catch (e) { out += " | scene error: " + e; }
    ::logInfo("[CAV_TEST][SCENE] " + _msg + " travelling=" + ::Tactical.getNavigator().IsTravelling + out);
};

T.newChecker <- function()
{
    local c = {
        Checks = 0,
        Fails = [],
        Notes = []
    };
    c.ok <- function( _cond, _msg )
    {
        this.Checks += 1;
        if (!_cond)
        {
            this.Fails.push(_msg + " [hidden arena tiles " + T.countHidden() + "]");
            if (this.Fails.len() == 1)
                T.logScene(_msg);
        }
        return _cond;
    };
    c.eq <- function( _actual, _expected, _msg )
    {
        this.Checks += 1;
        local matched = (_actual == _expected) && (typeof _actual == typeof _expected || ((typeof _actual == "integer" || typeof _actual == "float") && (typeof _expected == "integer" || typeof _expected == "float")));
        if (!matched)
        {
            this.Fails.push(_msg + " (actual=" + _actual + ", expected=" + _expected + ")");
            if (this.Fails.len() == 1)
                T.logScene(_msg);
        }
        return matched;
    };
    c.approx <- function( _actual, _expected, _eps, _msg )
    {
        this.Checks += 1;
        local diff = _actual - _expected;
        if (diff < 0)
            diff = -diff;
        if (diff > _eps)
        {
            this.Fails.push(_msg + " (actual=" + _actual + ", expected=" + _expected + ", eps=" + _eps + ")");
            if (this.Fails.len() == 1)
                T.logScene(_msg);
        }
        return diff <= _eps;
    };
    c.inRange <- function( _actual, _lo, _hi, _msg )
    {
        this.Checks += 1;
        local inside = (_actual >= _lo && _actual <= _hi);
        if (!inside)
        {
            this.Fails.push(_msg + " (actual=" + _actual + ", range=[" + _lo + "," + _hi + "])");
            if (this.Fails.len() == 1)
                T.logScene(_msg);
        }
        return inside;
    };
    c.note <- function( _text )
    {
        this.Notes.push(_text);
    };
    return c;
};

T.finishCase <- function( _num, _name, _c )
{
    if (_c.Checks <= 0)
    {
        this.fail(_num, _name, "no assertions executed");
        return false;
    }
    if (_c.Fails.len() > 0)
    {
        local summary = "checks=" + _c.Checks + " fails=" + _c.Fails.len() + " first=" + _c.Fails[0];
        for (local i = 1; i < _c.Fails.len(); ++i)
            summary += " #" + (i + 1) + "=" + _c.Fails[i];
        this.fail(_num, _name, summary);
        return false;
    }
    local detail = "checks=" + _c.Checks;
    if (_c.Notes.len() > 0)
        detail += " " + _c.Notes[0];
    this.pass(_num, _name, detail);
    return true;
};

T.caseRun <- function( _num, _name, _fn )
{
    local c = this.newChecker();
    try
    {
        _fn(c);
    }
    catch (err)
    {
        c.Fails.push("exception: " + err);
        T.logScene("exception: " + err);
        c.Checks += 1;
    }
    return this.finishCase(_num, _name, c);
};

// Mandatory save-protection hook: guarantees no player save or autosave is ever written.
T.installSaveGuard <- function( _mod )
{
    if (this.SaveGuardInstalled)
        return;
    this.SaveGuardInstalled = true;
    _mod.hook("scripts/states/world_state", function(q)
    {
        q.autosave = @(__original) function() {};
        q.saveCampaign = @(__original) function(...) {};
        q.showGameFinishScreen = @(__original) function(...) {};
    });
    _mod.hook("scripts/states/tactical_state", function(q)
    {
        q.showRetreatScreen = @(__original) function( _tag = null )
        {
            if (!T.CombatActive || !T.CombatLockEnd || !T.MirrorActive)
                return __original(_tag);
            // Follow the "continue fighting" branch without opening a blocking
            // dialog. The simulation still resolves morale, flight and attacks.
            ::Tactical.TurnSequenceBar.setBusy(false);
            ::logInfo("[CAV_TEST][INFO] mirror continued after enemy rout");
            return true;
        };
    });
};

// Each mirror reuses the same tactical state. An enemy rout belongs to one leg.
T.beginMirrorLeg <- function()
{
    this.MirrorActive = true;
    ::Tactical.Entities.m.IsEnemyRetreating = false;
    ::Tactical.State.m.IsEnemyRetreatDialogShown = false;
};

T.isOnField <- function( unit )
{
    return unit != null && !::MSU.isNull(unit) && unit.isAlive() && !unit.isDying() && unit.isPlacedOnMap();
};

// In-memory stream compatible with Battle Brothers DataOut / DataIn for zero-disk-write roundtrip tests.
T.newMemStream <- function()
{
    local stream = {
        Buf = [],
        Pos = 0,
        Meta = {
            Version = 66,
            getVersion = function() { return 66; }
        }
    };
    stream.resetRead <- function() { this.Pos = 0; };
    stream.getMetaData <- function() { return this.Meta; };
    stream.writeString <- function( _v ) { this.Buf.push(_v == null ? "" : "" + _v); };
    stream.readString <- function() { return this.Buf[this.Pos++]; };
    stream.writeBool <- function( _v ) { this.Buf.push(_v ? true : false); };
    stream.readBool <- function() { return this.Buf[this.Pos++] ? true : false; };
    stream.writeI8 <- function( _v ) { this.Buf.push(_v.tointeger()); };
    stream.readI8 <- function() { return this.Buf[this.Pos++].tointeger(); };
    stream.writeU8 <- function( _v ) { this.Buf.push(_v.tointeger()); };
    stream.readU8 <- function() { return this.Buf[this.Pos++].tointeger(); };
    stream.writeI16 <- function( _v ) { this.Buf.push(_v.tointeger()); };
    stream.readI16 <- function() { return this.Buf[this.Pos++].tointeger(); };
    stream.writeU16 <- function( _v ) { this.Buf.push(_v.tointeger()); };
    stream.readU16 <- function() { return this.Buf[this.Pos++].tointeger(); };
    stream.writeI32 <- function( _v ) { this.Buf.push(_v.tointeger()); };
    stream.readI32 <- function() { return this.Buf[this.Pos++].tointeger(); };
    stream.writeU32 <- function( _v ) { this.Buf.push(_v.tointeger()); };
    stream.readU32 <- function() { return this.Buf[this.Pos++].tointeger(); };
    stream.writeF32 <- function( _v ) { this.Buf.push(_v.tofloat()); };
    stream.readF32 <- function() { return this.Buf[this.Pos++].tofloat(); };
    return stream;
};

// Build default campaign settings for fresh automated campaign boot (never touches user saves).
T.makeCampaignSettings <- function( _scenarioID = "scenario.pale_sovereign", _seed = "CAVTEST01" )
{
    return {
        Name = "CavTestCo",
        Banner = "banner_01",
        Difficulty = 1,
        EconomicDifficulty = 1,
        BudgetDifficulty = 1,
        Ironman = false,
        PermanentDestruction = false,
        ExplorationMode = false,
        GreaterEvil = 0,
        EvilRandom = false,
        Seed = _seed,
        StartingScenario = _scenarioID
    };
};

// Disable or restore BBFusion random affixes strictly in memory (never persists to player MSU settings).
T.setRandomAffixes <- function( _enabled )
{
    if (!("BBFusion" in ::getroottable()))
        return;
    local D = ::BBFusion.Diablo;
    if (!this.AffixesHooked)
    {
        this.AffixesHooked = true;
        this.AffixesOrigApply = D.__ApplyMSUSettings;
        D.__ApplyMSUSettings = function( _phase = "early" )
        {
            T.AffixesOrigApply(_phase);
            if (T.AffixesDisabled)
                ::BBFusion.Diablo.MSU.EnableRandomStats = false;
        };
    }
    this.AffixesDisabled = !_enabled;
    if (this.AffixesDisabled)
    {
        D.MSU.EnableRandomStats = false;
        ::logInfo("[CAV_TEST] random affixes off");
    }
    else if (this.AffixesOrigApply != null)
    {
        try { this.AffixesOrigApply("early"); } catch (e) {}
        ::logInfo("[CAV_TEST] random affixes on");
    }
};

T.stopRandomAffixes <- function()
{
    this.setRandomAffixes(false);
};

// Snapshot global runtime hooks and MSU memory settings once before the first campaign starts.
T.captureGlobalBaseline <- function()
{
    if (this.OrigWorldGetTime == null && ("World" in ::getroottable()) && ::World != null)
    {
        try { this.OrigWorldGetTime = ::World.getTime; } catch (e0) {}
    }
    if (this.OrigMSUValues != null)
        return;
    this.OrigMSUValues = [];
    local capture = function( _modSettings, _ids )
    {
        if (_modSettings == null)
            return;
        foreach (id in _ids)
        {
            try
            {
                local setting = _modSettings.getSetting(id);
                if (setting != null)
                    T.OrigMSUValues.push({ Setting = setting, Value = setting.getValue() });
            }
            catch (e) {}
        }
    };
    try
    {
        if ("MsuChoiceChampion" in ::getroottable() && ::MsuChoiceChampion != null)
            capture(::MsuChoiceChampion.Mod.ModSettings, ["PreChampionVariant", "ChampionVariant", "ChampionChanceAdditional"]);
    }
    catch (e1) {}
    try
    {
        if ("PaleSovereign" in ::getroottable() && ::PaleSovereign != null && "MSU" in ::PaleSovereign && ::PaleSovereign.MSU != null)
            capture(::PaleSovereign.MSU.ModSettings, ["PaleDiff_Preset", "PaleMounts_Enabled", "PaleMounts_EnemyEnabled", "PaleMounts_EnemyRateMult", "PaleFlight_Enabled", "PaleFlight_Bob", "PaleFlight_FX"]);
    }
    catch (e2) {}
};

T.addCleanupHook <- function( _fn )
{
    if (_fn != null)
        this.CleanupHooks.push(_fn);
};

T.runCleanupHooks <- function()
{
    local hooks = this.CleanupHooks;
    this.CleanupHooks = [];
    foreach (fn in hooks)
    {
        try { fn(); } catch (e) { ::logWarning("[CAV_TEST] cleanup hook error: " + e); }
    }
};

// Restore volatile global runtime state between campaigns in the same game process.
T.resetBetweenCampaigns <- function()
{
    this.runCleanupHooks();
    if (this.OrigWorldGetTime != null && ("World" in ::getroottable()) && ::World != null)
    {
        try { ::World.getTime = this.OrigWorldGetTime; } catch (e0) {}
    }
    if (this.OrigMSUValues != null)
    {
        foreach (item in this.OrigMSUValues)
        {
            try
            {
                item.Setting.setPersistence(false);
                if (item.Setting.getValue() != item.Value)
                    item.Setting.set(item.Value);
            }
            catch (e1) {}
        }
    }
    try { ::Const.World.Buildings.reset(); } catch (e2) {}
    try
    {
        if ("PaleSovereign" in ::getroottable() && ::PaleSovereign != null)
        {
            local S = ::PaleSovereign;
            S.Battle = null;
            if ("ActiveHQBattle" in S)
                S.ActiveHQBattle = false;
            if ("HeadlessMissLast" in S)
                S.HeadlessMissLast = null;
            if ("Difficulty" in S && S.Difficulty != null)
            {
                S.Difficulty.PendingScriptedOverflow = 0;
                S.Difficulty.PendingScriptedTime = 0.0;
                if ("InContractDepth" in S.Difficulty)
                    S.Difficulty.InContractDepth = 0;
            }
            if ("Mounts" in S && S.Mounts != null)
            {
                S.Mounts.Battle = S.Mounts.newBattle();
                if ("Raise" in S.Mounts && S.Mounts.Raise != null && "resetBattle" in S.Mounts.Raise)
                    S.Mounts.Raise.resetBattle();
                if ("AI" in S.Mounts && S.Mounts.AI != null && "LanceSwitchRound" in S.Mounts.AI)
                    S.Mounts.AI.LanceSwitchRound = {};
            }
            if ("Flight" in S && S.Flight != null)
            {
                S.Flight.ForceEnabled = null;
                if ("resetBattleState" in S.Flight)
                    S.Flight.resetBattleState();
            }
        }
    }
    catch (e3) {}
};

// Record baseline parked units once at the start of a shared flat tactical arena.
T.captureArenaBaseline <- function()
{
    this.ArenaKeep = {};
    try
    {
        foreach (u in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (u == null || ::MSU.isNull(u) || !u.isPlacedOnMap())
                continue;
            local sq = u.getTile().SquareCoords;
            this.ArenaKeep[u.getID()] <- { Entity = u, X = sq.X, Y = sq.Y };
        }
    }
    catch (e) {}
};

// Clean up spawned test actors, corpses, tile effects, and transient battle caches between merged tactical groups.
T.resetTacticalBetweenGroups <- function( _arena, _onDone )
{
    local self = this;
    this.waitUntilIdle(function()
    {
        self.despawnLeftovers();
        local M = ("PaleSovereign" in ::getroottable() && ::PaleSovereign != null && "Mounts" in ::PaleSovereign) ? ::PaleSovereign.Mounts : null;

        // 1. Remove every non-baseline entity and return baseline parked actors to their parking tiles.
        try
        {
            foreach (u in clone ::Tactical.Entities.getAllInstancesAsArray())
            {
                if (u == null || ::MSU.isNull(u))
                    continue;
                local uid = u.getID();
                if (!(uid in self.ArenaKeep))
                {
                    try
                    {
                        if (u.isPlacedOnMap())
                            u.removeFromMap();
                    }
                    catch (eRm) {}
                }
            }
            foreach (uid, keep in self.ArenaKeep)
            {
                local u = keep.Entity;
                if (u == null || ::MSU.isNull(u) || !u.isAlive() || u.isDying())
                    continue;
                try { if (M != null) M.detach(u); } catch (eDet) {}
                try { u.setHitpoints(u.getHitpointsMax()); } catch (eHp) {}
                try { u.setFatigue(0); } catch (eFat) {}
                try
                {
                    if (u.isPlacedOnMap())
                    {
                        local cur = u.getTile().SquareCoords;
                        if (cur.X != keep.X || cur.Y != keep.Y)
                            self.placeAt(u, keep.X, keep.Y);
                    }
                }
                catch (eMv) {}
            }
        }
        catch (eEnt) {}

        // 2. Wipe corpses, tile effects, and objects across the arena and its margin.
        if (_arena != null)
        {
            for (local x = _arena.X - self.Margin; x < _arena.X + _arena.W + self.Margin; ++x)
            {
                for (local y = _arena.Y - self.Margin; y < _arena.Y + _arena.H + self.Margin; ++y)
                {
                    local tile = ::Tactical.getTileSquare(x, y);
                    if (tile == null)
                        continue;
                    try { self.clearTile(tile); } catch (eClr) {}
                    try { tile.IsCorpseSpawned = false; } catch (eC1) {}
                    try { tile.Properties.Corpse = null; } catch (eC2) {}
                    try { tile.Properties.Effect = null; } catch (eC3) {}
                    try { tile.clear(::Const.Tactical.DetailFlag.Corpse); } catch (eC4) {}
                    tile.Level = 0;
                    tile.Type = ::Const.Tactical.TerrainType.FlatGround;
                    tile.IsBadTerrain = false;
                }
            }
        }

        // 3. Reset transient battle tables so the next tactical group starts from a clean state.
        try
        {
            if (M != null)
            {
                M.Battle = M.newBattle();
                if ("Raise" in M && M.Raise != null && "resetBattle" in M.Raise)
                    M.Raise.resetBattle();
                if ("AI" in M && M.AI != null && "LanceSwitchRound" in M.AI)
                    M.AI.LanceSwitchRound = {};
            }
            if ("PaleSovereign" in ::getroottable() && ::PaleSovereign != null)
            {
                if ("Flight" in ::PaleSovereign && ::PaleSovereign.Flight != null && "resetBattleState" in ::PaleSovereign.Flight)
                    ::PaleSovereign.Flight.resetBattleState();
                if ("beginBattle" in ::PaleSovereign)
                    ::PaleSovereign.beginBattle(false);
            }
        }
        catch (eB) {}

        if (_arena != null)
        {
            self.revealArena(_arena.X + _arena.W / 2, _arena.Y + _arena.H / 2, ::Math.max(_arena.W, _arena.H));
            self.lightArena();
        }
        if (_onDone != null)
            _onDone();
    });
};

// Return from world_state to main_menu_state without restarting the game process, with self-heal retry.
T.exitToMainMenu <- function( _ws )
{
    if (this.ExitingWorld || this.SuiteDone)
        return;
    ::logInfo("[CAV_TEST][CAMPAIGN_EXIT] next_plan=" + this.PlanIndex + "/" + this.Plans.len());
    this.resetBetweenCampaigns();
    this.ExitingWorld = true;
    this.PendingExitWorld = false;
    this.ExitHealAttempts = 0;
    try { ::World.Assets.m.IsIronman = false; } catch (eIr) {}
    // Drain MenuStack while WorldScreen is still alive so onDestroyUI -> MenuStack.destroy() never invokes updateTopbarAssets on a destroyed WorldScreen.
    try
    {
        if (_ws.m.MenuStack != null && _ws.m.MenuStack.hasBacksteps())
            _ws.m.MenuStack.popAll(true);
    }
    catch (eMs) {}
    try
    {
        if (_ws.m.EventScreen != null && _ws.m.EventScreen.isVisible())
            _ws.m.EventScreen.hide();
    }
    catch (eEv) {}
    try { _ws.exitGame(); } catch (eEx) { ::logWarning("[CAV_TEST] exitGame error: " + eEx); }

    local ws = _ws;
    local healFn = null;
    healFn = function( _tag )
    {
        if (!T.ExitingWorld || T.SuiteDone)
            return;
        T.ExitHealAttempts += 1;
        ::logWarning("[CAV_TEST] exit_heal attempt=" + T.ExitHealAttempts);
        if (T.ExitHealAttempts < 2)
        {
            try { ws.exitGame(); } catch (eH1) { ::logWarning("[CAV_TEST] exit_heal retry error: " + eH1); }
        }
        else
        {
            try { ws.m.ExitGame = true; } catch (eH2) {}
            try { ws.sendMessageToSiblings("AboutToFinish"); } catch (eH3) { ::logWarning("[CAV_TEST] exit_heal force error: " + eH3); }
        }
        if (T.ExitHealAttempts < 4)
            ::Time.scheduleEvent(::TimeUnit.Real, 2000, healFn, null);
    };
    ::Time.scheduleEvent(::TimeUnit.Real, 2000, healFn, null);
};

// Complete the current campaign plan: either terminate suite immediately (last plan) or return to main menu for next plan.
T.finishCurrentPlan <- function( _ws, _inCombatTs = null )
{
    local hasMore = (this.PlanIndex + 1 < this.Plans.len());
    if (!hasMore)
    {
        this.SuiteDone = true;
        this.Done = true;
        ::logInfo("[CAV_TEST][SUITE_DONE] plans=" + this.Plans.len());
        return;
    }
    this.PlanIndex += 1;
    if (_inCombatTs != null)
    {
        this.CombatOnFinished = function()
        {
            T.PendingExitWorld = true;
        };
        this.finishCombatAndContinue(_inCombatTs);
    }
    else
    {
        this.PendingExitWorld = true;
    }
};

// Execute the active campaign plan (either a merged tactical batch or a dedicated world-state group).
T.executeCurrentPlan <- function( _ws )
{
    if (this.PlanIndex >= this.Plans.len())
    {
        this.SuiteDone = true;
        this.Done = true;
        ::logInfo("[CAV_TEST][SUITE_DONE] plans=" + this.Plans.len());
        return;
    }
    local plan = this.Plans[this.PlanIndex];
    local kind = ("Kind" in plan) ? plan.Kind : "world";
    local groups = plan.Groups;
    local csv = "";
    foreach (i, g in groups)
        csv += (i > 0 ? "," : "") + g;
    ::logInfo("[CAV_TEST][PLAN_START] index=" + this.PlanIndex + " kind=" + kind + " groups=" + csv + " seed=" + plan.Seed);

    if (kind == "tactical")
    {
        local startedInPre = {};
        local preSteps = [];
        foreach (gid in groups)
        {
            local g = gid;
            local def = (g in this.Registry) ? this.Registry[g] : null;
            if (def != null && "OnPreCombat" in def && def.OnPreCombat != null)
            {
                preSteps.push(function( next )
                {
                    T.logGroupStart(g, def.Title);
                    startedInPre[g] <- true;
                    try
                    {
                        def.OnPreCombat(_ws, next);
                    }
                    catch (err)
                    {
                        ::logError("[CAV_TEST] OnPreCombat exception in " + g + ": " + err);
                        T.fail(0, g + "_precombat_exception", "" + err);
                        next();
                    }
                });
            }
        }

        local enterSharedCombat = function()
        {
            local maxW = 10, maxH = 7;
            foreach (gid in groups)
            {
                local def = (gid in T.Registry) ? T.Registry[gid] : null;
                if (def != null)
                {
                    if ("ArenaW" in def && def.ArenaW > maxW)
                        maxW = def.ArenaW;
                    if ("ArenaH" in def && def.ArenaH > maxH)
                        maxH = def.ArenaH;
                }
            }
            local dummySpec = clone ::Const.World.Spawn.Troops.BanditThug;
            dummySpec.Faction <- ::Const.Faction.Enemy;
            dummySpec.Variant <- 0;
            T.startFlatCombat(_ws, "CavTest_TacticalBatch", [dummySpec], function( _ts )
            {
                local arena = T.prepareFlatArena(maxW, maxH);
                T.captureArenaBaseline();
                local tacSteps = [];
                for (local idx = 0; idx < groups.len(); ++idx)
                {
                    local g = groups[idx];
                    local isLastInBatch = (idx == groups.len() - 1);
                    local def = (g in T.Registry) ? T.Registry[g] : null;
                    tacSteps.push(function( next )
                    {
                        if (def == null)
                        {
                            T.logGroupStart(g, "Missing group");
                            T.fail(0, "missing_group_" + g, "Group not registered in T.Registry");
                            T.logGroupDone(g);
                            next();
                            return;
                        }
                        if (!(g in startedInPre))
                            T.logGroupStart(g, def.Title);
                        local doneOne = function()
                        {
                            T.logGroupDone(g);
                            if (isLastInBatch)
                                next();
                            else
                                T.resetTacticalBetweenGroups(arena, next);
                        };
                        try
                        {
                            if ("OnTactical" in def && def.OnTactical != null)
                                def.OnTactical(_ts, arena, doneOne);
                            else
                                doneOne();
                        }
                        catch (err)
                        {
                            ::logError("[CAV_TEST] OnTactical exception in " + g + ": " + err);
                            T.fail(0, g + "_tactical_exception", "" + err);
                            doneOne();
                        }
                    });
                }
                T.runSeq(tacSteps, function()
                {
                    T.finishCurrentPlan(_ws, _ts);
                });
            });
        };

        if (preSteps.len() > 0)
            T.runSeq(preSteps, enterSharedCombat);
        else
            enterSharedCombat();
        return;
    }

    // World-isolated group (1 fresh campaign per group).
    local gid = groups[0];
    local def = (gid in this.Registry) ? this.Registry[gid] : null;
    if (def == null)
    {
        this.logGroupStart(gid, "Missing group");
        this.fail(0, "missing_group_" + gid, "Group not registered in T.Registry");
        this.logGroupDone(gid);
        this.finishCurrentPlan(_ws, null);
        return;
    }
    this.logGroupStart(gid, def.Title);
    local finished = false;
    local onWorldDone = function( _inCombatTs = null )
    {
        if (finished)
            return;
        finished = true;
        T.logGroupDone(gid);
        T.finishCurrentPlan(_ws, _inCombatTs);
    };
    try
    {
        def.OnWorld(_ws, onWorldDone);
    }
    catch (err)
    {
        ::logError("[CAV_TEST] OnWorld exception in " + gid + ": " + err);
        this.fail(0, gid + "_world_exception", "" + err);
        onWorldDone(null);
    }
};

// Install unified multi-campaign suite hooks (single game launch, merged tactical batch + fresh-campaign world groups).
T.installSuiteRunner <- function( _mod, _suiteCfg )
{
    if (this.SuiteInstalled)
        return;
    this.SuiteInstalled = true;
    this.installSaveGuard(_mod);
    this.Plans = ("Plans" in _suiteCfg) ? _suiteCfg.Plans : [];
    this.PlanIndex = 0;
    this.SuiteDone = false;
    this.ExitingWorld = false;
    this.PendingExitWorld = false;
    local suppressAutoEvents = ("SuppressAutoEvents" in _suiteCfg) ? _suiteCfg.SuppressAutoEvents : true;

    if (suppressAutoEvents)
    {
        _mod.hook("scripts/events/event_manager", function(q)
        {
            q.update = @(__original) function() {};
        });
    }

    _mod.hook("scripts/states/main_menu_state", function(q)
    {
        q.onUpdate = @(__original) function()
        {
            __original();
            if (T.SuiteDone || T.ExitingWorld || T.BootSent)
                return;
            if (T.PlanIndex >= T.Plans.len())
                return;
            if (this.m.MainMenuScreen == null || !this.m.MainMenuScreen.isVisible() || this.m.MainMenuScreen.isAnimating())
                return;
            if (this.isInLoadingScreen())
                return;
            local now = ::Time.getRealTimeF();
            if (T.BootReadyAt <= 0.0)
            {
                T.BootReadyAt = now + 0.35;
                return;
            }
            if (now < T.BootReadyAt)
                return;
            T.BootSent = true;
            T.Arena = null;
            T.captureGlobalBaseline();
            local plan = T.Plans[T.PlanIndex];
            local affixes = ("Affixes" in plan) && plan.Affixes;
            local scenarioID = ("Scenario" in plan) ? plan.Scenario : "scenario.pale_sovereign";
            local seedStr = ("Seed" in plan) ? plan.Seed : "CAVTEST01";
            T.setRandomAffixes(affixes);
            try { ::Const.World.Buildings.reset(); } catch (eBld) {}
            try { this.m.ModSettingsShown = true; } catch (e) {}
            local settings = T.makeCampaignSettings(scenarioID, seedStr);
            this.campaign_menu_module_onStartPressed(settings);
        };
    });

    _mod.hook("scripts/states/world_state", function(q)
    {
        q.onUpdate = @(__original) function()
        {
            __original();
            if (T.SuiteDone || T.ExitingWorld)
                return;
            if (T.PendingExitWorld)
            {
                if (::LoadingScreen != null && (::LoadingScreen.isVisible() || ::LoadingScreen.isAnimating()))
                    return;
                if (("State" in ::Tactical) && ::Tactical.State != null)
                    return;
                if (this.m.CombatProperties != null)
                    return;
                if (this.m.EventScreen != null && this.m.EventScreen.isVisible())
                {
                    if (!this.m.EventScreen.isAnimating())
                        try { this.m.EventScreen.onButtonPressed(0); } catch (eEv2) {}
                    return;
                }
                T.exitToMainMenu(this);
                return;
            }
            if (T.WorldStarted || T.CombatActive)
                return;
            if (::LoadingScreen != null && (::LoadingScreen.isVisible() || ::LoadingScreen.isAnimating()))
                return;
            if (("State" in ::Tactical) && ::Tactical.State != null)
                return;
            if (this.m.CombatProperties != null)
                return;
            try { if (::MSU.Serialization.IsLoading) return; } catch (e) {}

            // Dismiss any opening origin event screen before running tests. It may open first and hide the world
            // screen, so it goes before the check for that screen.
            if (this.m.EventScreen != null && this.m.EventScreen.isVisible())
            {
                if (!this.m.EventScreen.isAnimating())
                {
                    try { this.m.EventScreen.onButtonPressed(0); } catch (eEv) {}
                }
                return;
            }

            if (this.m.WorldScreen == null || !this.m.WorldScreen.isVisible() || this.m.WorldScreen.isAnimating())
                return;

            T.WorldStarted = true;
            try
            {
                this.setPause(true);
                local player = this.getPlayer();
                if (player != null)
                    player.setAttackableByAI(false);
            }
            catch (eP) {}

            local ws = this;
            ::Time.scheduleEvent(::TimeUnit.Real, 100, function( _tag )
            {
                try { T.executeCurrentPlan(ws); }
                catch (err)
                {
                    ::logError("[CAV_TEST] executeCurrentPlan exception: " + err);
                    T.fail(0, "plan_exception", "" + err);
                    T.logGroupDone(T.GroupID);
                    T.finishCurrentPlan(ws, null);
                }
            }, null);
        };

        q.onFinish = @(__original) function()
        {
            __original();
            if (T.ExitingWorld)
            {
                T.ExitingWorld = false;
                T.PendingExitWorld = false;
                T.WorldStarted = false;
                T.BootSent = false;
                T.BootReadyAt = 0.0;
                T.CombatActive = false;
                T.CombatReadyFired = false;
                T.CombatLeaveSent = false;
                T.CombatLockEnd = false;
                ::logInfo("[CAV_TEST][CAMPAIGN_EXITED] next_plan=" + T.PlanIndex + "/" + T.Plans.len());
            }
        };
    });

    _mod.hook("scripts/states/tactical_state", function(q)
    {
        q.isBattleEnded = @(__original) function()
        {
            if (T.CombatActive && T.CombatLockEnd)
                return false;
            return __original();
        };

        q.onUpdate = @(__original) function()
        {
            __original();
            if (("CavTestTurbo50" in ::getroottable()) && ::CavTestTurbo50)
            {
                try { ::Time.setVirtualSpeed(50.0); } catch (eTurbo1) {}
            }
            if (!T.CombatActive || this.isInLoadingScreen())
                return;
            if (!T.CombatReadyFired)
            {
                local active = ::Tactical.TurnSequenceBar.getActiveEntity();
                if (active != null && T.CombatOnReady != null)
                {
                    T.CombatReadyFired = true;
                    // Freeze initial non-allied dummies so they never walk across the arena before parking.
                    try
                    {
                        foreach (u in ::Tactical.Entities.getAllInstancesAsArray())
                        {
                            if (u != null && !::MSU.isNull(u) && !u.isAlliedWithPlayer() && u.isAlive())
                            {
                                u.setActionPoints(0);
                                try { if (u.getAIAgent() != null) u.getAIAgent().setFinished(true); } catch (eAi) {}
                            }
                        }
                    }
                    catch (eFrz) {}
                    local fn = T.CombatOnReady;
                    local ts = this;
                    ::Time.scheduleEvent(::TimeUnit.Real, 80, function( _tag )
                    {
                        T.waitUntilIdle(function()
                        {
                            try { fn(ts); }
                            catch (err)
                            {
                                ::logError("[CAV_TEST] OnCombatReady exception: " + err);
                                T.fail(0, "combat_ready_exception", "" + err);
                                T.logGroupDone(T.GroupID);
                                T.finishCurrentPlan(null, ts);
                            }
                        });
                    }, null);
                }
            }
            if (!T.CombatLeaveSent && this.isBattleEnded() && this.m.TacticalCombatResultScreen != null && this.m.TacticalCombatResultScreen.isVisible())
            {
                T.CombatLeaveSent = true;
                try { this.tactical_combat_result_screen_onLeavePressed(); } catch (eLeave) {}
            }
        };

        q.onFinish = @(__original) function()
        {
            __original();
            if (("CavTestTurbo50" in ::getroottable()) && ::CavTestTurbo50)
            {
                try { T.disableTurbo50(this); } catch (eTD) {}
            }
            if (T.CombatActive)
            {
                T.CombatActive = false;
                T.CombatReadyFired = false;
                T.CombatLeaveSent = false;
                T.CombatLockEnd = false;
                local cb = T.CombatOnFinished;
                T.CombatOnReady = null;
                T.CombatOnFinished = null;
                if (cb != null)
                {
                    ::Time.scheduleEvent(::TimeUnit.Real, 100, function( _tag )
                    {
                        try { cb(); }
                        catch (err) { ::logError("[CAV_TEST] OnCombatFinished exception: " + err); }
                    }, null);
                }
            }
        };
    });
};

// Register a test group into the unified suite runner (also works standalone when CavTestPlan is absent).
T.registerGroup <- function( _mod, _gid, _def )
{
    this.Registry[_gid] <- _def;
    if ("CavTestPlan" in ::getroottable() && ::CavTestPlan != null)
        return;
    local plan = {
        Kind = ("Kind" in _def) ? _def.Kind : "world",
        Groups = [_gid],
        Scenario = ("Scenario" in _def) ? _def.Scenario : "scenario.pale_sovereign",
        Seed = ("Seed" in _def) ? _def.Seed : "CAVTEST01",
        Affixes = ("Affixes" in _def) ? _def.Affixes : false
    };
    this.installSuiteRunner(_mod, { Plans = [plan] });
};

// Legacy single-group bootstrap (retained for standalone scripts such as g8_paired_benchmarks.nut).
T.installBootstrap <- function( _mod, _cfg )
{
    this.installSaveGuard(_mod);
    local affixes = "Affixes" in _cfg && _cfg.Affixes;
    local scenarioID = ("Scenario" in _cfg) ? _cfg.Scenario : "scenario.pale_sovereign";
    local seedStr = ("Seed" in _cfg) ? _cfg.Seed : "CAVTEST01";
    local onWorldReady = ("OnWorldReady" in _cfg) ? _cfg.OnWorldReady : null;
    local suppressAutoEvents = ("SuppressAutoEvents" in _cfg) ? _cfg.SuppressAutoEvents : true;

    if (suppressAutoEvents)
    {
        _mod.hook("scripts/events/event_manager", function(q)
        {
            q.update = @(__original) function() {};
        });
    }

    _mod.hook("scripts/states/main_menu_state", function(q)
    {
        q.onUpdate = @(__original) function()
        {
            __original();
            if (T.BootSent)
                return;
            if (this.m.MainMenuScreen == null || !this.m.MainMenuScreen.isVisible() || this.m.MainMenuScreen.isAnimating())
                return;
            if (this.isInLoadingScreen())
                return;
            local now = ::Time.getRealTimeF();
            if (T.BootReadyAt <= 0.0)
            {
                T.BootReadyAt = now + 0.35;
                return;
            }
            if (now < T.BootReadyAt)
                return;
            T.BootSent = true;
            T.setRandomAffixes(affixes);
            try { this.m.ModSettingsShown = true; } catch (e) {}
            local settings = T.makeCampaignSettings(scenarioID, seedStr);
            this.campaign_menu_module_onStartPressed(settings);
        };
    });

    _mod.hook("scripts/states/world_state", function(q)
    {
        q.onUpdate = @(__original) function()
        {
            __original();
            if (T.Done || T.WorldStarted || T.CombatActive)
                return;
            if (::LoadingScreen != null && (::LoadingScreen.isVisible() || ::LoadingScreen.isAnimating()))
                return;
            if (("State" in ::Tactical) && ::Tactical.State != null)
                return;
            if (this.m.CombatProperties != null)
                return;
            try { if (::MSU.Serialization.IsLoading) return; } catch (e) {}

            // Dismiss any opening origin event screen before running tests. It may open first and hide the world
            // screen, so it goes before the check for that screen.
            if (this.m.EventScreen != null && this.m.EventScreen.isVisible())
            {
                if (!this.m.EventScreen.isAnimating())
                {
                    try { this.m.EventScreen.onButtonPressed(0); } catch (eEv) {}
                }
                return;
            }

            if (this.m.WorldScreen == null || !this.m.WorldScreen.isVisible() || this.m.WorldScreen.isAnimating())
                return;

            T.WorldStarted = true;
            try
            {
                this.setPause(true);
                local player = this.getPlayer();
                if (player != null)
                    player.setAttackableByAI(false);
            }
            catch (eP) {}

            if (onWorldReady != null)
            {
                local ws = this;
                ::Time.scheduleEvent(::TimeUnit.Real, 100, function( _tag )
                {
                    try { onWorldReady(ws); }
                    catch (err)
                    {
                        ::logError("[CAV_TEST] OnWorldReady exception: " + err);
                        T.fail(0, "world_ready_exception", "" + err);
                        T.logGroupDone(T.GroupID);
                    }
                }, null);
            }
        };
    });

    _mod.hook("scripts/states/tactical_state", function(q)
    {
        q.isBattleEnded = @(__original) function()
        {
            if (T.CombatActive && T.CombatLockEnd)
                return false;
            return __original();
        };

        q.onUpdate = @(__original) function()
        {
            __original();
            if (("CavTestTurbo50" in ::getroottable()) && ::CavTestTurbo50)
            {
                try { ::Time.setVirtualSpeed(50.0); } catch (eTurbo1) {}
            }
            if (!T.CombatActive || this.isInLoadingScreen())
                return;
            if (!T.CombatReadyFired)
            {
                local active = ::Tactical.TurnSequenceBar.getActiveEntity();
                if (active != null && T.CombatOnReady != null)
                {
                    T.CombatReadyFired = true;
                    try
                    {
                        foreach (u in ::Tactical.Entities.getAllInstancesAsArray())
                        {
                            if (u != null && !::MSU.isNull(u) && !u.isAlliedWithPlayer() && u.isAlive())
                            {
                                u.setActionPoints(0);
                                try { if (u.getAIAgent() != null) u.getAIAgent().setFinished(true); } catch (eAi2) {}
                            }
                        }
                    }
                    catch (eFrz2) {}
                    local fn = T.CombatOnReady;
                    local ts = this;
                    ::Time.scheduleEvent(::TimeUnit.Real, 80, function( _tag )
                    {
                        T.waitUntilIdle(function()
                        {
                            try { fn(ts); }
                            catch (err)
                            {
                                ::logError("[CAV_TEST] OnCombatReady exception: " + err);
                                T.fail(0, "combat_ready_exception", "" + err);
                                T.finishCombatAndContinue(ts);
                            }
                        });
                    }, null);
                }
            }
            if (!T.CombatLeaveSent && this.isBattleEnded() && this.m.TacticalCombatResultScreen != null && this.m.TacticalCombatResultScreen.isVisible())
            {
                T.CombatLeaveSent = true;
                try { this.tactical_combat_result_screen_onLeavePressed(); } catch (eLeave) {}
            }
        };

        q.onFinish = @(__original) function()
        {
            __original();
            if (("CavTestTurbo50" in ::getroottable()) && ::CavTestTurbo50)
            {
                try { T.disableTurbo50(this); } catch (eTD) {}
            }
            if (T.CombatActive)
            {
                T.CombatActive = false;
                T.CombatReadyFired = false;
                T.CombatLeaveSent = false;
                T.CombatLockEnd = false;
                local cb = T.CombatOnFinished;
                T.CombatOnReady = null;
                T.CombatOnFinished = null;
                if (cb != null)
                {
                    ::Time.scheduleEvent(::TimeUnit.Real, 100, function( _tag )
                    {
                        try { cb(); }
                        catch (err) { ::logError("[CAV_TEST] OnCombatFinished exception: " + err); }
                    }, null);
                }
            }
        };
    });
};

// Launch a controlled flat-terrain tactical combat from world_state.
T.startFlatCombat <- function( _worldState, _combatID, _enemySpecs, _onReady, _onFinished = null, _terrain = "tactical.plains" )
{
    this.CombatActive = true;
    this.CombatReadyFired = false;
    this.CombatLeaveSent = false;
    this.MirrorActive = false;
    this.CombatLockEnd = true;
    this.CombatOnReady = _onReady;
    this.CombatOnFinished = _onFinished;
    local props = _worldState.getLocalCombatProperties(_worldState.getPlayer().getPos());
    props.CombatID = _combatID;
    props.IsAutoAssigningBases = false;
    props.IsAttackingLocation = false;
    props.LocationTemplate = null;
    props.TerrainTemplate = _terrain;
    props.Entities = [];
    foreach (spec in _enemySpecs)
        props.Entities.push(spec);
    _worldState.startScriptedCombat(props, false, false, false);
};

// End controlled combat safely after Navigator finishes any movement animation.
T.finishCombatAndContinue <- function( _tacticalState )
{
    local self = this;
    this.waitUntilIdle(function()
    {
        self.CombatLockEnd = false;
        try
        {
            foreach (side in ::Tactical.Entities.getAllInstances())
            {
                if (side == null)
                    continue;
                foreach (e in clone side)
                {
                    if (e != null && !::MSU.isNull(e) && !e.isAlliedWithPlayer() && e.isAlive() && !e.isDying() && e.isPlacedOnMap())
                        e.kill(null, null, ::Const.FatalityType.None, true);
                }
            }
            if (_tacticalState != null)
            {
                local ts = _tacticalState;
                ::Time.scheduleEvent(::TimeUnit.Real, 150, function( _tag )
                {
                    if (!self.CombatActive || self.CombatLeaveSent)
                        return;
                    try
                    {
                        if (ts.isInLoadingScreen())
                            return;
                        // Revealing the result screen is delayed. Fleeing is not the same
                        // as leaving it and must not disable the onUpdate result handler.
                        if (!ts.isBattleEnded())
                            ts.flee(true);
                    }
                    catch (eF) { ::logWarning("[CAV_TEST] finish combat fallback: " + eF); }
                }, null);
            }
        }
        catch (err) { ::logError("[CAV_TEST] combat cleanup failure: " + err); }
    });
};

// Wait until Navigator is not travelling, no Virtual events remain, and no charge is in flight.
T.waitUntilIdle <- function( _cb, _maxPolls = 160 )
{
    local M = ::PaleSovereign.Mounts;
    local state = { Polls = 0 };
    local pollFn = null;
    pollFn = function( _tag )
    {
        local travelling = false;
        local hasEvent = false;
        local charging = (M != null && M.Battle != null && M.Battle.Charge != null);
        try { travelling = ::Tactical.getNavigator().IsTravelling; } catch (e1) {}
        try { hasEvent = ::Time.hasEventScheduled(::TimeUnit.Virtual); } catch (e2) {}
        if ((!travelling && !hasEvent && !charging) || state.Polls >= _maxPolls)
        {
            T.despawnLeftovers();
            _cb();
            return;
        }
        state.Polls += 1;
        ::Time.scheduleEvent(::TimeUnit.Real, 50, pollFn, null);
    };
    ::Time.scheduleEvent(::TimeUnit.Real, 40, pollFn, null);
};

// Run an array of async step functions sequentially: step(next).
T.runSeq <- function( _steps, _onDone )
{
    local idx = { V = 0 };
    local advance = null;
    advance = function()
    {
        if (idx.V >= _steps.len())
        {
            if (_onDone != null)
                _onDone();
            return;
        }
        local stepNum = idx.V + 1;
        local stepFn = _steps[idx.V];
        idx.V += 1;
        T.waitUntilIdle(function()
        {
            local fired = false;
            local nextOnce = function()
            {
                if (fired)
                    return;
                fired = true;
                advance();
            };
            try
            {
                stepFn(nextOnce);
            }
            catch (err)
            {
                ::logError("[CAV_TEST] Async step exception: " + err);
                T.fail(0, "async_step", "step " + stepNum + " threw: " + err);
                nextOnce();
            }
        });
    };
    advance();
};

// Ensure target tile is visible for actor and active entity so skill.use / useForFree never silently fails.
T.ensureVisible <- function( _actor, _tile )
{
    if (_tile == null)
        return;
    try { _tile.addVisibilityForFaction(::Const.Faction.Player); } catch (e1) {}
    try { _tile.addVisibilityForFaction(::Const.Faction.Enemy); } catch (e2) {}
    if (_actor != null && !::MSU.isNull(_actor))
    {
        try { _tile.addVisibilityForFaction(_actor.getFaction()); } catch (e3) {}
        try { _actor.updateVisibilityForFaction(); } catch (e4) {}
    }
    try
    {
        local active = ::Tactical.TurnSequenceBar.getActiveEntity();
        if (active != null && !::MSU.isNull(active) && active.isAlive() && active.isPlacedOnMap()
            && active.getTile().SquareCoords.X > 2 && (_actor == null || ::MSU.isNull(_actor) || active.getID() != _actor.getID()))
        {
            active.updateVisibilityForFaction();
        }
    }
    catch (eActVis) {}
    try { _tile.addVisibilityForCurrentEntity(); } catch (e5) {}
    this.lightArena();
};

// Skill checks ask what the active entity sees, and he stands far away: every visibility update shrinks the arena
// back to his natural sight, which depends on the random map. Light all arena tiles again after each update.
T.Arena <- null;
T.countHidden <- function()
{
    local hidden = 0;
    if (this.Arena != null && ("Tactical" in ::getroottable()) && ::Tactical != null && ::Tactical.isActive())
        for (local x = this.Arena.X; x < this.Arena.X + this.Arena.W; ++x)
            for (local y = this.Arena.Y; y < this.Arena.Y + this.Arena.H; ++y)
            {
                if (!::Tactical.isValidTileSquare(x, y))
                    continue;
                local tile = ::Tactical.getTileSquare(x, y);
                if (tile != null && !tile.IsVisibleForEntity)
                    hidden += 1;
            }
    return hidden;
};
T.lightArena <- function()
{
    if (this.Arena == null || !("Tactical" in ::getroottable()) || ::Tactical == null || !::Tactical.isActive())
        return;
    for (local x = this.Arena.X - this.Margin; x < this.Arena.X + this.Arena.W + this.Margin; ++x)
        for (local y = this.Arena.Y - this.Margin; y < this.Arena.Y + this.Arena.H + this.Margin; ++y)
        {
            if (!::Tactical.isValidTileSquare(x, y))
                continue;
            local tile = ::Tactical.getTileSquare(x, y);
            if (tile != null)
                try { tile.addVisibilityForCurrentEntity(); } catch (e) {}
        }
};

// Reveal a whole tactical arena around (_cx, _cy) for both factions and current active entity.
T.revealArena <- function( _cx, _cy, _radius = 8 )
{
    local sz = ::Tactical.getMapSize();
    local minX = ::Math.max(0, _cx - _radius);
    local maxX = ::Math.min(sz.X - 1, _cx + _radius);
    local minY = ::Math.max(0, _cy - _radius);
    local maxY = ::Math.min(sz.Y - 1, _cy + _radius);
    for (local x = minX; x <= maxX; ++x)
    {
        for (local y = minY; y <= maxY; ++y)
        {
            local tile = ::Tactical.getTileSquare(x, y);
            if (tile == null)
                continue;
            try { tile.addVisibilityForFaction(::Const.Faction.Player); } catch (e1) {}
            try { tile.addVisibilityForFaction(::Const.Faction.Enemy); } catch (e2) {}
            try { tile.addVisibilityForCurrentEntity(); } catch (e3) {}
        }
    }
    local active = ::Tactical.TurnSequenceBar.getActiveEntity();
    if (active != null && !::MSU.isNull(active) && active.isAlive() && active.isPlacedOnMap())
    {
        try { active.updateVisibilityForFaction(); } catch (e4) {}
    }
};

// Safely place or move an actor onto (x, y) while Navigator is idle.
// clear() only takes the ground details away. A tree or rock of the random map stays and blocks the tile without a
// word: teleport does nothing, and spawnEntity puts the unit on top of it.
T.clearTile <- function( _tile )
{
    if (!_tile.IsEmpty && !_tile.IsOccupiedByActor)
        _tile.removeObject();
    _tile.clear();
};

T.placeAt <- function( _actor, _x, _y )
{
    if (_actor == null || ::MSU.isNull(_actor) || !_actor.isAlive() || _actor.isDying())
        return null;
    local tile = ::Tactical.getTileSquare(_x, _y);
    if (tile == null)
        return null;
    if (tile.IsOccupiedByActor && tile.getEntity() != null && !::MSU.isEqual(tile.getEntity(), _actor))
        return null;
    if (!tile.IsEmpty && !tile.IsOccupiedByActor)
        this.clearTile(tile);
    if (_actor.isPlacedOnMap())
    {
        local prevFree = null;
        try
        {
            prevFree = ::PaleSovereign.Mounts.Battle.FreeMove;
            ::PaleSovereign.Mounts.Battle.FreeMove = _actor.getID();
        }
        catch (e0) {}
        ::Tactical.getNavigator().teleport(_actor, tile, null, null, false, 0.0);
        try { ::PaleSovereign.Mounts.Battle.FreeMove = prevFree; } catch (e1) {}
    }
    else
    {
        ::Tactical.addEntityToMap(_actor, tile.Coords.X, tile.Coords.Y);
    }
    this.ensureVisible(_actor, tile);
    return tile;
};

// Park all existing tactical units out of the test rectangle so arena tiles are unobstructed.
// The Margin around it is cleared and lit as well: retreats, pulls and wheel-abouts step over the edge onto random terrain.
T.Margin <- 4;
T.prepareFlatArena <- function( _w = 10, _h = 7 )
{
    local sz = ::Tactical.getMapSize();
    local ox = ::Math.max(4, (sz.X / 2) - (_w / 2));
    local oy = ::Math.max(4, (sz.Y / 2) - (_h / 2));
    local slot = 0, slots = 2 * (sz.Y - 2);
    local all = ::Tactical.Entities.getAllInstancesAsArray();
    foreach (u in all)
    {
        if (u == null || ::MSU.isNull(u) || !u.isPlacedOnMap())
            continue;
        // Everyone, not only those inside: the enemy spawns at a random spot and would walk in while the tests run.
        if (u.getTile().SquareCoords.X > 2)
        {
            // Skip parking tiles blocked by trees or rocks; a unit left behind would collide with test spawns.
            local dst = null;
            while (dst == null && slot < slots)
            {
                local tile = ::Tactical.getTileSquare(1 + slot % 2, 1 + slot / 2);
                slot += 1;
                if (tile != null && tile.IsEmpty)
                    dst = tile;
            }
            if (dst != null)
                ::Tactical.getNavigator().teleport(u, dst, null, null, false, 0.0);
        }
    }
    for (local x = ox - this.Margin; x < ox + _w + this.Margin; ++x)
    {
        for (local y = oy - this.Margin; y < oy + _h + this.Margin; ++y)
        {
            local tile = ::Tactical.getTileSquare(x, y);
            if (tile == null)
                continue;
            this.clearTile(tile);
            tile.Level = 0;
            tile.Type = ::Const.Tactical.TerrainType.FlatGround;
            tile.IsBadTerrain = false;
        }
    }
    this.revealArena(ox + _w / 2, oy + _h / 2, ::Math.max(_w, _h));
    this.Arena = { X = ox, Y = oy, W = _w, H = _h };
    this.lightArena();
    return this.Arena;
};

// Spawn an entity directly onto the tactical map and reveal it.
T.spawnUnit <- function( _script, _faction, _x, _y, _equipRandom = false )
{
    local tile = ::Tactical.getTileSquare(_x, _y);
    if (tile == null)
        return null;
    // Someone left over on this tile would share it with the new unit, and the test would read the wrong one.
    if (tile.IsOccupiedByActor && tile.getEntity() != null)
    {
        local other = tile.getEntity(), sz = ::Tactical.getMapSize(), parked = null;
        for (local i = 0; i < 2 * (sz.Y - 2) && parked == null; ++i)
        {
            local spot = ::Tactical.getTileSquare(1 + i % 2, 1 + i / 2);
            if (spot != null && spot.IsEmpty)
                parked = this.placeAt(other, 1 + i % 2, 1 + i / 2);
        }
        ::logInfo("[CAV_TEST][INFO] moved " + other.getName() + " off " + _x + "," + _y + (parked == null ? " FAILED" : ""));
    }
    if (!tile.IsEmpty && !tile.IsOccupiedByActor)
        this.clearTile(tile);
    local ent = ::Tactical.spawnEntity(_script, tile.Coords.X, tile.Coords.Y);
    if (ent == null)
        return null;
    ent.setFaction(_faction);
    try { ent.setDiscovered(true); } catch (eD) {}
    try { ent.m.IsHiddenToPlayer = false; } catch (eH) {}
    if (_equipRandom)
    {
        try { ent.assignRandomEquipment(); } catch (e) {}
    }
    ent.getSkills().update();
    this.ensureVisible(ent, ent.getTile());
    return ent;
};

// Actors whose removal had to wait because someone was still moving; without this they block tiles of the next test.
T.Leftovers <- [];
T.despawnLeftovers <- function()
{
    local list = this.Leftovers;
    this.Leftovers = [];
    foreach (a in list)
        this.despawnUnit(a);
};

// Safely remove a test actor from map; while Navigator.IsTravelling the removal waits for the next idle moment.
T.despawnUnit <- function( _actor )
{
    if (_actor == null || ::MSU.isNull(_actor))
        return;
    try
    {
        if (::Tactical.getNavigator().IsTravelling)
        {
            this.Leftovers.push(_actor);
            return;
        }
        if (_actor.isPlacedOnMap())
            _actor.removeFromMap();
    }
    catch (e) {}
};

// Unequip main/off/body/head and equip specified scripts cleanly.
T.equipLoadout <- function( _actor, _mainScript = null, _offScript = null, _bodyScript = null, _headScript = null )
{
    local items = _actor.getItems();
    foreach (slot in [::Const.ItemSlot.Mainhand, ::Const.ItemSlot.Offhand, ::Const.ItemSlot.Body, ::Const.ItemSlot.Head])
    {
        local old = items.getItemAtSlot(slot);
        if (old != null && old != -1)
            items.unequip(old);
    }
    if (_bodyScript != null)
        items.equip(::new(_bodyScript));
    if (_headScript != null)
        items.equip(::new(_headScript));
    if (_mainScript != null)
        items.equip(::new(_mainScript));
    if (_offScript != null)
        items.equip(::new(_offScript));
    _actor.getSkills().update();
};

// Deterministically tune body/head armor StaminaModifier so M.getWeight(_actor) equals _weight.
T.setExactArmorWeight <- function( _actor, _weight )
{
    local items = _actor.getItems();
    local body = items.getItemAtSlot(::Const.ItemSlot.Body);
    local head = items.getItemAtSlot(::Const.ItemSlot.Head);
    if (body == null || body == -1)
    {
        body = ::new("scripts/items/armor/linen_tunic");
        items.equip(body);
    }
    if (head != null && head != -1)
    {
        head.m.StaminaModifier = 0;
        head.m.BBF_BaseStaminaModifier <- 0;
    }
    local wNeg = -_weight.tointeger();
    body.m.StaminaModifier = wNeg;
    body.m.BBF_BaseStaminaModifier <- wNeg;
    _actor.getSkills().update();
    body.m.StaminaModifier = wNeg;
};

// Construct a fixed physical HitInfo for controlled body/head split tests.
T.makePhysicalHit <- function( _regularDmg, _armorDmg, _directFrac, _bodyPart = 0 )
{
    local hit = clone ::Const.Tactical.HitInfo;
    hit.DamageRegular = _regularDmg;
    hit.DamageArmor = _armorDmg;
    hit.DamageDirect = _directFrac;
    hit.BodyPart = _bodyPart;
    hit.BodyDamageMult = 1.0;
    hit.FatalityChanceMult = 0.0;
    hit.PaleMountPhysical <- true;
    hit.PaleMountFixed <- true;
    return hit;
};

// Add a perk skill cleanly if not already present.
T.givePerk <- function( _actor, _scriptPath )
{
    local sk = ::new(_scriptPath);
    if (!_actor.getSkills().hasSkill(sk.getID()))
        _actor.getSkills().add(sk);
    _actor.getSkills().update();
    return sk;
};

// Find a clear line of tiles starting at _origin in hex direction _dir of length _steps.
T.traceLine <- function( _origin, _dir, _steps )
{
    local out = [_origin];
    local cur = _origin;
    for (local i = 0; i < _steps; ++i)
    {
        if (!cur.hasNextTile(_dir))
            return null;
        cur = cur.getNextTile(_dir);
        out.push(cur);
    }
    return out;
};

// Find a straight direction inside _arena with _dist + 1 empty flat tiles.
T.findStraightLine <- function( _arena, _dist )
{
    local candidateYs = [_arena.Y + (_arena.H / 2)];
    for (local oy = 0; oy < _arena.H; ++oy)
    {
        local cy = _arena.Y + oy;
        if (candidateYs.find(cy) == null)
            candidateYs.push(cy);
    }
    foreach (sy in candidateYs)
    {
        for (local ox = 0; ox < _arena.W; ++ox)
        {
            local start = ::Tactical.getTileSquare(_arena.X + ox, sy);
            if (start == null || !start.IsEmpty)
                continue;
            foreach (d in [1, 2, 0, 3, 4, 5])
            {
                local line = this.traceLine(start, d, _dist + 1);
                if (line == null)
                    continue;
                local valid = true;
                foreach (t in line)
                {
                    if (!t.IsEmpty
                        || t.SquareCoords.X < _arena.X || t.SquareCoords.X >= _arena.X + _arena.W
                        || t.SquareCoords.Y < _arena.Y || t.SquareCoords.Y >= _arena.Y + _arena.H)
                    {
                        valid = false;
                        break;
                    }
                }
                if (valid)
                    return { Dir = d, Tiles = line };
            }
        }
    }
    return null;
};
