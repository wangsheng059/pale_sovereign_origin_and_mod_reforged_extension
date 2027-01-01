// Covers:
//   2. Wild / solo flyer No-Wait (`TurnSequenceBar.canEntityWait` & `entityWaitTurn` -> false) and 2-turn Anti-Kite (`NoMeleeTurns`).
//   3. Universal flying rider AI (hover anti-forced-landing, wing-injury early landing, takeoff `>= takeOff + 2*hover` gate,
//      round-1 airborne opening, head-stunned rider mount skills & landing, `F.executeFlyOver` obstacle vaulting,
//      air-to-air intercept, airborne `pale_wheel_about` obstacle bypass, `pale_eagle_mark`, `pale_vulture_scavenge`).
//   4. Universal solo flyer & flying pet AI (inheriting native enemy AI agent while adding 4-quadrant `pale_beast_charge`,
//      land-to-melee anti-hover-stall, `pale_wing_buffet_takeoff`, `F.executeFlyOver`, and 2-turn anti-kite close-in).
//   5. Ground unit anti-air & anti-stall (cross-layer melee 0-weight, bag throwing/ranged/net swap when only airborne foes remain,
//      `actives.pale_pass_under` bottleneck bypass, dive-anticipation spearwall/shieldwall, net/web/bow/fire anti-air priority
//      with strict `Reach >= 9` giant net immunity).
//   6. Built-in hooks for Goblin Sky-Hunter Bat Riders, Orc Shaman spells, and Flamewing Wyvern Boss 2-phase AI.
local S = ::PaleSovereign;
local M = S.Mounts;
local F = S.Flight;
local AI = M.AI;
local mod = S.Mod;

local unwrap = function( _obj )
{
    if (_obj == null)
        return null;
    try { if (::MSU.isNull(_obj)) return null; } catch (e) {}
    try { if (_obj instanceof ::WeakTableRef) return _obj.get(); } catch (e) {}
    try { if (typeof _obj == "weakref") return _obj.ref(); } catch (e) {}
    return _obj;
};

local enumeratedDirs = {};
local scriptExists = function( _path )
{
    if (typeof _path != "string" || _path == "")
        return false;
    local slashIdx = -1;
    for (local i = _path.len() - 1; i >= 0; --i)
    {
        if (_path.slice(i, i + 1) == "/")
        {
            slashIdx = i;
            break;
        }
    }
    if (slashIdx <= 0)
        return false;
    local dir = _path.slice(0, slashIdx);
    if (!(dir in enumeratedDirs))
    {
        local set = {};
        local files = null;
        try { files = ::IO.enumerateFiles(dir); } catch (e) { files = null; }
        if (files != null)
            foreach (f in files)
                set[f] <- true;
        enumeratedDirs[dir] <- set;
    }
    return _path in enumeratedDirs[dir];
};

local hookIfExists = function( _path, _fn )
{
    if (scriptExists(_path))
        mod.hook(_path, _fn);
};

// §7.4 #2: Wild / Solo Flyer marker (applies to all 11 solo flyers including tamed & soulbound flying pets;
// NEVER applies to human/undead flying riders or mounted undead coffin pets).
F.IsWildFlyer <- "pale_wild_flyer";
F.isWildFlyer <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null || M.isMounted(_actor))
        return false;
    if (this.isSoloFlyer(_actor))
        return true;
    try
    {
        if (_actor.m.IsWildFlyer == true)
            return true;
    }
    catch (e0) {}
    try
    {
        local flags = _actor.getFlags();
        if (flags != null && flags.has(this.IsWildFlyer))
            return true;
    }
    catch (e1) {}
    return false;
};

// True when `_actor` is currently airborne and active `pale_land` is unlocked (`getLandBlock == null`).
if (!("canActiveLand" in F))
{
    F.canActiveLand <- function( _actor )
    {
        _actor = unwrap(_actor);
        return _actor != null && this.isAirborne(_actor) && this.getLandBlock(_actor) == null;
    };
}

// Shared consumable true-corpse predicate matching `pale_vulture_scavenge.isValidScavengeCorpseTile`.
if (!("tileHasConsumableCorpse" in F))
{
    F.tileHasConsumableCorpse <- function( _tile )
    {
        if (_tile == null || !_tile.IsCorpseSpawned || !_tile.Properties.has("Corpse"))
            return false;
        local corpse = _tile.Properties.get("Corpse");
        if (corpse == null || !("IsConsumable" in corpse) || !corpse.IsConsumable)
            return false;
        if (("IsGuardCorpse" in corpse && corpse.IsGuardCorpse) || ("PaleNoConsume" in corpse && corpse.PaleNoConsume) || ("PaleGuardID" in corpse && corpse.PaleGuardID != null))
            return false;
        if ("IsResurrecting" in corpse && corpse.IsResurrecting)
            return false;
        if ("Actor" in corpse && corpse.Actor != null && !::MSU.isNull(corpse.Actor))
        {
            local ca = unwrap(corpse.Actor);
            if (ca != null)
            {
                if (ca.isAlive())
                    return false;
                if (ca.getFlags().has("pale_guard") || ca.getFlags().has("undead_guard"))
                    return false;
            }
        }
        return true;
    };
}

// Pre-register §6.2 ① Orc Shaman canonical skill IDs into `F.SkillLayerRules` alongside `pale_*` aliases.
if ("registerSkillLayerRule" in F)
{
    F.registerSkillLayerRule("actives.orc_shaman_ere_we_go", "spell_cross_layer");
    F.registerSkillLayerRule("actives.orc_shaman_totem_gaze", "ranged_single");
    F.registerSkillLayerRule("actives.orc_shaman_skull_crack", "spell_cross_layer");
    F.registerSkillLayerRule("actives.pale_orc_shaman_follow_me", "spell_cross_layer");
    F.registerSkillLayerRule("actives.pale_orc_shaman_totem_gaze", "ranged_single");
    F.registerSkillLayerRule("actives.pale_orc_shaman_skullcrush", "spell_cross_layer");
}

local FAI = {
    DebugLog = false,
    CombatStartRound = null,
    AllowAirToGroundMeleeTargetEval = 0,
    CustomEvaluators = [],
    NonMeleeHarassSkills = {
        ["actives.pale_eagle_mark"] = true,
        ["actives.pale_wyvern_spit"] = true,
        ["actives.pale_mount_wyvern_spit"] = true,
        ["actives.pale_mount_bone_dragon_breath"] = true,
        ["actives.pale_vulture_ember"] = true,
        ["actives.pale_mount_vulture_ember"] = true,
        ["actives.pale_ash_vulture_embers"] = true,
        ["actives.pale_flamewing_breath"] = true,
        ["actives.pale_bat_blood_shriek"] = true,
        ["actives.pale_mount_bat_shriek"] = true,
        ["actives.pale_frost_raven_cry"] = true,
        ["actives.pale_frost_crow_caw"] = true,
        ["actives.pale_barrow_crows_blind"] = true
    },
    // Some control spells do not set IsAttack. Support, summoning and leash
    // skills share their layer classification but cannot deter an enemy flyer.
    AntiAirControl = {
        ["actives.pale_dark_swarm"] = true,
        ["actives.pale_bat_tide"] = true,
        ["actives.pale_crow_blind"] = true,
        ["actives.pale_bat_shriek"] = true,
        ["actives.orc_shaman_skull_crack"] = true,
        ["actives.pale_orc_skull_crush"] = true,
        ["actives.horrific_scream"] = true,
        ["actives.banshee_scream"] = true,
        ["actives.pale_horrific_wail"] = true,
        ["actives.pale_banshee_wail"] = true,
        ["actives.charm"] = true,
        ["actives.hex"] = true,
        ["actives.sleep"] = true,
        ["actives.nightmare"] = true,
        ["actives.insects"] = true,
        ["actives.wither"] = true,
        ["actives.pale_soul_strike"] = true,
        ["actives.pale_weaken"] = true,
        ["actives.pale_crusader_indictment"] = true,
        ["actives.pale_crusader_indictment_skill"] = true
    },
    FlightMoveWaitModes = {
        fly_over = true,
        pass_under = true,
        beast_charge = true
    },
    FlightDirectUseModes = {
        take_off = true,
        wing_buffet = true,
        land = true,
        fly_over = true,
        pass_under = true,
        beast_charge = true,
        eagle_mark = true,
        vulture_scavenge = true,
        counter_net = true,
        flyer_skill = true
    }
};
S.FlightAI <- FAI;
F.AI <- FAI;
::include("pale_sovereign/flight_ai_choices");

// ───────────────────────── 1. Threat, Capability & Equipment Query Helpers ─────────────────────────

FAI.isCloseQuartersMeleeSkill <- function( _skill )
{
    if (_skill == null)
        return false;
    local id = _skill.getID();
    if (id == F.BeastChargeID || id == M.ChargeID || id == "actives.pale_spectral_charge")
        return true;
    if (id in this.NonMeleeHarassSkills)
        return false;
    if (!_skill.isActive() || !_skill.isAttack() || _skill.isRanged())
        return false;
    return _skill.getMaxRange() <= 2;
};

FAI.anyHostileAliveOnMap <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null)
        return false;
    try
    {
        foreach (fac, list in ::Tactical.Entities.getAllInstances())
        {
            if (list == null)
                continue;
            foreach (u in list)
            {
                local foe = unwrap(u);
                if (AI.isEntityValid(foe) && foe.isAttackable() && !foe.isAlliedWith(_actor))
                    return true;
            }
        }
    }
    catch (e) {}
    return false;
};

// True if `_foe` (either a flying rider or a solo flyer) can dive/charge `_tile` this turn or next turn (`_soon == true`).
FAI.canFlyerThreatenTile <- function( _foe, _tile, _soon = false, _airTarget = null )
{
    _foe = unwrap(_foe);
    if (!F.isEnabled() || !AI.isEntityValid(_foe) || _tile == null || !F.isFlyer(_foe))
        return false;
    if (_foe.getMoraleState() == ::Const.MoraleState.Fleeing)
        return false;
    if (!_soon && ("isArenaChargeLocked" in M) && M.isArenaChargeLocked())
        return false;
    local props = _foe.getCurrentProperties();
    if (props.IsRooted || props.IsStunned)
        return false;

    local foeTile = _foe.getTile();
    local dist = foeTile.getDistanceTo(_tile);
    if (dist < 2)
        return false;

    local airTarget = _airTarget != null ? _airTarget : (_tile.IsOccupiedByActor && F.isAirborne(_tile.getEntity()));
    if (airTarget && !F.isAirborne(_foe)) return false;
    if (F.isFlyingRider(_foe))
    {
        if (!_soon && M.getChargeBlock(_foe) != null) return false;
        local state = M.getState(_foe);
        if (state == null || !state.Riding || state.Family.Charge == null || M.getMainhandMelee(_foe) == null)
            return false;
        if (M.chargeCooldownLeft(state, _foe) > (_soon ? 1 : 0))
            return false;
        local aloft = F.isAirborne(_foe);
        if (aloft && !airTarget && !_soon && !F.canDiveChargeThisTurn(_foe))
            return false;
        if (!aloft && foeTile.hasZoneOfControlOtherThan(_foe.getAlliedFactions()))
            return false;
        if (aloft && F.countSameLayerHostilesAtTile(_foe, foeTile, true) > 0 && foeTile.hasZoneOfControlOtherThan(_foe.getAlliedFactions()))
            return false;

        local cost = M.chargeCost(state, _foe);
        local ap = _soon ? _foe.getActionPointsMax() : _foe.getActionPoints();
        local riderSpare = _foe.getFatigueMax() - _foe.getFatigue() + (_soon ? AI.getRecovery(_foe) : 0) - cost.RiderFatigue;
        local hoverDeduction = (aloft && _soon) ? F.getHoverFatigue(_foe) : 0;
        local groundRec = (!aloft && _soon) ? M.getMountFatigueRec(_foe) : 0;
        local mountSpare = M.getMountFatigueAvailable(_foe) + groundRec - hoverDeduction - cost.MountFatigue;
        if (ap < cost.AP || riderSpare < 0 || mountSpare < 0)
            return false;
        local range = M.chargeRange(state, _foe);
        local extraSteps = ::Math.min((ap - cost.AP) / 2, mountSpare / (aloft ? 3 : 2));
        return dist <= range + 1 + ::Math.max(0, extraSteps);
    }

    if (F.isSoloFlyer(_foe))
    {
        local st = F.getState(_foe);
        if (st != null && st.SoloKey == "pale_barrow_crows")
            return false;
        if (F.getBeastChargeCooldownLeft(_foe) > (_soon ? 1 : 0))
            return false;
        local aloft = F.isAirborne(_foe);
        if (aloft && !airTarget && !_soon && !F.canDiveChargeThisTurn(_foe))
            return false;
        if (foeTile.hasZoneOfControlOtherThan(_foe.getAlliedFactions()))
            return false;
        local apCost = aloft ? 7 : 6;
        local fatCost = 20;
        local ap = _soon ? _foe.getActionPointsMax() : _foe.getActionPoints();
        local fatSpare = _foe.getFatigueMax() - _foe.getFatigue() + (_soon ? AI.getRecovery(_foe) : 0) - fatCost;
        if (ap < apCost || fatSpare < 0)
            return false;
        local range = F.getBeastChargeRange(_foe);
        local extraSteps = ::Math.min((ap - apCost) / 2, fatSpare / 3);
        return dist <= range + 1 + ::Math.max(0, extraSteps);
    }
    return false;
};

// Check whether a grounded actor currently holds any usable active skill capable of hitting/affecting an Airborne foe.
FAI.hasEquippedAntiAirAction <- function( _actor, _airborneFoes = null )
{
    _actor = unwrap(_actor);
    if (_actor == null || F.isAirborne(_actor))
        return true;
    if (_actor.isArmedWithRangedWeapon())
        return true;
    foreach (sk in _actor.getSkills().getAllSkillsOfType(::Const.SkillType.Active))
    {
        if (sk == null || sk.isHidden() || !sk.isUsable())
            continue;
        local id = sk.getID();
        if (id == F.PassUnderID || id == F.TakeOffID || id == F.WingBuffetID)
            continue;
        local rule = F.classifySkill(sk);
        if (rule == "net_air_roll")
        {
            if (_airborneFoes == null)
                return true;
            foreach (foe in _airborneFoes)
                if (!F.isGiantNetImmune(foe) && M.getNetBlock(foe) == null)
                    return true;
            continue;
        }
        if (rule == "ranged_single" || rule == "ranged_cone_line" || rule == "kraken_grab"
            || rule == "flask_single_air" || rule == "cross_layer_daze" || rule == "cross_layer_both")
        {
            if (sk.isAttack() || id == "actives.throw_daze_bomb" || id == "actives.kraken_ensnare_skill" || id == "actives.kraken_ensnare")
                return true;
        }
        if (rule == "spell_cross_layer" && (sk.isAttack() || id in FAI.NonMeleeHarassSkills || id in FAI.AntiAirControl))
            return true;
    }
    return false;
};

FAI.findBagAntiAirItem <- function( _actor, _airborneFoes )
{
    _actor = unwrap(_actor);
    if (_actor == null)
        return null;
    local items = _actor.getItems();
    if (items == null)
        return null;
    local bag = items.getAllItemsAtSlot(::Const.ItemSlot.Bag);
    if (bag == null || bag.len() == 0)
        return null;

    local anyNettable = false;
    local minAirDist = 99;
    local myTile = _actor.isPlacedOnMap() ? _actor.getTile() : null;
    if (_airborneFoes != null)
    {
        foreach (foe in _airborneFoes)
        {
            if (!AI.isEntityValid(foe))
                continue;
            if (!F.isGiantNetImmune(foe) && M.getNetBlock(foe) == null && !foe.getCurrentProperties().IsRooted
                && myTile != null && myTile.getDistanceTo(foe.getTile()) <= 2 && F.getNetHitchance(_actor, foe) >= 20)
                anyNettable = true;
            if (myTile != null)
                minAirDist = ::Math.min(minAirDist, myTile.getDistanceTo(foe.getTile()));
        }
    }

    // 1. Prefer ranged / throwing weapon in bag with remaining ammo.
    local curMain = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
    local curOff = items.getItemAtSlot(::Const.ItemSlot.Offhand);
    local hasExtraBagSlot = items.hasEmptySlot(::Const.ItemSlot.Bag);
    local rangedChoice = null;
    foreach (it in bag)
    {
        if (it == null || it == -1)
            continue;
        if (it.isItemType(::Const.Items.ItemType.RangedWeapon))
        {
            local ammoOk = true;
            try
            {
                if (it.getAmmoMax() > 0 && it.getAmmo() <= 0)
                    ammoOk = false;
            }
            catch (eAm) {}
            if (!ammoOk)
                continue;
            // A 2H ranged weapon (Bow/Crossbow) displaces BOTH Mainhand and Offhand; ensure Bag has room if both slots are occupied!
            local blocksOff = it.getBlockedSlotType() == ::Const.ItemSlot.Offhand;
            if (blocksOff && curMain != null && curMain != -1 && curOff != null && curOff != -1 && !hasExtraBagSlot)
                continue;
            local id = it.getID();
            if (id.find("javelin") != null || id.find("throwing_spear") != null)
                return { Item = it, Slot = ::Const.ItemSlot.Mainhand };
            if (rangedChoice == null) rangedChoice = { Item = it, Slot = ::Const.ItemSlot.Mainhand };
        }
    }

    if (rangedChoice != null) return rangedChoice;

    // 2. Offhand net / flashpot / flask if nettable/in-range airborne foe is nearby and offhand can equip it.
    local mainBlocksOff = curMain != null && curMain != -1 && curMain.getBlockedSlotType() == ::Const.ItemSlot.Offhand;
    if (!mainBlocksOff && minAirDist <= 5)
    {
        foreach (it in bag)
        {
            if (it == null || it == -1)
                continue;
            local iid = it.getID();
            if (anyNettable && iid.find("throwing_net") != null)
                return { Item = it, Slot = ::Const.ItemSlot.Offhand };
            if (iid.find("daze_bomb") != null || iid.find("acid_flask") != null || iid.find("holy_water") != null)
                return { Item = it, Slot = ::Const.ItemSlot.Offhand };
        }
    }
    return null;
};

FAI.isGoblinBatRider <- function( _actor, _role = null )
{
    _actor = unwrap(_actor);
    if (_actor == null || !F.isFlyingRider(_actor))
        return false;
    if (this.isSkyHunter(_actor) || this.isBatArcher(_actor)) return true;
    if (F.getFlyerFamilyID(_actor) == "giant_bat")
    {
        local cn = _role != null ? _role.ClassName : "";
        if (cn == "")
        {
            try { cn = _actor.ClassName; } catch (e) { cn = ""; }
        }
        if (cn.find("goblin") != null)
            return true;
        try
        {
            if (_actor.getFlags().has("goblin"))
                return true;
        }
        catch (e2) {}
    }
    return false;
};


if ("BGP" in ::getroottable() && ::BGP != null && "Autopilot" in ::BGP && ::BGP.Autopilot != null && "Frontline" in ::BGP.Autopilot)
{
    local front = ::BGP.Autopilot.Frontline;
    local wrapFront = function( _name, _make )
    {
        if (_name in front)
            front[_name] = _make(front[_name]);
    };

    wrapFront("canEnemyMeleeThreatenTile", @(_original) function( _foe, _tile )
    {
        if (F.isEnabled() && _foe != null && !::MSU.isNull(_foe) && F.isAirborne(_foe))
            return FAI.canFlyerThreatenTile(_foe, _tile, false);
        if (_original.call(this, _foe, _tile))
            return true;
        return F.isEnabled() && _foe != null && _tile != null && FAI.canFlyerThreatenTile(_foe, _tile, false);
    });

    // The Plan A estimator counts each foe once, including overlap with ordinary reach.
    wrapFront("riderThreatBeforeTurn", @(_original) function( _actor, _foe )
    {
        if (!AI.actsBeforeNextTurn(_foe, _actor)) return false;
        if (F.isEnabled() && F.isFlyer(_foe))
            return FAI.canFlyerThreatenTile(_foe, _actor.getTile(), _foe.isTurnDone());
        return M.isMounted(_foe) && AI.canRiderChargeTile(_foe, _actor.getTile(), _foe.isTurnDone());
    });

    wrapFront("sameMeleeLayer", @(_original) function( actor, foe )
    {
        return F.sameLayer(actor, foe);
    });

    wrapFront("netValueFactor", @(_original) function( _actor, _foe )
    {
        if (M.getNetBlock(_foe) != null) return 0.0;
        if (!F.isEnabled() || !F.isAirborne(_foe)) return 1.0;
        local hit = F.getNetHitchance(_actor, _foe);
        if (hit < 20) return 0.0;
        return hit * (FAI.canFlyerThreatenTile(_foe, _actor.getTile(), false) ? 0.018 : 0.014);
    });

    wrapFront("enemyEliteScore", @(_original) function( _foe, _info = null )
    {
        local score = _original.call(this, _foe, _info);
        if (score <= 0.0 || !F.isEnabled() || _foe == null || ::MSU.isNull(_foe) || !F.isAirborne(_foe))
            return score;
        if (M.getNetBlock(_foe) != null || F.isGiantNetImmune(_foe))
            return score;
        local bonus = 1.20;
        local fState = F.getState(_foe);
        if (fState != null && fState.MarkedTargetID != null)
            bonus += 0.55;
        local mState = M.getState(_foe);
        if ((mState != null && mState.Riding && mState.Mount.FireLossMult > 1.0) || _foe.getFlags().has("undead"))
            bonus += 0.30;
        return score + bonus;
    });

    wrapFront("foeOffenseThreat", @(_original) function( _foe )
    {
        local threat = _original.call(this, _foe);
        if (F.isEnabled() && _foe != null && !::MSU.isNull(_foe) && F.isAirborne(_foe) && F.canDiveChargeThisTurn(_foe))
            threat = ::Math.minf(2.40, threat * 1.18);
        return threat;
    });
}

// ───────────────────────── 3. Wild / Solo Flyer No-Wait & 2-Turn Anti-Kite Tracking (§7.4 #2) ─────────────────────────

mod.hook("scripts/ui/screens/tactical/modules/turn_sequence_bar/turn_sequence_bar", function(q)
{
    q.canEntityWait = @(__original) function( _entity )
    {
        if (F.isEnabled() && _entity != null && F.isWildFlyer(_entity))
            return false;
        return __original(_entity);
    };

    q.entityWaitTurn = @(__original) function( _entity )
    {
        if (F.isEnabled() && _entity != null && F.isWildFlyer(_entity))
        {
            local ent = unwrap(_entity);
            if (ent != null)
            {
                try { ent.m.IsWaitActionSpent = true; } catch (e) {}
            }
            return false;
        }
        return __original(_entity);
    };
});

mod.hook("scripts/skills/skill_container", function(q)
{
    q.onCombatStarted = @(__original) function()
    {
        FAI.CombatStartRound = F.getRound();
        __original();
    };
});

mod.hook("scripts/states/tactical_state", function(q)
{
    q.onFinish = @(__original) function()
    {
        FAI.CombatStartRound = null;
        FAI.AllowAirToGroundMeleeTargetEval = 0;
        __original();
    };
});

mod.hook("scripts/entity/tactical/actor", function(q)
{
    q.onTurnStart = @(__original) function()
    {
        __original();
        if (!F.isEnabled() || !this.isAlive() || !F.isSoloFlyer(this))
            return;
        local st = F.ensureState(this);
        local round = F.getRound();
        if (!("MeleeTrackRound" in st) || st.MeleeTrackRound != round)
        {
            st.MeleeTrackRound <- round;
            st.DidMeleeThisRound <- false;
            local arenaLocked = ("isArenaChargeLocked" in M) && M.isArenaChargeLocked();
            st.MustMeleeThisTurn <- (!arenaLocked && st.NoMeleeTurns >= 2);
        }
    };

    q.onTurnEnd = @(__original) function()
    {
        // The next round can still reference a retired active entity.
        // Its automatic recover/reload must not run on another actor's tile.
        if (this.isAlive() && !this.isDying() && !F.ownsMapTile(this)) return;
        if (F.isEnabled() && this.isAlive() && F.isSoloFlyer(this))
        {
            local st = F.ensureState(this);
            local arenaLocked = ("isArenaChargeLocked" in M) && M.isArenaChargeLocked();
            if (!arenaLocked)
            {
                local didMelee = ("DidMeleeThisRound" in st) && st.DidMeleeThisRound;
                if (didMelee)
                    st.NoMeleeTurns = 0;
                else if (FAI.anyHostileAliveOnMap(this))
                    st.NoMeleeTurns += 1;
            }
            st.MustMeleeThisTurn <- false;
        }
        __original();
    };
});

mod.hook("scripts/skills/skill", function(q)
{
    q.use = @(__original) function( _targetTile, _forFree = false )
    {
        local actor = this.getActorOwnerSafe();
        if (this.getID()=="actives.recover" && !F.ownsMapTile(actor)) return false;
        local trackMelee = F.isEnabled() && actor!=null && this.isAttack()
            && FAI.isCloseQuartersMeleeSkill(this) && F.ownsMapTile(actor) && F.isSoloFlyer(actor);
        local isEagleMark = F.isEnabled() && actor != null && this.getID() == F.EagleMarkID;
        local ok = __original(_targetTile, _forFree);
        if (actor != null && actor.isAlive())
        {
            if (trackMelee)
            {
                local st = F.getState(actor);
                if (st != null)
                {
                    st.DidMeleeThisRound <- true;
                    st.NoMeleeTurns = 0;
                    st.MustMeleeThisTurn <- false;
                }
            }
            if (ok && isEagleMark)
            {
                local st = F.ensureState(actor);
                if (st != null)
                    st.LastEagleMarkRound <- F.getRound();
            }
        }
        return ok;
    };
});

// ───────────────────────── 4. Head-Stunned Rider Aloft Agent Enablement (§2.6 & §7.4 #3) ─────────────────────────

mod.hook("scripts/ai/tactical/agent", function(q)
{
    foreach (agentFn in ["think", "evaluate"])
    {
        if (q.contains(agentFn, true))
        {
            local fnKey = agentFn;
            q[fnKey] = @(__original) function( ... )
            {
                local actor = unwrap(this.getActor());
                // Rotation detaches both actors. Reforged can still request evaluation
                // while the navigator is busy. Leave the agent's cursor untouched until
                // onMovementFinish puts this actor back and drains its swap callback.
                local hasSwapCbs = false;
                if (actor != null && actor.isAlive() && !actor.isDying() && !actor.isPlacedOnMap())
                {
                    try { hasSwapCbs = actor.m.RF_switchEntitiesCallbacks != null && actor.m.RF_switchEntitiesCallbacks.len() != 0; }
                    catch (eSW) { hasSwapCbs = false; }
                }
                if (hasSwapCbs && ::Tactical.getNavigator().IsTravelling)
                    return;
                local riderHeadStun = F.isEnabled() && AI.isEntityValid(actor) && actor.getSkills().hasSkill(F.RiderStunnedAloftID);
                if (!riderHeadStun)
                {
                    local args = [this];
                    args.extend(vargv);
                    return __original.acall(args);
                }

                local cp = actor.m.CurrentProperties;
                local prevStun = cp.IsStunned;
                cp.IsStunned = false;
                local ret = null;
                try
                {
                    local args = [this];
                    args.extend(vargv);
                    ret = __original.acall(args);
                }
                catch (e)
                {
                    if (AI.isEntityValid(actor) && actor.getSkills().hasSkill(F.RiderStunnedAloftID))
                        actor.m.CurrentProperties.IsStunned = prevStun;
                    throw e;
                }
                if (AI.isEntityValid(actor) && actor.getSkills().hasSkill(F.RiderStunnedAloftID))
                    actor.m.CurrentProperties.IsStunned = prevStun;
                return ret;
            };
        }
    }

    q.sortBehaviors = @(__original) function()
    {
        local ret = __original();
        if (!F.isEnabled())
            return ret;
        local actor = unwrap(this.getActor());
        if (!AI.isEntityValid(actor))
            return ret;

        local bid = ::Const.AI.Behavior.ID[AI.BehaviorIDKey];
        local pBeh = this.getBehavior(bid);

        // During pale_rider_stunned_aloft, strictly zero every behavior except PaleMountedCharge and ai_idle.
        if (actor.getSkills().hasSkill(F.RiderStunnedAloftID))
        {
            local changed = false;
            foreach (b in this.m.Behaviors)
            {
                if (b != pBeh && b.ClassName != "ai_idle" && b.m.Score > 0)
                {
                    b.m.Score = 0;
                    changed = true;
                }
            }
            if (changed)
                this.m.SortedBehaviors.sort(@(_a, _b) _b.getScore() <=> _a.getScore());
            return ret;
        }

        // For solo flyers & flight modes selected in PaleMountedCharge, enforce deterministic arbitration over random behavior lottery.
        if (pBeh != null && pBeh.m.Score > 0 && (F.isSoloFlyer(actor) || (pBeh.m.Mode in FAI.FlightDirectUseModes) || pBeh.m.Mode == "move_beast_charge" || pBeh.m.Mode == "swap_antiair" || pBeh.m.SkillID == "move_flight_approach" || pBeh.m.SkillID == "move_avoid_fire_land"))
        {
            local st = F.getState(actor);
            local mustMelee = F.isSoloFlyer(actor) && st != null && ("MustMeleeThisTurn" in st) && st.MustMeleeThisTurn;
            local topOther = 0.0;
            foreach (b in this.m.Behaviors)
            {
                if (b == pBeh || b.m.Score <= 0 || b.ClassName == "ai_idle")
                    continue;
                if (mustMelee && (b.ClassName == "ai_engage_ranged" || b.ClassName.find("ai_attack_bow") == 0 || b.ClassName.find("ai_attack_ranged") == 0))
                {
                    b.m.Score = 0;
                    continue;
                }
                if (b.ClassName == "ai_engage_melee")
                    continue;
                topOther = ::Math.maxf(topOther, b.m.Score * 1.0);
            }
            if (pBeh.m.Score >= topOther || mustMelee || pBeh.m.Priority == "anti_forced_landing")
            {
                local changed = false;
                foreach (b in this.m.Behaviors)
                {
                    if (b != pBeh && b.ClassName != "ai_idle" && b.m.Score > 0)
                    {
                        b.m.Score = 0;
                        changed = true;
                    }
                }
                if (changed)
                    this.m.SortedBehaviors.sort(@(_a, _b) _b.getScore() <=> _a.getScore());
            }
        }
        return ret;
    };
});

// ───────────────────────── 5. Airborne Cavalry Outlook, Lane, Dive Target-Value & Wheel-About Extensions ─────────────────────────

// Scoped helper allowing post-dive landing melee weapon target valuation (`userAir && !targetAir && rule == "same_layer"`)
// inside `AI.scoreChargePlan`, `findBestSpectralChargeOption`, `getTargetWeight`/`profileFoes`, and `findBestPositioningOption`
// without allowing standing cross-layer melee attacks in `estimateNormalBaseline` / `findBestStrikeOption` / `ai_attack_default`.
FAI.withAirToGroundMeleeTargetEval <- function( _actor, _fn )
{
    local enable = F.isEnabled() && _actor != null && F.isAirborne(_actor);
    if (!enable)
        return _fn();

    // Evict any cached `0.0` `"target:<id>"` memo entries so post-dive valuation gets the true target score.
    local cache = AI.cacheFor(_actor);
    if (cache != null && "Memo" in cache && cache.Memo != null)
    {
        local staleKeys = [];
        foreach (mk, mv in cache.Memo)
        {
            if (typeof mk == "string" && mk.find("target:") == 0 && (typeof mv == "float" || typeof mv == "integer") && mv <= 0.0)
                staleKeys.push(mk);
        }
        foreach (sk in staleKeys)
            delete cache.Memo[sk];
    }

    ++this.AllowAirToGroundMeleeTargetEval;
    local ret = null;
    try
    {
        ret = _fn();
    }
    catch (e)
    {
        --this.AllowAirToGroundMeleeTargetEval;
        throw e;
    }
    --this.AllowAirToGroundMeleeTargetEval;
    return ret;
};

local origScoreChargePlan = AI.scoreChargePlan;
AI.scoreChargePlan = function( _behavior, _actor, _plan, _stepAP, _stepFat, _role, _masterCtx, _baseline )
{
    local isDive = F.isEnabled() && _plan != null && ("ChargeMode" in _plan) && _plan.ChargeMode == "dive";
    if (!isDive)
        return origScoreChargePlan.call(this, _behavior, _actor, _plan, _stepAP, _stepFat, _role, _masterCtx, _baseline);
    local selfAI = this;
    return FAI.withAirToGroundMeleeTargetEval(_actor, function()
    {
        return origScoreChargePlan.call(selfAI, _behavior, _actor, _plan, _stepAP, _stepFat, _role, _masterCtx, _baseline);
    });
};

local origFindBestSpectralCharge = AI.findBestSpectralChargeOption;
AI.findBestSpectralChargeOption = function( _behavior, _actor, _role, _masterCtx, _baseline, _enemies, _failedKeys, _diag )
{
    if (!F.isEnabled() || !F.isAirborne(_actor))
        return origFindBestSpectralCharge.call(this, _behavior, _actor, _role, _masterCtx, _baseline, _enemies, _failedKeys, _diag);
    local selfAI = this;
    return FAI.withAirToGroundMeleeTargetEval(_actor, function()
    {
        return origFindBestSpectralCharge.call(selfAI, _behavior, _actor, _role, _masterCtx, _baseline, _enemies, _failedKeys, _diag);
    });
};

local origGetTargetWeight = AI.getTargetWeight;
AI.getTargetWeight = function( _behavior, _actor, _foe )
{
    if (!F.isEnabled() || !F.isAirborne(_actor) || !F.isFlyingRider(_actor))
        return origGetTargetWeight.call(this, _behavior, _actor, _foe);
    local selfAI = this;
    return FAI.withAirToGroundMeleeTargetEval(_actor, function()
    {
        return origGetTargetWeight.call(selfAI, _behavior, _actor, _foe);
    });
};

local origProfileFoes = AI.profileFoes;
AI.profileFoes = function( _behavior, _actor, _role )
{
    if (!F.isEnabled() || !F.isAirborne(_actor) || !F.isFlyingRider(_actor))
        return origProfileFoes.call(this, _behavior, _actor, _role);
    local selfAI = this;
    return FAI.withAirToGroundMeleeTargetEval(_actor, function()
    {
        return origProfileFoes.call(selfAI, _behavior, _actor, _role);
    });
};

local origFindBestPositioning = AI.findBestPositioningOption;
AI.findBestPositioningOption = function( _behavior, _actor, _role, _masterCtx, _baseline, _enemies, _failedKeys, _diag )
{
    if (!F.isEnabled() || !F.isAirborne(_actor) || !F.isFlyingRider(_actor))
        return origFindBestPositioning.call(this, _behavior, _actor, _role, _masterCtx, _baseline, _enemies, _failedKeys, _diag);
    local selfAI = this;
    return FAI.withAirToGroundMeleeTargetEval(_actor, function()
    {
        return origFindBestPositioning.call(selfAI, _behavior, _actor, _role, _masterCtx, _baseline, _enemies, _failedKeys, _diag);
    });
};

local origGetChargeOutlook = AI.getChargeOutlook;
AI.getChargeOutlook = function( _actor, _role, _extraFatigue = 0, _extraMountFat = 0 )
{
    if (!F.isEnabled() || !F.isAirborne(_actor))
        return origGetChargeOutlook.call(this, _actor, _role, _extraFatigue, _extraMountFat);

    local out = { Ready = false, Range = 0, Steps = 0, Cost = null };
    local state = _role.State;
    if (!_role.IsMounted || state == null || state.Family.Charge == null || _role.IsRanged || M.getChargeAttack(_actor) == null)
        return out;
    if (M.chargeCooldownLeft(state, _actor) > 1)
        return out;

    local cost = M.chargeCost(state, _actor);
    local riderFat = ::Math.max(0, _actor.getFatigue() + _extraFatigue - this.getRecovery(_actor));
    local riderSpare = _actor.getFatigueMax() - riderFat - cost.RiderFatigue;
    // Airborne mounts do NOT recover fatigue aloft; next turn's onTurnStart charges HoverFatigue!
    local hoverNext = F.getHoverFatigue(_actor);
    local mountFatNext = state.MountFat + _extraMountFat + hoverNext;
    if (mountFatNext > state.MountFatMax)
        return out;
    local mountSpare = state.MountFatMax - mountFatNext - cost.MountFatigue;
    if (riderSpare < 0 || mountSpare < 0 || _actor.getActionPointsMax() < cost.AP)
        return out;

    out.Ready = true;
    out.Cost = cost;
    out.Range = M.chargeRange(state, _actor);
    local budget = _actor.getActionPointsMax() - cost.AP;
    if (M.isLight(_actor))
        budget += ::Math.min(2, budget / 2);
    out.Steps = ::Math.max(0, ::Math.min(3, ::Math.min(budget / 2, mountSpare / 3)));
    return out;
};

local origGetLaneFactor = AI.getLaneFactor;
AI.getLaneFactor = function( _actor, _role, _tile, _foes )
{
    if (!F.isEnabled() || !F.isAirborne(_actor))
        return origGetLaneFactor.call(this, _actor, _role, _tile, _foes);

    local checked = {}, open = 0, total = 0;
    foreach (foe in _foes)
    {
        if (foe.Fleeing || total >= 5)
            continue;
        local dir = _tile.getDirectionTo(foe.Tile);
        foreach (offset in [0, 1, 5])
        {
            local way = (dir + offset) % 6;
            if (way in checked)
                continue;
            checked[way] <- true;
            ++total;
            if (F.traceAirborneCharge(_actor, _tile, way, 2, -1, way, false) != null)
                ++open;
        }
    }
    return total == 0 ? 1.0 : 0.30 + 0.70 * ::Math.minf(1.0, open * 1.6 / total);
};

// Airborne Wheel About (`pale_wheel_about`) obstacle-vaulting candidate finder (2-tile midpoint only needs `F.canFlyThrough`).
local origFindBestWheelAbout = AI.findBestWheelAboutOption;
AI.findBestWheelAboutOption = function( _behavior, _actor, _role, _masterCtx, _baseline, _enemies, _failedKeys, _diag )
{
    if (!F.isEnabled() || !F.isAirborne(_actor))
        return origFindBestWheelAbout.call(this, _behavior, _actor, _role, _masterCtx, _baseline, _enemies, _failedKeys, _diag);

    if (!_role.IsMounted)
        return null;
    local state = _role.State;
    if (state == null || state.Turn.Charged || state.Turn.Wheeled || state.Turn.Disengaged)
        return null;
    local skill = _actor.getSkills().getSkillByID(M.WheelID);
    if (skill == null || skill.isHidden() || !skill.isUsable() || !skill.isAffordable() || M.getSkillBlock(skill) != null)
        return null;
    local adjAirEnemies = M.countAdjacentEnemies(_actor);
    if (adjAirEnemies <= 0 || adjAirEnemies >= 4)
        return null;
    local props = _actor.getCurrentProperties();
    if (props.IsRooted || props.IsStunned)
        return null;

    local origin = _actor.getTile();
    local maxR = skill.getMaxRange();
    local allies = _actor.getAlliedFactions();
    local wheelMountFat = 0;
    try { wheelMountFat = skill.getMountFatigueCost(); } catch (eWMF) { wheelMountFat = 0; }
    if (M.getMountFatigueAvailable(_actor) - wheelMountFat < F.getHoverFatigue(_actor))
        return null;

    local candTiles = {};
    for (local d1 = 0; d1 < 6; ++d1)
    {
        if (!origin.hasNextTile(d1))
            continue;
        local t1 = origin.getNextTile(d1);
        if (F.canHoverAt(t1) && ::Math.abs(t1.Level - origin.Level) <= 3)
            candTiles[t1.ID] <- t1;
        if (maxR >= 2 && F.canFlyThrough(t1, _actor, false))
        {
            for (local d2 = 0; d2 < 6; ++d2)
            {
                if (!t1.hasNextTile(d2))
                    continue;
                local t2 = t1.getNextTile(d2);
                if (t2.ID != origin.ID && origin.getDistanceTo(t2) == 2 && F.canHoverAt(t2) && ::Math.abs(t2.Level - origin.Level) <= 3)
                    candTiles[t2.ID] <- t2;
            }
        }
    }

    local destinations = [];
    foreach (tid, dest in candTiles)
    {
        if (dest.hasZoneOfControlOtherThan(allies) || !this.isTileVisibleForAI(_actor, dest) || !skill.isUsableOn(dest))
            continue;
        local key = "wheel_about:" + M.WheelID + ":" + dest.ID;
        if (_failedKeys != null && (key in _failedKeys))
            continue;
        ++_diag.CandidatesCount;
        destinations.push(dest);
    }
    if (this.cacheFor(_actor) != null)
        this.cacheFor(_actor).WheelTiles <- destinations;
    if (destinations.len() == 0)
        return null;

    local scoreBase = ::Const.AI.Behavior.Score.Attack;
    if (!_role.IsRanged)
    {
        local pick = this.scoreMeleeWheel(_behavior, _actor, _role, _baseline, skill, destinations);
        if (pick == null)
            return null;
        return {
            Mode = "wheel_about", Key = "wheel_about:" + M.WheelID + ":" + pick.Tile.ID, Skill = skill, SkillID = M.WheelID,
            Target = null, TargetID = -1, TargetTile = pick.Tile, StepTile = null, LandingTile = pick.Tile,
            Plan = null, Score = scoreBase * pick.Value, Priority = "normal", PaidAP = skill.getActionPointCost()
        };
    }

    local best = null;
    foreach (dest in destinations)
    {
        local minAirFoeDist = 99;
        foreach (foe in _enemies)
            if (F.isAirborne(foe))
                minAirFoeDist = ::Math.min(minAirFoeDist, dest.getDistanceTo(foe.getTile()));
        local val = 1.60 + adjAirEnemies * 0.45 + ::Math.minf(0.60, ::Math.max(0, minAirFoeDist - 1) * 0.25);
        local sc = scoreBase * val;
        if (best == null || sc > best.Score)
        {
            best = {
                Mode = "wheel_about", Key = "wheel_about:" + M.WheelID + ":" + dest.ID, Skill = skill, SkillID = M.WheelID,
                Target = null, TargetID = -1, TargetTile = dest, StepTile = null, LandingTile = dest,
                Plan = null, Score = sc, Priority = "normal", PaidAP = skill.getActionPointCost()
            };
        }
    }
    return best;
};

// ───────────────────────── 6. Shared Flight Skill & Positioning Evaluators ─────────────────────────

FAI.findBestEagleMarkOption <- function( _behavior, _actor, _enemies, _failedKeys, _reserveMountFat = 0 )
{
    local skill = _actor.getSkills().getSkillByID(F.EagleMarkID);
    if (skill == null || skill.isHidden() || !skill.isUsable() || !skill.isAffordable() || F.getSkillBlock(skill) != null)
        return null;

    // Enforce at most 1 Eagle Mark cast per actor per round, and never overwrite an active mark on a living non-fleeing target!
    local fState = F.getState(_actor);
    if (fState != null)
    {
        if (("LastEagleMarkRound" in fState) && fState.LastEagleMarkRound == F.getRound())
            return null;
        if (fState.MarkedTargetID != null)
        {
            local curMarked = null;
            try { curMarked = ::Tactical.getEntityByID(fState.MarkedTargetID); } catch (eEM) { curMarked = null; }
            if (AI.isEntityValid(curMarked) && curMarked.getMoraleState() != ::Const.MoraleState.Fleeing && curMarked.getSkills().hasSkill(F.EagleMarkedID))
                return null;
        }
    }

    if (F.isFlyingRider(_actor))
    {
        local mCost = 0;
        try { mCost = skill.getMountFatigueCost(); } catch (eEMF) { mCost = 0; }
        if (M.getMountFatigueAvailable(_actor) < mCost + _reserveMountFat)
            return null;
    }

    local origin = _actor.getTile();
    local selfRanged = _actor.isArmedWithRangedWeapon();
    local alliedRangedCount = selfRanged ? 1 : 0;
    foreach (ally in AI.collectAllies(_actor))
    {
        if (ally.isArmedWithRangedWeapon() || ally.getSkills().hasSkill("actives.throw_net") || ally.getSkills().hasSkill("actives.pale_mount_web"))
            ++alliedRangedCount;
    }
    if (alliedRangedCount == 0 && _enemies.len() > 0)
    {
        // Even without archers, marking an airborne target helps bag netters; otherwise skip spending fatigue on pure melee board.
        local anyAirTarget = false;
        foreach (foe in _enemies)
            if (F.isAirborne(foe))
            {
                anyAirTarget = true;
                break;
            }
        if (!anyAirTarget)
            return null;
    }

    local scoreBase = ::Const.AI.Behavior.Score.Attack;
    local best = null;
    foreach (foe in _enemies)
    {
        if (!AI.isEntityValid(foe) || foe.getSkills().hasSkill(F.EagleMarkedID))
            continue;
        local ft = foe.getTile();
        local d = origin.getDistanceTo(ft);
        if (d < skill.getMinRange() || d > skill.getMaxRange() || !AI.isTileVisibleForAI(_actor, ft) || !skill.isUsableOn(ft))
            continue;
        local key = "eagle_mark:" + F.EagleMarkID + ":" + ft.ID;
        if (_failedKeys != null && (key in _failedKeys))
            continue;

        local rdef = foe.getCurrentProperties().getRangedDefense();
        local val = 0.85 + ::Math.minf(0.55, ::Math.max(0, rdef) * 0.025) + ::Math.min(3, alliedRangedCount) * 0.16;
        if (F.isAirborne(foe))
            val += 0.35;
        if (AI.isHighValueBackliner(foe))
            val += 0.30;
        if (F.isSoloFlyer(_actor))
            val += this.markSupport(_actor, foe);
        if (_actor.getSkills().hasSkill("effects.pale_fh_eagle_snipe") && selfRanged)
        {
            local ammo=_actor.getItems().getItemAtSlot(::Const.ItemSlot.Ammo);
            local weapon=_actor.getMainhandItem();
            if (ammo==null || ammo.getAmmo()<=0 || weapon==null || d>weapon.getRangeMax() ||
                !origin.hasLineOfSightTo(ft,_actor.getCurrentProperties().getVision())) val*=0.50;
            else if (_actor.getActionPoints()>=skill.getActionPointCost()+4)
                val+=0.52+(!foe.isTurnDone()?0.18:0.0)+(foe.getHitpoints()<=55?0.24:0.0);
        }
        if (selfRanged && _actor.getActionPoints() >= skill.getActionPointCost() + 4)
            val += 0.35; // 2 AP mark + immediate ranged shot in the same turn!
        if (foe.getMoraleState() == ::Const.MoraleState.Fleeing)
            val *= 0.4;

        local sc = scoreBase * val;
        if (best == null || sc > best.Score)
        {
            best = {
                Mode = "eagle_mark", Key = key, Skill = skill, SkillID = F.EagleMarkID,
                Target = foe, TargetID = foe.getID(), TargetTile = ft, StepTile = null, LandingTile = null,
                Plan = null, Score = sc, Priority = "normal", PaidAP = skill.getActionPointCost()
            };
        }
    }
    return best;
};

FAI.findBestVultureScavengeOption <- function( _behavior, _actor, _failedKeys )
{
    local isRider = F.isFlyingRider(_actor);
    local mState = isRider ? M.getState(_actor) : null;
    local wingInj = F.hasWingInjury(_actor);
    local scavenge = _actor.getSkills().getSkillByID(F.ScavengeID);
    if (scavenge == null) return null;
    local hpPct = isRider ? 1.0 : _actor.getHitpointsPct();
    local durPct = (isRider && mState != null && mState.Record.DurMax > 0) ? (mState.Record.Dur * 1.0 / mState.Record.DurMax) : 1.0;

    if (!wingInj && hpPct > 0.65 && durPct > 0.65)
        return null;

    local origin = _actor.getTile();
    local tiles = [origin];
    for (local d = 0; d < 6; ++d)
        if (origin.hasNextTile(d))
            tiles.push(origin.getNextTile(d));

    local scoreBase = ::Const.AI.Behavior.Score.Attack;

    // Case 1: Already grounded -> execute pale_vulture_scavenge directly.
    if (!F.isAirborne(_actor))
    {
        local scSk = _actor.getSkills().getSkillByID(F.ScavengeID);
        if (scSk == null || scSk.isHidden() || !scSk.isUsable() || !scSk.isAffordable())
            return null;
        local best = null;
        foreach (t in tiles)
        {
            if (!F.tileHasConsumableCorpse(t) || !AI.isTileVisibleForAI(_actor, t) || !scSk.isUsableOn(t))
                continue;
            local key = "vulture_scavenge:" + F.ScavengeID + ":" + t.ID;
            if (_failedKeys != null && (key in _failedKeys))
                continue;
            local val = 1.35 + (wingInj ? 0.65 : 0.0) + (1.0 - ::Math.minf(hpPct, durPct)) * 0.80;
            local sc = scoreBase * val;
            if (best == null || sc > best.Score)
            {
                best = {
                    Mode = "vulture_scavenge", Key = key, Skill = scSk, SkillID = F.ScavengeID,
                    Target = null, TargetID = -1, TargetTile = t, StepTile = null, LandingTile = null,
                    Plan = null, Score = sc, Priority = "normal", PaidAP = scSk.getActionPointCost()
                };
            }
        }
        return best;
    }

    // Case 2: Airborne and badly hurt / wing-injured -> land on safe tile adjacent to a consumable corpse when AP covers both landing and scavenging.
    if ((wingInj || hpPct <= 0.50 || durPct <= 0.50) && F.canActiveLand(_actor) && _actor.getActionPoints() >= 2 + scavenge.getActionPointCost())
    {
        local st = F.getState(_actor);
        if (st != null && st.ScavengeUses >= 2)
            return null;
        local landSk = _actor.getSkills().getSkillByID(F.LandID);
        if (landSk == null || landSk.isHidden() || !landSk.isUsable() || !landSk.isAffordable())
            return null;
        if (AI.hasNegativeTile(_behavior, origin, _actor) || F.countSameLayerHostilesAtTile(_actor, origin, false) >= 2)
            return null;
        local hasCorpse = false;
        foreach (t in tiles)
            if (F.tileHasConsumableCorpse(t) && AI.isTileVisibleForAI(_actor, t))
            {
                hasCorpse = true;
                break;
            }
        if (!hasCorpse || !landSk.isUsableOn(origin))
            return null;
        local key = "land:for_scavenge:" + origin.ID;
        if (_failedKeys != null && (key in _failedKeys))
            return null;
        return {
            Mode = "land", Key = key, Skill = landSk, SkillID = F.LandID,
            Target = null, TargetID = -1, TargetTile = origin, StepTile = null, LandingTile = origin,
            Plan = null, Score = scoreBase * (wingInj ? 1.55 : 1.28), Priority = "normal", PaidAP = landSk.getActionPointCost()
        };
    }
    return null;
};

// Obstacle-vaulting or airborne closing/staging move via `actives.pale_fly_over` (`1..4` straight hex tiles) or airborne walk.
FAI.findBestAirborneApproach <- function( _behavior, _actor, _enemies, _failedKeys, _opts = null )
{
    if (!F.isAirborne(_actor) || !_actor.isPlacedOnMap() || _actor.getCurrentProperties().IsRooted || _actor.getCurrentProperties().IsStunned)
        return null;
    if (_enemies == null || _enemies.len() == 0)
        return null;

    local mustClose = _opts != null && ("MustClose" in _opts) && _opts.MustClose;
    if (!mustClose && AI.isSquadHolding(_actor))
        return null;

    local idealMin = (_opts != null && "IdealMin" in _opts) ? _opts.IdealMin : 3;
    local idealMax = (_opts != null && "IdealMax" in _opts) ? _opts.IdealMax : 4;
    local reserveMountFat = (_opts != null && "ReserveMountFat" in _opts) ? _opts.ReserveMountFat : 0;

    local origin = _actor.getTile();
    local curAP = _actor.getActionPoints();
    if (curAP < 2)
        return null;

    local isRider = F.isFlyingRider(_actor);
    local fatAvail = isRider ? (M.getMountFatigueAvailable(_actor) - reserveMountFat) : (_actor.getFatigueMax() - _actor.getFatigue());
    if (fatAvail < 3)
        return null;

    // Pick best focal enemy (backliners/unacted/nearest; or nearest enemy when MustClose).
    local curMinDist = 99;
    local focalFoe = null;
    local bestFocalWeight = -999.0;
    foreach (foe in _enemies)
    {
        if (!AI.isEntityValid(foe))
            continue;
        local d = origin.getDistanceTo(foe.getTile());
        if (d < curMinDist)
            curMinDist = d;
        local w = -d * 1.0;
        if (!mustClose)
        {
            if (isRider && AI.isHighValueBackliner(foe))
                w += 2.5;
            if (F.isAirborne(foe) && !_actor.isArmedWithRangedWeapon() && (isRider || _actor.getSkills().hasSkill("actives.pale_gryphon_claw")))
                w += 2.0;
        }
        if (focalFoe == null || w > bestFocalWeight)
        {
            bestFocalWeight = w;
            focalFoe = foe;
        }
    }
    if (focalFoe == null)
        return null;

    local focalTile = focalFoe.getTile();
    local curFocalDist = origin.getDistanceTo(focalTile);
    local caster=_opts!=null && "Caster" in _opts && _opts.Caster;
    local isRangedFlyer = caster || _actor.isArmedWithRangedWeapon();
    // A caster already in reach gains nothing by setting up a dive.
    // Check the nearest threat as well as the distant focus target.
    if (caster && curMinDist>=idealMin && curMinDist<=idealMax
        && !AI.hasNegativeTile(_behavior,origin,_actor)) return null;
    local keepsScreen=function(tile)
    {
        if (!caster) return true;
        local gap=AI.Casters.nearest(_actor,tile,_enemies);
        return curMinDist<idealMin ? gap>curMinDist && gap<=idealMax+1 : gap>=idealMin && gap<curMinDist;
    };
    if (!mustClose && isRangedFlyer && curFocalDist >= idealMin && curFocalDist <= idealMax
        && origin.hasLineOfSightTo(focalTile, _actor.getCurrentProperties().getVision()))
        return null;
    if (mustClose && curMinDist <= 1)
        return null;

    // Helper: check if `candTile` unlocks a valid next-turn/immediate dive or beast-charge corridor onto `focalTile`.
    local hasChargeCorridorFrom = function( _candTile )
    {
        if (isRangedFlyer || _candTile == null)
            return false;
        local d = _candTile.getDistanceTo(focalTile);
        if (d < 2 || d > idealMax + 1)
            return false;
        local fSt = F.getState(_actor);
        local savedTakeOff = fSt != null ? fSt.TakeOffRound : null;
        if (fSt != null)
            fSt.TakeOffRound = null;
        local ok = false;
        try
        {
            if (isRider)
                ok = M.planCharge(_actor, focalTile, _candTile).len() > 0;
            else if (F.isSoloFlyer(_actor))
                ok = F.planBeastCharge(_actor, focalTile, _candTile).len() > 0;
        }
        catch (eC) { ok = false; }
        if (fSt != null)
            fSt.TakeOffRound = savedTakeOff;
        return ok;
    };
    local originHasCorridor = hasChargeCorridorFrom(origin);
    local playerApproach = isRider && AI.PlanA.controls(_actor);

    local allies = _actor.getAlliedFactions();
    local flyOverSk = _actor.getSkills().getSkillByID(F.FlyOverID);
    local canUseFlyOver = flyOverSk != null && !flyOverSk.isHidden() && flyOverSk.isUsable();
    local nav = ::Tactical.getNavigator();
    local navSettings = AI.buildNavSettings(_actor);

    local best = null;
    local bestVal = 0.0;
    local scoreBase = ::Const.AI.Behavior.Score.Attack;

    // 1. Evaluate 1..4 straight-line `pale_fly_over` destinations (vaulting obstacles, walls, water, trees, and frontline blockers!).
    if (canUseFlyOver)
    {
        for (local dir = 0; dir < 6; ++dir)
        {
            local cur = origin;
            for (local step = 1; step <= 4; ++step)
            {
                if (!cur.hasNextTile(dir))
                    break;
                cur = cur.getNextTile(dir);
                if (!F.canHoverAt(cur) || ::Math.abs(cur.Level - origin.Level) > 3 || !AI.isTileVisibleForAI(_actor, cur))
                    continue;
                if (cur.hasZoneOfControlOtherThan(allies) && !mustClose)
                    continue;
                local cost = F.getFlyOverCost(_actor, step);
                local fatNeed = isRider ? cost.MountFatigue : cost.RiderFatigue;
                if (cost.AP > curAP || fatNeed > fatAvail || !flyOverSk.isUsableOn(cur))
                    continue;
                local path = F.traceFlyOverPath(origin, cur, _actor);
                if (path == null)
                    continue;
                local key = "fly_over:" + F.FlyOverID + ":" + cur.ID;
                if (_failedKeys != null && (key in _failedKeys))
                    continue;

                if (!keepsScreen(cur)) continue;
                local newDist = cur.getDistanceTo(focalTile);
                if ((mustClose || !isRider) && newDist >= curFocalDist)
                    continue;

                local obs = F.scanFlyOverObstacles(path);
                local terrainObs = ::Math.max(0, obs.ObstacleCount - obs.Units);
                local navBlocked = terrainObs > 0 || !nav.findPath(origin, cur, navSettings, 0);
                local distGain = curFocalDist - newDist;
                local unlocksCorridor = !originHasCorridor && hasChargeCorridorFrom(cur);
                // When origin already has a valid dive/charge corridor inside `[idealMin..idealMax]`, never hop over engaged units
                // (`obs.Units`) or shuffle laterally (`distGain <= 0`); only vault genuine terrain barriers while closing distance.
                if (!mustClose && !isRangedFlyer && originHasCorridor && curFocalDist >= idealMin && curFocalDist <= idealMax)
                {
                    if (distGain <= 0 || !navBlocked)
                        continue;
                }
                local bandBonus = (!mustClose && newDist >= idealMin && newDist <= idealMax && (isRangedFlyer || unlocksCorridor || distGain > 0)) ? 0.55 : 0.0;
                if (!mustClose && distGain <= 0 && bandBonus <= 0.0 && !unlocksCorridor)
                    continue;
                if (!mustClose && !isRangedFlyer && distGain < 0 && !unlocksCorridor && curFocalDist >= 2)
                    continue;
                if (!mustClose && distGain < 0 && !unlocksCorridor && !(curFocalDist < idealMin && newDist >= idealMin && newDist <= idealMax))
                    continue;

                local val = 0.65 + ::Math.max(0, distGain) * 0.24 + bandBonus + (navBlocked ? 0.40 : 0.0) + (unlocksCorridor ? 0.70 : 0.0) - cost.AP * 0.02;
                // Avoid ending over ground fire if hover turns left <= 1!
                if (playerApproach)
                    val -= AI.PlanA.routePenalty(_actor, cur, fatNeed, cost.AP);
                else if (isRider && F.getHoverTurnsLeft(_actor) <= 1 && AI.getTileFireHazard(cur))
                    val -= 1.5;

                if (val > bestVal)
                {
                    bestVal = val;
                    best = {
                        Mode = "fly_over", Key = key, Skill = flyOverSk, SkillID = F.FlyOverID,
                        Target = null, TargetID = -1, TargetTile = cur, StepTile = cur, LandingTile = cur,
                        Plan = null, Score = scoreBase * (mustClose ? ::Math.maxf(1.35, val) : ::Math.maxf(1.15, val)),
                        Priority = mustClose ? "anti_kite" : "normal", PaidAP = cost.AP
                    };
                }
            }
        }
    }

    // 2. Also evaluate curved 1..4 tile airborne pathing (`collectReachable`) when straight hex rays miss the best staging angle.
    foreach (entry in AI.collectReachable(_behavior, _actor, 4, origin, curAP, fatAvail))
    {
        local dest = entry.Tile;
        if (!F.canHoverAt(dest) || !AI.isTileVisibleForAI(_actor, dest))
            continue;
        local key = "move_only:flight_approach:" + dest.ID;
        if (_failedKeys != null && (key in _failedKeys))
            continue;
        if (!keepsScreen(dest)) continue;
        local newDist = dest.getDistanceTo(focalTile);
        if ((mustClose || !isRider) && newDist >= curFocalDist)
            continue;
        local distGain = curFocalDist - newDist;
        local unlocksCorridor = !originHasCorridor && hasChargeCorridorFrom(dest);
        if (!mustClose && !isRangedFlyer && originHasCorridor && curFocalDist >= idealMin && curFocalDist <= idealMax)
            continue;
        local bandBonus = (!mustClose && newDist >= idealMin && newDist <= idealMax && (isRangedFlyer || unlocksCorridor || distGain > 0)) ? 0.55 : 0.0;
        if (!mustClose && distGain <= 0 && bandBonus <= 0.0 && !unlocksCorridor)
            continue;
        if (!mustClose && !isRangedFlyer && distGain < 0 && !unlocksCorridor && curFocalDist >= 2)
            continue;
        if (!mustClose && distGain < 0 && !unlocksCorridor && !(curFocalDist < idealMin && newDist >= idealMin && newDist <= idealMax))
            continue;
        local val = 0.62 + ::Math.max(0, distGain) * 0.24 + bandBonus + (unlocksCorridor ? 0.70 : 0.0) - entry.AP * 0.02;
        if (playerApproach)
            val -= AI.PlanA.routePenalty(_actor, dest, entry.Fatigue, entry.AP);
        if (val > bestVal)
        {
            bestVal = val;
            best = {
                Mode = "move_only", Key = key, Skill = null, SkillID = "move_flight_approach",
                Target = null, TargetID = -1, TargetTile = dest, StepTile = dest, LandingTile = dest,
                Plan = null, Score = scoreBase * (mustClose ? ::Math.maxf(1.35, val) : ::Math.maxf(1.15, val)),
                Priority = mustClose ? "anti_kite" : "normal", PaidAP = entry.AP
            };
        }
    }

    return best;
};

// ───────────────────────── 7. Head-Stunned Rider & Flying Rider Turn Extensions (§7.4 #3) ─────────────────────────

FAI.evaluateHeadStunnedRider <- function( _behavior, _actor, _enemies, _failedKeys )
{
    local mState = M.getState(_actor);
    local origin = _actor.getTile();
    local hoverCost = F.getHoverFatigue(_actor);
    local mountAvail = mState != null ? M.getMountFatigueAvailable(_actor) : 0;
    local scoreBase = ::Const.AI.Behavior.Score.Attack;

    local landSk = _actor.getSkills().getSkillByID(F.LandID);
    local canLand = landSk != null && !landSk.isHidden() && landSk.isUsable() && landSk.isAffordable() && landSk.isUsableOn(origin);
    local nextHoverUnaffordable = mountAvail < hoverCost;
    local underHeavyFocus = (_actor.getHitpointsPct() <= 0.45 || (mState != null && mState.Record.Dur * 100 <= mState.Record.DurMax * 40))
        && !AI.hasNegativeTile(_behavior, origin, _actor)
        && F.countSameLayerHostilesAtTile(_actor, origin, false) == 0;

    // 1. Try offensive/support whitelisted MountInnateSkills first if we can still afford to stay aloft (or still have >=2 AP to land after!).
    local reserveAPForLand = (canLand && (nextHoverUnaffordable || underHeavyFocus)) ? landSk.getActionPointCost() : 0;
    local reserveFatForHover = (!nextHoverUnaffordable && !underHeavyFocus) ? hoverCost : 0;

    local bestSkillOpt = null;
    foreach (sid, _ in F.MountInnateSkills)
    {
        if (sid == F.LandID)
            continue;
        local sk = _actor.getSkills().getSkillByID(sid);
        if (sk == null || sk.isHidden() || !sk.isUsable() || !sk.isAffordable())
            continue;
        if (_actor.getActionPoints() - sk.getActionPointCost() < reserveAPForLand)
            continue;
        local mCost = 0;
        try { mCost = sk.getMountFatigueCost(); } catch (eMF) { mCost = 0; }
        if (mountAvail - mCost < reserveFatForHover)
            continue;
        if (sid == "actives.pale_mount_bone_dragon_breath" && AI.PlanA.controls(_actor))
        {
            local cone = AI.PlanA.boneBreath(_actor, sk, _enemies, _failedKeys);
            if (cone != null && (bestSkillOpt == null || cone.Score > bestSkillOpt.Score)) bestSkillOpt = cone;
            continue;
        }

        if (sid == F.EagleMarkID)
        {
            // Never cast Eagle Mark if we intend to land right away (landing immediately clears Eagle Mark).
            if (canLand && (nextHoverUnaffordable || underHeavyFocus))
                continue;
            local markOpt = this.findBestEagleMarkOption(_behavior, _actor, _enemies, _failedKeys, reserveFatForHover);
            if (markOpt != null)
            {
                markOpt.Score = ::Math.maxf(markOpt.Score, scoreBase * 1.20);
                bestSkillOpt = markOpt;
            }
            continue;
        }

        foreach (foe in _enemies)
        {
            if (!AI.isEntityValid(foe))
                continue;
            local ft = foe.getTile();
            local d = origin.getDistanceTo(ft);
            if (d < sk.getMinRange() || d > sk.getMaxRange() || !AI.isTileVisibleForAI(_actor, ft) || !sk.isUsableOn(ft))
                continue;
            local key = "flyer_skill:" + sid + ":" + ft.ID;
            if (_failedKeys != null && (key in _failedKeys))
                continue;
            local sc = scoreBase * this.innateValue(_actor, sk, foe, false);
            if (sc <= 0.0) continue;
            if (bestSkillOpt == null || sc > bestSkillOpt.Score)
            {
                bestSkillOpt = {
                    Mode = "flyer_skill", Key = key, Skill = sk, SkillID = sid,
                    Target = foe, TargetID = foe.getID(), TargetTile = ft, StepTile = null, LandingTile = null,
                    Plan = null, Score = sc, Priority = "normal", PaidAP = sk.getActionPointCost()
                };
            }
        }
    }
    if (bestSkillOpt != null)
        return bestSkillOpt;

    // 2. Active safe landing if next hover will trigger forced landing (-2 AP x 2T) or rider/mount is endangered over safe ground.
    if (canLand && (nextHoverUnaffordable || underHeavyFocus) && !AI.getTileFireHazard(origin))
    {
        local key = "land:stunned_aloft:" + origin.ID;
        if (_failedKeys == null || !(key in _failedKeys))
        {
            return {
                Mode = "land", Key = key, Skill = landSk, SkillID = F.LandID,
                Target = null, TargetID = -1, TargetTile = origin, StepTile = null, LandingTile = origin,
                Plan = null, Score = scoreBase * 1.60, Priority = "anti_forced_landing", PaidAP = landSk.getActionPointCost()
            };
        }
    }
    return null;
};

FAI.evaluateFlyingRiderFlightLayer <- function( _behavior, _actor, _role, _currentBest, _enemies, _failedKeys )
{
    local mState = _role.State;
    if (mState == null || !mState.Riding || !F.isFlyingMount(mState.Mount.ID))
        return _currentBest;

    local origin = _actor.getTile();
    local scoreBase = ::Const.AI.Behavior.Score.Attack;
    local hoverCost = F.getHoverFatigue(_actor);
    local mountAvail = M.getMountFatigueAvailable(_actor);
    local wingInj = F.hasWingInjury(_actor);
    local best = _currentBest;
    local consider = function( _cand )
    {
        if (_cand != null && _cand.Score > 0.0 && (best == null || _cand.Score > best.Score))
            best = _cand;
    };

    // Interception is a separate priority, not a multiplier on the previously selected ground target.
    if (_role.Caster==null && this.isGoblinBatRider(_actor, _role) && (best == null || (best.Priority != "mentor_emergency" && best.Priority != "mentor_intercept"))
        && (!F.isAirborne(_actor) || F.getHoverTurnsLeft(_actor) > (wingInj ? 1 : 0)))
    {
        local hunt = this.skyHunt(_behavior, _actor, _role, _enemies, _failedKeys, best);
        if (hunt != null)
        {
            hunt.Priority = "sky_hunt";
            hunt.Score = ::Math.maxf(hunt.Score, scoreBase * 2.0);
            if (_actor.getID() in AI.LastDecisions) AI.LastDecisions[_actor.getID()].Hold = false;
            return hunt;
        }
    }

    // Goblin Sky-Hunter Bat Rider preference: target enemy flyers, avoid diving/charging Size >= 9 gryphons/wyverns!
    if (best != null && this.isGoblinBatRider(_actor, _role) && best.Target != null)
    {
        if ((best.Mode == "charge" || best.Mode == "move_charge") && F.isFlyer(best.Target) && F.getSizeValue(best.Target) >= 9)
            best.Score *= 0.25;
        else if (F.isAirborne(best.Target) && F.getSizeValue(best.Target) < 9)
            best.Score *= 1.30;
    }

    // Vulture scavenge (grounded heal or hurt land-to-scavenge).
    consider(this.findBestVultureScavengeOption(_behavior, _actor, _failedKeys));

    if (best == null || (best.Priority != "mentor_emergency" && best.Priority != "mentor_intercept"))
    {
        consider(this.bestMountAttack(_actor, _enemies, _failedKeys, F.isAirborne(_actor) ? hoverCost : 0));
        local keepNet = false;
        if (this.isGoblinBatRider(_actor, _role))
            foreach (foe in _enemies)
                if (F.isAirborne(foe) && AI.isTileVisibleForAI(_actor, foe.getTile()) && M.getNetBlock(foe) == null
                    && !foe.getCurrentProperties().IsRooted && foe.getMoraleState() != ::Const.MoraleState.Fleeing)
                {
                    keepNet = true;
                    break;
                }
        if (!keepNet) consider(this.counterNet(_actor, _enemies, _failedKeys));
    }

    if (F.isAirborne(_actor))
    {
        local turnsLeft = F.getHoverTurnsLeft(_actor);
        if (turnsLeft == null)
            turnsLeft = 0;

        // Urgent anti-forced-landing & Wing Injury descent (§7.4 #3):
        // Next turn's HoverFatigue cannot be paid (`turnsLeft == 0`), OR Wing Injury makes hover tight (`wingInj && turnsLeft <= 1`).
        local mustDescend = (turnsLeft <= 0) || (wingInj && turnsLeft <= 1);
        if (_role.Caster!=null)
        {
            local landing=AI.Casters.landToCast(_behavior,_actor,_role,_enemies,_failedKeys,mustDescend);
            if (landing!=null && (mustDescend || best==null || best.Score<landing.Score)) return landing;
        }
        if (!mustDescend && best != null && best.Mode == "move_only" && best.StepTile != null
            && mountAvail - origin.getDistanceTo(best.StepTile) * 3 < hoverCost)
            best = null;
        if (mustDescend)
        {
            local isDiveCand = function( _c )
            {
                return _c != null && (_c.Mode == "charge" || _c.Mode == "spectral_charge" || _c.Mode == "move_charge")
                    && _c.Plan != null && ("ChargeMode" in _c.Plan) && _c.Plan.ChargeMode == "dive";
            };

            // If `origEvaluateActor` returned `Mode == "wait"` (e.g. Phase 1 staging) or another non-dive action,
            // explicitly search for a valid air-to-ground dive BEFORE falling back to `2-AP pale_land`!
            if (!isDiveCand(best) && !_role.IsRanged && F.canDiveChargeThisTurn(_actor) && _enemies.len() > 0)
            {
                local masterCtx = AI.getMasterContext(_actor, _role, _enemies);
                local baseline = AI.estimateNormalBaseline(_behavior, _actor, _role, _enemies);
                local dDiag = { CandidatesCount = 0, RejectedReasons = [], Spare = null };
                local diveOpt = AI.findBestChargeOption(_behavior, _actor, _role, masterCtx, baseline, _enemies, _failedKeys, dDiag);
                if (!isDiveCand(diveOpt) && isDiveCand(dDiag.Spare))
                    diveOpt = dDiag.Spare;
                if (!isDiveCand(diveOpt))
                {
                    local specOpt = AI.findBestSpectralChargeOption(_behavior, _actor, _role, masterCtx, baseline, _enemies, _failedKeys, dDiag);
                    if (isDiveCand(specOpt))
                        diveOpt = specOpt;
                }
                // Direct `M.planCharge` fallback if heuristic thresholds rejected a non-hazardous dive that beats spending 2 AP on passive landing!
                if (!isDiveCand(diveOpt) && M.getChargeBlock(_actor) == null)
                {
                    local cSk = _actor.getSkills().getSkillByID(M.ChargeID);
                    if (cSk != null && !cSk.isHidden() && cSk.isUsable() && cSk.isAffordable() && mountAvail >= cSk.getMountFatigueCost())
                    {
                        local bestDirectPlan = null, bestDirectFoe = null;
                        foreach (foe in _enemies)
                        {
                            if (!AI.isEntityValid(foe) || F.isAirborne(foe) || !AI.isTileVisibleForAI(_actor, foe.getTile()))
                                continue;
                            local pls = M.planCharge(_actor, foe.getTile(), origin);
                            foreach (pl in pls)
                            {
                                if (("ChargeMode" in pl) && pl.ChargeMode == "dive" && pl.Hazard == 0 && !pl.Brace
                                    && !AI.hasNegativeTile(_behavior, pl.Landing, _actor)
                                    && F.countSameLayerHostilesAtTile(_actor, pl.Landing, false) <= 2)
                                {
                                    local cKey = "charge:" + M.ChargeID + ":" + foe.getTile().ID + ":" + pl.Landing.ID;
                                    if (_failedKeys != null && (cKey in _failedKeys))
                                        continue;
                                    if (bestDirectPlan == null || pl.Score > bestDirectPlan.Score)
                                    {
                                        bestDirectPlan = pl;
                                        bestDirectFoe = foe;
                                    }
                                    break;
                                }
                            }
                        }
                        if (bestDirectPlan != null)
                        {
                            local ft = bestDirectFoe.getTile();
                            diveOpt = {
                                Mode = "charge",
                                Key = "charge:" + M.ChargeID + ":" + ft.ID + ":" + bestDirectPlan.Landing.ID,
                                Skill = cSk, SkillID = M.ChargeID, Target = bestDirectFoe, TargetID = bestDirectFoe.getID(),
                                TargetTile = ft, StepTile = null, LandingTile = bestDirectPlan.Landing,
                                Plan = bestDirectPlan, Score = scoreBase * 1.85, Priority = "anti_forced_landing",
                                PaidAP = cSk.getActionPointCost()
                            };
                        }
                    }
                }
                if (isDiveCand(diveOpt))
                    best = diveOpt;
            }

            // Priority 1: Convert descent into an air-to-ground dive charge if a valid dive plan exists!
            if (isDiveCand(best))
            {
                if (_actor.getID() in AI.LastDecisions)
                    AI.LastDecisions[_actor.getID()].Hold = false;
                best.Score = ::Math.maxf(best.Score * 1.35, scoreBase * 1.85);
                best.Priority = "anti_forced_landing";
                return best;
            }

            // Priority 2: If ranged rider has AP >= 6 (shoot + 2 AP land), shoot first before landing (never Eagle Mark before landing!).
            if (F.canActiveLand(_actor) && best != null && (best.Mode == "archer_shot" || best.Mode == "strike")
                && !AI.hasNegativeTile(_behavior, origin, _actor) && _actor.getActionPoints() - best.PaidAP >= 2)
            {
                return best;
            }

            // Priority 3: Active 2-AP `pale_land` (respects 2-turn post-takeoff lock automatically via `F.canActiveLand` / `landSk.isUsable()`!).
            local landSk = _actor.getSkills().getSkillByID(F.LandID);
            if (F.canActiveLand(_actor) && landSk != null && !landSk.isHidden() && landSk.isUsable() && landSk.isAffordable())
            {
                local onFire = AI.hasNegativeTile(_behavior, origin, _actor);
                if (!onFire && landSk.isUsableOn(origin))
                {
                    local key = "land:anti_forced:" + origin.ID;
                    if (_failedKeys == null || !(key in _failedKeys))
                    {
                        if (_actor.getID() in AI.LastDecisions)
                            AI.LastDecisions[_actor.getID()].Hold = false;
                        return {
                            Mode = "land", Key = key, Skill = landSk, SkillID = F.LandID,
                            Target = null, TargetID = -1, TargetTile = origin, StepTile = null, LandingTile = origin,
                            Plan = null, Score = scoreBase * 2.10, Priority = "anti_forced_landing", PaidAP = landSk.getActionPointCost()
                        };
                    }
                }
                else if (onFire && _actor.getActionPoints() >= 4 && mountAvail >= 3)
                {
                    // Step 1 tile off ground fire first, then land on the next evaluation!
                    local allies = _actor.getAlliedFactions();
                    for (local d = 0; d < 6; ++d)
                    {
                        if (!origin.hasNextTile(d))
                            continue;
                        local nt = origin.getNextTile(d);
                        if (!F.canHoverAt(nt) || ::Math.abs(nt.Level - origin.Level) > 3 || nt.hasZoneOfControlOtherThan(allies) || AI.hasNegativeTile(_behavior, nt, _actor))
                            continue;
                        local stepKey = "move_only:avoid_fire_land:" + nt.ID;
                        if (_failedKeys != null && (stepKey in _failedKeys))
                            continue;
                        if (_actor.getID() in AI.LastDecisions)
                            AI.LastDecisions[_actor.getID()].Hold = false;
                        return {
                            Mode = "move_only", Key = stepKey, Skill = null, SkillID = "move_avoid_fire_land",
                            Target = null, TargetID = -1, TargetTile = nt, StepTile = nt, LandingTile = nt,
                            Plan = null, Score = scoreBase * 2.15, Priority = "anti_forced_landing", PaidAP = 2
                        };
                    }
                }
            }
        }

        // Guard against non-dive actions overspending MountFatigue into unintended forced landing next turn!
        if (best != null && best.Mode != "land" && !(best.Plan != null && ("ChargeMode" in best.Plan) && best.Plan.ChargeMode == "dive"))
        {
            local actMountFat = 0;
            if (best.Skill != null)
            {
                try { actMountFat = best.Skill.getMountFatigueCost(); } catch (eMF) { actMountFat = 0; }
            }
            if (actMountFat > 0 && mountAvail >= hoverCost && (mountAvail - actMountFat) < hoverCost)
            {
                // Spending this mount fatigue leaves < hoverCost; only allow if AP remains to land right after, else reconsider!
                if (!F.canActiveLand(_actor) || _actor.getActionPoints() - best.PaidAP < 2 || AI.hasNegativeTile(_behavior, origin, _actor))
                    best = null;
            }
        }

        // Eagle Mark support (raptor riders).
        consider(this.findBestEagleMarkOption(_behavior, _actor, _enemies, _failedKeys, hoverCost));

        // Air-to-air intercept bonus when enemy airborne flyers are active.
        if (best != null && best.Target != null && F.isAirborne(best.Target) && !_role.IsRanged)
            best.Score *= 1.22;

        // Round-1 / Out-of-range airborne opening, squadmate dive commit & obstacle vaulting (`F.executeFlyOver`): never idle-burn HoverFatigue!
        local curRound = F.getRound();
        local isOpeningRound = curRound <= 1
            || (this.CombatStartRound != null && curRound <= this.CombatStartRound);
        local minFoeDist = 99;
        local alliesEngaged = AI.hasAlliedInfantryContact(_actor);
        foreach (foe in _enemies)
        {
            if (!AI.isEntityValid(foe))
                continue;
            local ft = foe.getTile();
            minFoeDist = ::Math.min(minFoeDist, origin.getDistanceTo(ft));
            if (!alliesEngaged && !F.isAirborne(foe))
            {
                for (local d = 0; d < 6; ++d)
                {
                    if (!ft.hasNextTile(d))
                        continue;
                    local nt = ft.getNextTile(d);
                    if (!nt.IsOccupiedByActor)
                        continue;
                    local occ = nt.getEntity();
                    if (AI.isEntityValid(occ) && occ.getID() != _actor.getID() && occ.isAlliedWith(_actor) && !F.isAirborne(occ))
                    {
                        alliesEngaged = true;
                        break;
                    }
                }
            }
        }
        local chargeR = M.chargeRange(mState, _actor);

        local squadHold = AI.isSquadHolding(_actor);

        // When an airborne melee rider has `best == null` or `"wait"` while enemies are already within dive reach
        // (especially once allies are engaged or wait is spent), commit to the best non-hazard dive instead of hovering overhead!
        if (_role.Caster==null && !_role.IsRanged && !squadHold
            && (best == null || (best.Mode == "wait" && (alliesEngaged || _actor.isWaitActionSpent()))))
        {
            local isDiveCand2 = function( _c )
            {
                return _c != null && (_c.Mode == "charge" || _c.Mode == "spectral_charge" || _c.Mode == "move_charge")
                    && _c.Plan != null && ("ChargeMode" in _c.Plan) && _c.Plan.ChargeMode == "dive";
            };

            if (F.canDiveChargeThisTurn(_actor) && minFoeDist <= (chargeR + 1) && _enemies.len() > 0)
            {
                local masterCtx2 = AI.getMasterContext(_actor, _role, _enemies);
                local baseline2 = AI.estimateNormalBaseline(_behavior, _actor, _role, _enemies);
                local dDiag2 = { CandidatesCount = 0, RejectedReasons = [], Spare = null };
                local diveOpt2 = AI.findBestChargeOption(_behavior, _actor, _role, masterCtx2, baseline2, _enemies, _failedKeys, dDiag2);
                if (!isDiveCand2(diveOpt2) && isDiveCand2(dDiag2.Spare))
                    diveOpt2 = dDiag2.Spare;
                if (!isDiveCand2(diveOpt2))
                {
                    local specOpt2 = AI.findBestSpectralChargeOption(_behavior, _actor, _role, masterCtx2, baseline2, _enemies, _failedKeys, dDiag2);
                    if (isDiveCand2(specOpt2))
                        diveOpt2 = specOpt2;
                }
                if (!isDiveCand2(diveOpt2) && M.getChargeBlock(_actor) == null && M.getMainhandMelee(_actor) != null)
                {
                    local cSk2 = _actor.getSkills().getSkillByID(M.ChargeID);
                    local cCost2 = M.chargeCost(mState, _actor);
                    local curAP2 = _actor.getActionPoints();
                    local riderFatAvail2 = _actor.getFatigueMax() - _actor.getFatigue();
                    if (cSk2 != null && cCost2 != null && !cSk2.isHidden() && cSk2.isUsable()
                        && curAP2 >= cCost2.AP && riderFatAvail2 >= cCost2.RiderFatigue && mountAvail >= cCost2.MountFatigue)
                    {
                        local startCands = [{ Tile = origin, StepTile = null, ExtraAP = 0 }];
                        local stepNetAP = (M.isLight(_actor) && mState != null && mState.Turn != null && mState.Turn.Refunded < F.LightRefundStepCap) ? 1 : 2;
                        if ((minFoeDist < 2 || minFoeDist > chargeR) && curAP2 - stepNetAP >= cCost2.AP && mountAvail - 3 >= cCost2.MountFatigue)
                        {
                            local allies2 = _actor.getAlliedFactions();
                            for (local sd = 0; sd < 6; ++sd)
                            {
                                if (!origin.hasNextTile(sd))
                                    continue;
                                local st = origin.getNextTile(sd);
                                if (F.canHoverAt(st) && ::Math.abs(st.Level - origin.Level) <= 3 && !st.hasZoneOfControlOtherThan(allies2))
                                    startCands.push({ Tile = st, StepTile = st, ExtraAP = stepNetAP });
                            }
                        }

                        local bestDirectPlan2 = null, bestDirectFoe2 = null, bestDirectStep2 = null, bestDirectRank2 = -999.0, bestExtraAP2 = 0;
                        foreach (sc in startCands)
                        {
                            foreach (foe in _enemies)
                            {
                                if (!AI.isEntityValid(foe) || F.isAirborne(foe) || !AI.isTileVisibleForAI(_actor, foe.getTile()))
                                    continue;
                                local dFoe = sc.Tile.getDistanceTo(foe.getTile());
                                if (dFoe < 2 || dFoe > chargeR + 1)
                                    continue;
                                local pls = M.planCharge(_actor, foe.getTile(), sc.Tile);
                                foreach (pl in pls)
                                {
                                    if (!("ChargeMode" in pl) || pl.ChargeMode != "dive" || pl.Hazard > 0
                                        || AI.hasNegativeTile(_behavior, pl.Landing, _actor))
                                        continue;
                                    local cKey = (sc.StepTile == null)
                                        ? ("charge:" + M.ChargeID + ":" + foe.getTile().ID + ":" + pl.Landing.ID + ":" + origin.ID)
                                        : ("move_charge:" + M.ChargeID + ":" + foe.getTile().ID + ":" + pl.Landing.ID + ":" + sc.StepTile.ID);
                                    if (_failedKeys != null && (cKey in _failedKeys))
                                        continue;
                                    local crowd = F.countSameLayerHostilesAtTile(_actor, pl.Landing, false);
                                    if (crowd > 3 && !alliesEngaged)
                                        continue;
                                    local ramDmg = pl.Brace ? pl.Braced.Total : pl.Ram.Total;
                                    local pTier = ("PincerTier" in pl) ? pl.PincerTier : (pl.Pincer ? 1 : 0);
                                    local allyNear = AI.countAlliesNear(_actor, pl.Landing, 2) >= 1;
                                    local rank = ramDmg * 0.03 + pTier * 0.55 + (1.0 - foe.getHitpointsPct()) * 0.80
                                        + (allyNear ? 0.35 : 0.0) - ::Math.max(0, crowd - 1) * 0.45
                                        - (pl.Brace ? 0.65 : 0.0) - (sc.StepTile != null ? 0.20 : 0.0);
                                    if (_actor.getFlags().has("FH_Boss") || _actor.getFlags().has("PaleCrusaderBoss"))
                                    {
                                        if (!allyNear && crowd>=3 && ramDmg<foe.getHitpoints()) continue;
                                        rank+=allyNear?0.38:0.0;
                                        rank-=pl.Hazard*0.70;
                                        if (AI.isHighValueBackliner(foe) && !foe.isTurnDone()) rank+=0.43;
                                        if (_actor.getSkills().hasSkill("effects.pale_fh_aerie_dive") && !foe.getSkills().hasSkill("effects.staggered")) rank+=0.26;
                                    }
                                    if (rank > bestDirectRank2)
                                    {
                                        bestDirectRank2 = rank;
                                        bestDirectPlan2 = pl;
                                        bestDirectFoe2 = foe;
                                        bestDirectStep2 = sc.StepTile;
                                        bestExtraAP2 = sc.ExtraAP;
                                    }
                                }
                            }
                            if (sc.StepTile == null && bestDirectPlan2 != null)
                                break; // Prefer direct in-place dive whenever available!
                        }

                        if (bestDirectPlan2 != null)
                        {
                            local ft2 = bestDirectFoe2.getTile();
                            local isMoveCharge2 = bestDirectStep2 != null;
                            diveOpt2 = {
                                Mode = isMoveCharge2 ? "move_charge" : "charge",
                                Key = isMoveCharge2
                                    ? ("move_charge:" + M.ChargeID + ":" + ft2.ID + ":" + bestDirectPlan2.Landing.ID + ":" + bestDirectStep2.ID)
                                    : ("charge:" + M.ChargeID + ":" + ft2.ID + ":" + bestDirectPlan2.Landing.ID + ":" + origin.ID),
                                Skill = cSk2, SkillID = M.ChargeID, Target = bestDirectFoe2, TargetID = bestDirectFoe2.getID(),
                                TargetTile = ft2, StepTile = bestDirectStep2, LandingTile = bestDirectPlan2.Landing,
                                Plan = bestDirectPlan2, Score = scoreBase * 1.45, Priority = "normal",
                                PaidAP = cCost2.AP + bestExtraAP2
                            };
                        }
                    }
                }
                if (isDiveCand2(diveOpt2))
                {
                    if (_actor.getID() in AI.LastDecisions)
                        AI.LastDecisions[_actor.getID()].Hold = false;
                    diveOpt2.Score = ::Math.maxf(diveOpt2.Score, scoreBase * 1.45);
                    return diveOpt2;
                }
            }
            else if (!F.canDiveChargeThisTurn(_actor) && minFoeDist <= 1 && F.canActiveLand(_actor)
                && _actor.getActionPoints() >= 6 && !AI.hasNegativeTile(_behavior, origin, _actor)
                && F.countSameLayerHostilesAtTile(_actor, origin, false) >= 1)
            {
                local landSk2 = _actor.getSkills().getSkillByID(F.LandID);
                local landKey2 = "land:engage_melee:" + origin.ID;
                if (landSk2 != null && !landSk2.isHidden() && landSk2.isUsable() && landSk2.isAffordable()
                    && landSk2.isUsableOn(origin) && (_failedKeys == null || !(landKey2 in _failedKeys)))
                {
                    if (_actor.getID() in AI.LastDecisions)
                        AI.LastDecisions[_actor.getID()].Hold = false;
                    return {
                        Mode = "land", Key = landKey2, Skill = landSk2, SkillID = F.LandID,
                        Target = null, TargetID = -1, TargetTile = origin, StepTile = null, LandingTile = origin,
                        Plan = null, Score = scoreBase * 1.35, Priority = "normal", PaidAP = landSk2.getActionPointCost()
                    };
                }
            }
        }

        local allowReplaceWait = isOpeningRound || minFoeDist > (chargeR + 2) || _actor.isWaitActionSpent();

        if (squadHold && !_role.IsRanged && (best == null || best.Mode == "wait")
            && !AI.PlanA.keepAirContact(_actor, _role, _enemies))
        {
            // While holding the line, proactively land onto a safe hex to stop burning HoverFatigue instead of circling overhead.
            if (F.canActiveLand(_actor) && !AI.hasNegativeTile(_behavior, origin, _actor)
                && F.countSameLayerHostilesAtTile(_actor, origin, true) == 0
                && F.countSameLayerHostilesAtTile(_actor, origin, false) == 0)
            {
                local holdLandSk = _actor.getSkills().getSkillByID(F.LandID);
                local holdLandKey = "land:hold_line:" + origin.ID;
                if (holdLandSk != null && !holdLandSk.isHidden() && holdLandSk.isUsable() && holdLandSk.isAffordable()
                    && holdLandSk.isUsableOn(origin) && (_failedKeys == null || !(holdLandKey in _failedKeys)))
                {
                    if (_actor.getID() in AI.LastDecisions)
                        AI.LastDecisions[_actor.getID()].Hold = false;
                    return {
                        Mode = "land", Key = holdLandKey, Skill = holdLandSk, SkillID = F.LandID,
                        Target = null, TargetID = -1, TargetTile = origin, StepTile = null, LandingTile = origin,
                        Plan = null, Score = scoreBase * 1.18, Priority = "normal", PaidAP = holdLandSk.getActionPointCost()
                    };
                }
            }
            return best;
        }

        if ((best == null || (best.Mode == "wait" && allowReplaceWait))
            && !AI.PlanA.keepAirContact(_actor, _role, _enemies))
        {
            local maxR = _role.Caster!=null ? 6 : _role.IsRanged && _actor.getMainhandItem() != null ? ::Math.max(4, _actor.getMainhandItem().getRangeMax()) : (chargeR + 1);
            local minR = _role.Caster!=null ? 4 : _role.IsRanged ? ::Math.max(3, maxR - 2) : 2;
            local approachOpt = this.findBestAirborneApproach(_behavior, _actor, _enemies, _failedKeys, {
                MustClose = false,
                IdealMin = minR,
                IdealMax = maxR,
                Caster = _role.Caster!=null,
                ReserveMountFat = hoverCost
            });
            if (approachOpt != null)
            {
                if (_actor.getID() in AI.LastDecisions)
                    AI.LastDecisions[_actor.getID()].Hold = false;
                best = approachOpt;
            }
        }

        return best;
    }

    // Grounded flying rider: evaluate `pale_wing_buffet_takeoff` (T5 bone_dragon break-out vs surrounded/ZoC with 0 OA) & `pale_take_off` (§7.4 #3)!
    if (!wingInj)
    {
        local riderWbSk = _actor.getSkills().getSkillByID(F.WingBuffetID);
        if (riderWbSk != null && !riderWbSk.isHidden() && riderWbSk.isUsable() && riderWbSk.isAffordable())
        {
            local wbFat = 26;
            try { wbFat = riderWbSk.getMountFatigueCost(); } catch (eWBF) { wbFat = 26; }
            local adjFoes = M.countAdjacentEnemies(_actor);
            if (adjFoes >= 2 && mountAvail >= (wbFat + 2 * hoverCost) && riderWbSk.isUsableOn(origin))
            {
                local wbKey = "wing_buffet:" + F.WingBuffetID + ":" + origin.ID;
                if (_failedKeys == null || !(wbKey in _failedKeys))
                    consider({
                        Mode = "wing_buffet", Key = wbKey, Skill = riderWbSk, SkillID = F.WingBuffetID,
                        Target = null, TargetID = -1, TargetTile = origin, StepTile = null, LandingTile = origin,
                        Plan = null, Score = scoreBase * (1.35 + ::Math.min(4, adjFoes) * 0.15), Priority = "normal",
                        PaidAP = riderWbSk.getActionPointCost()
                    });
            }
        }

        local takeOffSk = _actor.getSkills().getSkillByID(F.TakeOffID);
        local takeOffFat = F.getTakeOffFatigue(_actor);
        if (takeOffSk != null && !takeOffSk.isHidden() && takeOffSk.isUsable() && takeOffSk.isAffordable()
            && F.getTakeOffBlock(_actor) == null
            && mountAvail >= (takeOffFat + 2 * hoverCost))
        {
            local adjGroundEnemies = M.countAdjacentEnemies(_actor);
            local wantTakeOff = false;
            local takeOffVal = 1.15;

            if (_role.Caster!=null)
            {
                // Take off to escape a melee threat, never to prepare a dive.
                wantTakeOff=adjGroundEnemies==1;
                takeOffVal=1.60;
            }
            else if (_role.IsRanged)
            {
                // Ranged flying rider takes off to escape ground melee pressure (<= 1 enemy) or gain line of sight. Target scoring uses the live high-angle penalty.
                if (adjGroundEnemies == 1 || (adjGroundEnemies == 0 && _enemies.len() > 0))
                {
                    wantTakeOff = true;
                    takeOffVal = adjGroundEnemies == 1 ? 1.55 : 1.25;
                }
            }
            else if (!AI.isSquadHolding(_actor) && adjGroundEnemies == 0 && _enemies.len() > 0)
            {
                // Melee flying rider grounded with no immediate high-score ground charge/strike takes off to unlock 1.00-1.30x obstacle-vaulting dive!
                local hasStrongGroundAction = best != null && (best.Mode == "charge" || best.Mode == "spectral_charge" || best.Mode == "strike") && best.Score >= scoreBase * 1.15;
                if (!hasStrongGroundAction)
                {
                    wantTakeOff = true;
                    takeOffVal = 1.32;
                }
            }

            if (wantTakeOff && takeOffSk.isUsableOn(origin))
            {
                local key = "take_off:" + F.TakeOffID + ":" + origin.ID;
                if (_failedKeys == null || !(key in _failedKeys))
                    consider({
                        Mode = "take_off", Key = key, Skill = takeOffSk, SkillID = F.TakeOffID,
                        Target = null, TargetID = -1, TargetTile = origin, StepTile = null, LandingTile = origin,
                        Plan = null, Score = scoreBase * takeOffVal, Priority = "normal", PaidAP = takeOffSk.getActionPointCost()
                    });
            }
        }
    }

    return best;
};

// ───────────────────────── 8. Solo Flyer & Flying Pet Unified Evaluator (§7.4 #1, #2, #3) ─────────────────────────

FAI.scoreBeastChargePlan <- function( _behavior, _actor, _foe, _plan, _mustMelee )
{
    local mode = ("ChargeMode" in _plan) ? _plan.ChargeMode : "ground";
    local ramDmg = _plan.Brace ? _plan.Braced.Total : _plan.Ram.Total;
    local atk = F.getBeastPrimaryAttack(_actor);
    local clawDmg = 22.0;
    local hitPct = F.getBeastChargeHitchance(_actor, _foe, _plan) * 0.01;
    if (atk != null)
    {
        try
        {
            local exp = atk.getExpectedDamage(_foe);
            clawDmg = exp.HitpointDamage + exp.DirectDamage + exp.ArmorDamage * 0.35;
        }
        catch (e) {}
    }
    local expectedDealt = ramDmg + clawDmg * hitPct;
    local lethal = (ramDmg + clawDmg) >= _foe.getHitpoints() && hitPct >= 0.45;
    local val = 0.85 + expectedDealt * 0.022 + (lethal ? 0.95 : 0.0);
    local skills = _actor.getSkills();
    local gryphon = skills.hasSkill("actives.pale_gryphon_claw");
    local wyvern = skills.hasSkill("actives.pale_wyvern_spit");
    local crowd = F.countSameLayerHostilesAtTile(_actor, _plan.Landing, mode == "air");
    if (gryphon)
    {
        if (crowd <= 1) val += 0.38;
        if (F.isAirborne(_foe)) val += 0.90;
        if (_foe.isArmedWithRangedWeapon() && crowd <= 2) val += 0.30;
        if (crowd >= 3) val -= 0.32;
        if (_foe.getHitpointsPct() < 0.65) val += 0.32;
    }
    if (skills.hasSkill(F.EagleMarkID))
    {
        if (crowd == 1 && _foe.getArmor(::Const.BodyPart.Body) < 60) val += 0.38;
        if (_foe.getHitpointsPct() < 0.5) val += 0.35;
        if (crowd >= 3) val -= 0.48;
    }
    if (wyvern)
    {
        if (_foe.getSkills().hasSkill("effects.pale_wyvern_poison")) val += 0.48;
        if (mode == "dive" && F.getState(_actor).NoMeleeTurns == 0 && this.canPoison(_foe)
            && _actor.getSkills().getSkillByID("actives.pale_wyvern_spit").isUsableOn(_foe.getTile()))
            val -= 0.55;
    }
    if (skills.hasSkill("actives.pale_flamewing_breath") && mode == "dive" && _actor.getHitpointsPct() > 0.40)
        val -= 1.15;
    if (F.isAirborne(_foe)) val += 0.15;
    if (_plan.PincerTier == 2)
        val += 0.25;
    else if (_plan.PincerTier == 1)
        val += 0.12;

    // Penalize diving directly into spearwalls (2.00x counter) or braces (1.60x counter), unless MustMelee forces engagement and no safer target exists!
    local hazardPen = _plan.Hazard * (mode == "dive" ? 1.35 : 0.95) + (_plan.Brace ? (mode == "dive" ? 0.65 : 0.40) : 0.0);
    local crowdPen = ::Math.max(0, crowd - 1) * (F.getSizeValue(_actor) <= 5 ? 0.46 : 0.20);
    if (mode != "air" && AI.getTileFireHazard(_plan.Landing)) hazardPen += 1.25;
    if (_mustMelee)
    {
        hazardPen *= 0.45;
        crowdPen *= 0.50;
        val += 0.90;
    }
    local net = val - hazardPen - crowdPen;
    if (!_mustMelee && net <= 0.35)
        return -1.0;
    return ::Math.maxf(_mustMelee ? 0.25 : 0.36, net);
};

FAI.evaluateSoloFlyer <- function( _behavior, _actor, _enemies, _failedKeys )
{
    if (!F.isSoloFlyer(_actor) || !_actor.isPlacedOnMap())
        return null;

    local st = F.ensureState(_actor);
    local arenaLocked = ("isArenaChargeLocked" in M) && M.isArenaChargeLocked();
    local mustMelee = (!arenaLocked && (("MustMeleeThisTurn" in st && st.MustMeleeThisTurn) || st.NoMeleeTurns >= 2));
    local origin = _actor.getTile();
    local aloft = F.isAirborne(_actor);
    local curAP = _actor.getActionPoints();
    local fatAvail = _actor.getFatigueMax() - _actor.getFatigue();
    local scoreBase = ::Const.AI.Behavior.Score.Attack;

    local best = null;
    local consider = function( _cand )
    {
        if (_cand != null && _cand.Score > 0.0 && (best == null || _cand.Score > best.Score))
            best = _cand;
    };

    // 1. Vulture Scavenge when wounded / wing-injured (skip only if MustMelee can hit an enemy right now).
    if (!mustMelee)
        consider(this.findBestVultureScavengeOption(_behavior, _actor, _failedKeys));

    // 2. Grounded Wing-Buffet Takeoff (surrounded by >= 2 grounded foes!) or regular Takeoff when grounded & unengaged.
    if (!aloft && !mustMelee && !F.hasWingInjury(_actor))
    {
        local wbSk = _actor.getSkills().getSkillByID(F.WingBuffetID);
        local adjGround = F.countGroundAdjacentZoCEnemies(_actor);
        if (wbSk != null && !wbSk.isHidden() && wbSk.isUsable() && wbSk.isAffordable() && adjGround >= 2 && wbSk.isUsableOn(origin))
        {
            local wbKey = "wing_buffet:" + F.WingBuffetID + ":" + origin.ID;
            if (_failedKeys == null || !(wbKey in _failedKeys))
                consider({
                    Mode = "wing_buffet", Key = wbKey, Skill = wbSk, SkillID = F.WingBuffetID,
                    Target = null, TargetID = -1, TargetTile = origin, StepTile = null, LandingTile = origin,
                    Plan = null, Score = scoreBase * (1.55 + adjGround * 0.20), Priority = "normal", PaidAP = wbSk.getActionPointCost()
                });
        }

        local toSk = _actor.getSkills().getSkillByID(F.TakeOffID);
        if (toSk != null && !toSk.isHidden() && toSk.isUsable() && toSk.isAffordable() && adjGround == 0 && _enemies.len() > 0 && toSk.isUsableOn(origin))
        {
            local minGroundDist = 99;
            foreach (foe in _enemies)
                if (!F.isAirborne(foe))
                    minGroundDist = ::Math.min(minGroundDist, origin.getDistanceTo(foe.getTile()));
            if (minGroundDist > 2)
            {
                local toKey = "take_off:" + F.TakeOffID + ":" + origin.ID;
                if (_failedKeys == null || !(toKey in _failedKeys))
                    consider({
                        Mode = "take_off", Key = toKey, Skill = toSk, SkillID = F.TakeOffID,
                        Target = null, TargetID = -1, TargetTile = origin, StepTile = null, LandingTile = origin,
                        Plan = null, Score = scoreBase * 1.30, Priority = "normal", PaidAP = toSk.getActionPointCost()
                    });
            }
        }
    }

    // 3. Same-Layer Direct Melee Attack (air-to-air OR ground-to-ground).
    local primaryAtk = F.getBeastPrimaryAttack(_actor);
    foreach (attack in _actor.getSkills().getAllSkillsOfType(::Const.SkillType.Active))
    {
        if (attack == null || attack.isGarbage() || !attack.isTargeted() || attack.getID() == F.BeastChargeID
            || !this.isCloseQuartersMeleeSkill(attack) || attack.isHidden() || !attack.isUsable() || !attack.isAffordable())
            continue;
        foreach (foe in _enemies)
        {
            if (!AI.isEntityValid(foe) || !F.sameLayer(_actor, foe))
                continue;
            local ft = foe.getTile();
            local d = origin.getDistanceTo(ft);
            if (d < attack.getMinRange() || d > attack.getMaxRange() || !AI.isTileVisibleForAI(_actor, ft) || !attack.isUsableOn(ft))
                continue;
            local sKey = "strike:" + attack.getID() + ":" + ft.ID;
            if (_failedKeys != null && (sKey in _failedKeys))
                continue;
            local val = this.beastStrike(_actor, attack, foe);
            if (val <= 0.0) continue;
            if (mustMelee) val += 0.95;
            consider({
                Mode = "strike", Key = sKey, Skill = attack, SkillID = attack.getID(),
                Target = foe, TargetID = foe.getID(), TargetTile = ft, StepTile = null, LandingTile = null,
                Plan = null, Score = scoreBase * val, Priority = mustMelee ? "anti_kite" : "normal", PaidAP = attack.getActionPointCost()
            });
        }
    }

    // 4. Unified Beast Charge / Pounce (`actives.pale_beast_charge`: direct OR 1..2 step approach + pounce!).
    local freshMark = !mustMelee && st.MarkedTargetID != null && "LastEagleMarkRound" in st && st.LastEagleMarkRound == F.getRound();
    local bcSk = _actor.getSkills().getSkillByID(F.BeastChargeID);
    if (bcSk != null && !bcSk.isHidden() && bcSk.isUsable() && (!AI.isSquadHolding(_actor) || mustMelee))
    {
        local bcAP = bcSk.getActionPointCost();
        local bcFat = bcSk.getFatigueCost();
        if (curAP >= bcAP && fatAvail >= bcFat)
        {
            local maxDirectDist = F.getBeastChargeRange(_actor) + 1;
            foreach (foe in _enemies)
            {
                if (!AI.isEntityValid(foe) || (freshMark && !F.isAirborne(foe)))
                    continue;
                local ft = foe.getTile();
                if (!AI.isTileVisibleForAI(_actor, ft))
                    continue;
                local d = origin.getDistanceTo(ft);
                if (d >= 2 && d <= maxDirectDist)
                {
                    local plans = F.planBeastCharge(_actor, ft, origin);
                    if (plans.len() > 0)
                    {
                        local pl = this.raptorLanding(_actor, plans, mustMelee);
                        local bKey = "beast_charge:" + F.BeastChargeID + ":" + ft.ID + ":" + pl.Landing.ID;
                        if (_failedKeys == null || !(bKey in _failedKeys))
                        {
                            local pVal = this.scoreBeastChargePlan(_behavior, _actor, foe, pl, mustMelee);
                            if (pVal > 0.0)
                                consider({
                                    Mode = "beast_charge", Key = bKey, Skill = bcSk, SkillID = F.BeastChargeID,
                                    Target = foe, TargetID = foe.getID(), TargetTile = ft, StepTile = null, LandingTile = pl.Landing,
                                    Plan = pl, Score = scoreBase * pVal, Priority = mustMelee ? "anti_kite" : "normal", PaidAP = bcAP
                                });
                        }
                    }
                }
            }

            // Step 1..2 tiles then pounce (`move_beast_charge`) if AP & Fatigue cover both!
            if (curAP >= bcAP + 2 && fatAvail >= bcFat + 3 && !_actor.getCurrentProperties().IsRooted)
            {
                local stepEntries = AI.collectReachable(_behavior, _actor, ::Math.min(2, (curAP - bcAP) / 2), origin, curAP - bcAP, fatAvail - bcFat);
                foreach (entry in stepEntries)
                {
                    local stTile = entry.Tile;
                    if (aloft && !F.canHoverAt(stTile))
                        continue;
                    foreach (foe in _enemies)
                    {
                        if (!AI.isEntityValid(foe) || (freshMark && !F.isAirborne(foe)))
                            continue;
                        local ft = foe.getTile();
                        if (!AI.isTileVisibleForAI(_actor, ft))
                            continue;
                        local d = stTile.getDistanceTo(ft);
                        if (d < 2 || d > maxDirectDist)
                            continue;
                        local plans = F.planBeastCharge(_actor, ft, stTile);
                        if (plans.len() == 0)
                            continue;
                        local pl = this.raptorLanding(_actor, plans, mustMelee);
                        local mbKey = "move_beast_charge:" + stTile.ID + ":" + ft.ID + ":" + pl.Landing.ID;
                        if (_failedKeys != null && (mbKey in _failedKeys))
                            continue;
                        local pVal = this.scoreBeastChargePlan(_behavior, _actor, foe, pl, mustMelee) - entry.AP * 0.04;
                        if (pVal > 0.0)
                            consider({
                                Mode = "move_beast_charge", Key = mbKey, Skill = bcSk, SkillID = F.BeastChargeID,
                                Target = foe, TargetID = foe.getID(), TargetTile = ft, StepTile = stTile, LandingTile = pl.Landing,
                                Plan = pl, Score = scoreBase * pVal, Priority = mustMelee ? "anti_kite" : "normal", PaidAP = entry.AP + bcAP
                            });
                    }
                }
            }
        }
    }

    // 5. Anti-Hover-Stall & Anti-Kite Land-to-Melee:
    // When airborne and adjacent (`distance == 1`, `|Level| <= 1`) to a grounded foe (e.g. pounce on cooldown or MustMelee),
    // land via `pale_land` (`2 AP`) and claw/bite!
    if (aloft && !freshMark && F.canActiveLand(_actor) && primaryAtk != null && (!AI.isSquadHolding(_actor) || mustMelee))
    {
        local landSk = _actor.getSkills().getSkillByID(F.LandID);
        local minAPNeed = 2 + primaryAtk.getActionPointCost();
        if (landSk != null && !landSk.isHidden() && landSk.isUsable() && landSk.isAffordable() && curAP >= minAPNeed && !AI.getTileFireHazard(origin))
        {
            local adjGroundFoe = null;
            foreach (foe in _enemies)
            {
                if (!F.isAirborne(foe) && origin.getDistanceTo(foe.getTile()) == 1 && ::Math.abs(foe.getTile().Level - origin.Level) <= 1)
                {
                    adjGroundFoe = foe;
                    break;
                }
            }
            if (adjGroundFoe != null && landSk.isUsableOn(origin))
            {
                local lKey = "land:melee_engage:" + origin.ID;
                if (_failedKeys == null || !(lKey in _failedKeys))
                    consider({
                        Mode = "land", Key = lKey, Skill = landSk, SkillID = F.LandID,
                        Target = null, TargetID = -1, TargetTile = origin, StepTile = null, LandingTile = origin,
                        Plan = null, Score = scoreBase * (mustMelee ? 1.75 : 1.42),
                        Priority = mustMelee ? "anti_kite" : "normal", PaidAP = landSk.getActionPointCost()
                    });
            }
        }
    }

    // Petrify only under pressure. Spend spare AP after the smash when possible.
    local stone = _actor.getSkills().getSkillByID("actives.pale_gargoyle_petrify");
    if (!mustMelee && !aloft && stone != null && !stone.isHidden() && stone.isUsable() && stone.isAffordable())
    {
        local crowd = F.countSameLayerHostilesAtTile(_actor, origin, false);
        local key = "flyer_skill:" + stone.getID() + ":" + origin.ID;
        if ((crowd >= 2 || (crowd == 1 && _actor.getHitpointsPct() < 0.55)) && (_failedKeys == null || !(key in _failedKeys)))
            consider({
                Mode = "flyer_skill", Key = key, Skill = stone, SkillID = stone.getID(),
                Target = null, TargetID = -1, TargetTile = origin, StepTile = null, LandingTile = null,
                Plan = null, Score = scoreBase * 0.90, Priority = "normal", PaidAP = stone.getActionPointCost()
            });
    }

    // 6. Ranged / Harassment / Eagle Mark skills (STRICTLY suppressed when `mustMelee` is active per §7.4 #2!).
    if (!mustMelee)
    {
        consider(this.findBestEagleMarkOption(_behavior, _actor, _enemies, _failedKeys, 0));

        // Support any innate ranged / breath / spit / blind active skill on the solo flyer.
        foreach (sk in _actor.getSkills().getAllSkillsOfType(::Const.SkillType.Active))
        {
            if (sk == null || sk.isHidden() || !sk.isUsable() || !sk.isAffordable())
                continue;
            local sid = sk.getID();
            if (sid == F.TakeOffID || sid == F.LandID || sid == F.WingBuffetID || sid == F.FlyOverID
                || sid == F.PassUnderID || sid == F.BeastChargeID || sid == F.EagleMarkID || sid == F.ScavengeID)
                continue;
            if (sid == "actives.pale_flamewing_breath")
            {
                consider(this.flamewingBreath(_behavior, _actor, sk, _enemies, _failedKeys));
                continue;
            }
            if (!sk.isTargeted() || (!sk.isRanged() && !(sid in this.NonMeleeHarassSkills)))
                continue;

            foreach (foe in _enemies)
            {
                if (!AI.isEntityValid(foe))
                    continue;
                local ft = foe.getTile();
                local d = origin.getDistanceTo(ft);
                if (d < sk.getMinRange() || d > sk.getMaxRange() || !AI.isTileVisibleForAI(_actor, ft) || !sk.isUsableOn(ft))
                    continue;
                local fKey = "flyer_skill:" + sid + ":" + ft.ID;
                if (_failedKeys != null && (fKey in _failedKeys))
                    continue;
                local val = this.innateValue(_actor, sk, foe, true);
                if (val <= 0.0) continue;
                consider({
                    Mode = "flyer_skill", Key = fKey, Skill = sk, SkillID = sid,
                    Target = foe, TargetID = foe.getID(), TargetTile = ft, StepTile = null, LandingTile = null,
                    Plan = null, Score = scoreBase * val, Priority = "normal", PaidAP = sk.getActionPointCost()
                });
            }
        }
    }

    // External harassment must not bypass the forced melee turn either.
    if (!mustMelee) foreach (fn in this.CustomEvaluators)
    {
        local cOpt = fn(_behavior, _actor, _enemies, _failedKeys);
        consider(cOpt);
    }

    // 8. Approach / Obstacle-Vaulting (`F.executeFlyOver` or walk):
    // When `mustMelee` is true and no melee/pounce was reachable, MUST move closer (never retreat)!
    // When `best == null` on a normal turn, close distance to optimal pounce staging band (`3..5`) so solo flyer never idles at spawn.
    if (best == null && _enemies.len() > 0)
    {
        if (aloft)
        {
            local range = F.getBeastChargeRange(_actor);
            consider(this.findBestAirborneApproach(_behavior, _actor, _enemies, _failedKeys, {
                MustClose = mustMelee,
                IdealMin = mustMelee ? 1 : 3,
                IdealMax = mustMelee ? 1 : (range + 1),
                ReserveMountFat = 0
            }));
        }
        else if (mustMelee && curAP >= 2 && !_actor.getCurrentProperties().IsRooted)
        {
            // Grounded solo flyer under MustMelee: step closer toward nearest grounded enemy if vanilla pathing hesitated.
            local nearestFoe = null, minD = 99;
            foreach (foe in _enemies)
            {
                local d = origin.getDistanceTo(foe.getTile());
                if (d < minD)
                {
                    minD = d;
                    nearestFoe = foe;
                }
            }
            if (nearestFoe != null && minD > 1)
            {
                local bestStep = null, bestStepD = minD;
                foreach (entry in AI.collectReachable(_behavior, _actor, 4, origin, curAP, fatAvail))
                {
                    local nd = entry.Tile.getDistanceTo(nearestFoe.getTile());
                    if (nd < bestStepD)
                    {
                        local skey = "move_only:flight_approach:" + entry.Tile.ID;
                        if (_failedKeys == null || !(skey in _failedKeys))
                        {
                            bestStepD = nd;
                            bestStep = entry;
                        }
                    }
                }
                if (bestStep != null)
                    consider({
                        Mode = "move_only", Key = "move_only:flight_approach:" + bestStep.Tile.ID, Skill = null, SkillID = "move_flight_approach",
                        Target = null, TargetID = -1, TargetTile = bestStep.Tile, StepTile = bestStep.Tile, LandingTile = bestStep.Tile,
                        Plan = null, Score = scoreBase * 1.35, Priority = "anti_kite", PaidAP = bestStep.AP
                    });
            }
        }
    }

    return best;
};

// ───────────────────────── 9. P3/P4 Orc Shaman & Flamewing Wyvern Boss Built-In AI (§7.1 & §7.4 #3) ─────────────────────────

FAI.evaluateOrcShaman <- function( _behavior, _actor, _enemies, _failedKeys )
{
    local skills = _actor.getSkills();
    local findFirstSkill = function( _ids )
    {
        foreach (sid in _ids)
        {
            local sk = skills.getSkillByID(sid);
            if (sk != null)
                return sk;
        }
        return null;
    };
    local followSk = findFirstSkill(["actives.orc_shaman_ere_we_go", "actives.pale_orc_shaman_follow_me"]);
    local gazeSk = findFirstSkill(["actives.orc_shaman_totem_gaze", "actives.pale_orc_totem_gaze", "actives.pale_orc_shaman_totem_gaze"]);
    local crushSk = findFirstSkill(["actives.orc_shaman_skull_crack", "actives.pale_orc_skull_crush", "actives.pale_orc_shaman_skullcrush"]);
    if (followSk == null && gazeSk == null && crushSk == null)
        return null;

    local origin = _actor.getTile();
    local scoreBase = ::Const.AI.Behavior.Score.Attack;
    local best = null;
    local consider = function( _c )
    {
        if (_c != null && _c.Score > 0.0 && (best == null || _c.Score > best.Score))
            best = _c;
    };

    // 1. "跟我上！" (`pale_orc_shaman_follow_me`): prioritize covering wyvern flyers & orc frontline!
    if (followSk != null && !followSk.isHidden() && followSk.isUsable() && followSk.isAffordable())
    {
        local allies = AI.collectAllies(_actor);
        if (!followSk.isTargeted())
        {
            local nearbyAllies = 0, nearbyFlyers = 0;
            foreach (al in allies)
            {
                if (origin.getDistanceTo(al.getTile()) <= 4)
                {
                    ++nearbyAllies;
                    if (F.isFlyer(al))
                        ++nearbyFlyers;
                }
            }
            local fKey = "flyer_skill:" + followSk.getID() + ":" + origin.ID;
            if ((nearbyAllies >= 2 || nearbyFlyers >= 1) && (_failedKeys == null || !(fKey in _failedKeys)))
                consider({
                    Mode = "flyer_skill", Key = fKey, Skill = followSk, SkillID = followSk.getID(),
                    Target = null, TargetID = -1, TargetTile = origin, StepTile = null, LandingTile = null,
                    Plan = null, Score = scoreBase * (1.45 + nearbyFlyers * 0.20 + nearbyAllies * 0.10), Priority = "normal", PaidAP = followSk.getActionPointCost()
                });
        }
        else
        {
            local weights = {};
            foreach (al in allies) weights[al.getID()] <- this.cryWeight(_actor, al, _enemies);
            allies.push(_actor);
            foreach (al in allies)
            {
                local at = al.getTile();
                if (origin.getDistanceTo(at) > followSk.getMaxRange() || !AI.isTileVisibleForAI(_actor, at) || !followSk.isUsableOn(at))
                    continue;
                local cluster = 0.0;
                foreach (al2 in allies)
                    if (al2.getID() in weights && at.getDistanceTo(al2.getTile()) <= 1)
                        cluster += weights[al2.getID()];
                local fKey = "flyer_skill:" + followSk.getID() + ":" + at.ID;
                if (cluster >= 1.40 && (_failedKeys == null || !(fKey in _failedKeys)))
                    consider({
                        Mode = "flyer_skill", Key = fKey, Skill = followSk, SkillID = followSk.getID(),
                        Target = al, TargetID = al.getID(), TargetTile = at, StepTile = null, LandingTile = null,
                        Plan = null, Score = scoreBase * (0.85 + ::Math.minf(5.0, cluster) * 0.41), Priority = "normal", PaidAP = followSk.getActionPointCost()
                    });
            }
        }
    }

    // 2. "图腾凝视" (`pale_orc_shaman_totem_gaze`) & "碎颅咒" (`pale_orc_shaman_skullcrush`): snipe anti-air archers & heavy targets!
    foreach (spSk in [gazeSk, crushSk])
    {
        if (spSk == null || spSk.isHidden() || !spSk.isUsable() || !spSk.isAffordable())
            continue;
        local sid = spSk.getID();
        foreach (foe in _enemies)
        {
            if (!AI.isEntityValid(foe))
                continue;
            local ft = foe.getTile();
            local d = origin.getDistanceTo(ft);
            if (d < spSk.getMinRange() || d > spSk.getMaxRange() || !AI.isTileVisibleForAI(_actor, ft) || !spSk.isUsableOn(ft))
                continue;
            local sKey = "flyer_skill:" + sid + ":" + ft.ID;
            if (_failedKeys != null && (sKey in _failedKeys))
                continue;
            local val = this.shamanOffense(_actor, spSk, foe, spSk == crushSk);
            if (val <= 0.0) continue;
            consider({
                Mode = "flyer_skill", Key = sKey, Skill = spSk, SkillID = sid,
                Target = foe, TargetID = foe.getID(), TargetTile = ft, StepTile = null, LandingTile = null,
                Plan = null, Score = scoreBase * val, Priority = "normal", PaidAP = spSk.getActionPointCost()
            });
        }
    }
    if (best == null && gazeSk != null && gazeSk.getID() == "actives.orc_shaman_totem_gaze")
    {
        local reserve = gazeSk.isUsable() && gazeSk.isAffordable() ? gazeSk.getActionPointCost() : 0;
        best = this.shamanStep(_behavior, _actor, _enemies, _failedKeys, reserve);
    }
    return best;
};

// ───────────────────────── 10. Ground Unit Anti-Air Swap & `pale_pass_under` (§7.4 #4) ─────────────────────────

FAI.evaluateGroundPassUnderAndAntiAir <- function( _behavior, _actor, _enemies, _failedKeys )
{
    if (F.isAirborne(_actor) || F.isSoloFlyer(_actor) || !_actor.isPlacedOnMap())
        return null;
    if (!F.anyAirborne())
        return null;

    local origin = _actor.getTile();
    local scoreBase = ::Const.AI.Behavior.Score.Attack;
    local groundFoes = [], airFoes = [];
    foreach (foe in _enemies)
    {
        if (!AI.isEntityValid(foe))
            continue;
        if (F.isAirborne(foe))
            airFoes.push(foe);
        else
            groundFoes.push(foe);
    }

    // A. When ONLY Airborne enemies are visible and this ground unit holds only ground-melee skills, swap to Bag throwing/ranged/net!
    if (groundFoes.len() == 0 && airFoes.len() > 0 && !M.isMounted(_actor) && !this.hasEquippedAntiAirAction(_actor, airFoes))
    {
        local bagChoice = this.findBagAntiAirItem(_actor, airFoes);
        if (bagChoice != null)
        {
            local items = _actor.getItems();
            local curSlotItem = items.getItemAtSlot(bagChoice.Slot);
            local curOffItem = (bagChoice.Slot == ::Const.ItemSlot.Mainhand && bagChoice.Item.getBlockedSlotType() == ::Const.ItemSlot.Offhand)
                ? items.getItemAtSlot(::Const.ItemSlot.Offhand) : null;
            local toPay = [bagChoice.Item];
            if (curSlotItem != null && curSlotItem != -1)
                toPay.push(curSlotItem);
            if (curOffItem != null && curOffItem != -1)
                toPay.push(curOffItem);
            if (items.isActionAffordable(toPay))
            {
                local swKey = "swap_antiair:" + bagChoice.Item.getInstanceID();
                if (_failedKeys == null || !(swKey in _failedKeys))
                {
                    return {
                        Mode = "swap_antiair", Key = swKey, Skill = null, SkillID = "swap_antiair",
                        Target = null, TargetID = -1, TargetTile = origin, StepTile = null, LandingTile = null,
                        SwapItem = bagChoice.Item, SwapSlot = bagChoice.Slot, Plan = null,
                        Score = scoreBase * 1.90, Priority = "normal", PaidAP = AI.getItemSwitchAP(_actor)
                    };
                }
            }
        }
    }

    // B. `actives.pale_pass_under` (`从下方穿过`): when an adjacent airborne unit blocks our straight corridor toward a grounded enemy!
    if (groundFoes.len() > 0 && F.hasAdjacentAirborneUnit(_actor) && !_actor.getCurrentProperties().IsRooted)
    {
        local passSk = _actor.getSkills().getSkillByID(F.PassUnderID);
        if (passSk != null && !passSk.isHidden() && passSk.isUsable())
        {
            // Skip if already adjacent (same-layer) to a grounded enemy we want to hit in place.
            local alreadyInGroundMelee = false;
            foreach (gf in groundFoes)
                if (origin.getDistanceTo(gf.getTile()) == 1 && ::Math.abs(gf.getTile().Level - origin.Level) <= 1)
                {
                    alreadyInGroundMelee = true;
                    break;
                }

            if (!alreadyInGroundMelee)
            {
                local nearestGF = null, curBestDist = 99;
                foreach (gf in groundFoes)
                {
                    local d = origin.getDistanceTo(gf.getTile());
                    if (d < curBestDist)
                    {
                        curBestDist = d;
                        nearestGF = gf;
                    }
                }
                if (nearestGF != null)
                {
                    local gfTile = nearestGF.getTile();
                    local nav = ::Tactical.getNavigator();
                    local navSettings = AI.buildNavSettings(_actor);
                    local detourTiles = 99;
                    if (nav.findPath(origin, gfTile, navSettings, 1))
                    {
                        local pathCost = nav.getCostForPath(_actor, navSettings, 99, 999);
                        detourTiles = pathCost.Tiles + 1; // +1 because findPath stopped at distance 1
                    }

                    local bestPass = null;
                    for (local dir = 0; dir < 6; ++dir)
                    {
                        local cur = origin;
                        for (local step = 2; step <= 3; ++step)
                        {
                            if (!cur.hasNextTile(dir))
                                break;
                            cur = (step == 2) ? origin.getNextTile(dir) : cur;
                            if (step == 2)
                            {
                                if (!cur.hasNextTile(dir))
                                    break;
                                cur = cur.getNextTile(dir);
                            }
                            else
                            {
                                cur = cur.getNextTile(dir);
                            }
                            if (cur.IsOccupiedByActor || !AI.isTileVisibleForAI(_actor, cur))
                                continue;
                            local pPlan = F.getPassUnderPlan(_actor, cur);
                            if (!pPlan.Valid || pPlan.DestTile == null || pPlan.DestTile.ID != cur.ID || !passSk.isUsableOn(cur))
                                continue;
                            if (pPlan.AP > _actor.getActionPoints() || (_actor.getFatigue() + pPlan.Fatigue) > _actor.getFatigueMax())
                                continue;
                            if (pPlan.MountFatigue > 0 && M.getMountFatigueAvailable(_actor) < pPlan.MountFatigue)
                                continue;

                            local pKey = "pass_under:" + F.PassUnderID + ":" + cur.ID;
                            if (_failedKeys != null && (pKey in _failedKeys))
                                continue;

                            local newDist = cur.getDistanceTo(gfTile);
                            // Require passing under to strictly reduce distance AND beat walking around the blocker by >= 2 tiles (or choke completely blocked!).
                            local totalViaPass = step + newDist;
                            if (newDist < curBestDist && (detourTiles >= 99 || detourTiles >= totalViaPass + 1))
                            {
                                local val = 1.25 + (curBestDist - newDist) * 0.25 + (newDist == 1 && (_actor.getActionPoints() - pPlan.AP) >= 4 ? 0.40 : 0.0);
                                local sc = scoreBase * val;
                                if (bestPass == null || sc > bestPass.Score)
                                {
                                    bestPass = {
                                        Mode = "pass_under", Key = pKey, Skill = passSk, SkillID = F.PassUnderID,
                                        Target = null, TargetID = -1, TargetTile = cur, StepTile = cur, LandingTile = cur,
                                        Plan = pPlan, Score = sc, Priority = "normal", PaidAP = pPlan.AP
                                    };
                                }
                            }
                        }
                    }
                    if (bestPass != null)
                        return bestPass;
                }
            }
        }
    }

    return null;
};

// ───────────────────────── 11. Hook `M.AI.evaluateActor` & `ai_pale_mounted_charge` ─────────────────────────

local origEvaluateActor = AI.evaluateActor;
AI.evaluateActor = function( _behavior, _entity, _failedKeys = null )
{
    local actor = this.unwrap(_entity);
    if (!this.isEntityValid(actor)) return null;
    // A ground caster's spells and the beasts' run-up are not flight actions.
    local flyingRules=F.isEnabled(), shaman=actor.getSkills().hasSkill("actives.orc_shaman_skull_crack");
    local frontier="FH" in S && "rushStep" in S.FH && actor.getFlags().has("FH_ProfileApplied");
    if (!flyingRules && !shaman && !frontier)
        return origEvaluateActor.call(this, _behavior, _entity, _failedKeys);

    if (actor.getMoraleState() == ::Const.MoraleState.Fleeing || ::Tactical.State.isAutoRetreat())
        return null;

    // 1. Head-stunned flying rider aloft (`pale_rider_stunned_aloft` sets IsStunned = true outside `agent.think`).
    if (actor.getSkills().hasSkill(F.RiderStunnedAloftID))
    {
        local enemies = this.collectVisibleEnemies(_behavior, actor);
        this.openCache(_behavior, actor, enemies);
        local ret = null, err = null;
        try { ret = FAI.evaluateHeadStunnedRider(_behavior, actor, enemies, _failedKeys); }
        catch (e) { err = e; }
        this.closeCache();
        if (err != null)
            throw err;
        return ret;
    }

    if (actor.getCurrentProperties().IsStunned)
        return null;

    // 2. Wild / Tamed / Soulbound Solo Flyers.
    if (flyingRules && F.isSoloFlyer(actor))
    {
        local enemies = this.collectVisibleEnemies(_behavior, actor);
        if (enemies.len() == 0)
            enemies = this.collectKnownEnemies(_behavior, actor, []);
        this.openCache(_behavior, actor, enemies);
        local ret = null, err = null;
        try { ret = FAI.evaluateSoloFlyer(_behavior, actor, enemies, _failedKeys); }
        catch (e) { err = e; }
        this.closeCache();
        if (err != null)
            throw err;
        return ret;
    }

    // 3. Reuse the current Plan A survey across the ground and flight
    // evaluators. Ground choices still receive visible enemies only.
    local view = AI.PlanA.controls(actor) ? {} : null;
    local baseGroundOpt = origEvaluateActor.call(this, _behavior, _entity, _failedKeys, view);
    local enemies = view != null && "Visible" in view ? view.Visible : this.collectVisibleEnemies(_behavior, actor);
    local shared = view != null && "Cache" in view ? view.Cache : null;
    if (frontier && enemies.len()>0 && (baseGroundOpt==null || baseGroundOpt.Priority=="normal"))
    {
        local step=actor.ClassName=="orc_crimson_chanter"?S.FH.chanterStep(_behavior,actor,enemies,_failedKeys)
            :actor.ClassName=="orc_feral_boar_reaver"?S.FH.reaverStep(_behavior,actor,enemies,_failedKeys)
            :S.FH.rushStep(_behavior,actor,enemies,_failedKeys);
        if (step==null) step=S.FH.heavyWait(actor,enemies,_failedKeys);
        if (step!=null && (baseGroundOpt==null || step.Score>baseGroundOpt.Score)) baseGroundOpt=step;
    }
    if (!flyingRules && !shaman) return baseGroundOpt;
    if (flyingRules && F.isFlyingRider(actor))
    {
        local baseOpt = baseGroundOpt;
        local role = view != null && "Role" in view ? view.Role : this.getRoleProfile(actor);
        if (enemies.len() == 0)
            enemies = shared != null ? shared.Enemies : this.collectKnownEnemies(_behavior, actor, []);
        if (shared != null) this.Cache = shared;
        else this.openCache(_behavior, actor, enemies);
        local merged = null, err = null;
        try
        {
            merged = FAI.evaluateFlyingRiderFlightLayer(_behavior, actor, role, baseOpt, enemies, _failedKeys);
            if (shaman && (merged==null || merged.Priority!="anti_forced_landing"))
            {
                local cast=FAI.evaluateOrcShaman(_behavior,actor,enemies,_failedKeys);
                if (cast!=null && cast.Mode=="flyer_skill" && (merged==null || cast.Score>merged.Score
                    || role.Caster!=null && AI.Casters.spell(cast.SkillID) && M.countAdjacentEnemies(actor)==0)) merged=cast;
            }
        }
        catch (e) { err = e; }
        this.closeCache();
        if (err != null)
            throw err;
        return merged;
    }

    // 4. Ground Units (including Orc Shaman spells, `pale_pass_under`, and bag anti-air swap even when `M.Battle.HasRiders == false`!).
    local extraOpt = null;
    // Raised and coffin greenskins can spawn on foot or be assigned a ground mount.
    // Keep their original role while using only the skills and items actually present.
    local hunter = FAI.isSkyHunter(actor) || FAI.isBatArcher(actor);
    if (hunter && (baseGroundOpt == null || (baseGroundOpt.Priority != "mentor_emergency" && baseGroundOpt.Priority != "mentor_intercept")))
    {
        local role = view != null && "Role" in view ? view.Role : this.getRoleProfile(actor);
        local hunt = FAI.skyHunt(_behavior, actor, role, enemies, _failedKeys, baseGroundOpt);
        if (hunt != null)
        {
            hunt.Priority = "sky_hunt";
            hunt.Score = ::Math.maxf(hunt.Score, ::Const.AI.Behavior.Score.Attack * 2.0);
            return hunt;
        }
    }
    if (enemies.len() > 0)
    {
        if (shared != null) this.Cache = shared;
        else this.openCache(_behavior, actor, enemies);
        try
        {
            local net = FAI.counterNet(actor, enemies, _failedKeys);
            if (view != null && !hunter && net == null && (baseGroundOpt == null
                || (baseGroundOpt.Priority != "mentor_emergency" && baseGroundOpt.Priority != "mentor_intercept")))
                net = AI.PlanA.netStep(_behavior, actor, enemies, _failedKeys);
            local shamanOpt = FAI.evaluateOrcShaman(_behavior, actor, enemies, _failedKeys);
            local groundAirOpt = flyingRules ? FAI.evaluateGroundPassUnderAndAntiAir(_behavior, actor, enemies, _failedKeys) : null;
            if (shamanOpt != null && (groundAirOpt == null || shamanOpt.Score >= groundAirOpt.Score))
                extraOpt = shamanOpt;
            else
                extraOpt = groundAirOpt;
            if (net != null && (extraOpt == null || net.Score > extraOpt.Score)) extraOpt = net;
        }
        catch (eG)
        {
            this.closeCache();
            throw eG;
        }
        this.closeCache();
    }
    if (extraOpt!=null && shaman && M.isMounted(actor) && AI.Casters.spell(extraOpt.SkillID) && M.countAdjacentEnemies(actor)==0
        && (baseGroundOpt==null || baseGroundOpt.Priority!="caster_emergency")) return extraOpt;
    if (extraOpt != null && (baseGroundOpt == null || extraOpt.Score > baseGroundOpt.Score))
        return extraOpt;
    return baseGroundOpt;
};

mod.hook("scripts/ai/tactical/behaviors/ai_pale_mounted_charge", function(q)
{
    q.m.SwapSlot <- ::Const.ItemSlot.Mainhand;

    q.onEvaluate = @(__original) function( _entity )
    {
        this.m.SwapSlot = ::Const.ItemSlot.Mainhand;
        local score = __original(_entity);
        if (score <= 0)
            return score;

        // Route new flight move/swap phases cleanly after base `onEvaluate` populates `this.m.Mode`.
        if (this.m.Mode == "move_beast_charge")
            this.m.Phase = "move";
        else if (this.m.Mode == "swap_antiair")
        {
            this.m.Phase = "swap_antiair";
            if (this.m.SwapItem != null && this.m.SwapItem.getSlotType() == ::Const.ItemSlot.Offhand)
                this.m.SwapSlot = ::Const.ItemSlot.Offhand;
        }
        return score;
    };

    q.revalidateBeforeUse = @(__original) function( _entity )
    {
        local mode = this.m.Mode;
        if (mode == null || (!F.isEnabled() && mode!="flyer_skill" && mode!="counter_net"))
            return __original(_entity);

        // Allow airborne `wheel_about` (with Level diff up to 3) & all dedicated flight modes.
        if (mode == "wheel_about" && F.isAirborne(_entity))
        {
            if (AI.isNavigating() || _entity.getCurrentProperties().IsRooted || _entity.getCurrentProperties().IsStunned)
                return false;
            local tile = this.m.TargetTile;
            local skill = _entity.getSkills().getSkillByID(M.WheelID);
            if (tile == null || skill == null || skill.isHidden() || !skill.isUsable() || !skill.isAffordable() || M.getSkillBlock(skill) != null)
                return false;
            if (!F.canHoverAt(tile) || tile.hasZoneOfControlOtherThan(_entity.getAlliedFactions()) || !AI.isTileVisibleForAI(_entity, tile) || !skill.isUsableOn(tile))
                return false;
            this.m.Skill = skill;
            return true;
        }

        // Allow `strike` for solo flyers (`!M.isMounted(_entity)`).
        if (mode == "strike" && F.isSoloFlyer(_entity))
        {
            if (AI.isNavigating() || _entity.getCurrentProperties().IsStunned)
                return false;
            local tile = this.m.TargetTile;
            local skill = this.m.SkillID != "" ? _entity.getSkills().getSkillByID(this.m.SkillID) : this.m.Skill;
            if (tile == null || !tile.IsOccupiedByActor || skill == null || skill.isHidden() || !skill.isUsable() || !skill.isAffordable())
                return false;
            if (F.getSkillBlock(skill) != null || !AI.isTileVisibleForAI(_entity, tile) || !skill.isUsableOn(tile))
                return false;
            local tgt = AI.unwrap(tile.getEntity());
            if (!AI.isEntityValid(tgt) || tgt.getID() != this.m.TargetID || tgt.isAlliedWith(_entity))
                return false;
            if (skill.getID() == "actives.pale_flamewing_tail" && FAI.areaValue(_entity, skill, tgt) < 2)
                return false;
            this.m.Skill = skill;
            return true;
        }

        if (!(mode in FAI.FlightDirectUseModes))
            return __original(_entity);

        if (!AI.isEntityValid(_entity) || AI.isNavigating())
            return false;
        local riderStunAloft = _entity.getSkills().hasSkill(F.RiderStunnedAloftID);
        if (_entity.getCurrentProperties().IsStunned && !(riderStunAloft && (this.m.SkillID in F.MountInnateSkills)))
            return false;

        local tile = this.m.TargetTile;
        if (tile == null)
            return false;
        local skill = this.m.SkillID != "" ? _entity.getSkills().getSkillByID(this.m.SkillID) : this.m.Skill;
        if (skill == null || skill.isHidden() || !skill.isUsable() || !skill.isAffordable())
            return false;
        if (M.getSkillBlock(skill) != null || F.getSkillBlock(skill) != null)
            return false;
        if (tile.ID != _entity.getTile().ID && !AI.isTileVisibleForAI(_entity, tile))
            return false;

        if (mode == "beast_charge")
        {
            if (!F.isSoloFlyer(_entity) || _entity.getCurrentProperties().IsRooted || F.getBeastChargeBlock(_entity) != null)
                return false;
            if (!tile.IsOccupiedByActor)
                return false;
            local tgt = AI.unwrap(tile.getEntity());
            if (!AI.isEntityValid(tgt) || tgt.getID() != this.m.TargetID || tgt.isAlliedWith(_entity))
                return false;
            local plans = F.planBeastCharge(_entity, tile, _entity.getTile());
            if (plans.len() == 0)
                return false;
            local chosen = plans[0];
            if (this.m.LandingTile != null)
            {
                foreach (pl in plans)
                    if (pl.Landing.ID == this.m.LandingTile.ID)
                    {
                        chosen = pl;
                        break;
                    }
            }
            this.m.LandingTile = chosen.Landing;
            try { skill.m.PreferredLanding = chosen.Landing.ID; } catch (ePL) {}
            if (!skill.isUsableOn(tile))
            {
                try { skill.m.PreferredLanding = null; } catch (ePL2) {}
                return false;
            }
            this.m.Skill = skill;
            return true;
        }

        if (mode == "fly_over")
        {
            if (!F.canHoverAt(tile) || !skill.isUsableOn(tile))
                return false;
            this.m.Skill = skill;
            return true;
        }

        if (mode == "pass_under")
        {
            if (!tile.IsEmpty || !skill.isUsableOn(tile))
                return false;
            this.m.Skill = skill;
            return true;
        }

        if (mode == "take_off" || mode == "wing_buffet" || mode == "land")
        {
            local selfTile = _entity.getTile();
            this.m.TargetTile = selfTile;
            if (!skill.isUsableOn(selfTile))
                return false;
            this.m.Skill = skill;
            return true;
        }

        if (mode == "vulture_scavenge")
        {
            if (!F.tileHasConsumableCorpse(tile) || !skill.isUsableOn(tile))
                return false;
            this.m.Skill = skill;
            return true;
        }

        if (mode == "counter_net")
        {
            if (!tile.IsOccupiedByActor || !skill.isUsableOn(tile)) return false;
            local foe = AI.unwrap(tile.getEntity());
            if (!AI.isEntityValid(foe) || foe.getID() != this.m.TargetID || foe.isAlliedWith(_entity)
                || foe.getCurrentProperties().IsRooted || M.getNetBlock(foe) != null || F.getNetHitchance(_entity, foe, skill) < 20)
                return false;
            this.m.Skill = skill;
            return true;
        }
        if (mode == "eagle_mark" || mode == "flyer_skill")
        {
            if (skill.isTargeted())
            {
                if (skill.getID() == "actives.pale_mount_bone_dragon_breath" && AI.PlanA.controls(_entity)
                    && ((this.m.TargetID < 0 && !tile.IsEmpty) || AI.PlanA.boneCone(_entity, skill, tile) <= 0.0))
                    return false;
                if (skill.getID() == "actives.pale_flamewing_breath"
                    && (FAI.flameCone(_entity, skill, _entity.getTile(), tile) <= 0.0 || (this.m.TargetID < 0 && !tile.IsEmpty))) return false;
                if (this.m.TargetID >= 0)
                {
                    if (!tile.IsOccupiedByActor)
                        return false;
                    local tgt = AI.unwrap(tile.getEntity());
                    if (!AI.isEntityValid(tgt) || tgt.getID() != this.m.TargetID)
                        return false;
                    if (skill.getID() == "actives.pale_mount_bone_dragon_breath"
                        && FAI.areaValue(_entity, skill, tgt) == 0)
                        return false;
                }
                if (!skill.isUsableOn(tile))
                    return false;
            }
            this.m.Skill = skill;
            return true;
        }

        return __original(_entity);
    };

    q.onExecute = @(__original) function( _entity )
    {
        if (!F.isEnabled() || !AI.isEntityValid(_entity) || this.m.Mode == null)
            return __original(_entity);

        local nav = ::Tactical.getNavigator();

        // Wait until BOTH TacticalNavigator travel/teleport AND container busy lock (e.g. beast_charge) settle!
        if (this.m.Phase == "arrived")
        {
            local busy = false;
            try { busy = _entity.getSkills().isBusy(); } catch (eB) { busy = false; }
            if ((nav.IsTravelling || busy) && ++this.m.WaitTicks <= 180)
                return false;
            return __original(_entity);
        }

        // Bag anti-air weapon / net swap for ground melee units when only airborne enemies remain.
        if (this.m.Phase == "swap_antiair" && this.m.Mode == "swap_antiair")
        {
            if (nav.IsTravelling)
            {
                if (++this.m.WaitTicks > 180)
                    return this.abortAndFinish();
                return false;
            }
            local swap = this.m.SwapItem;
            local slot = this.m.SwapSlot;
            local items = _entity.getItems();
            if (swap == null || ::MSU.isNull(swap) || items == null)
                return this.abortAndFinish();
            local bag = items.getAllItemsAtSlot(::Const.ItemSlot.Bag);
            if (bag == null || bag.find(swap) == null)
                return this.abortAndFinish();
            local curEquipped = items.getItemAtSlot(slot);
            // For the net loadout the freed bag slot holds the pike until the throw is resolved.
            if (this.m.Priority == "sky_hunt")
            {
                if (curEquipped != null || !FAI.isSkyHunter(_entity) || swap.getSlotType() != slot)
                    return this.abortAndFinish();
                local main = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
                if (slot == ::Const.ItemSlot.Offhand && main != null && main.getBlockedSlotType() == ::Const.ItemSlot.Offhand)
                {
                    if (main.getID() != "weapon.goblin_pike") return this.abortAndFinish();
                    curEquipped = main;
                }
            }
            local curOffEquipped = (slot == ::Const.ItemSlot.Mainhand && swap.getBlockedSlotType() == ::Const.ItemSlot.Offhand)
                ? items.getItemAtSlot(::Const.ItemSlot.Offhand) : null;
            if (curEquipped != null && curEquipped != -1 && curOffEquipped != null && curOffEquipped != -1 && !items.hasEmptySlot(::Const.ItemSlot.Bag))
                return this.abortAndFinish();
            local toPay = [swap];
            if (curEquipped != null && curEquipped != -1)
                toPay.push(curEquipped);
            if (curOffEquipped != null && curOffEquipped != -1)
                toPay.push(curOffEquipped);
            if (!items.isActionAffordable(toPay))
                return this.abortAndFinish();

            items.payForAction(toPay);
            if (curEquipped != null && curEquipped != -1)
                items.unequip(curEquipped);
            if (curOffEquipped != null && curOffEquipped != -1)
                items.unequip(curOffEquipped);
            items.removeFromBag(swap);
            local cond = swap.getCondition();
            items.equip(swap);
            if (cond > 0 && !_entity.isPlayerControlled())
            {
                try { swap.setCondition(cond); } catch (eC) {}
            }
            if (this.m.Priority == "sky_hunt" && !::MSU.isEqual(items.getItemAtSlot(slot), swap))
            {
                if (curEquipped != null) items.equip(curEquipped);
                items.addToBag(swap);
                _entity.getSkills().update();
                return this.abortAndFinish();
            }
            if (curEquipped != null && curEquipped != -1 && items.hasEmptySlot(::Const.ItemSlot.Bag))
                items.addToBag(curEquipped);
            if (curOffEquipped != null && curOffEquipped != -1 && items.hasEmptySlot(::Const.ItemSlot.Bag))
                items.addToBag(curOffEquipped);

            _entity.getSkills().update();
            _entity.setDirty(true);
            ++this.m.TurnActions;
            local ag = this.getAgent();
            if (ag != null && !::MSU.isNull(ag))
            {
                if (!_entity.isHiddenToPlayer())
                    ag.declareAction();
                ag.declareEvaluationDelay(200);
            }
            this.resetPlan();
            return true;
        }

        // Handle `move_beast_charge` step phase -> transitions into `beast_charge` use phase after navigator settles!
        if (this.m.Phase == "move" && this.m.Mode == "move_beast_charge")
        {
            if (!this.m.IsMoving)
            {
                if (nav.IsTravelling)
                {
                    if (++this.m.WaitTicks > 180)
                        return this.abortAndFinish();
                    return false;
                }
                if (++this.m.PhaseSteps > 6)
                    return this.abortAndFinish();
                local dest = this.m.StepTile, origin = _entity.getTile(), cTile = this.m.TargetTile;
                if (dest == null || !dest.IsEmpty || dest.ID == origin.ID || _entity.getCurrentProperties().IsRooted || _entity.getCurrentProperties().IsStunned)
                    return this.abortAndFinish();
                if (cTile == null || !cTile.IsOccupiedByActor || !AI.isTileVisibleForAI(_entity, cTile) || F.getBeastChargeBlock(_entity) != null)
                    return this.abortAndFinish();
                local settings = AI.buildNavSettings(_entity);
                if (!nav.findPath(origin, dest, settings, 0))
                    return this.abortAndFinish();
                local cost = nav.getCostForPath(_entity, settings, _entity.getActionPoints(), _entity.getFatigueMax() - _entity.getFatigue());
                if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.Tiles < 1)
                    return this.abortAndFinish();

                this.m.StartTileID = origin.ID;
                this.m.MoveStartTime = ::Time.getExactTime();
                this.m.IsMoving = true;
                this.m.WaitTicks = 0;
                return false;
            }
            if (nav.travel(_entity, _entity.getActionPoints(), _entity.getFatigueMax() - _entity.getFatigue()))
            {
                if (::Time.getExactTime() - this.m.MoveStartTime > 10.0)
                    return this.abortAndFinish();
                return false;
            }
            this.m.IsMoving = false;
            if (!AI.isEntityValid(_entity))
            {
                this.resetPlan();
                return true;
            }
            if (_entity.getTile().ID == this.m.StartTileID)
                return this.abortAndFinish();

            this.m.Mode = "beast_charge";
            this.m.Phase = "use";
            this.m.IsFirstExecuted = false;
            this.m.WaitTicks = 0;
            return false;
        }

        // For teleporting skills (`fly_over`, `pass_under`, `beast_charge`), run `__original(_entity)` and if it just executed,
        // wait in `Phase = "arrived"` until `nav.IsTravelling == false` and `!isBusy()`!
        local wasTeleportSkill = this.m.Phase == "use" && (this.m.Mode in FAI.FlightMoveWaitModes);
        local prevActions = this.m.TurnActions;
        local done = __original(_entity);
        if (done && wasTeleportSkill && this.m.TurnActions > prevActions && AI.isEntityValid(_entity))
        {
            local busyNow = false;
            try { busyNow = _entity.getSkills().isBusy(); } catch (eB2) { busyNow = false; }
            if (nav.IsTravelling || busyNow)
            {
                --this.m.TurnActions; // `Phase = "arrived"` increments `TurnActions` once settled!
                this.m.Mode = "move_only";
                this.m.Phase = "arrived";
                this.m.WaitTicks = 0;
                return false;
            }
        }
        return done;
    };
});

// ───────────────────────── 12. Anti-Air Target Weighting & Ground Anti-Stall Hooks (§7.4 #4) ─────────────────────────

mod.hook("scripts/ai/tactical/behavior", function(q)
{
    q.queryTargetValue = @(__original) function( _entity, _target, _skill = null )
    {
        if (!F.isEnabled() || !F.anyAirborne())
            return __original(_entity, _target, _skill);

        local actor = unwrap(_entity);
        local target = unwrap(_target);
        if (actor == null || target == null)
            return __original(_entity, _target, _skill);

        local userAir = F.isAirborne(actor);
        local targetAir = F.isAirborne(target);

        if (_skill != null)
        {
            local sid = _skill.getID();

            // Hard Giant Net Immunity (`baseReach >= 9`) & Spectral Net Block: NEVER evaluate nets/webs on immune flyers!
            if (sid == "actives.throw_net" || sid == "actives.rf_net_pull" || sid == AI.SkillIDs.Web)
            {
                if (F.isGiantNetImmune(target) || M.getNetBlock(target) != null)
                    return 0.0;
            }

            // Hard Layer Filter: skills that cannot cross layers return 0.0 against cross-layer targets
            // (except during scoped air-to-ground dive arrival target valuation!).
            if (userAir != targetAir)
            {
                local rule = F.classifySkill(_skill);
                local allowPostDiveEval = FAI.AllowAirToGroundMeleeTargetEval > 0 && userAir && !targetAir && rule == "same_layer";
                if (!allowPostDiveEval && (rule == "same_layer" || rule == "ground_only"))
                    return 0.0;
            }
        }

        local score = __original(_entity, _target, _skill);
        if (score <= 0.0)
            return score;

        if (_skill!=null && _skill.isAttack() && _skill.isRanged() && actor.getFlags().has("FH_Boss"))
        {
            if (target.getSkills().hasSkill(F.EagleMarkedID) && actor.getSkills().hasSkill("effects.pale_fh_eagle_snipe"))
                score*=1.48;
            if (target.getHitpoints()<=35 && !target.isTurnDone()) score*=1.22;
            if (target.getMoraleState()==::Const.MoraleState.Fleeing) score*=0.65;
        }
        // 1. Net / Spider Web Anti-Air Priority: crashing an airborne flyer deals 50% Full pierce damage + grounded root!
        if (_skill != null && targetAir)
        {
            local sid = _skill.getID();
            if (sid == "actives.throw_net" || sid == AI.SkillIDs.Web)
            {
                local netHit = F.getNetHitchance(actor, target, _skill);
                if (netHit < 20)
                    return score * 0.25;
                score *= 1.65 * ::Math.minf(1.20, netHit / 60.0);
                local tfState = F.getState(target);
                if (tfState != null && tfState.MarkedTargetID != null)
                    score *= 1.25;
                else if (FAI.canFlyerThreatenTile(target, actor.getTile(), target.isTurnDone()))
                    score *= 1.15;
                return score;
            }
        }

        // 2. Ranged Weapon & Flaming Arrows Anti-Air Priority (-20 RDef, 0 cover, Wingspan Exposure, Eagle Mark / Flammable focus).
        if (_skill != null && targetAir && _skill.isAttack() && _skill.isRanged())
        {
            score *= 1.28;
            local tfState = F.getState(target);
            if (tfState != null && tfState.MarkedTargetID != null)
                score *= 1.30; // Knock down / cripple Eagle Mark maintainers first!

            if (!F.hasWingInjury(target))
            {
                local tmState = M.getState(target);
                if (tmState != null && tmState.Riding && tmState.Record.DurMax > 0)
                {
                    local durPct = tmState.Record.Dur * 1.0 / tmState.Record.DurMax;
                    if (durPct <= 0.58)
                        score *= 1.22; // Push flying mount into <=35% Wing Injury or destruction fall!
                }
                else if (F.isSoloFlyer(target) && target.getHitpointsPct() <= 0.52)
                {
                    score *= 1.22; // Push solo flyer into <=30% Wing Injury!
                }
            }

            if ("FireAI" in S && S.FireAI != null && S.FireAI.isFireSkill(_skill))
            {
                local tmState = M.getState(target);
                local flammable = (tmState != null && tmState.Riding && tmState.Mount.FireLossMult > 1.0) || target.getFlags().has("undead");
                if (flammable)
                    score *= 1.25;
            }
            return score;
        }

        // 3. Ground melee `ai_engage_melee` target query (`_skill == null`): heavily down-weight unreachable Airborne targets!
        if (_skill == null && !userAir && targetAir && !actor.isArmedWithRangedWeapon())
        {
            return score * 0.04;
        }

        return score;
    };
});

// Double belt-and-suspenders guard on `ai_attack_throw_net`: never finalize a `Reach >= 9` giant-net-immune target.
mod.hook("scripts/ai/tactical/behaviors/ai_attack_throw_net", function(q)
{
    q.evaluate = @(__original) function( _entity )
    {
        local done = __original(_entity);
        if (done && this.m.Score > 0 && F.isEnabled())
        {
            local tgtTile = null;
            try { tgtTile = this.m.TargetTile; } catch (e0) { tgtTile = null; }
            if (tgtTile != null && tgtTile.IsOccupiedByActor)
            {
                local tgt = unwrap(tgtTile.getEntity());
                if (tgt != null && (F.isGiantNetImmune(tgt) || M.getNetBlock(tgt) != null
                        || (AI.PlanA.controls(_entity) && F.isAirborne(tgt)
                            && (F.getNetHitchance(_entity, tgt) < 20 || AI.PlanA.netFactor(_entity, tgt) <= 0))))
                {
                    try { this.m.TargetTile = null; } catch (e1) {}
                    try { this.m.Skill = null; } catch (e2) {}
                    try { this.m.SelectedSkill = null; } catch (e3) {}
                    this.m.Score = 0;
                }
            }
        }
        return done;
    };
});

// Prevent ground melee units from stalling/oscillating beneath untouchable flyers when ONLY Airborne enemies remain,
// and prevent airborne solo flyers from using vanilla ground `ai_engage_melee` to hover uselessly without attacking!
mod.hook("scripts/ai/tactical/behaviors/ai_engage_melee", function(q)
{
    q.evaluate = @(__original) function( _entity )
    {
        if (!F.isEnabled() || !F.anyAirborne())
            return __original(_entity);

        local actor = unwrap(_entity);
        if (!AI.isEntityValid(actor))
            return __original(_entity);

        local ag = this.getAgent();
        if (ag != null)
        {
            local userAir = F.isAirborne(actor);
            if (!userAir && !actor.isArmedWithRangedWeapon())
            {
                local anyGroundFoe = false;
                local anyAirFoe = false;
                foreach (op in ag.getKnownOpponents())
                {
                    local foe = unwrap(op.Actor);
                    if (!AI.isEntityValid(foe) || foe.isAlliedWith(actor) || !AI.mayTrackCurrentOpponent(actor, foe) || !foe.isAttackable())
                        continue;
                    if (F.isAirborne(foe))
                        anyAirFoe = true;
                    else
                        anyGroundFoe = true;
                }
                if (anyAirFoe && !anyGroundFoe)
                {
                    // Zero ground enemies left: stand ground (or swap bag ranged / raise spearwall / shieldwall / finish turn cleanly)!
                    try { this.m.Thread = null; } catch (e0) {}
                    try { this.m.TargetTile = null; } catch (e1) {}
                    this.m.Score = 0;
                    return true;
                }
            }
            else if (userAir && (F.isSoloFlyer(actor) || (F.isFlyingRider(actor) && !actor.isArmedWithRangedWeapon())))
            {
                // Airborne melee flyers/riders navigate via `PaleMountedCharge` (`fly_over` / `charge` / `beast_charge` / `land` / `move_flight_approach`),
                // preventing vanilla `ai_engage_melee` from walking to distance 1 in mid-air above a grounded enemy (where cross-layer melee & MinRange 2 dive are both blocked)!
                local anyAirFoe = false;
                foreach (op in ag.getKnownOpponents())
                {
                    local foe = unwrap(op.Actor);
                    if (AI.isEntityValid(foe) && !foe.isAlliedWith(actor) && AI.mayTrackCurrentOpponent(actor, foe) && F.isAirborne(foe))
                    {
                        anyAirFoe = true;
                        break;
                    }
                }
                if (!anyAirFoe)
                {
                    try { this.m.Thread = null; } catch (e2) {}
                    try { this.m.TargetTile = null; } catch (e3) {}
                    this.m.Score = 0;
                    return true;
                }
            }
        }

        return __original(_entity);
    };
});

// Prevent `ai_switchto_melee` from swapping away a ranged/throwing weapon when ONLY Airborne enemies remain
// or when an overhead Airborne enemy hovers on an adjacent hex without any same-layer melee threat!
hookIfExists("scripts/ai/tactical/behaviors/ai_switchto_melee", function(q)
{
    q.onEvaluate = @(__original) function( _entity )
    {
        if (!F.isEnabled() || !F.anyAirborne())
            return __original(_entity);
        local actor = unwrap(_entity);
        if (!AI.isEntityValid(actor) || F.isAirborne(actor))
            return __original(_entity);

        local ag = this.getAgent();
        if (ag != null && actor.isArmedWithRangedWeapon())
        {
            local anyGroundFoe = false;
            local anyAirFoe = false;
            foreach (op in ag.getKnownOpponents())
            {
                local foe = unwrap(op.Actor);
                if (!AI.isEntityValid(foe) || foe.isAlliedWith(actor) || !AI.mayTrackCurrentOpponent(actor, foe) || !foe.isAttackable())
                    continue;
                if (F.isAirborne(foe))
                    anyAirFoe = true;
                else
                    anyGroundFoe = true;
            }
            if (anyAirFoe && !anyGroundFoe)
                return ::Const.AI.Behavior.Score.Zero;
        }

        // Hide cross-layer neighbors so an overhead airborne unit at distance 1 does not trigger panic switch-to-melee.
        local myTile = actor.getTile();
        local hidden = [];
        for (local d = 0; d < 6; ++d)
        {
            if (!myTile.hasNextTile(d))
                continue;
            local nt = myTile.getNextTile(d);
            if (nt.IsOccupiedByActor && F.isAirborne(nt.getEntity()))
                hidden.push(nt.ID);
        }
        if (hidden.len() == 0)
            return __original(_entity);
        local added = [];
        foreach (tid in hidden)
        {
            if (!(tid in F.HiddenOccupiedTiles))
            {
                F.HiddenOccupiedTiles[tid] <- true;
                added.push(tid);
            }
        }
        local ret = ::Const.AI.Behavior.Score.Zero;
        try { ret = __original(_entity); }
        catch (e)
        {
            foreach (tid in added)
                if (tid in F.HiddenOccupiedTiles)
                    delete F.HiddenOccupiedTiles[tid];
            throw e;
        }
        foreach (tid in added)
            if (tid in F.HiddenOccupiedTiles)
                delete F.HiddenOccupiedTiles[tid];
        return ret;
    };
});

// Boost Spearwall & Shieldwall for ground melee defenders facing dive-capable airborne flyers (especially when only airborne foes remain).
mod.hook("scripts/ai/tactical/behaviors/ai_defend_spearwall", function(q)
{
    q.onEvaluate = @(__original) function( _entity )
    {
        if (!F.isEnabled() || !F.anyAirborne() || F.isAirborne(_entity) || M.isMounted(_entity))
            return __original(_entity);

        local score = __original(_entity);
        local actor = unwrap(_entity);
        if (!AI.isEntityValid(actor))
            return score;
        local spSk = actor.getSkills().getSkillByID("actives.spearwall");
        if (spSk == null || spSk.isHidden() || !spSk.isUsable() || !spSk.isAffordable() || actor.getSkills().hasSkill("effects.spearwall"))
            return score;

        local ag = this.getAgent();
        if (ag == null)
            return score;
        local myTile = actor.getTile();
        if (myTile.hasZoneOfControlOtherThan(actor.getAlliedFactions()))
            return score;

        local diveThreats = 0;
        foreach (op in ag.getKnownOpponents())
        {
            local foe = unwrap(op.Actor);
            if (!AI.isEntityValid(foe) || foe.isAlliedWith(actor) || !AI.mayTrackCurrentOpponent(actor, foe)
                || !F.isAirborne(foe) || foe.isArmedWithRangedWeapon())
                continue;
            if (AI.actsBeforeNextTurn(foe, actor) && FAI.canFlyerThreatenTile(foe, myTile, foe.isTurnDone()))
                ++diveThreats;
        }
        if (diveThreats > 0)
        {
            this.m.Skill = spSk;
            local baseSc = score > 0 ? score : (::Const.AI.Behavior.Score.Zero + 45.0);
            return baseSc * (1.15 + 0.20 * ::Math.min(3, diveThreats));
        }
        return score;
    };
});

hookIfExists("scripts/ai/tactical/behaviors/ai_defend_shieldwall", function(q)
{
    q.onEvaluate = @(__original) function( _entity )
    {
        local score = __original(_entity);
        if (!F.isEnabled() || !F.anyAirborne() || F.isAirborne(_entity))
            return score;
        local actor = unwrap(_entity);
        if (!AI.isEntityValid(actor) || actor.isArmedWithRangedWeapon())
            return score;
        local swSk = actor.getSkills().getSkillByID("actives.shieldwall");
        if (swSk == null || swSk.isHidden() || !swSk.isUsable() || !swSk.isAffordable() || actor.getSkills().hasSkill("effects.shieldwall"))
            return score;

        local ag = this.getAgent();
        if (ag == null)
            return score;
        local anyGround = false, nearAir = 0, myTile = actor.getTile();
        foreach (op in ag.getKnownOpponents())
        {
            local foe = unwrap(op.Actor);
            if (!AI.isEntityValid(foe) || foe.isAlliedWith(actor) || !AI.mayTrackCurrentOpponent(actor, foe))
                continue;
            if (!F.isAirborne(foe))
                anyGround = true;
            else if (myTile.getDistanceTo(foe.getTile()) <= 7)
                ++nearAir;
        }
        if (!anyGround && nearAir > 0)
        {
            this.m.Skill = swSk;
            local baseSc = score > 0 ? score : 40.0;
            return baseSc * 1.30;
        }
        return score;
    };
});

::include("pale_sovereign/mounts_ai_plan_a");
