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
        BootSent = false,
        BootReadyAt = 0.0,
        WorldStarted = false,
        CombatActive = false,
        CombatReadyFired = false,
        CombatOnReady = null,
        CombatOnFinished = null,
        CombatLockEnd = false,
        SaveGuardInstalled = false
    };
}

local T = ::CavTest;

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

// Bootstrap hooks for a test group: starts a fresh campaign, enters world_state, invokes _onWorldReady.
// 随机词条会让同一场测试的数值对不上，所以默认关掉。只改内存里的开关，不写玩家的模组设置。
T.stopRandomAffixes <- function()
{
    if (!("BBFusion" in ::getroottable()))
        return;
    local D = ::BBFusion.Diablo, apply = D.__ApplyMSUSettings;
    D.__ApplyMSUSettings = function( _phase = "early" )
    {
        apply(_phase);
        ::BBFusion.Diablo.MSU.EnableRandomStats = false;
    };
    D.MSU.EnableRandomStats = false;
    ::logInfo("[CAV_TEST] random affixes off");
};

// 要带着随机词条测，就在 _cfg 里写 Affixes = true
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
                T.BootReadyAt = now + 1.5;
                return;
            }
            if (now < T.BootReadyAt)
                return;
            T.BootSent = true;
            if (!affixes)
                T.stopRandomAffixes();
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
                ::Time.scheduleEvent(::TimeUnit.Real, 250, function( _tag )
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
            if (!T.CombatActive || this.isInLoadingScreen())
                return;
            if (!T.CombatReadyFired)
            {
                local active = ::Tactical.TurnSequenceBar.getActiveEntity();
                if (active != null && T.CombatOnReady != null)
                {
                    T.CombatReadyFired = true;
                    local fn = T.CombatOnReady;
                    local ts = this;
                    ::Time.scheduleEvent(::TimeUnit.Real, 150, function( _tag )
                    {
                        try { fn(ts); }
                        catch (err)
                        {
                            ::logError("[CAV_TEST] OnCombatReady exception: " + err);
                            T.fail(0, "combat_ready_exception", "" + err);
                            T.finishCombatAndContinue(ts);
                        }
                    }, null);
                }
            }
            if (this.isBattleEnded() && this.m.TacticalCombatResultScreen != null && this.m.TacticalCombatResultScreen.isVisible())
            {
                try { this.tactical_combat_result_screen_onLeavePressed(); } catch (eLeave) {}
            }
        };

        q.onFinish = @(__original) function()
        {
            __original();
            if (T.CombatActive)
            {
                T.CombatActive = false;
                T.CombatReadyFired = false;
                T.CombatLockEnd = false;
                local cb = T.CombatOnFinished;
                T.CombatOnReady = null;
                T.CombatOnFinished = null;
                if (cb != null)
                {
                    ::Time.scheduleEvent(::TimeUnit.Real, 300, function( _tag )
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
            local enemies = clone ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Enemy);
            foreach (e in enemies)
            {
                if (e != null && !::MSU.isNull(e) && e.isAlive() && !e.isDying() && e.isPlacedOnMap())
                    e.kill(null, null, ::Const.FatalityType.None, true);
            }
            if (_tacticalState != null)
            {
                local ts = _tacticalState;
                ::Time.scheduleEvent(::TimeUnit.Real, 300, function( _tag )
                {
                    try
                    {
                        if (ts.m.TacticalCombatResultScreen != null && ts.m.TacticalCombatResultScreen.isVisible())
                            ts.tactical_combat_result_screen_onLeavePressed();
                        else
                            ts.flee(true);
                    }
                    catch (eF) {}
                }, null);
            }
        }
        catch (err) {}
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
        local stepFn = _steps[idx.V];
        idx.V += 1;
        T.waitUntilIdle(function()
        {
            try
            {
                stepFn(advance);
            }
            catch (err)
            {
                ::logError("[CAV_TEST] Async step exception: " + err);
                advance();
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
    try { _tile.addVisibilityForCurrentEntity(); } catch (e5) {}
    this.lightArena();
};

// Skill checks ask what the active entity sees, and he stands far away: every visibility update shrinks the arena
// back to his natural sight, which depends on the random map. Light all arena tiles again after each update.
T.Arena <- null;
T.countHidden <- function()
{
    local hidden = 0;
    if (this.Arena != null)
        for (local x = this.Arena.X; x < this.Arena.X + this.Arena.W; ++x)
            for (local y = this.Arena.Y; y < this.Arena.Y + this.Arena.H; ++y)
            {
                local tile = ::Tactical.getTileSquare(x, y);
                if (tile != null && !tile.IsVisibleForEntity)
                    hidden += 1;
            }
    return hidden;
};
T.lightArena <- function()
{
    if (this.Arena == null)
        return;
    for (local x = this.Arena.X - this.Margin; x < this.Arena.X + this.Arena.W + this.Margin; ++x)
        for (local y = this.Arena.Y - this.Margin; y < this.Arena.Y + this.Arena.H + this.Margin; ++y)
        {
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
