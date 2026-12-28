// Pale Sovereign Cavalry System (§9.1–9.2):
// Single-entry necromancer raising, Scourge soul-binding, taming, commanding,
// same-hit same-tile double-death tracking, atomic rollback, and anti-duplication settlement guards.
// Loaded in Late queue after mounts_charge, mounts_hooks, and mounts_settlement.
// General raising, taming, commanding, and settlement guards are open to ALL campaigns
// (never gated by ::PaleSovereign.isActive()); Pale Sovereign origin-only features check S.isActive() / S.Battle.
local S = ::PaleSovereign, M = S.Mounts, mod = S.Mod;

local R = {
    // §5.2 Living -> same-tier Undead mount conversion table (14 non-consecrated living mounts).
    // Consecrated mounts (sanctum_warhorse, unicorn) are excluded from §9.1 temporary raising.
    LivingToUndead = {
        nag = "bone_nag",
        camel = "bone_camel",
        dire_mount_wolf = "rotten_wolf",
        tamed_hyena = "rotten_hyena",
        spider = "rotten_spider",
        warhorse = "bone_warhorse",
        war_camel = "bone_war_camel",
        tamed_direwolf = "undead_direwolf",
        frenzied_hyena = "frenzied_rotten_hyena",
        venomfang_spider = "undead_spider",
        serpent_mount = "necroserpent",
        war_boar = "rotten_boar",
        knight_warhorse = "hellfire_destrier",
        frenzied_direwolf = "frenzied_hellwolf",
        ironmane_boar = "ironmane_rotten_boar"
    },

    // Explicit mounted-subclass -> walking-prototype script registry (extensible by mounts_enemies.nut).
    PrototypeMap = {},

    // Scoped call-entry state to disambiguate BGP.Necro.raise callers ("raise" / "soul_bind" / null).
    ActiveEntry = null,

    // Re-entrancy flag set while BGP.Necro.raise executes vanilla/spawn resurrection for a player caster.
    InPlayerRaise = false,

    // Accessory serialization tag for captured native mounts (cleanly outside BGP_Gear for all origins).
    CoffinMountTag = "\npale_cmount=",

    // §9.1 required hover warning text and numeric rules.
    MountedPreviewText = "连同原骑复活，本场有效，消耗该坐骑遗骸与鞍甲掉落资格",
    MountRaisePct = 0.45,
    CoffinDurScale = 0.60,
    CoffinRecoveryPct = 50,

    // Controlled test hook for deterministic atomic rollback verification (null / "spawn" / "attach").
    DebugFailStage = null
};
M.Raise <- R;

// ───────────────────────── Per-Battle State ─────────────────────────
R.newBattleState <- function()
{
    return {
        NextSeq = 1,
        PendingDeaths = {},      // actorID -> pending same-hit double-death pair during kill()
        PairsBySeq = {},         // seq -> confirmed same-hit same-tile double-death pair
        PairsByUID = {},         // origMountUID -> confirmed pair
        ConsumedMounts = {},     // origMountUID -> { Seq, RaisedID, Entry, Round }
        CapturedMounts = {},     // origMountUID -> { Reason, ActorID, Mounted }
        CapturedEntities = {},   // actorID -> true (deduplicates repeat capture clicks)
        EntityMeta = {},         // actorID -> provenance table (§9.2)
        SoulboundEntityIDs = {}, // actorID -> true (blocks re-tame/re-bind/re-death elite farming)
        ConsumedSouls = {},      // actorID -> true (blocks claiming same soul twice after auto-resurrect)
        LastPreview = null,      // { UserID, SkillID, TileID, Signature, CorpseRef, Mounted, MountUID }
        DeathLog = {},           // actorID -> diagnostic record
        CoffinBattle = {}        // mountUID -> { ChargeRound, WheelUntil, Destroyed } (fallback if M.Coffins absent)
    };
};

R.battle <- function()
{
    if (M.Battle == null)
        M.Battle = M.newBattle();
    if (!("Raise" in M.Battle) || M.Battle.Raise == null)
        M.Battle.Raise <- this.newBattleState();
    return M.Battle.Raise;
};

R.resetBattle <- function()
{
    if (M.Battle == null)
        M.Battle = M.newBattle();
    M.Battle.Raise <- this.newBattleState();
    this.ActiveEntry = null;
    this.InPlayerRaise = false;
    return M.Battle.Raise;
};

// ───────────────────────── Safe Utilities ─────────────────────────
R.unwrap <- function( _obj )
{
    if (_obj == null)
        return null;
    try
    {
        if (::MSU.isNull(_obj))
            return null;
    }
    catch (e) {}
    try
    {
        if (_obj instanceof ::WeakTableRef)
            return _obj.get();
    }
    catch (e) {}
    try
    {
        if (typeof _obj == "weakref")
            return _obj.ref();
    }
    catch (e) {}
    return _obj;
};

R.getFlags <- function( _actor )
{
    _actor = this.unwrap(_actor);
    if (_actor == null)
        return null;
    try { return _actor.getFlags(); } catch (e) { return null; }
};

R.hasFlag <- function( _actor, _key )
{
    local flags = this.getFlags(_actor);
    if (flags == null)
        return false;
    try { return flags.has(_key); } catch (e) { return false; }
};

R.getFlagStr <- function( _actor, _key )
{
    local flags = this.getFlags(_actor);
    if (flags == null)
        return "";
    try
    {
        if (!flags.has(_key))
            return "";
        local val = flags.get(_key);
        return typeof val == "string" ? val : "";
    }
    catch (e) {}
    return "";
};

R.getActorID <- function( _actor )
{
    _actor = this.unwrap(_actor);
    if (_actor == null)
        return null;
    try { return _actor.getID(); } catch (e) { return null; }
};

R.isPetActor <- function( _actor )
{
    _actor = this.unwrap(_actor);
    if (_actor == null)
        return false;
    try
    {
        local it = _actor.m.Item;
        return it != null && !::MSU.isNull(it);
    }
    catch (e) {}
    return false;
};

R.scriptOf <- function( _obj )
{
    _obj = this.unwrap(_obj);
    if (_obj == null)
        return "";
    try
    {
        local path = ::IO.scriptFilenameByHash(_obj.ClassNameHash);
        return typeof path == "string" ? path : "";
    }
    catch (e) {}
    return "";
};

R.scriptStem <- function( _script )
{
    if (typeof _script != "string" || _script == "")
        return "";
    local cut = 0;
    local at = _script.find("/");
    while (at != null)
    {
        cut = at + 1;
        at = _script.find("/", cut);
    }
    return _script.slice(cut);
};

R.isTempRecord <- function( _record )
{
    if (_record == null || typeof _record != "table")
        return false;
    if ("Source" in _record && _record.Source == "raised_temp")
        return true;
    if ("UID" in _record && typeof _record.UID == "string")
    {
        if (_record.UID.find("tmpmount-") == 0 || _record.UID.find("tmparmor-") == 0)
            return true;
    }
    return false;
};

R.isPlayerRaisedMinion <- function( _actor )
{
    _actor = this.unwrap(_actor);
    if (_actor == null)
        return false;
    local src = this.getFlagStr(_actor, "PaleRaiseSource");
    if (src == "raise")
        return true;
    local id = this.getActorID(_actor);
    if (id != null)
    {
        local b = this.battle();
        if (id in b.EntityMeta && b.EntityMeta[id].Origin == "raise")
            return true;
    }
    if (this.hasFlag(_actor, "bgp_necro_minion") && !this.isPetActor(_actor) && !this.hasFlag(_actor, "PaleSummoned")
        && !this.hasFlag(_actor, "PaleFormationSummon") && !this.isPendingSoulboundActor(_actor))
    {
        local master = null;
        try { master = ::BGP.Necro.getMaster(_actor); } catch (e) { master = null; }
        if (master != null)
            return true;
    }
    return false;
};

R.isPendingSoulboundActor <- function( _actor )
{
    _actor = this.unwrap(_actor);
    if (_actor == null)
        return false;
    // Permanent recruited Soulbound brothers are player entities; exclude them from tactical pending-soulbound check.
    local isPlayer = false;
    try { isPlayer = ::isKindOf(_actor, "player"); } catch (e) { isPlayer = false; }
    if (isPlayer)
        return false;
    if (this.hasFlag(_actor, "PalePendingSoulbound") || this.hasFlag(_actor, "PaleSoulbound"))
        return true;
    if (this.getFlagStr(_actor, "PaleRaiseSource") == "soul_bind")
        return true;
    local id = this.getActorID(_actor);
    if (id != null)
    {
        local b = this.battle();
        if (id in b.SoulboundEntityIDs)
            return true;
        if (id in b.EntityMeta && b.EntityMeta[id].PendingSoulbound)
            return true;
    }
    return false;
};

R.isSummonedOrPermanent <- function( _actor )
{
    _actor = this.unwrap(_actor);
    if (_actor == null)
        return false;
    if (this.isPetActor(_actor))
        return true;
    try
    {
        if (::isKindOf(_actor, "player"))
            return true;
    }
    catch (e) {}
    return this.hasFlag(_actor, "PaleSummoned") || this.hasFlag(_actor, "PaleFormationSummon")
        || this.hasFlag(_actor, "PalePermanentUndead");
};

R.getProvenance <- function( _actor )
{
    _actor = this.unwrap(_actor);
    if (_actor == null)
        return null;
    local id = this.getActorID(_actor);
    local b = this.battle();
    if (id != null && id in b.EntityMeta)
        return b.EntityMeta[id];
    local state = M.getState(_actor);
    local mountKind = "none";
    if (state != null && state.Riding)
        mountKind = state.Temporary ? "temporary" : (state.Rider == "spectral" ? "spectral" : "native");
    local origin = "native";
    if (this.isPendingSoulboundActor(_actor))
        origin = "soul_bind";
    else if (this.isPlayerRaisedMinion(_actor))
        origin = "raise";
    else if (this.hasFlag(_actor, "PaleAutoResurrected"))
        origin = "auto_resurrect";
    else if (this.hasFlag(_actor, "PaleSummoned") || this.hasFlag(_actor, "PaleFormationSummon"))
        origin = "summon";
    else if (this.isPetActor(_actor))
        origin = "pet";
    local master = null;
    try { master = ::BGP.Necro.getMaster(_actor); } catch (e) { master = null; }
    return {
        Origin = origin,
        PrototypeScript = this.resolveBaseScript(this.scriptOf(_actor), _actor),
        CasterID = master != null ? this.getActorID(master) : null,
        MountKind = mountKind,
        OrigDeathSeq = null,
        OrigMountUID = state != null && state.Record != null ? state.Record.UID : null,
        PendingSoulbound = this.isPendingSoulboundActor(_actor)
    };
};

// ───────────────────────── Walking Prototype Script Normalization ─────────────────────────
R.registerPrototype <- function( _mountedScript, _protoScript )
{
    if (typeof _mountedScript == "string" && _mountedScript != "" && typeof _protoScript == "string" && _protoScript != "")
        this.PrototypeMap[_mountedScript] <- _protoScript;
};

R.resolveBaseScript <- function( _script, _actor = null )
{
    _actor = this.unwrap(_actor);
    local raw = typeof _script == "string" ? _script : "";
    if (raw == "" && _actor != null)
        raw = this.scriptOf(_actor);
    // Preserve vanilla Goblin Wolfrider exception (never remap wolfrider to goblin_fighter).
    if (raw.find("goblin_wolfrider") != null)
        return raw;

    if (_actor != null)
    {
        local fProto = this.getFlagStr(_actor, "PaleMountProto");
        if (fProto != "" && fProto.find("goblin_wolfrider") == null)
            return fProto;
        local fBase = this.getFlagStr(_actor, "PaleBaseScript");
        if (fBase != "" && fBase.find("goblin_wolfrider") == null)
            return fBase;
        foreach (field in ["PaleMountProto", "PaleBaseScript", "BaseScript", "MountProto"])
        {
            try
            {
                local val = _actor.m[field];
                if (typeof val == "string" && val != "" && val.find("goblin_wolfrider") == null)
                    return val;
            }
            catch (e) {}
        }
    }

    if (raw != "" && raw in this.PrototypeMap)
        return this.PrototypeMap[raw];

    // Delegate to mounts_enemies.nut if it exposes a prototype resolver or map.
    if ("Enemies" in M && M.Enemies != null)
    {
        try
        {
            if ("baseScriptOf" in M.Enemies)
            {
                local res = M.Enemies.baseScriptOf(_actor != null ? _actor : raw);
                if (typeof res == "string" && res != "" && res != raw)
                    return res;
                if (_actor != null && raw != "")
                {
                    res = M.Enemies.baseScriptOf(raw);
                    if (typeof res == "string" && res != "" && res != raw)
                        return res;
                }
            }
            if ("getBaseScript" in M.Enemies)
            {
                local res = M.Enemies.getBaseScript(raw, _actor);
                if (typeof res == "string" && res != "" && res != raw)
                    return res;
            }
            else if ("getPrototypeScript" in M.Enemies)
            {
                local res = M.Enemies.getPrototypeScript(raw, _actor);
                if (typeof res == "string" && res != "" && res != raw)
                    return res;
            }
            if ("MountedToBase" in M.Enemies && raw in M.Enemies.MountedToBase)
                return M.Enemies.MountedToBase[raw];
            if ("PrototypeMap" in M.Enemies && raw in M.Enemies.PrototypeMap)
                return M.Enemies.PrototypeMap[raw];
        }
        catch (e) {}
    }

    // Walk BB inheritance parent via SuperName -> ClassNameHash for mounted subclasses.
    if (_actor != null && raw.find("/mounted/") != null)
    {
        local superName = null;
        try { superName = _actor.SuperName; } catch (e) { superName = null; }
        if (typeof superName == "string" && superName != "" && superName != "actor" && superName != "human")
        {
            try
            {
                local superTbl = _actor[superName];
                if (superTbl != null && "ClassNameHash" in superTbl)
                {
                    local superScript = ::IO.scriptFilenameByHash(superTbl.ClassNameHash);
                    if (typeof superScript == "string" && superScript != "" && superScript.find("/mounted/") == null)
                        return superScript;
                }
            }
            catch (e) {}
        }
    }

    // Basename pattern fallback for scripts/entity/tactical/mounted/*.nut.
    if (raw.find("/mounted/") != null)
    {
        local stem = this.scriptStem(raw);
        if (stem.find("pale_mounted_") == 0)
            stem = stem.slice(13);
        else if (stem.find("mounted_") == 0)
            stem = stem.slice(8);
        if (stem.len() > 8 && stem.slice(stem.len() - 8) == "_mounted")
            stem = stem.slice(0, stem.len() - 8);
        if (stem != "" && stem.find("goblin_wolfrider") == null)
        {
            local enemyPath = "scripts/entity/tactical/enemies/" + stem;
            if ("Necro" in ::BGP && enemyPath in ::BGP.Necro.RaiseMap)
                return enemyPath;
            local isHumanActor = false;
            if (_actor != null)
                try { isHumanActor = ::isKindOf(_actor, "human"); } catch (e) { isHumanActor = false; }
            if (isHumanActor)
                return "scripts/entity/tactical/humans/" + stem;
            return enemyPath;
        }
    }

    return raw;
};

// ───────────────────────── Mount Conversion & Same-Hit Double-Death ─────────────────────────
R.mapRaisedMountID <- function( _origMountID )
{
    if (typeof _origMountID != "string" || _origMountID == "" || _origMountID == "unicorn")
        return null;
    if (!(_origMountID in M.Mounts))
        return null;
    local def = M.Mounts[_origMountID];
    if (def.Consecrated)
        return null;
    local targetID = def.Undead ? _origMountID : (_origMountID in this.LivingToUndead ? this.LivingToUndead[_origMountID] : null);
    if (targetID == null || !(targetID in M.Mounts))
        return null;
    return targetID;
};

R.isSameHitDoubleDeath <- function( _actor, _state, _mounted, _fatality )
{
    _actor = this.unwrap(_actor);
    local out = { OK = false, Reason = "", RaisedMountID = null, Armor = "", ArmorVal = 0, ArmorVariant = 0, Weight = 0 };
    if (_actor == null || _state == null || _state.Record == null)
    {
        out.Reason = "no_state";
        return out;
    }
    if (this.hasFlag(_actor,"PaleNoResurrection") || this.hasFlag(_actor,"PaleCrusaderBoss"))
    {
        out.Reason = "sealed";
        return out;
    }
    if (_fatality == ::Const.FatalityType.Unconscious)
    {
        out.Reason = "unconscious";
        return out;
    }
    if (!_mounted || !_state.Riding || _state.Dismounted)
    {
        out.Reason = "not_mounted_at_death";
        return out;
    }
    if (!_state.Destroyed || _state.Record.Dur > 0)
    {
        out.Reason = "mount_survived";
        return out;
    }
    // PendingDismount == "destroyed" is set inside M.applySplit during the current onDamageReceived
    // and cleared by M.dismount after any earlier non-fatal hit.
    if (_state.PendingDismount != "destroyed")
    {
        out.Reason = "not_same_hit";
        return out;
    }
    if (_state.Temporary || this.isTempRecord(_state.Record))
    {
        out.Reason = "temporary_mount";
        return out;
    }
    if (_state.Rider == "spectral")
    {
        out.Reason = "spectral_mount";
        return out;
    }
    if (M.isVanillaWolfrider(_actor))
    {
        out.Reason = "vanilla_wolfrider";
        return out;
    }
    if (this.isPetActor(_actor))
    {
        out.Reason = "coffin_pet";
        return out;
    }
    local isPlayer = false;
    try { isPlayer = ::isKindOf(_actor, "player"); } catch (e) { isPlayer = false; }
    if (isPlayer || M.getBoundRecord(_actor) != null)
    {
        out.Reason = "player_property";
        return out;
    }
    if (this.isPlayerRaisedMinion(_actor) || this.isPendingSoulboundActor(_actor) || this.isSummonedOrPermanent(_actor)
        || this.hasFlag(_actor, "PaleAutoResurrected") || this.hasFlag(_actor, "PaleTempMounted") || this.hasFlag(_actor, "PaleTempMount"))
    {
        out.Reason = "non_native_unit";
        return out;
    }

    local uid = _state.Record.UID;
    local ledger = M.Battle != null && "Ledger" in M.Battle ? M.Battle.Ledger : null;
    local entry = ledger != null && uid in ledger ? ledger[uid] : null;
    if (entry == null || entry.Side != "enemy")
    {
        out.Reason = "not_enemy_ledger";
        return out;
    }
    if (M.Battle != null && "Settled" in M.Battle && uid in M.Battle.Settled)
    {
        out.Reason = "already_settled";
        return out;
    }
    local b = this.battle();
    if (uid in b.ConsumedMounts || uid in b.CapturedMounts)
    {
        out.Reason = "already_consumed";
        return out;
    }

    local origMountID = _state.Record.Mount;
    if (origMountID == "unicorn" || (origMountID in M.Mounts && M.Mounts[origMountID].Consecrated))
    {
        out.Reason = "consecrated_or_unicorn";
        return out;
    }
    local raisedMountID = this.mapRaisedMountID(origMountID);
    if (raisedMountID == null)
    {
        out.Reason = "unmapped_mount";
        return out;
    }

    local weight = M.getWeight(_actor);
    local targetDef = M.Mounts[raisedMountID];
    if (M.getEffectiveMountProps(targetDef.ID).LimitWeight && weight > M.WeightLimit)
    {
        out.Reason = "overweight";
        return out;
    }
    if (!_actor.isPlacedOnMap() || _actor.getTile() == null)
    {
        out.Reason = "not_on_map";
        return out;
    }

    // Mirror remaining non-consecrated, compatible saddle armor at the moment of death.
    local armorID = _state.Record.Armor;
    local armorVal = _state.Record.ArmorVal;
    local armorVar = _state.Record.ArmorVariant;
    if (armorID != "" && armorID in M.Armors && M.checkArmor(raisedMountID, armorID) == null)
    {
        armorVal = ::Math.max(0, ::Math.min(armorVal, M.Armors[armorID].Armor)).tointeger();
    }
    else
    {
        armorID = "";
        armorVal = 0;
        armorVar = 0;
    }

    out.OK = true;
    out.Reason = "eligible";
    out.RaisedMountID = raisedMountID;
    out.Armor = armorID;
    out.ArmorVal = armorVal;
    out.ArmorVariant = armorVar;
    out.Weight = weight;
    return out;
};

R.getDeathLog <- function( _actorID )
{
    local b = this.battle();
    return _actorID in b.DeathLog ? b.DeathLog[_actorID] : null;
};

R.isMountConsumed <- function( _uid )
{
    local b = this.battle();
    return _uid != null && _uid in b.ConsumedMounts;
};

R.isMountCaptured <- function( _uid )
{
    local b = this.battle();
    return _uid != null && _uid in b.CapturedMounts;
};

// Track rider death BEFORE vanilla actor.kill -> generateCorpse -> afterKill runs.
M.on("rider.killed", function( _context )
{
    local actor = R.unwrap(_context.Actor);
    local state = _context.State;
    local actorID = R.getActorID(actor);
    if (actor == null || actorID == null)
        return;

    local tile = null;
    try { if (actor.isPlacedOnMap()) tile = actor.getTile(); } catch (e) { tile = null; }
    local check = R.isSameHitDoubleDeath(actor, state, _context.Mounted, _context.Fatality);
    local b = R.battle();

    b.DeathLog[actorID] <- {
        ActorID = actorID,
        MountUID = state != null && state.Record != null ? state.Record.UID : "",
        OrigMountID = state != null && state.Record != null ? state.Record.Mount : "",
        RaisedMountID = check.RaisedMountID,
        SameHit = check.OK,
        Reason = check.Reason,
        DeathTileID = tile != null ? tile.ID : -1,
        CorpseTileID = -1,
        Paired = false
    };

    if (!check.OK || tile == null)
        return;

    local seq = b.NextSeq++;
    local pair = {
        Seq = seq,
        ActorID = actorID,
        DeathTileID = tile.ID,
        CorpseTileID = -1,
        MountUID = state.Record.UID,
        OrigMountID = state.Record.Mount,
        RaisedMountID = check.RaisedMountID,
        MountVariant = state.Record.Variant,
        MountChamp = M.isChampRecord(state.Record),
        OriginMountUID = state.Record.UID,
        SpectralVariant = ("SpectralVariant" in state.Record) ? state.Record.SpectralVariant : 0,
        Armor = check.Armor,
        ArmorVal = check.ArmorVal,
        ArmorVariant = check.ArmorVariant,
        OrigWeight = check.Weight,
        CorpseRef = null,
        DeathInfo = null,
        CorpseOffset = false,
        Consumed = false
    };
    b.PendingDeaths[actorID] <- pair;
});

R.bindCorpsePair <- function( _pair, _corpse, _corpseTile )
{
    local b = this.battle();
    _pair.CorpseTileID = _corpseTile.ID;
    _pair.CorpseRef = _corpse;
    _pair.DeathInfo = ::BGP.Necro.getInfo(_corpse);
    _corpse.PaleMountPairSeq <- _pair.Seq;
    _corpse.PaleMountPairUID <- _pair.MountUID;
    b.PairsBySeq[_pair.Seq] <- _pair;
    b.PairsByUID[_pair.MountUID] <- _pair;
    if (_pair.ActorID in b.DeathLog)
    {
        b.DeathLog[_pair.ActorID].CorpseTileID = _corpseTile.ID;
        b.DeathLog[_pair.ActorID].Paired = true;
    }
};

// ───────────────────────── Pair Validation & Preview ─────────────────────────
R.isForbiddenCorpseForMountPair <- function( _corpse )
{
    if (_corpse == null || typeof _corpse != "table")
        return true;
    if (("PaleShot" in _corpse) && _corpse.PaleShot)
        return true;
    if (("PaleGhostDissipated" in _corpse) && _corpse.PaleGhostDissipated)
        return true;
    if (::BGP.Necro.blocksResurrection(_corpse))
        return true;
    if (("BGP_Consumed" in _corpse) && _corpse.BGP_Consumed)
        return true;
    if (::BGP.Necro.isUnconsciousCorpse(_corpse) || ::BGP.Necro.isGuardCorpse(_corpse))
        return true;
    if (("IsHeadAttached" in _corpse) && !_corpse.IsHeadAttached)
    {
        local inf = ::BGP.Necro.getInfo(_corpse);
        if (inf == null || inf.IsHuman)
            return true;
    }
    return false;
};

R.getEligiblePair <- function( _user, _tile, _corpse = null )
{
    _user = this.unwrap(_user);
    if (_user == null || !_user.isPlayerControlled() || !::BGP.Necro.canRaiseAll(_user))
        return null;
    local corpse = _corpse != null ? _corpse : (_tile != null ? ::BGP.Necro.getCorpse(_tile) : null);
    if (this.isForbiddenCorpseForMountPair(corpse))
        return null;
    if (!("PaleMountPairSeq" in corpse) || !("PaleMountPairUID" in corpse))
        return null;

    local b = this.battle();
    local seq = corpse.PaleMountPairSeq;
    if (!(seq in b.PairsBySeq))
        return null;
    local pair = b.PairsBySeq[seq];
    if (pair.Consumed)
        return null;
    if (pair.CorpseRef != corpse || pair.MountUID != corpse.PaleMountPairUID)
        return null;
    if (pair.DeathInfo != null && ::BGP.Necro.getInfo(corpse) != pair.DeathInfo)
        return null;

    // Enforce strict same-tile pairing (never search neighbor tiles or borrow unrelated corpses).
    local tileID = _tile != null ? _tile.ID : (("Tile" in corpse && corpse.Tile != null) ? corpse.Tile.ID : -1);
    if (tileID < 0 || pair.DeathTileID != tileID || pair.CorpseTileID != tileID)
        return null;
    if (_tile != null && (!_tile.IsCorpseSpawned || ::BGP.Necro.getCorpse(_tile) != corpse))
        return null;

    if (pair.MountUID in b.ConsumedMounts || pair.MountUID in b.CapturedMounts)
        return null;
    if (M.Battle != null && "Settled" in M.Battle && pair.MountUID in M.Battle.Settled)
        return null;
    if (!(pair.RaisedMountID in M.Mounts))
        return null;
    return pair;
};

R.previewRaise <- function( _user, _tile, _isSoulBind = false )
{
    _user = this.unwrap(_user);
    local out = {
        Valid = false,
        Mode = "",
        Mounted = false,
        RiderScript = "",
        MountID = "",
        MountName = "",
        MountDur = 0,
        MountDurMax = 0,
        ArmorID = "",
        ArmorName = "",
        ArmorVal = 0,
        ArmorMax = 0,
        PairSeq = -1,
        MountUID = "",
        Signature = "",
        WarningText = ""
    };
    if (_user == null || _tile == null || !_tile.IsEmpty || !_tile.IsCorpseSpawned)
        return out;
    local corpse = ::BGP.Necro.getCorpse(_tile);
    if (corpse == null)
        return out;
    local plan = ::BGP.Necro.getRaisePlan(_user, corpse);
    if (plan == null)
        return out;
    if (_isSoulBind)
    {
        if (S.Battle != null && "SoulUsed" in S.Battle && S.Battle.SoulUsed)
            return out;
        if ("countItems" in S && S.countItems("misc.pale_chain") <= 0)
            return out;
        if (!("soulClassOfCorpse" in S) || S.soulClassOfCorpse(corpse) == null)
            return out;
    }

    out.Valid = true;
    out.Mode = plan.Mode;
    out.RiderScript = plan.Script;

    local pair = this.getEligiblePair(_user, _tile, corpse);
    if (pair != null)
    {
        local mountDef = M.Mounts[pair.RaisedMountID];
        local durMax = mountDef.Durability;
        local dur = ::Math.max(1, M.floor(durMax * this.MountRaisePct).tointeger());
        local armorDef = pair.Armor != "" && pair.Armor in M.Armors ? M.Armors[pair.Armor] : null;
        out.Mounted = true;
        out.MountID = pair.RaisedMountID;
        out.MountName = mountDef.Name;
        out.MountDur = dur;
        out.MountDurMax = durMax;
        out.ArmorID = armorDef != null ? pair.Armor : "";
        out.ArmorName = armorDef != null ? armorDef.Name : "";
        out.ArmorVal = armorDef != null ? pair.ArmorVal : 0;
        out.ArmorMax = armorDef != null ? armorDef.Armor : 0;
        out.PairSeq = pair.Seq;
        out.MountUID = pair.MountUID;
        out.WarningText = this.MountedPreviewText;
        out.Signature = "M|" + _tile.ID + "|" + plan.Script + "|" + pair.Seq + "|" + pair.MountUID + "|" + pair.RaisedMountID + "|" + out.ArmorID + "|" + out.ArmorVal;
    }
    else
    {
        out.Signature = "F|" + _tile.ID + "|" + plan.Script;
    }
    return out;
};

R.recordPreview <- function( _user, _skillID, _tile, _preview )
{
    local uid = this.getActorID(_user);
    if (uid == null || _tile == null || _preview == null || !_preview.Valid)
        return;
    local b = this.battle();
    b.LastPreview = {
        UserID = uid,
        SkillID = _skillID,
        TileID = _tile.ID,
        Signature = _preview.Signature,
        CorpseRef = ::BGP.Necro.getCorpse(_tile),
        Mounted = _preview.Mounted,
        MountUID = _preview.MountUID
    };
};

// Returns true if the cast may proceed; returns false (and refreshes preview) if hover preview went stale.
R.checkPreviewFresh <- function( _user, _skillID, _tile, _isSoulBind )
{
    local b = this.battle();
    local prev = b.LastPreview;
    local uid = this.getActorID(_user);
    if (prev == null || uid == null || _tile == null)
        return true;
    if (prev.UserID != uid || prev.SkillID != _skillID || prev.TileID != _tile.ID)
        return true;
    local now = this.previewRaise(_user, _tile, _isSoulBind);
    local curCorpse = ::BGP.Necro.getCorpse(_tile);
    if (!now.Valid || now.Signature != prev.Signature || curCorpse != prev.CorpseRef)
    {
        // Refresh cached preview to current reality and abort this stale click.
        b.LastPreview = now.Valid ? {
            UserID = uid,
            SkillID = _skillID,
            TileID = _tile.ID,
            Signature = now.Signature,
            CorpseRef = curCorpse,
            Mounted = now.Mounted,
            MountUID = now.MountUID
        } : null;
        try
        {
            if (::Tactical.isActive() && _user != null && !_user.isHiddenToPlayer())
                ::Tactical.EventLog.log("目标尸体状态已变化，已取消本次施法并刷新预览。");
            if (_user != null)
                _user.setDirty(true);
        }
        catch (e) {}
        return false;
    }
    b.LastPreview = null;
    return true;
};

// ───────────────────────── Temp Mount Attach & Atomic Rollback ─────────────────────────
R.attachRaisedTempMount <- function( _entity, _pair, _entry )
{
    _entity = this.unwrap(_entity);
    if (_entity == null || _pair == null || !(_pair.RaisedMountID in M.Mounts))
        return false;
    if (this.DebugFailStage == "attach")
        return false;

    local def = M.Mounts[_pair.RaisedMountID];
    if (M.getEffectiveMountProps(def.ID).LimitWeight && M.getWeight(_entity) > M.WeightLimit)
        return false;

    // Strip any horsemanship perks ("无出厂补甲及额外骑术").
    local skills = _entity.getSkills();
    foreach (key, perkID in M.Perk)
        if (skills.hasSkill(perkID))
            skills.removeByID(perkID);

    local isChamp = "MountChamp" in _pair && _pair.MountChamp;
    local durMax = M.maxDurabilityOf(_pair.RaisedMountID, false, isChamp);
    local dur = ::Math.max(1, M.floor(durMax * this.MountRaisePct).tointeger());

    local armorID = "";
    local armorVal = 0;
    local armorVar = 0;
    local armorUID = "";
    if (_pair.Armor != "" && _pair.Armor in M.Armors && M.checkArmor(_pair.RaisedMountID, _pair.Armor) == null)
    {
        armorID = _pair.Armor;
        armorVal = ::Math.max(0, ::Math.min(_pair.ArmorVal, M.Armors[armorID].Armor)).tointeger();
        armorVar = _pair.ArmorVariant;
        armorUID = "tmparmor-" + _pair.Seq + "-" + ::Math.rand(1000, 9999);
    }

    local rec = M.newRecord(_pair.RaisedMountID, {
        UID = "tmpmount-" + _pair.Seq + "-" + ::Math.rand(1000, 9999),
        Dur = dur,
        DurMax = durMax,
        Variant = _pair.MountVariant, Champ = isChamp, OwnershipState = "raised",
        OriginMountUID = "OriginMountUID" in _pair ? _pair.OriginMountUID : "",
        SpectralVariant = ("SpectralVariant" in _pair) ? _pair.SpectralVariant : 0,
        Rides = true,
        Armor = armorID,
        ArmorUID = armorUID,
        ArmorVal = armorVal,
        ArmorVariant = armorVar,
        Wreck = false,
        FactoryGiven = true,
        Source = "raised_temp",
        CareDay = -1,
        ArmorCareDay = -1
    });

    local roundNow = 0;
    try { roundNow = ::Time.getRound(); } catch (e) { roundNow = 0; }
    local state = M.attach(_entity, rec, {
        Temporary = true,
        RaisedNoChargeRound = roundNow,
        RaisedFromUID = _pair.MountUID,
        RaisedEntry = _entry
    });
    if (state == null)
        return false;

    // Immediately block charging on the turn it rises (and persist across onTurnStart via RaisedNoChargeRound).
    state.Turn.Charged = true;
    local flags = this.getFlags(_entity);
    if (flags != null)
    {
        flags.set("PaleTempMounted", true);
        flags.set("PaleTempMount", true);
    }
    try { skills.update(); } catch (e) {}
    try { _entity.setDirty(true); } catch (e) {}
    return true;
};

R.commitPairConsumed <- function( _pair, _entity, _entry )
{
    if (_pair == null)
        return;
    local b = this.battle();
    local roundNow = 0;
    try { roundNow = ::Time.getRound(); } catch (e) { roundNow = 0; }
    _pair.Consumed = true;
    b.ConsumedMounts[_pair.MountUID] <- {
        Seq = _pair.Seq,
        RaisedID = this.getActorID(_entity),
        Entry = _entry,
        Round = roundNow
    };
};

R.tagRaisedEntity <- function( _entity, _user, _protoScript, _entry, _pair )
{
    _entity = this.unwrap(_entity);
    if (_entity == null)
        return;
    local flags = this.getFlags(_entity);
    local casterID = this.getActorID(_user);
    if (flags != null)
    {
        if (typeof _protoScript == "string" && _protoScript != "")
            flags.set("PaleMountProto", _protoScript);
        flags.set("PaleRaiseSource", _entry);
        if (casterID != null)
            flags.set("PaleRaiseCasterID", casterID);
        if (_entry == "soul_bind")
            flags.set("PalePendingSoulbound", true);
    }
    local id = this.getActorID(_entity);
    if (id != null)
    {
        local b = this.battle();
        b.EntityMeta[id] <- {
            Origin = _entry,
            PrototypeScript = _protoScript,
            CasterID = casterID,
            MountKind = _pair != null ? "temporary" : "none",
            OrigDeathSeq = _pair != null ? _pair.Seq : null,
            OrigMountUID = _pair != null ? _pair.MountUID : null,
            PendingSoulbound = (_entry == "soul_bind")
        };
        if (_entry == "soul_bind")
            b.SoulboundEntityIDs[id] <- true;
    }
};

// A human resurrection transfers corpse gear, then picks up weapons and
// shields from the ground. Both inventories can change before attachment fails.
R.snapshotRaiseItems <- function( _tile, _corpse )
{
    local items = ("Items" in _corpse) ? this.unwrap(_corpse.Items) : null;
    local snapshot = { Container = items, Slots = [], Loot = clone _tile.Items, State = [] };
    local remember = function( item )
    {
        if (item == null || typeof item == "integer") return;
        snapshot.State.push({
            Item = item, Faction = item.m.LastEquippedByFaction, Loot = item.m.IsDroppedAsLoot,
            Condition = item.m.Condition
        });
    };
    if (items != null)
    {
        foreach (row in items.getData())
        {
            snapshot.Slots.push(clone row);
            foreach (item in row) remember(item);
        }
    }
    foreach (item in snapshot.Loot) remember(item);
    return snapshot;
};

R.restoreRaiseItems <- function( _tile, _saved, _entity )
{
    if (_saved == null) return;
    local live = this.unwrap(_entity.getItems());
    foreach (entry in _saved.State)
    {
        local item = entry.Item;
        if (live != null && this.unwrap(item.getContainer()) == live)
        {
            if (item.isInBag()) live.removeFromBag(item);
            else live.unequip(item);
        }
        item.m.LastEquippedByFaction = entry.Faction;
        item.m.IsDroppedAsLoot = entry.Loot;
        item.m.Condition = entry.Condition;
    }

    // The corpse has no skill container. Calling equip() or transferTo() on it
    // invokes live onEquip hooks. Restore the original slots and 2H blockers
    // directly, leaving any new mirror gear on the discarded temporary actor.
    if (_saved.Container != null)
    {
        local data = _saved.Container.getData();
        foreach (slot, row in _saved.Slots)
        {
            foreach (index, item in row)
            {
                if (item != null && typeof item != "integer")
                {
                    local dropped = _tile.Items.find(item);
                    if (dropped != null) _tile.Items.remove(dropped);
                    item.m.Tile = null;
                    item.setContainer(_saved.Container);
                    item.setCurrentSlotType(slot);
                }
                data[slot][index] = item;
            }
        }
    }
    // Restore only items taken from this hex, without another loot roll.
    foreach (idx, item in _saved.Loot)
    {
        if (_tile.Items.find(item) != null) continue;
        _tile.Items.insert(::Math.min(idx, _tile.Items.len()), item);
        item.m.Tile = _tile;
    }
    _tile.IsContainingItems = _tile.Items.len() != 0;
};

R.snapshotTileForRaise <- function( _tile, _corpse, _pair )
{
    if (_tile == null || _corpse == null || typeof _corpse != "table")
        return null;
    local snap = {
        Tile = _tile,
        Corpse = _corpse,
        Pair = _pair,
        RaiseItems = _pair != null ? this.snapshotRaiseItems(_tile, _corpse) : null,
        DeathInfo = ::BGP.Necro.getInfo(_corpse),
        HadBGPConsumed = "BGP_Consumed" in _corpse,
        OldBGPConsumed = "BGP_Consumed" in _corpse ? _corpse.BGP_Consumed : null,
        HadUCConsumed = "UC_Consumed" in _corpse,
        OldUCConsumed = "UC_Consumed" in _corpse ? _corpse.UC_Consumed : null,
        HadFaction = "Faction" in _corpse,
        OldFaction = "Faction" in _corpse ? _corpse.Faction : null,
        HadTile = "Tile" in _corpse,
        OldTile = "Tile" in _corpse ? _corpse.Tile : null,
        HadFlies = false,
        OldFlies = null,
        HadCorpseSpawned = false,
        OldRaisedHarvest = (S.Battle != null && "RaisedHarvest" in S.Battle) ? S.Battle.RaisedHarvest : null,
        HadQueuedShot = (S.Battle != null && "QueuedShots" in S.Battle && _tile.ID in S.Battle.QueuedShots),
        OldQueuedShot = (S.Battle != null && "QueuedShots" in S.Battle && _tile.ID in S.Battle.QueuedShots) ? S.Battle.QueuedShots[_tile.ID] : null
    };
    try { snap.HadCorpseSpawned = _tile.IsCorpseSpawned; } catch (e) {}
    try
    {
        if (_tile.Properties.has("IsSpawningFlies"))
        {
            snap.HadFlies = true;
            snap.OldFlies = _tile.Properties.get("IsSpawningFlies");
        }
    }
    catch (e) {}
    return snap;
};

R.rollbackRaise <- function( _snap, _entity )
{
    _entity = this.unwrap(_entity);
    if (_entity != null)
    {
        // Cleanly detach any partial temporary mount and purge its ledger slot.
        local partialState = M.getState(_entity);
        local partialUID = partialState != null && partialState.Record != null ? partialState.Record.UID : null;
        try { M.detach(_entity); } catch (e) {}
        if (partialUID != null && M.Battle != null && "Ledger" in M.Battle && partialUID in M.Battle.Ledger)
            delete M.Battle.Ledger[partialUID];

        if (_snap != null && _snap.RaiseItems != null)
            this.restoreRaiseItems(_snap.Tile, _snap.RaiseItems, _entity);

        local eid = this.getActorID(_entity);
        if (eid != null)
        {
            local b = this.battle();
            if (eid in b.EntityMeta)
                delete b.EntityMeta[eid];
            if (eid in b.SoulboundEntityIDs)
                delete b.SoulboundEntityIDs[eid];
        }

        // Never call removeFromMap while navigator is travelling.
        local travelling = false;
        try { travelling = ::Tactical.getNavigator().IsTravelling; } catch (e) { travelling = false; }
        if (!travelling)
        {
            try
            {
                _entity.m.IsDying = true;
                _entity.m.IsAlive = false;
                if (_entity.isPlacedOnMap())
                    _entity.removeFromMap();
            }
            catch (e) {}
        }
    }

    if (_snap == null)
        return;

    local corpse = _snap.Corpse;
    local tile = _snap.Tile;
    if (corpse != null)
    {
        try
        {
            if (_snap.HadBGPConsumed) corpse.BGP_Consumed = _snap.OldBGPConsumed;
            else if ("BGP_Consumed" in corpse) delete corpse.BGP_Consumed;
        }
        catch (e) {}
        try
        {
            if (_snap.HadUCConsumed) corpse.UC_Consumed = _snap.OldUCConsumed;
            else if ("UC_Consumed" in corpse) delete corpse.UC_Consumed;
        }
        catch (e) {}
        try { if (_snap.HadFaction) corpse.Faction = _snap.OldFaction; } catch (e) {}
        try { if (_snap.HadTile) corpse.Tile = _snap.OldTile; } catch (e) {}
    }

    if (tile != null && _snap.HadCorpseSpawned)
    {
        try
        {
            local needRestore = !tile.IsCorpseSpawned || !tile.Properties.has("Corpse") || tile.Properties.get("Corpse") != corpse;
            if (needRestore)
            {
                tile.Properties.set("Corpse", corpse);
                if (_snap.HadFlies)
                    tile.Properties.set("IsSpawningFlies", _snap.OldFlies);
                tile.IsCorpseSpawned = true;
                ::Tactical.Entities.addCorpse(tile);
            }
        }
        catch (e) {}
    }

    if (S.Battle != null)
    {
        if (_snap.OldRaisedHarvest != null && "RaisedHarvest" in S.Battle)
            S.Battle.RaisedHarvest = _snap.OldRaisedHarvest;
        if (tile != null && "QueuedShots" in S.Battle)
        {
            if (_snap.HadQueuedShot)
                S.Battle.QueuedShots[tile.ID] <- _snap.OldQueuedShot;
            else if (tile.ID in S.Battle.QueuedShots)
                delete S.Battle.QueuedShots[tile.ID];
        }
        if ("refreshScourgeFormation" in S)
            try { S.refreshScourgeFormation(); } catch (e) {}
    }
    if ("Necro" in ::BGP && "refreshFlySwarm" in ::BGP.Necro)
        try { ::BGP.Necro.refreshFlySwarm(); } catch (e) {}

    if (_snap.Pair != null)
    {
        _snap.Pair.Consumed = false;
        local b = this.battle();
        if (_snap.Pair.MountUID in b.ConsumedMounts)
            delete b.ConsumedMounts[_snap.Pair.MountUID];
    }
};

// ───────────────────────── Block Rising-Turn Charge (§9.1) ─────────────────────────
local origGetChargeBlock = M.getChargeBlock;
M.getChargeBlock = function( _actor )
{
    local block = origGetChargeBlock.call(this, _actor);
    if (block != null)
        return block;
    local state = this.getState(_actor);
    if (state != null && ("RaisedNoChargeRound" in state) && state.RaisedNoChargeRound != null)
    {
        local roundNow = 0;
        try { roundNow = ::Time.getRound(); } catch (e) { roundNow = 0; }
        if (roundNow <= state.RaisedNoChargeRound)
            return "复活当回合不能冲锋";
    }
    return null;
};

// ───────────────────────── Ironclad Anti-Stash / Anti-Bind Guards ─────────────────────────
local origStoreRecord = M.storeRecord;
M.storeRecord = function( _record, _isArmor = false )
{
    if (R.isTempRecord(_record))
    {
        ::logWarning("[亡灵主宰·骑兵] 已拦截临时坐骑/镜像鞍甲入库尝试");
        return false;
    }
    if (_record != null && (("NativeLocked" in _record && _record.NativeLocked) || ("Locked" in _record && _record.Locked)))
    {
        ::logWarning("[亡灵主宰·骑兵] 已拦截收服锁定原骑入库尝试");
        return false;
    }
    return origStoreRecord.call(this, _record, _isArmor);
};

local origBind = M.bind;
M.bind = function( _bro, _record )
{
    if (R.isTempRecord(_record) || (_record != null && (("NativeLocked" in _record && _record.NativeLocked) || ("Locked" in _record && _record.Locked))))
        return false;
    return origBind.call(this, _bro, _record);
};

// ───────────────────────── Post-Battle Settlement Closure (§9.1–9.2, §5.4) ─────────────────────────
M.on("settle.before", function( _context )
{
    local entry = _context.Entry;
    local outcome = _context.Outcome;
    if (entry == null || outcome == null)
        return;

    // 1. Temporary mounts and mirror armor NEVER produce drops, wrecks, carrion, or stash items.
    if ((entry.State != null && entry.State.Temporary) || R.isTempRecord(entry.Record))
    {
        outcome.Result = "none";
        outcome.DropArmor = false;
        return;
    }

    local b = R.battle();
    // 2. Consumed double-death mount remains forfeit both mount and saddle armor drop eligibility.
    if (entry.UID in b.ConsumedMounts)
    {
        outcome.Result = "none";
        outcome.DropArmor = false;
        return;
    }

    // 3. Tamed or commanded enemy cavalry produce ZERO mount or saddle armor loot (§4.7 / §5.4).
    if (entry.UID in b.CapturedMounts)
    {
        outcome.Result = "none";
        outcome.DropArmor = false;
        return;
    }
});

// ───────────────────────── BGP.Necro Core Hooks (All Campaigns) ─────────────────────────
if ("Necro" in ::BGP)
{
    local origMakeDeathInfo = ::BGP.Necro.makeDeathInfo;
    ::BGP.Necro.makeDeathInfo = function( _actor )
    {
        local info = origMakeDeathInfo.call(this, _actor);
        if (info == null)
            return info;
        local rawScript = "Script" in info && typeof info.Script == "string" ? info.Script : R.scriptOf(_actor);
        local protoScript = R.resolveBaseScript(rawScript, _actor);
        if (protoScript != "" && protoScript != rawScript)
        {
            info.OriginalScript <- rawScript;
            info.Script = protoScript;
        }
        local actorID = R.getActorID(_actor);
        info.DeathActorID <- actorID;
        if (R.hasFlag(_actor,"PaleNoResurrection")) info.PaleNoResurrection <- true;
        info.WasSoulbound <- R.isPendingSoulboundActor(_actor);
        info.WasPlayerRaised <- R.isPlayerRaisedMinion(_actor);
        info.WasAutoResurrected <- R.hasFlag(_actor, "PaleAutoResurrected");
        info.WasSummoned <- R.hasFlag(_actor, "PaleSummoned") || R.hasFlag(_actor, "PaleFormationSummon");
        info.WasPet <- R.isPetActor(_actor);
        info.WasMounted <- M.isMounted(_actor);
        info.RaiseSource <- R.getFlagStr(_actor, "PaleRaiseSource");
        info.OrigSoulConsumed <- R.hasFlag(_actor, "PaleSoulConsumed") || (actorID != null && actorID in R.battle().ConsumedSouls);
        return info;
    };

    local origOnGenerateCorpse = ::BGP.Necro.onGenerateCorpse;
    ::BGP.Necro.onGenerateCorpse = function( _actor, _corpse, _fatalityType = null, _tile = null )
    {
        if (_corpse!=null && R.hasFlag(_actor,"PaleNoResurrection"))
        {
            _corpse.PaleNoResurrection <- true;
            _corpse.IsResurrectable <- false;
            _corpse.Type <- "";
        }
        if (_corpse != null) _corpse.PaleVictimID <- R.getActorID(_actor);
        origOnGenerateCorpse.call(this, _actor, _corpse, _fatalityType, _tile);
        if (::BGP.Necro.blocksResurrection(_corpse)) return;
        local actorID = R.getActorID(_actor);
        if (actorID == null || _corpse == null || _fatalityType == ::Const.FatalityType.Unconscious)
            return;
        local b = R.battle();
        if (!(actorID in b.PendingDeaths))
            return;
        local pair = b.PendingDeaths[actorID];
        local corpseTile = _tile;
        if (corpseTile == null && ("Tile" in _corpse))
            corpseTile = _corpse.Tile;
        if (corpseTile != null && corpseTile.ID == pair.DeathTileID)
        {
            R.bindCorpsePair(pair, _corpse, corpseTile);
        }
        else
        {
            // Corpse was offset to an adjacent tile (e.g. death tile already had a corpse):
            // strictly reject same-tile pairing so neither tile steals the mount.
            pair.CorpseOffset = true;
            pair.CorpseTileID = corpseTile != null ? corpseTile.ID : -1;
            if (actorID in b.DeathLog)
            {
                b.DeathLog[actorID].CorpseTileID = pair.CorpseTileID;
                b.DeathLog[actorID].Reason = "corpse_offset";
            }
        }
    };

    local origAfterKill = ::BGP.Necro.afterKill;
    ::BGP.Necro.afterKill = function( _actor, _tile, _info )
    {
        origAfterKill.call(this, _actor, _tile, _info);
        local actorID = R.getActorID(_actor);
        if (actorID == null)
            return;
        local b = R.battle();
        if (!(actorID in b.PendingDeaths))
            return;
        local pair = b.PendingDeaths[actorID];
        // Fallback exact-info binding only if onGenerateCorpse was bypassed on the same tile.
        if (pair.CorpseRef == null && !pair.CorpseOffset && _tile != null && _tile.ID == pair.DeathTileID && _tile.IsCorpseSpawned)
        {
            local c = ::BGP.Necro.getCorpse(_tile);
            if (c != null && ::BGP.Necro.getInfo(c) == _info && !R.isForbiddenCorpseForMountPair(c))
                R.bindCorpsePair(pair, c, _tile);
        }
        delete b.PendingDeaths[actorID];
    };

    local origGetRaisePlan = ::BGP.Necro.getRaisePlan;
    ::BGP.Necro.getRaisePlan = function( _user, _corpse )
    {
        if (_corpse != null)
        {
            local info = ::BGP.Necro.getInfo(_corpse);
            if (info != null && "Script" in info && typeof info.Script == "string" && info.Script.find("/mounted/") != null)
            {
                local proto = R.resolveBaseScript(info.Script);
                if (proto != "" && proto != info.Script)
                {
                    if (!("OriginalScript" in info))
                        info.OriginalScript <- info.Script;
                    info.Script = proto;
                }
            }
        }
        local plan = origGetRaisePlan.call(this, _user, _corpse);
        if (plan == null)
            return null;
        local tile = ("Tile" in _corpse) ? _corpse.Tile : null;
        local pair = R.getEligiblePair(_user, tile, _corpse);
        plan.MountPair <- pair;
        plan.WillRaiseMounted <- (pair != null);
        plan.RaisedMountID <- (pair != null ? pair.RaisedMountID : null);
        return plan;
    };

    // Do not cancel a prisoner while an interrupted raise can still restore its corpse.
    local raising = null, consume = ::BGP.Necro.consumeCorpse;
    ::BGP.Necro.consumeCorpse = function(corpse)
    {
        local value = consume.call(this, corpse);
        if (corpse != raising) ::AC.Claims.claimCorpse(corpse, "consumed");
        return value;
    };
    local origRaise = ::BGP.Necro.raise;
    ::BGP.Necro.raise = function( _user, _tile )
    {
        local entry = R.ActiveEntry != null ? R.ActiveEntry : "raise";
        local corpse = ::BGP.Necro.getCorpse(_tile);
        if (::BGP.Necro.blocksResurrection(corpse)) return null;
        local pair = R.getEligiblePair(_user, _tile, corpse);
        local snap = R.snapshotTileForRaise(_tile, corpse, pair);

        local previousCorpse = raising;
        raising = corpse;
        local prevInPlayerRaise = R.InPlayerRaise;
        R.InPlayerRaise = (_user != null && !::MSU.isNull(_user) && _user.isPlayerControlled());

        local entity = null;
        local raiseErr = null;
        try
        {
            if (R.DebugFailStage == "spawn")
            {
                // Exercise premature consumeCorpse + removeCorpse rollback path deterministically.
                if (corpse != null)
                    ::BGP.Necro.consumeCorpse(corpse);
                if (_tile != null)
                    ::BGP.Necro.removeCorpse(_tile);
                throw "debug_forced_spawn_failure";
            }
            entity = origRaise.call(this, _user, _tile);
        }
        catch (err)
        {
            raiseErr = err;
            entity = null;
        }
        raising = previousCorpse;
        R.InPlayerRaise = prevInPlayerRaise;

        if (entity == null)
        {
            R.rollbackRaise(snap, null);
            if (raiseErr != null)
                ::logError("[亡灵主宰·骑兵] 复活失败，已原子回滚：" + raiseErr);
            return null;
        }

        local info = snap != null ? snap.DeathInfo : null;
        local protoScript = info != null && "Script" in info ? R.resolveBaseScript(info.Script) : R.resolveBaseScript(R.scriptOf(entity), entity);
        local mounted = false;

        if (pair != null)
        {
            local attachOk = false;
            try
            {
                attachOk = R.attachRaisedTempMount(entity, pair, entry);
            }
            catch (errMount)
            {
                ::logError("[亡灵主宰·骑兵] 附加临时坐骑异常，已原子回滚：" + errMount);
                attachOk = false;
            }
            if (!attachOk)
            {
                R.rollbackRaise(snap, entity);
                return null;
            }
            mounted = true;
        }

        if (mounted)
            R.commitPairConsumed(pair, entity, entry);
        else if ("Flight" in S && S.Flight.isSoloFlyer(entity))
        {
            if (corpse != null && ("PaleFlyerVariant" in corpse) && ("applyFlyerVariant" in entity))
            {
                try { entity.applyFlyerVariant(corpse.PaleFlyerVariant); } catch (eFV) {}
            }
            S.Flight.initializeRevivedFlyer(entity);
            try
            {
                entity.getBaseProperties().FatigueEffectMult = 1.0;
                entity.getCurrentProperties().FatigueEffectMult = 1.0;
            }
            catch (eFM) {}
        }
        R.tagRaisedEntity(entity, _user, protoScript, entry, mounted ? pair : null);
        ::AC.Claims.claimCorpse(corpse, entry, info);
        return entity;
    };
}

// ───────────────────────── Single-Entry Raise & Soul Bind Skill Hooks ─────────────────────────
R.appendTilePreviewRows <- function( _skill, _tile, _tooltip, _isSoulBind )
{
    if (_tile == null || _tooltip == null)
        return;
    local container = _skill.getContainer();
    if (container == null || ::MSU.isNull(container))
        return;
    local actor = R.unwrap(container.getActor());
    if (actor == null || !actor.isPlayerControlled())
        return;

    // Only append raise preview when this skill is actively selected on the tactical screen.
    // Read m.SelectedSkillID directly inside try/catch (never use `in` on BB .m tables).
    local selectedID = null;
    try
    {
        if (::Tactical.State != null)
            selectedID = ::Tactical.State.m.SelectedSkillID;
    }
    catch (e) { selectedID = null; }
    if (selectedID != _skill.getID())
        return;

    local preview = R.previewRaise(actor, _tile, _isSoulBind);
    if (!preview.Valid)
        return;
    R.recordPreview(actor, _skill.getID(), _tile, preview);
    local victimID = ::AC.Claims.corpseID(::BGP.Necro.getCorpse(_tile));
    if (victimID != null && victimID in ::AC.Claims.Rows && ::AC.Claims.Rows[victimID].State == "prisoner")
        _tooltip.push({ id = 94, type = "text", icon = "ui/icons/warning.png",
            text = ::MSU.Text.colorNegative("已登记为俘虏。复生成功后，战后不再获得这名俘虏。") });

    local ap = _skill.getActionPointCost();
    local fat = _skill.getFatigueCost();
    local costText = ap + " 行动点，" + fat + " 疲劳" + (_isSoulBind ? "，1 条缚魂锁链（成功才扣链）" : "（沿用原技能费用）");

    if (preview.Mounted)
    {
        local armorText = preview.ArmorName != "" ? ("，镜像鞍甲 " + preview.ArmorName + " " + preview.ArmorVal + " / " + preview.ArmorMax) : "";
        local riderNote = _isSoulBind ? "骑手满生命，战胜后仅收编骑手；" : "";
        _tooltip.push({
            id = 91,
            type = "text",
            icon = "ui/icons/special.png",
            text = (_isSoulBind ? "锁魂复生形态：" : "复活形态：") + ::MSU.Text.colorPositive("骑乘【" + preview.MountName + "】")
                + "（" + riderNote + "临时耐久 " + preview.MountDur + " / " + preview.MountDurMax + armorText + "，起身当轮禁冲）"
        });
        _tooltip.push({
            id = 92,
            type = "text",
            icon = "ui/icons/action_points.png",
            text = "消耗：" + costText
        });
        _tooltip.push({
            id = 93,
            type = "text",
            icon = "ui/tooltips/warning.png",
            text = ::MSU.Text.colorNegative(preview.WarningText)
        });
    }
    else
    {
        _tooltip.push({
            id = 91,
            type = "text",
            icon = "ui/icons/special.png",
            text = (_isSoulBind ? "锁魂复生形态：" : "复活形态：") + "步行" + (_isSoulBind ? "（骑手满生命）" : "") + "；消耗：" + costText
        });
    }
};

R.buildSkillHitFactors <- function( _skill, _targetTile, _isSoulBind )
{
    local ret = [];
    local container = _skill.getContainer();
    if (container == null || ::MSU.isNull(container) || _targetTile == null)
        return ret;
    local actor = R.unwrap(container.getActor());
    local preview = R.previewRaise(actor, _targetTile, _isSoulBind);
    if (!preview.Valid)
        return ret;
    if (preview.Mounted)
    {
        ret.push({ icon = "ui/tooltips/positive.png", text = "连同坐骑复活：" + preview.MountName + "（" + preview.MountDur + " / " + preview.MountDurMax + "，起身当轮禁冲）" });
        ret.push({ icon = "ui/tooltips/negative.png", text = preview.WarningText });
    }
    else
    {
        ret.push({ icon = "ui/icons/special.png", text = "只复活骑手，步行作战" });
    }
    return ret;
};

mod.hook("scripts/skills/actives/bgp_necro_raise_skill", function(q)
{
    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        if (ret != null)
        {
            ret.push({
                id = 15,
                type = "text",
                icon = "ui/icons/special.png",
                text = "同击同格双亡的敌方非祝圣骑兵（需能复活非人尸体）将沿用同一次费用连同原骑复活为临时亡灵坐骑（45% 耐久、镜像残甲、起身当轮禁冲），并消耗该坐骑遗骸与鞍甲掉落资格"
            });
        }
        return ret;
    };

    q.onQueryTileTooltip = @(__original) function( _tile, _tooltip )
    {
        if (__original != null)
            __original(_tile, _tooltip);
        R.appendTilePreviewRows(this, _tile, _tooltip, false);
    };

    q.getHitFactors = @(__original) function( _targetTile )
    {
        local ret = __original(_targetTile);
        ret.extend(R.buildSkillHitFactors(this, _targetTile, false));
        return ret;
    };

    q.use = @(__original) function( _targetTile, _forFree = false )
    {
        local actor = R.unwrap(this.getContainer().getActor());
        local savedAP = actor != null ? actor.getActionPoints() : null;
        local savedFat = actor != null ? actor.getFatigue() : null;
        local ok = __original(_targetTile, _forFree);
        if (!ok && actor != null && savedAP != null)
        {
            try
            {
                actor.setActionPoints(savedAP);
                actor.setFatigue(savedFat);
            }
            catch (e) {}
        }
        return ok;
    };

    q.onUse = @(__original) function( _user, _targetTile )
    {
        if (!R.checkPreviewFresh(_user, this.getID(), _targetTile, false))
            return false;
        local prevEntry = R.ActiveEntry;
        R.ActiveEntry = "raise";
        local ok = false;
        try
        {
            ok = __original(_user, _targetTile);
        }
        catch (err)
        {
            R.ActiveEntry = prevEntry;
            throw err;
        }
        R.ActiveEntry = prevEntry;
        return ok;
    };
});

// Hook Scourge soul bind skill (exists in pale_sovereign; checks origin/route via its own isHidden/isUsable).
mod.hook("scripts/skills/actives/pale_soul_bind", function(q)
{
    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        if (ret != null)
        {
            ret.push({
                id = 14,
                type = "text",
                icon = "ui/icons/special.png",
                text = "若原配人马同击同格双亡，坐骑以 45% 临时耐久与镜像残甲随同出战（起身当轮禁冲，消耗坐骑与鞍甲掉落资格）；骑手仍满生命，战胜后仅收编骑手"
            });
        }
        return ret;
    };

    q.onQueryTileTooltip = @(__original) function( _tile, _tooltip )
    {
        if (__original != null)
            __original(_tile, _tooltip);
        R.appendTilePreviewRows(this, _tile, _tooltip, true);
    };

    q.getHitFactors = @(__original) function( _targetTile )
    {
        local ret = __original(_targetTile);
        ret.extend(R.buildSkillHitFactors(this, _targetTile, true));
        return ret;
    };

    q.use = @(__original) function( _targetTile, _forFree = false )
    {
        local actor = R.unwrap(this.getContainer().getActor());
        local savedAP = actor != null ? actor.getActionPoints() : null;
        local savedFat = actor != null ? actor.getFatigue() : null;
        local ok = __original(_targetTile, _forFree);
        if (!ok && actor != null && savedAP != null)
        {
            try
            {
                actor.setActionPoints(savedAP);
                actor.setFatigue(savedFat);
            }
            catch (e) {}
        }
        return ok;
    };

    q.onUse = @(__original) function( _user, _targetTile )
    {
        if (!R.checkPreviewFresh(_user, this.getID(), _targetTile, true))
            return false;
        // Fail fast before consuming corpse or mount if no soul chain is available.
        if ("countItems" in S && S.countItems("misc.pale_chain") <= 0)
            return false;
        local prevEntry = R.ActiveEntry;
        R.ActiveEntry = "soul_bind";
        local ok = false;
        try
        {
            ok = __original(_user, _targetTile);
        }
        catch (err)
        {
            R.ActiveEntry = prevEntry;
            throw err;
        }
        R.ActiveEntry = prevEntry;
        return ok;
    };
});

// ───────────────────────── Enemy Auto-Resurrect / Non-Player Resurrect Guard ─────────────────────────
mod.hook("scripts/entity/tactical/tactical_entity_manager", function(q)
{
    q.onResurrect = @(__original) function( _corpse, _force = false )
    {
        local actor = __original(_corpse, _force);
        if (actor == null || R.InPlayerRaise)
            return actor;

        // Enemy self-resurrection, zombie infection, or enemy necromancer raise:
        // always walking (never restore old mount), tag provenance, preserve soul-chain transfer.
        ::AC.Claims.claimCorpse(_corpse, "auto");
        local flags = R.getFlags(actor);
        if (flags != null)
        {
            flags.set("PaleAutoResurrected", true);
            local info = ::BGP.Necro.getInfo(_corpse);
            if (info != null)
            {
                if ("Script" in info && typeof info.Script == "string" && info.Script != "")
                    flags.set("PaleMountProto", R.resolveBaseScript(info.Script));
                if (("OrigSoulConsumed" in info && info.OrigSoulConsumed)
                    || ("DeathActorID" in info && info.DeathActorID != null && info.DeathActorID in R.battle().ConsumedSouls))
                    flags.set("PaleSoulConsumed", true);
            }
        }
        if (M.isMounted(actor))
            M.detach(actor);
        return actor;
    };
});

// ───────────────────────── Pale Sovereign Soulbound & Soul-Chain Integration ─────────────────────────
if ("soulClassOfScript" in S)
{
    local origSoulClassOfScript = S.soulClassOfScript;
    S.soulClassOfScript = function( _script )
    {
        return origSoulClassOfScript.call(this, R.resolveBaseScript(_script));
    };
}

if ("soulClassOfCorpse" in S)
{
    local origSoulClassOfCorpse = S.soulClassOfCorpse;
    S.soulClassOfCorpse = function( _corpse )
    {
        if (_corpse == null || typeof _corpse != "table")
            return null;
        if (("PaleShot" in _corpse && _corpse.PaleShot)
            || ("PaleGhostDissipated" in _corpse && _corpse.PaleGhostDissipated)
            || ::BGP.Necro.blocksResurrection(_corpse))
            return null;
        local info = ::BGP.Necro.getInfo(_corpse);
        if (info != null)
        {
            // Pending Soulbound allies, player-raised minions, summons, and pets MUST NOT become new Soulbound corpses.
            if (("WasSoulbound" in info && info.WasSoulbound)
                || ("WasPlayerRaised" in info && info.WasPlayerRaised)
                || ("WasSummoned" in info && info.WasSummoned)
                || ("WasPet" in info && info.WasPet))
                return null;
        }
        return origSoulClassOfCorpse.call(this, _corpse);
    };
}

if ("bindSoul" in S)
{
    local origBindSoul = S.bindSoul;
    S.bindSoul = function( _entity, _class, _info )
    {
        local raw = R.unwrap(_entity);
        local id = R.getActorID(raw);
        local b = R.battle();
        // Deduplicate Soulbound registration by entity ID.
        if (id != null && this.Battle != null && "Soulbound" in this.Battle)
        {
            foreach (entry in this.Battle.Soulbound)
                if (R.getActorID(entry.Entity) == id)
                    return;
        }
        origBindSoul.call(this, _entity, _class, _info);
        if (raw != null)
        {
            local flags = R.getFlags(raw);
            if (flags != null)
                flags.set("PalePendingSoulbound", true);
            // Keep rising-turn charge lock and no-extra-horsemanship rule intact after bindSoul/makeMiniboss.
            local st = M.getState(raw);
            if (st != null && st.Temporary)
            {
                st.Turn.Charged = true;
                try
                {
                    local sk = raw.getSkills();
                    foreach (k, perkID in M.Perk)
                        if (sk.hasSkill(perkID))
                            sk.removeByID(perkID);
                }
                catch (e) {}
            }
            if (id != null)
            {
                b.SoulboundEntityIDs[id] <- true;
                if (id in b.EntityMeta)
                    b.EntityMeta[id].PendingSoulbound = true;
            }
        }
    };
}

if ("soulSpecies" in S)
{
    local origSoulSpecies = S.soulSpecies;
    S.soulSpecies = function( _script )
    {
        return origSoulSpecies.call(this, R.resolveBaseScript(_script));
    };
}

if ("isTameEliteScript" in S)
{
    local origIsTameEliteScript = S.isTameEliteScript;
    S.isTameEliteScript = function( _script )
    {
        return origIsTameEliteScript.call(this, R.resolveBaseScript(_script));
    };
}

if ("saveSoul" in S)
{
    local origSaveSoul = S.saveSoul;
    S.saveSoul = function( _mark )
    {
        origSaveSoul.call(this, _mark);
        if (_mark != null && "Target" in _mark && _mark.Target != null)
            R.battle().ConsumedSouls[_mark.Target] <- true;
    };
}

mod.hook("scripts/skills/actives/pale_soul_chain", function(q)
{
    q.onVerifyTarget = @(__original) function( _origin, _tile )
    {
        if (_tile == null || !_tile.IsOccupiedByActor)
            return false;
        local target = R.unwrap(_tile.getEntity());
        if (target == null)
            return false;
        if (R.isPendingSoulboundActor(target) || R.isPlayerRaisedMinion(target) || R.isSummonedOrPermanent(target))
            return false;
        if (R.hasFlag(target, "PaleSoulConsumed") || (R.getActorID(target) in R.battle().ConsumedSouls))
            return false;
        return __original(_origin, _tile);
    };
});

// ───────────────────────── Captured Native Mount Storage (All Origins) ─────────────────────────
R.isNativeCapturableMount <- function( _entity )
{
    _entity = this.unwrap(_entity);
    if (_entity == null || !M.isMounted(_entity))
        return false;
    local state = M.getState(_entity);
    if (state == null || state.Record == null || !state.Riding || state.Dismounted)
        return false;
    if (state.Temporary || this.isTempRecord(state.Record) || state.Rider == "spectral" || state.Record.Dur <= 0)
        return false;
    if (this.isPlayerRaisedMinion(_entity) || this.isPendingSoulboundActor(_entity) || this.isSummonedOrPermanent(_entity)
        || this.hasFlag(_entity, "PaleAutoResurrected") || this.hasFlag(_entity, "PaleTempMounted") || this.hasFlag(_entity, "PaleTempMount"))
        return false;

    local uid = state.Record.UID;
    if (M.Battle != null && "Ledger" in M.Battle && uid in M.Battle.Ledger)
    {
        if (M.Battle.Ledger[uid].Side != "enemy")
            return false;
    }
    local mountID = state.Record.Mount;
    if (!(mountID in M.Mounts))
        return false;
    local def = M.Mounts[mountID];
    // Native enemy undead cavalry ride undead mounts; exclude consecrated or living mounts.
    return def.Undead && !def.Consecrated;
};

// Build the ×60% scaled, coffin-locked native mount record (§4.7).
R.buildCapturedCoffinMountRecord <- function( _state )
{
    local orig = _state.Record;
    local def = M.Mounts[orig.Mount];
    // Scale once from standard mount durability ×60%, preserving live durability ratio via M.rescale.
    local petMax = ::Math.max(1, M.floor(M.maxDurabilityOf(orig.Mount, false, M.isChampRecord(orig)) * this.CoffinDurScale).tointeger());
    local petDur = M.rescale(orig.Dur, orig.DurMax, petMax).tointeger();

    local armorID = "";
    local armorUID = "";
    local armorVal = 0;
    local armorVar = 0;
    local nativeArmor = "";
    local nativeArmorUID = "";
    local nativeArmorLocked = false;
    if (orig.Armor != "" && orig.Armor in M.Armors && M.checkArmor(orig.Mount, orig.Armor) == null)
    {
        armorID = orig.Armor;
        armorUID = M.newUID("ca");
        armorVal = ::Math.max(0, ::Math.min(orig.ArmorVal, M.Armors[armorID].Armor)).tointeger();
        armorVar = orig.ArmorVariant;
        nativeArmor = armorID;
        nativeArmorUID = armorUID;
        nativeArmorLocked = true;
    }

    return M.newRecord(orig.Mount, {
        UID = M.newUID("cm"),
        Dur = petDur,
        DurMax = petMax,
        Variant = orig.Variant, Champ = M.isChampRecord(orig), OriginMountUID = orig.UID,
        SpectralVariant = ("SpectralVariant" in orig) ? orig.SpectralVariant : 0,
        Rides = true,
        Armor = armorID,
        ArmorUID = armorUID,
        ArmorVal = armorVal,
        ArmorVariant = armorVar,
        Wreck = false,
        FactoryGiven = true,
        Source = "tamed_native",
        CareDay = -1,
        ArmorCareDay = -1,
        // Flat scalar metadata preserved by M.pack / M.unpack across save/load (aligned with M.Coffins).
        PetScaled = true,
        Locked = true,
        NativeLocked = true,
        NativeArmor = nativeArmor,
        NativeArmorUID = nativeArmorUID,
        ArmorLocked = nativeArmorLocked,
        NativeArmorLocked = nativeArmorLocked,
        ArmorStashed = false,
        CoffinDestroyed = false,
        OriginUID = orig.UID
    });
};

// Keep PetScaled DurMax intact when unpacking a coffin mount record (M.normalize resets non-standard DurMax).
R.unpackCoffinMount <- function( _text )
{
    if (typeof _text != "string" || _text == "")
        return null;
    local rec = M.unpack(_text);
    if (rec == null)
        return null;
    if ("PetScaled" in rec && rec.PetScaled && rec.Mount in M.Mounts)
    {
        local petMax = ::Math.max(1, M.floor(M.Mounts[rec.Mount].Durability * this.CoffinDurScale).tointeger());
        // Recover raw Dur from packed string because M.normalize rescaled DurMax back to full.
        local rawDur = null;
        foreach (part in ::split(_text, "|"))
        {
            if (part.find("Dur=i") == 0)
            {
                try { rawDur = part.slice(5).tointeger(); } catch (e) { rawDur = null; }
                break;
            }
        }
        rec.DurMax = petMax;
        rec.Dur = rawDur != null ? ::Math.max(0, ::Math.min(rawDur, petMax)) : ::Math.max(0, ::Math.min(rec.Dur, petMax));
    }
    return rec;
};

R.getCoffinMount <- function( _item )
{
    _item = this.unwrap(_item);
    if (_item == null)
        return null;
    // Prefer M.Coffins when loaded so Pale Sovereign camp ops and tamed coffins share one source of truth.
    if ("Coffins" in M && M.Coffins != null)
    {
        try
        {
            if ("getMountSummary" in M.Coffins)
            {
                local sum = M.Coffins.getMountSummary(_item);
                if (sum != null && "ActiveRecord" in sum && sum.ActiveRecord != null)
                {
                    local rec = M.cloneRecord(sum.ActiveRecord);
                    if ("ScaledDurMax" in sum && sum.ScaledDurMax > 0)
                    {
                        rec.Dur = sum.ScaledDur;
                        rec.DurMax = sum.ScaledDurMax;
                        rec.PetScaled <- true;
                    }
                    return rec;
                }
            }
            else if ("readData" in M.Coffins && "getActiveRecord" in M.Coffins)
            {
                local data = M.Coffins.readData(_item);
                local rec = data != null ? M.Coffins.getActiveRecord(data) : null;
                if (rec != null)
                {
                    local out = M.cloneRecord(rec);
                    if ("getScaledDurability" in M.Coffins)
                    {
                        local sc = M.Coffins.getScaledDurability(out);
                        if (sc.DurMax > 0)
                        {
                            out.Dur = sc.Dur;
                            out.DurMax = sc.DurMax;
                            out.PetScaled <- true;
                        }
                    }
                    return out;
                }
            }
            else if ("getMountRecord" in M.Coffins)
            {
                local rec = M.Coffins.getMountRecord(_item);
                if (rec != null)
                {
                    local out = M.cloneRecord(rec);
                    if ("getScaledDurability" in M.Coffins)
                    {
                        local sc = M.Coffins.getScaledDurability(out);
                        if (sc.DurMax > 0)
                        {
                            out.Dur = sc.Dur;
                            out.DurMax = sc.DurMax;
                            out.PetScaled <- true;
                        }
                    }
                    return out;
                }
            }
        }
        catch (e) {}
    }
    local packed = null;
    try { packed = _item.m.PaleCoffinMount; } catch (e) { packed = null; }
    return typeof packed == "string" && packed != "" ? this.unpackCoffinMount(packed) : null;
};

R.saveCoffinMount <- function( _item, _record )
{
    _item = this.unwrap(_item);
    if (_item == null)
        return false;
    if (_record != null && this.isTempRecord(_record))
        return false;

    // Delegate authoritatively to M.Coffins when loaded (single persisted copy, zero duplicate tags,
    // and never commit battle loot suppression during fillFromEntity!).
    if ("Coffins" in M && M.Coffins != null && ("setNativeMount" in M.Coffins || "setMountRecord" in M.Coffins))
    {
        if (_record == null)
        {
            if ("hasAnyMount" in M.Coffins && M.Coffins.hasAnyMount(_item) && "readData" in M.Coffins && "writeData" in M.Coffins)
            {
                try
                {
                    local d = M.Coffins.readData(_item);
                    d.NativeRec = "";
                    d.SelfRec = "";
                    d.LichRec = "";
                    d.Mode = "none";
                    d.Rides = false;
                    d.BrokenLock = false;
                    M.Coffins.writeData(_item, d);
                }
                catch (eClr) {}
            }
            try { _item.m.PaleCoffinMount = ""; } catch (e0) { try { _item.m.PaleCoffinMount <- ""; } catch (e1) {} }
            return true;
        }
        try
        {
            if ("setNativeMount" in M.Coffins)
            {
                local params = M.Coffins.setNativeMount.getinfos().parameters;
                if (params.len() >= 4)
                    M.Coffins.setNativeMount(_item, _record, false);
                else
                    M.Coffins.setNativeMount(_item, _record);
            }
            else if ("setMountRecord" in M.Coffins)
            {
                M.Coffins.setMountRecord(_item, _record);
            }
            try { _item.m.PaleCoffinMount = ""; } catch (e0) { try { _item.m.PaleCoffinMount <- ""; } catch (e1) {} }
            return true;
        }
        catch (e)
        {
            ::logError("[亡灵主宰·骑兵] 同步收服原骑到 M.Coffins 失败，回退至本地配件存储：" + e);
        }
    }

    local packed = _record != null ? M.pack(_record) : "";
    try { _item.m.PaleCoffinMount = packed; }
    catch (e) { try { _item.m.PaleCoffinMount <- packed; } catch (e2) {} }
    return true;
};

// Commit post-capture bookkeeping ONLY after tame or bind has definitively succeeded.
R.finalizeCaptureSuccess <- function( _target, _reason, _wasMounted, _origMountUID, _proof = null )
{
    _target = this.unwrap(_target);
    if (_proof!=null) S.FH.onQuestCapture(_target,_reason,_proof);
    local b = this.battle();
    local targetID = this.getActorID(_target);
    if (targetID != null)
        b.CapturedEntities[targetID] <- true;

    if (typeof _origMountUID == "string" && _origMountUID != "")
    {
        b.CapturedMounts[_origMountUID] <- {
            Reason = _reason,
            ActorID = targetID,
            Mounted = _wasMounted
        };
        if ("Coffins" in M && M.Coffins != null && "confirmBattleCapture" in M.Coffins)
            try { M.Coffins.confirmBattleCapture(_origMountUID); } catch (e) {}
    }

    // Cancel any active Champion soul mark on this entity so capture never grants both a coffin and a pending soul (§9.2).
    if (targetID != null && S.Battle != null && "Mark" in S.Battle && S.Battle.Mark != null && S.Battle.Mark.Target == targetID)
    {
        S.Battle.Mark.Captured <- false;
        S.Battle.Mark = null;
    }

    // Cleanly detach battlefield mount state AFTER capture succeeded (dissipates temp mounts & mirror armor).
    if (_target != null && M.getState(_target) != null)
        try { M.detach(_target); } catch (e) {}
};

// ───────────────────────── Taming & Commanding Hooks (All Campaigns with AC) ─────────────────────────
if (::BGP.HasAC && "NecroPet" in ::BGP)
{
    // 1. Prototype normalization in NecroPet lookup (covers both bgp_necro_bind and AC resolveTameType).
    local origGetTypeForScript = ::BGP.NecroPet.getTypeForScript;
    ::BGP.NecroPet.getTypeForScript = function( _script, _undeadOnly )
    {
        local proto = R.resolveBaseScript(_script);
        return origGetTypeForScript.call(this, proto, _undeadOnly);
    };

    local origGetTypeForEntity = ::BGP.NecroPet.getTypeForEntity;
    ::BGP.NecroPet.getTypeForEntity = function( _e, _undeadOnly )
    {
        local raw = R.unwrap(_e);
        if (raw == null)
            return null;
        // Living goblins, living orcs, and living humans NEVER become undead merely by riding a mount (§9.2).
        if (_undeadOnly && !R.hasFlag(raw, "undead"))
            return null;
        local rawScript = R.scriptOf(raw);
        local proto = R.resolveBaseScript(rawScript, raw);
        // Preserve Black Pyramid dedicated champion pet types even when the enemy was mounted.
        local flags = R.getFlags(raw);
        if (flags != null && proto != "")
        {
            if (proto == "scripts/entity/tactical/enemies/black_pyramid_mummy" && flags.has("isChampionMummy_confirmed"))
            {
                local mw = ::BGP.Necro.WrapperDir + "bgp_undead_bp_mummy_champion";
                if (mw in ::BGP.NecroPet.Types)
                    return ::BGP.NecroPet.Types[mw];
            }
            else if (!_undeadOnly && proto == "scripts/entity/tactical/enemies/black_pyramid_direwolf_champion" && flags.has("isChampionDirewolf"))
            {
                local dw = ::BGP.Necro.WrapperDir + "bgp_undead_bp_direwolf_champion";
                if (dw in ::BGP.NecroPet.Types)
                    return ::BGP.NecroPet.Types[dw];
            }
        }
        local ret = origGetTypeForEntity.call(this, raw, _undeadOnly);
        if (ret != null)
            return ret;
        if (proto != "" && proto != rawScript)
            return origGetTypeForScript.call(this, proto, _undeadOnly);
        return null;
    };

    // 2. Capture native original mount OR strictly exclude temporary mounts/mirror armor in fillFromEntity.
    //    NEVER mutates _e's battlefield mount state here so failed equip/stash never strips the actor's horse!
    local origFillFromEntity = ::BGP.NecroPet.fillFromEntity;
    ::BGP.NecroPet.fillFromEntity = function( _item, _e )
    {
        origFillFromEntity.call(this, _item, _e);
        local raw = R.unwrap(_e);
        if (raw == null || _item == null)
            return;
        if (R.isNativeCapturableMount(raw))
        {
            local state = M.getState(raw);
            local rec = R.buildCapturedCoffinMountRecord(state);
            R.saveCoffinMount(_item, rec);
        }
        else
        {
            // Explicitly clear any stale mount data (dismounted riders or temporary raised mounts yield walking coffins).
            R.saveCoffinMount(_item, null);
        }
    };

    // 3. Fallback unleash/writeback for non-Pale-Sovereign campaigns when M.Coffins is absent.
    local origApplyScaling = ::BGP.NecroPet.applyScaling;
    ::BGP.NecroPet.applyScaling = function( _e )
    {
        origApplyScaling.call(this, _e);
        if ("Coffins" in M && M.Coffins != null)
            return;
        local raw = R.unwrap(_e);
        if (raw == null)
            return;
        local item = null;
        try { item = R.unwrap(raw.m.Item); } catch (e) { item = null; }
        if (item == null)
            return;
        local rec = R.getCoffinMount(item);
        if (rec == null || !rec.Rides || rec.Wreck || !(rec.Mount in M.Mounts))
            return;
        if (("CoffinDestroyed" in rec && rec.CoffinDestroyed) && rec.Dur * 100 < R.CoffinRecoveryPct * rec.DurMax)
            return;
        if (rec.Dur <= 0)
            return;
        local def = M.Mounts[rec.Mount];
        if (M.getEffectiveMountProps(def.ID).LimitWeight && M.getWeight(raw) > M.WeightLimit)
            return;

        // Strip any horsemanship perks per §4.7.
        local skills = raw.getSkills();
        foreach (key, perkID in M.Perk)
            if (skills.hasSkill(perkID))
                skills.removeByID(perkID);

        local state = M.attach(raw, M.cloneRecord(rec), { Temporary = false, CoffinItem = ::MSU.asWeakTableRef(item) });
        if (state != null)
        {
            // Restore persisted per-battle cooldowns so leashing/re-unleashing never resets them (§4.7).
            local b = R.battle();
            if (rec.UID in b.CoffinBattle)
            {
                local saved = b.CoffinBattle[rec.UID];
                state.ChargeRound = saved.ChargeRound;
                state.WheelUntil = saved.WheelUntil;
            }
            // Mark side as "other" so P1 loot/ours settlement does not duplicate coffin mounts.
            if (M.Battle != null && "Ledger" in M.Battle && rec.UID in M.Battle.Ledger)
                M.Battle.Ledger[rec.UID].Side = "other";
        }
    };

    // Fallback writeback helper when M.Coffins is absent.
    R.syncFallbackCoffinWriteback <- function( _entity )
    {
        if ("Coffins" in M && M.Coffins != null)
            return;
        local raw = this.unwrap(_entity);
        if (raw == null)
            return;
        local state = M.getState(raw);
        if (state == null || state.Record == null || state.Temporary)
            return;
        local item = null;
        try { item = this.unwrap(raw.m.Item); } catch (e) { item = null; }
        if (item == null)
            return;
        local rec = M.cloneRecord(state.Record);
        if (state.Destroyed || rec.Dur <= 0)
        {
            rec.Dur = 0;
            rec.CoffinDestroyed <- true;
        }
        else if (("CoffinDestroyed" in rec) && rec.Dur * 100 >= this.CoffinRecoveryPct * rec.DurMax)
        {
            rec.CoffinDestroyed = false;
        }
        local b = this.battle();
        b.CoffinBattle[rec.UID] <- {
            ChargeRound = state.ChargeRound,
            WheelUntil = state.WheelUntil,
            Destroyed = state.Destroyed
        };
        this.saveCoffinMount(item, rec);
    };

    M.on("rider.dismounted", function( _context ) { R.syncFallbackCoffinWriteback(_context.Actor); });
    M.on("rider.killed", function( _context ) { R.syncFallbackCoffinWriteback(_context.Actor); });
    M.on("mount.damaged", function( _context ) { R.syncFallbackCoffinWriteback(_context.Actor); });

    // 4. Accessory serialization for captured native mounts (cleanly outside BGP_Gear, works in ALL origins).
    mod.rawHookTree("scripts/items/accessory/accessory", function(p)
    {
        if (!p.rawin("serializeCompanionName") || !p.rawin("deserializeCompanionName") || p.rawin("PaleCoffinMountHooked"))
            return;
        p.PaleCoffinMountHooked <- true;
        p.m.PaleCoffinMount <- "";

        local origSer = p.serializeCompanionName;
        p.serializeCompanionName <- function()
        {
            local packed = "";
            try { packed = this.m.PaleCoffinMount; } catch (e) { packed = ""; }
            if (typeof packed != "string" || packed == "")
                return origSer.call(this);
            local oldName = this.m.Name;
            this.m.Name = oldName + R.CoffinMountTag + packed;
            local ret = null;
            try
            {
                ret = origSer.call(this);
            }
            catch (err)
            {
                this.m.Name = oldName;
                throw err;
            }
            this.m.Name = oldName;
            return ret;
        };

        local origDes = p.deserializeCompanionName;
        p.deserializeCompanionName <- function( _cn )
        {
            origDes.call(this, _cn);
            try
            {
                local name = this.m.Name;
                local cut = name.find(R.CoffinMountTag);
                if (cut != null)
                {
                    local rest = name.slice(cut + R.CoffinMountTag.len());
                    local nextTag = rest.find("\n");
                    if (nextTag != null)
                    {
                        this.m.PaleCoffinMount = rest.slice(0, nextTag);
                        this.m.Name = name.slice(0, cut) + rest.slice(nextTag);
                    }
                    else
                    {
                        this.m.PaleCoffinMount = rest;
                        this.m.Name = name.slice(0, cut);
                    }
                }
            }
            catch (e)
            {
                ::logError("[亡灵主宰·骑兵] 读取棺椁坐骑存档段失败：" + e);
            }
        };
    });

    // 5. Tier 7 Necromancer "驱役亡灵" (bgp_necro_bind_skill) validation & capture closure (§9.2).
    mod.hook("scripts/skills/actives/bgp_necro_bind_skill", function(q)
    {
        q.canCommand = @(__original) function( _user, _target )
        {
            local user = R.unwrap(_user);
            local target = R.unwrap(_target);
            if (user == null || target == null)
                return false;
            if (target.getFlags().has("FH_NoCapture")) return false;
            local tid = R.getActorID(target);
            if (tid != null && tid in R.battle().CapturedEntities)
                return false;
            // Pending Soulbound allies, summons, and existing pets/permanent undead can NEVER be bound.
            if (R.isPendingSoulboundActor(target) || R.isSummonedOrPermanent(target))
                return false;
            // Player-raised minions can ONLY be commanded by their own caster while allied (even if charmed).
            if (R.isPlayerRaisedMinion(target))
            {
                if (!target.isAlliedWith(user))
                    return false;
                local master = null;
                try { master = ::BGP.Necro.getMaster(target); } catch (e) { master = null; }
                if (master == null || R.getActorID(master) != R.getActorID(user))
                    return false;
            }
            return __original(user, target);
        };

        q.onUse = @(__original) function( _user, _targetTile )
        {
            if (_targetTile == null || !_targetTile.IsOccupiedByActor)
                return false;
            local target = R.unwrap(_targetTile.getEntity());
            if (target == null || !target.isAlive() || target.isDying() || !target.isPlacedOnMap())
                return false;
            if (target.getFlags().has("FH_NoCapture")) return false;
            local tid = R.getActorID(target);
            if (tid != null && tid in R.battle().CapturedEntities)
                return false;

            // Snapshot mount metadata read-only BEFORE capture (never detach before confirming success!).
            local state = M.getState(target);
            local wasMounted = state != null && state.Riding;
            local origUID = state != null && state.Record != null ? state.Record.UID : "";

            local proof=S.FH.captureDestination(_user,target);
            local ok = __original(_user, _targetTile);
            if (ok)
                R.finalizeCaptureSuccess(target, "bind", wasMounted, origUID, proof);
            return ok;
        };
    });

    // 6. Taming ("驯服野兽 / 驯服亡灵", companions_tame) validation & capture closure (§4.7 / §9.2).
    mod.hook("scripts/companions/player/companions_tame", function(q)
    {
        q.onVerifyTarget = @(__original) function( _originTile, _targetTile )
        {
            if (_targetTile == null || !_targetTile.IsOccupiedByActor)
                return false;
            local target = R.unwrap(_targetTile.getEntity());
            if (target == null)
                return false;
            if (target.getFlags().has("FH_NoCapture")) return false;
            local tid = R.getActorID(target);
            if (tid != null && tid in R.battle().CapturedEntities)
                return false;
            // Pending Soulbound, player-raised minions (even if charmed), summons, and pets cannot be tamed.
            if (R.isPendingSoulboundActor(target) || R.isPlayerRaisedMinion(target) || R.isSummonedOrPermanent(target))
                return false;
            return __original(_originTile, _targetTile);
        };

        q.onUse = @(__original) function( _user, _targetTile )
        {
            if (_targetTile == null || !_targetTile.IsOccupiedByActor)
                return false;
            local target = R.unwrap(_targetTile.getEntity());
            if (target == null || !target.isAlive() || target.isDying() || !target.isPlacedOnMap())
                return false;
            if (target.getFlags().has("FH_NoCapture")) return false;
            local tid = R.getActorID(target);
            if (tid != null && tid in R.battle().CapturedEntities)
                return false;

            // Snapshot mount metadata read-only BEFORE RNG roll (failed tame MUST NOT strip the mount!).
            local state = M.getState(target);
            local wasMounted = state != null && state.Riding;
            local origUID = state != null && state.Record != null ? state.Record.UID : "";

            local proof=S.FH.captureDestination(_user,target);
            local ret = __original(_user, _targetTile);

            // AC marks tamed target !isAlive() and removes it from map ONLY when the roll succeeds.
            local captured = false;
            try { captured = !target.isAlive(); } catch (e) { captured = false; }
            if (captured)
                R.finalizeCaptureSuccess(target, "tame", wasMounted, origUID, proof);
            return ret;
        };
    });
}
