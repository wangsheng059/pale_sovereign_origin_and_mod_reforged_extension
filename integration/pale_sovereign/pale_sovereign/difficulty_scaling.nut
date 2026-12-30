// Day-based difficulty scaling:
// - Vanilla camps, roamers and contracts scale only in the Pale Sovereign origin (S.isActive()).
// - Hub armies (north, south, court, holy) use getArmyMult and scale in every origin.
// - Day 1..30 early-game protection (1.00x); scales to 1.95x @ Day 100, 2.33x @ Day 200, 2.64x @ Day 350+ ("标准强化").
// - Soft-caps effective spawn resources above a moving knee (900 to 1188; 40% slope, never below baseBudget).
// - Converts overflow resources into extra champion chance (+4% per 120 overflow, max +24%; beasts excluded)
//   and late-game non-boss enemy stat tempering (Tier 1..5: +3%..+15% HP, +1..+5 MAtk/RAtk/MDef/RDef).
// - Contracts scale at 75% of the extra increment; Pale Crusaders use max(crusaderLate, extra) without double-dipping;
//   Pale Castle A-table sieges/raids, legendary locations, arena fights, and friendly/neutral forces are exempted.
local S = ::PaleSovereign;
local mod = S.Mod;

S.Difficulty <- {
    Defaults = {
        PaleDiff_Preset = "标准强化",
        PaleDiff_CustomIntensity = 100,
        PaleDiff_SoftCapOverflow = true,
        PaleDiff_LateStatTemper = true,
        PaleDiff_ContractScaling = true
    },

    PresetScalars = {
        ["关闭"] = 0.0,
        ["温和"] = 0.65,
        ["标准强化"] = 1.0,
        ["高难灾厄"] = 1.5
    },

    // Curve milestones (Standard preset, scalar = 1.0)
    ProtectionDays = 30.0,
    SoftCapStart = 900.0,
    SoftCapSlope = 0.40,
    CampHardCap = 1500.0,
    PartyHardCap = 1100.0,
    ContractWeight = 0.75,
    OverflowPerChampStep = 120.0,
    ChampPctPerStep = 4.0,
    MaxBonusChamp = 24,
    TemperMinOverflow = 100.0,
    TemperStep = 150.0,
    MaxTemperTier = 5,

    // Re-entrancy and context guards
    BypassDepth = 0,
    InCreateDefendersDepth = 0,
    InContractDepth = 0,
    ActiveBonusChamp = 0,
    PendingScriptedOverflow = 0,
    PendingScriptedTime = -1000.0,
    WrappedCommon = false,
    WrappedHelpers = false,
    InstalledVeryLate = false,

    // Flag keys stored on world entities (automatically serialized via BB TagCollection)
    FlagOverflow = "PaleDiffOverflow",
    FlagMultPct = "PaleDiffMultPct",
    FlagBonusChamp = "PaleDiffBonusChamp",
    FlagTemperTier = "PaleDiffTemperTier",
    FlagScaledDay = "PaleDiffScaledDay",

    // Spawn lists that represent non-combat or civilian caravans/militia and should never be scaled
    ExemptSpawnListKeys = {
        Caravan = true,
        NobleCaravan = true,
        SouthernCaravan = true,
        Peasants = true,
        PeasantsArmed = true,
        PeasantsSouthern = true,
        Militia = true
    },

    // Substrings for unique bosses / dependent sub-entities excluded from late-game stat tempering
    TemperExcludedSubstrings = [
        "lindwurm_tail",
        "kraken",
        "trickster_god",
        "skeleton_lich",
        "lorekeeper",
        "pale_crusader_boss_",
        "black_pyramid_",
        "barbarian_madman",
        "phylactery",
        "flying_skull",
        "mirror_image",
        "flesh_golem_boss"
    ]
};

local D = S.Difficulty;

D.getSetting <- function( _id, _fallback = null )
{
    try
    {
        if ("MSU" in S && S.MSU != null && S.MSU.ModSettings != null)
        {
            local setting = S.MSU.ModSettings.getSetting(_id);
            if (setting != null)
                return setting.getValue();
        }
    }
    catch (e) {}
    if (_id in this.Defaults)
        return this.Defaults[_id];
    return _fallback;
};

D.getWorldDays <- function()
{
    try
    {
        if (("World" in ::getroottable()) && ::World != null && ("getTime" in ::World) && ::World.getTime() != null)
            return ::World.getTime().Days;
    }
    catch (e) {}
    return 0;
};

D.getIntensityScalar <- function()
{
    local preset = this.getSetting("PaleDiff_Preset", "标准强化");
    if (preset == "自定义")
    {
        local pct = 100.0;
        try { pct = this.getSetting("PaleDiff_CustomIntensity", 100).tofloat(); } catch (e) { pct = 100.0; }
        return ::Math.maxf(0.0, ::Math.minf(2.0, pct / 100.0));
    }
    if (preset in this.PresetScalars)
        return this.PresetScalars[preset];
    return 1.0;
};

D.isEnabled <- function()
{
    if (!S.isActive())
        return false;
    return this.getIntensityScalar() > 0.0001;
};

// Keep the original curve through day 49. Reach 1.50 times the old day-100
// budget on day 100, then slow the growth rate toward the late-game ceiling.
D.midgameRamp <- function( day )
{
    return ::Math.maxf(0.0,::Math.minf(1.0,(day-49.0)/51.0));
};
D.fieldPressure <- function( day )
{
    if (day<50) return 0.0;
    return this.midgameRamp(day) * ::Math.minf(1.0,this.getIntensityScalar());
};
D.getBaseExtraMult <- function( _days = null )
{
    local d = _days != null ? _days.tofloat() : this.getWorldDays().tofloat();
    if (d <= this.ProtectionDays) return 1.0;
    if (d <= 100.0)
        return 1.0 + 0.30 * ((d - this.ProtectionDays) / (100.0 - this.ProtectionDays)) + 0.65 * this.midgameRamp(d);
    if (d <= 200.0) return 1.95 + 0.38 * ((d - 100.0) / 100.0);
    if (d < 350.0) return 2.33 + 0.31 * ((d - 200.0) / 150.0);
    return 2.64;
};

// Hub armies use the same day curve in every origin. Vanilla camps, roamers and
// contracts stay behind isEnabled() and only scale for the Pale Sovereign origin.
D.getArmyMult <- function( _days = null )
{
    return 1.0 + (this.getBaseExtraMult(_days) - 1.0) * this.getIntensityScalar();
};

// Category: "camp" (100%), "roamer" (100%), "contract" (75% of increment when PaleDiff_ContractScaling is on)
D.getExtraMult <- function( _category = "camp", _days = null )
{
    if (!this.isEnabled())
        return 1.0;
    local scalar = this.getIntensityScalar();
    local baseMult = this.getBaseExtraMult(_days);
    local inc = (baseMult - 1.0) * scalar;
    if (inc <= 0.0)
        return 1.0;
    if (_category == "contract")
    {
        if (!this.getSetting("PaleDiff_ContractScaling", true))
            return 1.0;
        inc *= this.ContractWeight;
    }
    return 1.0 + inc;
};

D.calcTemperTier <- function( _overflow )
{
    if (_overflow == null || _overflow < this.TemperMinOverflow)
        return 0;
    local t = ::Math.floor((_overflow.tofloat() + 50.0) / this.TemperStep).tointeger();
    return ::Math.max(1, ::Math.min(this.MaxTemperTier, t));
};

D.calcBonusChamp <- function( _overflow )
{
    if (_overflow == null || _overflow <= 0.0)
        return 0;
    local pct = ::Math.floor((_overflow.tofloat() / this.OverflowPerChampStep) * this.ChampPctPerStep).tointeger();
    return ::Math.max(0, ::Math.min(this.MaxBonusChamp, pct));
};

// Grow the knee and ceilings more slowly than the budget. Keep the original floor.
D.applySoftCap <- function( _baseBudget, _rawBudget, _category = "camp", _days = null )
{
    local baseVal = ::Math.maxf(0.0, _baseBudget.tofloat());
    local rawVal = ::Math.maxf(baseVal, _rawBudget.tofloat());
    if (!this.getSetting("PaleDiff_SoftCapOverflow", true))
    {
        return {
            Base = baseVal,
            Raw = rawVal,
            Effective = rawVal,
            Overflow = 0.0,
            BonusChamp = 0,
            TemperTier = 0
        };
    }

    local room = 1.0 + 0.32 * this.fieldPressure(_days==null ? this.getWorldDays() : _days);
    local knee = this.SoftCapStart * room;
    local cfgHardCap = (_category == "camp") ? this.CampHardCap : this.PartyHardCap;
    local hardCap = ::Math.maxf(cfgHardCap * room, baseVal);
    local softEff = rawVal <= knee ? rawVal : ::Math.minf(hardCap, knee + (rawVal - knee) * this.SoftCapSlope);
    local eff = ::Math.maxf(baseVal, softEff);
    local overflow = ::Math.maxf(0.0, rawVal - eff);

    return {
        Base = baseVal,
        Raw = rawVal,
        Effective = eff,
        Overflow = overflow,
        BonusChamp = this.calcBonusChamp(overflow),
        TemperTier = this.calcTemperTier(overflow)
    };
};

// ---------------- Entity & Faction Guards ----------------

D.isCrusaderFactionID <- function( _factionID )
{
    if (_factionID == null)
        return false;
    try
    {
        if (("PaleCrusaders" in ::Const.Faction) && _factionID == ::Const.Faction.PaleCrusaders)
            return true;
    }
    catch (e) {}
    try
    {
        if ("getCrusaderFaction" in S)
        {
            local cf = S.getCrusaderFaction();
            if (cf != null && cf.getID() == _factionID)
                return true;
        }
    }
    catch (e2) {}
    return false;
};

D.isCrusaderWorldEntity <- function( _entity )
{
    if (_entity == null || ::MSU.isNull(_entity))
        return false;
    try
    {
        local tid = _entity.getTypeID();
        if (tid == "location.pale_crusader_outpost" || tid == "location.pale_crusader_bastion")
            return true;
    }
    catch (e) {}
    try
    {
        return this.isCrusaderFactionID(_entity.getFaction());
    }
    catch (e2) {}
    return false;
};

D.isArenaContractActive <- function()
{
    try
    {
        if (("Contracts" in ::World) && ::World.Contracts != null)
        {
            local active = ::World.Contracts.getActiveContract();
            if (active != null && !::MSU.isNull(active))
            {
                local cid = active.getType();
                if (typeof cid == "string" && cid.find("arena") != null)
                    return true;
            }
        }
    }
    catch (e) {}
    return false;
};

D.isExemptSpawnList <- function( _partyList )
{
    if (_partyList == null || !("World" in ::Const) || !("Spawn" in ::Const.World))
        return false;
    try
    {
        foreach (k, _ in this.ExemptSpawnListKeys)
        {
            if ((k in ::Const.World.Spawn) && ::Const.World.Spawn[k] == _partyList)
                return true;
        }
    }
    catch (e) {}
    return false;
};

D.isBeastTroopDef <- function( _tdef )
{
    if (_tdef == null || typeof _tdef != "table")
        return false;
    try
    {
        if (("AC_PH_Compat" in ::getroottable()) && ::AC_PH_Compat != null && ("isBeastTroopDef" in ::AC_PH_Compat))
            return ::AC_PH_Compat.isBeastTroopDef(_tdef);
    }
    catch (e) {}
    return false;
};

D.isBeastPartyList <- function( _partyList )
{
    if (_partyList == null)
        return false;
    try
    {
        if (("AC_PH_Compat" in ::getroottable()) && ::AC_PH_Compat != null && ("isBeastPartyList" in ::AC_PH_Compat))
            return ::AC_PH_Compat.isBeastPartyList(_partyList);
    }
    catch (e) {}
    return false;
};

D.isBeastsFactionID <- function( _factionID )
{
    if (_factionID == null)
        return false;
    try
    {
        if (("AC_PH_Compat" in ::getroottable()) && ::AC_PH_Compat != null && ("isBeastsFactionID" in ::AC_PH_Compat))
            return ::AC_PH_Compat.isBeastsFactionID(_factionID);
    }
    catch (e) {}
    try
    {
        if (("FactionManager" in ::World) && ::World.FactionManager != null)
        {
            local bf = ::World.FactionManager.getFactionOfType(::Const.FactionType.Beasts);
            if (bf != null && bf.getID() == _factionID)
                return true;
        }
    }
    catch (e2) {}
    return false;
};

D.isHostileFactionID <- function( _factionID )
{
    if (_factionID == null)
        return false;
    if (_factionID == ::Const.Faction.Player || _factionID == ::Const.Faction.PlayerAnimals || _factionID == ::Const.Faction.Civilian)
        return false;
    try
    {
        if (("FactionManager" in ::World) && ::World.FactionManager != null)
        {
            local fac = ::World.FactionManager.getFaction(_factionID);
            if (fac != null)
            {
                if (fac.isAlliedWithPlayer())
                    return false;
                local ft = fac.getType();
                if (ft == ::Const.FactionType.Player || ft == ::Const.FactionType.FreeCompany)
                    return false;
            }
        }
    }
    catch (e) {}
    return true;
};

D.isEligibleHostileWorldEntity <- function( _entity )
{
    if (_entity == null || ::MSU.isNull(_entity))
        return false;
    try
    {
        if (_entity.isAlliedWithPlayer())
            return false;
    }
    catch (e) { return false; }

    // Exclude player Strongholds, Pale Castles, and Pale Conquered Towns
    try
    {
        if (("isCastle" in S) && S.isCastle(_entity))
            return false;
        if (("conquestMode" in S) && S.conquestSpec(_entity).Governed)
            return false;
    }
    catch (e2) {}
    try
    {
        local tid = _entity.getTypeID();
        if (typeof tid == "string" && (tid.find("stronghold") != null || tid == "location.pale_crusader_hq"))
            return false;
    }
    catch (e3) {}

    // Exclude settlements (towns/citadels) unless explicitly spawned as combat parties
    try
    {
        if (::isKindOf(_entity, "settlement"))
            return false;
    }
    catch (e4) {}

    try
    {
        local fid = _entity.getFaction();
        if (!this.isHostileFactionID(fid))
            return false;
    }
    catch (e5) {}

    return true;
};

D.isEligibleScalingCamp <- function( _location )
{
    if (!this.isEligibleHostileWorldEntity(_location))
        return false;
    try
    {
        if (!_location.isLocationType(::Const.World.LocationType.Lair))
            return false;
        if (_location.isLocationType(::Const.World.LocationType.Unique))
            return false;
        if (!_location.m.IsScalingDefenders)
            return false;
    }
    catch (e) { return false; }
    return true;
};

// Resolve Crusader incremental multiplier using "max, never double-dip":
// totalMult = max(alreadyBakedCrusaderMult, targetExtraMult) -> delta = totalMult / alreadyBakedCrusaderMult.
D.resolveCrusaderCampDelta <- function( _camp, _targetExtraMult )
{
    local baked = 1.0;
    try
    {
        local flags = _camp.getFlags();
        local baseRes = flags != null ? flags.getAsInt("PaleBaseRes") : 0;
        if (baseRes > 0 && _camp.m.Resources > baseRes)
            baked = _camp.m.Resources.tofloat() / baseRes.tofloat();
    }
    catch (e) { baked = 1.0; }
    local target = ::Math.maxf(baked, _targetExtraMult);
    return {
        Baked = baked,
        TotalMult = target,
        Delta = target / ::Math.maxf(1.0, baked)
    };
};

D.resolveCrusaderPartyDelta <- function( _targetExtraMult, _days = null )
{
    local baked = 1.0;
    try
    {
        if ("crusaderLateGameResourceMult" in S)
            baked = ::Math.maxf(1.0, S.crusaderLateGameResourceMult(_days));
    }
    catch (e) { baked = 1.0; }
    local target = ::Math.maxf(baked, _targetExtraMult);
    return {
        Baked = baked,
        TotalMult = target,
        Delta = target / ::Math.maxf(1.0, baked)
    };
};

D.recordEntityScalingFlags <- function( _entity, _totalMult, _resInfo, _mergeMax = false )
{
    if (_entity == null || ::MSU.isNull(_entity))
        return;
    try
    {
        local flags = _entity.getFlags();
        if (flags == null)
            return;
        local multPct = ::Math.round(_totalMult * 100.0).tointeger();
        local ov = ::Math.round(_resInfo.Overflow).tointeger();
        local bc = _resInfo.BonusChamp.tointeger();
        local tt = _resInfo.TemperTier.tointeger();
        if (_mergeMax)
        {
            multPct = ::Math.max(flags.getAsInt(this.FlagMultPct), multPct);
            ov = ::Math.max(flags.getAsInt(this.FlagOverflow), ov);
            bc = ::Math.max(flags.getAsInt(this.FlagBonusChamp), bc);
            tt = ::Math.max(flags.getAsInt(this.FlagTemperTier), tt);
        }
        flags.set(this.FlagMultPct, multPct);
        flags.set(this.FlagOverflow, ov);
        flags.set(this.FlagBonusChamp, bc);
        flags.set(this.FlagTemperTier, tt);
        flags.set(this.FlagScaledDay, this.getWorldDays().tointeger());
    }
    catch (e) {}
};

D.clearEntityScalingFlags <- function( _entity )
{
    if (_entity == null || ::MSU.isNull(_entity))
        return;
    try
    {
        local flags = _entity.getFlags();
        if (flags == null)
            return;
        flags.remove(this.FlagMultPct);
        flags.remove(this.FlagOverflow);
        flags.remove(this.FlagBonusChamp);
        flags.remove(this.FlagTemperTier);
        flags.remove(this.FlagScaledDay);
    }
    catch (e) {}
};

D.isTemperExcludedActor <- function( _actor )
{
    if (_actor == null || ::MSU.isNull(_actor))
        return true;
    local script = "";
    try { script = ::IO.scriptFilenameByHash(_actor.ClassNameHash); } catch (e) { script = ""; }
    if (typeof script == "string" && script.len() > 0)
    {
        foreach (sub in this.TemperExcludedSubstrings)
        {
            if (script.find(sub) != null)
                return true;
        }
    }
    return false;
};

D.applyBattleTemper <- function( _strategicProperties )
{
    if (!this.isEnabled() || !this.getSetting("PaleDiff_LateStatTemper", true))
        return;
    if (("State" in ::Tactical) && ::Tactical.State != null && ::Tactical.State.isScenarioMode())
        return;
    if (_strategicProperties == null)
        return;
    if (("IsArenaMode" in _strategicProperties) && _strategicProperties.IsArenaMode)
        return;

    // Exempt Pale Castle A-table siege and Legendary Crusader HQ
    local cid = ("CombatID" in _strategicProperties) ? _strategicProperties.CombatID : "";
    if (cid == "Stronghold")
        return;
    try
    {
        if (("LocationTemplate" in _strategicProperties) && _strategicProperties.LocationTemplate != null
            && ("Template" in _strategicProperties.LocationTemplate) && _strategicProperties.LocationTemplate.Template.len() > 0
            && _strategicProperties.LocationTemplate.Template[0] == "tactical.pale_crusader_hq")
            return;
    }
    catch (e) {}

    local overflow = 0;
    if ("PaleDiffOverflow" in _strategicProperties)
        overflow = _strategicProperties.PaleDiffOverflow;

    // Fallback: inspect participating hostile world entities directly
    if (overflow <= 0 && ("Parties" in _strategicProperties) && _strategicProperties.Parties != null)
    {
        foreach (p in _strategicProperties.Parties)
        {
            if (p == null || ::MSU.isNull(p))
                continue;
            try
            {
                if (p.isAlliedWithPlayer())
                    continue;
                if (p.isLocationType(::Const.World.LocationType.Unique))
                    return;
            }
            catch (e2) {}
            try
            {
                local ov = p.getFlags().getAsInt(this.FlagOverflow);
                if (ov > overflow)
                    overflow = ov;
            }
            catch (e3) {}
        }
    }

    // Fallback: consume recent scripted combat overflow from addUnitsToCombat
    if (overflow <= 0 && this.PendingScriptedOverflow > 0)
    {
        local now = 0.0;
        try { now = ::Time.getRealTimeF(); } catch (e4) { now = 0.0; }
        if (now - this.PendingScriptedTime <= 10.0)
            overflow = this.PendingScriptedOverflow;
    }
    this.PendingScriptedOverflow = 0;

    local tier = this.calcTemperTier(overflow);
    if (tier <= 0)
        return;
    if (!("Entities" in ::Tactical) || ::Tactical.Entities == null)
        return;

    foreach (fac in ::Tactical.Entities.getAllInstances())
    {
        foreach (actor in fac)
        {
            if (actor == null || ::MSU.isNull(actor) || !actor.isAlive() || actor.isDying())
                continue;
            try
            {
                if (actor.isPlayerControlled() || actor.isAlliedWithPlayer())
                    continue;
                local af = actor.getFaction();
                if (af == ::Const.Faction.Player || af == ::Const.Faction.PlayerAnimals || af == ::Const.Faction.Civilian)
                    continue;
            }
            catch (e5) { continue; }

            if (this.isTemperExcludedActor(actor))
                continue;

            try
            {
                local skills = actor.getSkills();
                if (skills != null && !skills.hasSkill("effects.pale_diff_temper"))
                {
                    local eff = ::new(S.SkillDir + "effects/pale_diff_temper_effect");
                    eff.setTier(tier, overflow);
                    skills.add(eff);
                }
            }
            catch (e6) {}
        }
    }

    if (S.Battle != null)
    {
        S.Battle.DiffTemperTier <- tier;
        S.Battle.DiffOverflow <- overflow;
    }
};

// ---------------- Cross-Module Bypass & Contract Wrappers (Normal Queue) ----------------

D.wrapPaleSovereignHelpers <- function()
{
    if (this.WrappedHelpers)
        return;
    this.WrappedHelpers = true;

    // Exempt Pale Castle A-table tiered sieges & daily raids from extra global scaling
    if ("spawnTieredSiegeParty" in S)
    {
        local origSiege = S.spawnTieredSiegeParty;
        S.spawnTieredSiegeParty = function( ... )
        {
            D.BypassDepth += 1;
            local args = [this];
            args.extend(vargv);
            local ret = null;
            local caught = null;
            try { ret = origSiege.acall(args); }
            catch (e) { caught = e; }
            D.BypassDepth = ::Math.max(0, D.BypassDepth - 1);
            if (caught != null)
                throw caught;
            return ret;
        };
    }

    // Tag Pale Nether Contract party spawners so assignTroops uses 75% contract scaling
    foreach (fnName in ["spawnContractVesselParty", "spawnSaltAmbushParty"])
    {
        if (fnName in S)
        {
            local origFn = S[fnName];
            S[fnName] = function( ... )
            {
                D.InContractDepth += 1;
                local args = [this];
                args.extend(vargv);
                local ret = null;
                local caught = null;
                try { ret = origFn.acall(args); }
                catch (e) { caught = e; }
                D.InContractDepth = ::Math.max(0, D.InContractDepth - 1);
                if (caught != null)
                    throw caught;
                return ret;
            };
        }
    }
};

// ---------------- World & Tactical Hooks (VeryLate Queue) ----------------

D.installVeryLateHooks <- function()
{
    if (this.InstalledVeryLate)
        return;
    this.InstalledVeryLate = true;

    // 1. Hostile scaling Lairs: temporarily scale this.m.Resources during createDefenders and always restore it afterward.
    mod.hook("scripts/entity/world/location", function(q)
    {
        q.createDefenders = @(__original) function()
        {
            if (!D.isEnabled() || D.BypassDepth > 0 || !D.isEligibleScalingCamp(this))
            {
                D.clearEntityScalingFlags(this);
                return __original();
            }

            local days = D.getWorldDays();
            local targetExtra = D.getExtraMult("camp", days);
            local isCrusader = D.isCrusaderWorldEntity(this);
            local deltaMult = targetExtra;
            local totalMult = targetExtra;
            if (isCrusader)
            {
                local cr = D.resolveCrusaderCampDelta(this, targetExtra);
                deltaMult = cr.Delta;
                totalMult = cr.TotalMult;
            }

            if (deltaMult <= 1.0001)
            {
                D.clearEntityScalingFlags(this);
                return __original();
            }

            local origRes = this.m.Resources;
            if (origRes <= 0)
                return __original();

            local vanDayMult = ::Math.minf(3.0, 1.0 + days.tofloat() * 0.0075);
            local diffMult = 1.0;
            try { diffMult = ::Const.Difficulty.EnemyMult[::World.Assets.getCombatDifficulty()]; } catch (e) { diffMult = 1.0; }
            local recentMult = 1.0;
            try
            {
                if (::Time.getVirtualTimeF() - this.m.LastSpawnTime <= 60.0)
                    recentMult = 0.75;
            }
            catch (e2) {}

            local baseBudget = origRes.tofloat() * vanDayMult * diffMult * recentMult;
            local rawBudget = baseBudget * deltaMult;
            local resInfo = D.applySoftCap(baseBudget, rawBudget, "camp");
            local ratio = baseBudget > 0.0 ? (resInfo.Effective / baseBudget) : deltaMult;
            local tempRes = ::Math.maxf(origRes.tofloat(), origRes.tofloat() * ratio);

            local prevBonus = D.ActiveBonusChamp;
            D.InCreateDefendersDepth += 1;
            D.ActiveBonusChamp = resInfo.BonusChamp;
            this.m.Resources = tempRes;

            local ret = null;
            local caught = null;
            try { ret = __original(); }
            catch (e3) { caught = e3; }

            // Always restore persistent m.Resources so camp named-item & soul-jade chances stay untouched.
            this.m.Resources = origRes;
            D.ActiveBonusChamp = prevBonus;
            D.InCreateDefendersDepth = ::Math.max(0, D.InCreateDefendersDepth - 1);

            if (caught != null)
                throw caught;

            D.recordEntityScalingFlags(this, totalMult, resInfo, false);
            return ret;
        };

        // Append transparent scaling hint to discovered hostile scaling Lair tooltips.
        q.getTooltip = @(__original) function()
        {
            local ret = __original();
            try
            {
                if (ret != null && D.isEnabled() && D.isEligibleScalingCamp(this))
                {
                    local flags = this.getFlags();
                    local multPct = flags != null ? flags.getAsInt(D.FlagMultPct) : 0;
                    local ov = flags != null ? flags.getAsInt(D.FlagOverflow) : 0;
                    local bc = flags != null ? flags.getAsInt(D.FlagBonusChamp) : 0;
                    local tt = flags != null ? flags.getAsInt(D.FlagTemperTier) : 0;
                    if (multPct > 100 || ov > 0)
                    {
                        local incPct = ::Math.max(0, multPct - 100);
                        local line = "天数资源增幅：" + ::MSU.Text.colorNegative("+" + incPct + "%");
                        if (ov > 0)
                        {
                            local extras = [];
                            if (bc > 0)
                                extras.push("冠军率 +" + bc + "%");
                            if (tt > 0 && D.getSetting("PaleDiff_LateStatTemper", true))
                            {
                                local numerals = ["", "I", "II", "III", "IV", "V"];
                                extras.push("「苍白宿敌淬炼 " + numerals[::Math.min(5, tt)] + "」");
                            }
                            if (extras.len() > 0)
                                line += "（" + extras.reduce(@(a, b) a + "，" + b) + "）";
                        }
                        ret.push({
                            id = 126,
                            type = "hint",
                            icon = "ui/icons/special.png",
                            text = line
                        });
                    }
                }
            }
            catch (e) {}
            return ret;
        };
    });

    // 2. Contracts: scale addUnitsToEntity at 75% increment and tag contract execution scope for spawnEntity calls.
    mod.hook("scripts/contracts/contract", function(q)
    {
        q.addUnitsToEntity = @(__original) function( _worldParty, _party, _resources )
        {
            if (!D.isEnabled() || D.BypassDepth > 0 || D.isArenaContractActive()
                || D.isExemptSpawnList(_party) || !D.isEligibleHostileWorldEntity(_worldParty)
                || _resources == null || _resources <= 0)
            {
                return __original(_worldParty, _party, _resources);
            }

            local mult = D.getExtraMult("contract");
            if (mult <= 1.0001)
                return __original(_worldParty, _party, _resources);

            local baseVal = _resources.tofloat();
            local rawVal = baseVal * mult;
            local resInfo = D.applySoftCap(baseVal, rawVal, "contract");

            local prevBonus = D.ActiveBonusChamp;
            D.InContractDepth += 1;
            D.ActiveBonusChamp = resInfo.BonusChamp;

            local ret = null;
            local caught = null;
            try { ret = __original(_worldParty, _party, resInfo.Effective); }
            catch (e) { caught = e; }

            D.ActiveBonusChamp = prevBonus;
            D.InContractDepth = ::Math.max(0, D.InContractDepth - 1);

            if (caught != null)
                throw caught;

            D.recordEntityScalingFlags(_worldParty, mult, resInfo, true);
            return ret;
        };

        // Mark contract lifecycle frames so faction.spawnEntity inside contracts receives 75% contract scaling.
        // processInput runs the chosen dialog option, which is where most contract fights are put together and started.
        foreach (mName in ["start", "update", "setScreen", "processInput"])
        {
            if (q.contains(mName))
            {
                q[mName] = @(__original) function( ... )
                {
                    D.InContractDepth += 1;
                    local args = [this];
                    args.extend(vargv);
                    local ret = null;
                    local caught = null;
                    try { ret = __original.acall(args); }
                    catch (e) { caught = e; }
                    D.InContractDepth = ::Math.max(0, D.InContractDepth - 1);
                    if (caught != null)
                        throw caught;
                    return ret;
                };
            }
        }
    });

    // 3. Propagate world-entity overflow into StrategicProperties on battle start.
    mod.hook("scripts/states/world_state", function(q)
    {
        q.getLocalCombatProperties = @(__original) function( _pos, _ignoreNoEnemies = false )
        {
            local props = __original(_pos, _ignoreNoEnemies);
            if (props != null && D.isEnabled() && ("Parties" in props) && props.Parties != null)
            {
                local maxOv = 0;
                local hasUnique = false;
                foreach (p in props.Parties)
                {
                    if (p == null || ::MSU.isNull(p))
                        continue;
                    try
                    {
                        if (p.isAlliedWithPlayer())
                            continue;
                        if (p.isLocationType(::Const.World.LocationType.Unique))
                            hasUnique = true;
                    }
                    catch (e) {}
                    try
                    {
                        local ov = p.getFlags().getAsInt(D.FlagOverflow);
                        if (ov > maxOv)
                            maxOv = ov;
                    }
                    catch (e2) {}
                }
                if (!hasUnique && maxOv > 0)
                {
                    props.PaleDiffOverflow <- maxOv;
                    props.PaleDiffTemperTier <- D.calcTemperTier(maxOv);
                }
            }
            return props;
        };
    });

    // 4. Apply late-game stat tempering to eligible hostile non-boss actors after tactical_state.initMap finishes spawning.
    mod.hook("scripts/states/tactical_state", function(q)
    {
        q.initMap = @(__original) function()
        {
            local ret = __original();
            try
            {
                D.applyBattleTemper(this.m.StrategicProperties);
            }
            catch (e)
            {
                ::logError("[PaleSovereign.Difficulty] applyBattleTemper failed: " + e);
            }
            return ret;
        };
    });
};

// ---------------- Global Spawn Function Wrappers (AfterHooks Queue) ----------------

D.installAfterHooks <- function()
{
    if (this.WrappedCommon)
        return;
    if (!("World" in ::Const) || !("Common" in ::Const.World))
        return;
    this.WrappedCommon = true;

    // 1. Inject overflow bonus champion chance for createDefenders / contract.addUnitsToEntity (strictly excluding beasts).
    local origAddTroop = ::Const.World.Common.addTroop;
    ::Const.World.Common.addTroop = function( ... )
    {
        local args = [this];
        args.extend(vargv);
        if (D.ActiveBonusChamp > 0 && D.isEnabled())
        {
            local troop = vargv.len() > 1 ? vargv[1] : null;
            local tdef = (troop != null && typeof troop == "table" && ("Type" in troop)) ? troop.Type : null;
            if (!D.isBeastTroopDef(tdef))
            {
                while (args.len() < 4)
                    args.push(true);
                if (args.len() < 5)
                    args.push(D.ActiveBonusChamp);
                else
                    args[4] = (args[4] != null ? args[4] : 0) + D.ActiveBonusChamp;
            }
        }
        return origAddTroop.acall(args);
    };

    // 2. Roaming parties (and contract-spawned parties): scale _resources before DynamicSpawns & mounts_enemies run.
    local origAssignTroops = ::Const.World.Common.assignTroops;
    ::Const.World.Common.assignTroops = function( ... )
    {
        local args = [this];
        args.extend(vargv);

        if (!D.isEnabled() || D.BypassDepth > 0 || D.InCreateDefendersDepth > 0 || D.isArenaContractActive())
            return origAssignTroops.acall(args);

        local party = vargv.len() > 0 ? vargv[0] : null;
        local partyList = vargv.len() > 1 ? vargv[1] : null;
        local resources = vargv.len() > 2 ? vargv[2] : null;

        if (resources == null || resources <= 0 || D.isExemptSpawnList(partyList) || !D.isEligibleHostileWorldEntity(party))
            return origAssignTroops.acall(args);

        local category = D.InContractDepth > 0 ? "contract" : "roamer";
        local targetExtra = D.getExtraMult(category);
        local isCrusader = D.isCrusaderWorldEntity(party);
        local deltaMult = targetExtra;
        local totalMult = targetExtra;
        if (isCrusader)
        {
            local cr = D.resolveCrusaderPartyDelta(targetExtra);
            deltaMult = cr.Delta;
            totalMult = cr.TotalMult;
        }

        if (deltaMult <= 1.0001)
            return origAssignTroops.acall(args);

        local baseVal = resources.tofloat();
        local rawVal = baseVal * deltaMult;
        local resInfo = D.applySoftCap(baseVal, rawVal, category);

        args[3] = resInfo.Effective;
        local isBeast = D.isBeastPartyList(partyList);
        if (!isBeast)
        {
            try { isBeast = D.isBeastsFactionID(party.getFaction()); } catch (e) {}
        }
        if (resInfo.BonusChamp > 0 && !isBeast)
        {
            if (args.len() < 5)
                args.push(resInfo.BonusChamp);
            else
                args[4] = (args[4] != null ? args[4] : 0) + resInfo.BonusChamp;
        }

        local ret = origAssignTroops.acall(args);
        D.recordEntityScalingFlags(party, totalMult, resInfo, true);
        return ret;
    };

    // 3. Scripted / event / contract direct combat spawns: scale _resources before DynamicSpawns & mounts_enemies run.
    local origAddUnits = ::Const.World.Common.addUnitsToCombat;
    ::Const.World.Common.addUnitsToCombat = function( ... )
    {
        local args = [this];
        args.extend(vargv);

        if (!D.isEnabled() || D.BypassDepth > 0 || D.isArenaContractActive())
            return origAddUnits.acall(args);

        local partyList = vargv.len() > 1 ? vargv[1] : null;
        local resources = vargv.len() > 2 ? vargv[2] : null;
        local faction = vargv.len() > 3 ? vargv[3] : null;

        if (resources == null || resources <= 0 || D.isExemptSpawnList(partyList) || !D.isHostileFactionID(faction))
            return origAddUnits.acall(args);

        local category = D.InContractDepth > 0 ? "contract" : "roamer";
        local targetExtra = D.getExtraMult(category);
        local isCrusader = D.isCrusaderFactionID(faction);
        local deltaMult = targetExtra;
        if (isCrusader)
            deltaMult = D.resolveCrusaderPartyDelta(targetExtra).Delta;

        if (deltaMult <= 1.0001)
            return origAddUnits.acall(args);

        local baseVal = resources.tofloat();
        local rawVal = baseVal * deltaMult;
        local resInfo = D.applySoftCap(baseVal, rawVal, category);

        args[3] = resInfo.Effective;
        local isBeast = D.isBeastPartyList(partyList) || D.isBeastsFactionID(faction);
        if (resInfo.BonusChamp > 0 && !isBeast)
        {
            while (args.len() < 5)
                args.push(null);
            if (args.len() < 6)
                args.push(resInfo.BonusChamp);
            else
                args[5] = (args[5] != null ? args[5] : 0) + resInfo.BonusChamp;
        }

        if (resInfo.Overflow > 0.0)
        {
            local ov = ::Math.round(resInfo.Overflow).tointeger();
            local now = 0.0;
            try { now = ::Time.getRealTimeF(); } catch (e) { now = 0.0; }
            if (now - D.PendingScriptedTime > 10.0 || ov > D.PendingScriptedOverflow)
                D.PendingScriptedOverflow = ov;
            D.PendingScriptedTime = now;
        }

        return origAddUnits.acall(args);
    };
};

// Wrap Pale Sovereign internal bypass/contract helpers immediately on load
D.wrapPaleSovereignHelpers();
