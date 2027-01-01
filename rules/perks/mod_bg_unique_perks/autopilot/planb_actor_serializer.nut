// Plan B JSON serializers for actor core combat state and bag/inventory payloads.
local A = ::BGP.Autopilot;
local F = A.Frontline;

// Session-only history for the private adapter and the isolated recorder.
// A paid skill may return false on a miss. A wait resumes the current
// turn, so only onTurnStart (never onTurnResumed) starts a new ledger.
local activity = {};
F.installPlanBActivity <- function( hookOwner )
{
    local start = function( id )
    {
        activity[id] <- { round = ::Time.getRound(), steps = 0, used = false, pending = 0, origin = -1 };
    };
    local active = function( actor )
    {
        if (actor == null || ::MSU.isNull(actor)) return null;
        local id = actor.getID();
        local current = ::Tactical.TurnSequenceBar.getActiveEntity();
        if (current == null || ::MSU.isNull(current) || current.getID() != id) return null;
        // Some actors enter through the resumed-turn path without calling the
        // base onTurnStart. Only a real active command may create a late entry.
        if (!(id in activity) || activity[id].round != ::Time.getRound()) start(id);
        return activity[id];
    };
    hookOwner.hook("scripts/states/tactical_state", function(q)
    {
        q.onInit = @(__original) function()
        {
            activity.clear();
            return __original();
        };
    });
    hookOwner.hook("scripts/entity/tactical/actor", function(q)
    {
        q.onTurnStart = @(__original) function()
        {
            start(this.getID());
            return __original();
        };
        q.onMovementStart = @(__original) function( tile, tiles )
        {
            local progress = active(this);
            if (progress != null)
            {
                progress.origin = tile == null ? -1 : tile.ID;
                progress.pending = tiles;
            }
            return __original(tile, tiles);
        };
        q.onMovementFinish = @(__original) function( tile )
        {
            local progress = active(this);
            if (progress != null)
            {
                if (tile != null && progress.origin >= 0 && progress.origin != tile.ID)
                    progress.steps += ::Math.max(0, progress.pending);
                progress.pending = 0;
                progress.origin = -1;
            }
            return __original(tile);
        };
    });
    hookOwner.hook("scripts/skills/skill", function(q)
    {
        q.use = @(__original) function( tile, free = false )
        {
            if (free) return __original(tile, free);
            local actor = null, progress = null;
            try
            {
                actor = this.getContainer().getActor();
                progress = active(actor);
            }
            catch (ignored) {}
            if (progress == null || progress.used) return __original(tile, free);
            local ap = actor.getActionPoints(), fatigue = actor.getFatigue();
            local ok = __original(tile, free);
            if (ok || !::MSU.isNull(actor) && (actor.getActionPoints() < ap || actor.getFatigue() > fatigue))
                progress.used = true;
            return ok;
        };
    });
};

// Skill and defense before their multipliers, and the multipliers: situational bonuses join the first and are
// scaled by the second (character.nut __getValueWithMult). Left out when nothing scales or rounds.
F.statPartsJson <- function( _cp )
{
    local values = "", mults = "", plain = true;
    foreach (i, name in ["MeleeSkill", "RangedSkill", "MeleeDefense", "RangedDefense"])
    {
        local value = _cp[name], mult = _cp[name + "Mult"];
        values += (i ? "," : "") + value;
        mults += (i ? "," : "") + mult;
        plain = plain && mult == 1.0 && value == ::Math.floor(value);
    }
    return plain ? "" : ",\"stV\":[" + values + "],\"stM\":[" + mults + "]";
};

// What an AI cares about, in hundredths: hit chance, damage and wounds when it weighs a target, how readily it leaves
// a lost battle, recovers and raises its shield (men who guard something do so far more), how far armor and a stout heart put it off, and whether it
// lets others go first before it closes in; last, the behaviors it has not got.
F.tasteJson <- function( _u )
{
    try
    {
        local agent = _u.getAIAgent();
        if (agent == null || ::MSU.isNull(agent)) return "";
        local p = agent.getProperties(), ids = ::Const.AI.Behavior.ID, ret = "";
        local mult = function( _id ) { return agent.getBehavior(_id) == null ? 0.0 : p.BehaviorMult[_id]; };
        foreach (v in [p.TargetPriorityHitchanceMult, p.TargetPriorityDamageMult, p.TargetPriorityHitpointsMult, mult(ids.Retreat), mult(ids.Recover), mult(ids.Shieldwall) * p.OverallDefensivenessMult, p.TargetPriorityArmorMult, p.TargetPriorityBraveryMult, p.PreferWait ? 1.0 : 0.0])
            ret += (ret == "" ? "" : ",") + ::Math.round(v * 100).tointeger();
        // One bit for each behavior it lacks: the skill alone is of no use to it. The order is that of `Taste::LACKS`.
        local lacks = 0;
        foreach (i, id in [ids.Disengage, ids.Rotation, ids.SplitShield, ids.Riposte, ids.Spearwall, ids.Reap, ids.KnockOut, ids.Decapitate])
            if (agent.getBehavior(id) == null) lacks = lacks | (1 << i);
        // Not a lack, but which kind of agent it is: archers change weapons and slip away for other reasons.
        if (p.IsRangedUnit) lacks = lacks | 256;
        // Nor this one: whether it may stay behind with the archers.
        if (agent.getBehavior(ids.Protect) != null) lacks = lacks | 512;
        // And whether it never thinks of laying on hands, though it knows how.
        if ("RRHeal" in ids && agent.getBehavior(ids.RRHeal) == null) lacks = lacks | 1024;
        // Assassins carry no bombs: `ai_throw_bomb` makes them up, so many in a battle.
        local bombs = "", thrower = agent.getBehavior(ids.ThrowBomb);
        try { if (thrower != null) bombs = ",\"bombsUp\":" + ::Math.max(0, thrower.m.BombsMax - thrower.m.BombsUsed); } catch (eBombs) {}
        // How many have struck at him since his last turn: `ai_defend_riposte` waits for that.
        local struck = ",\"atkd\":" + _u.getAttackedCount();
        // How much it likes friends around it and minds a crowd or a wound, and how readily it steps, slips and lunges.
        ret += "," + lacks;
        foreach (v in [p.OverallFormationMult, p.EngageTargetMultipleOpponentsMult, p.OverallDefensivenessMult,
            "RF_PassingStep" in ids ? mult(ids.RF_PassingStep) : 1.0, mult(ids.Disengage), "RF_AttackLunge" in ids ? mult(ids.RF_AttackLunge) : 1.0])
            ret += "," + ::Math.round(v * 100).tointeger();
        return ",\"ai\":[" + ret + "]" + bombs + struck;
    }
    catch (eTaste) {}
    return "";
};

// What monsters keep in fields of their own: `bodyId` body of a lindwurm's tail; `beastN` size of a sand golem,
// spiders out of the eggs, tentacles the kraken lost, elites its matriarch laid; `coolT` turns until the web or the
// hex is ready; `sleepT` and `acidT` turns left of sleep and of lindwurm blood.
F.monsterJson <- function( _actor, _skills )
{
    local json = "";
    switch (_actor.ClassName)
    {
        case "lindwurm_tail":
            json += ",\"bodyId\":" + _actor.m.Body.getID();
            break;
        case "sand_golem":
        case "sand_golem_medium":
        case "sand_golem_high":
            json += ",\"beastN\":" + _actor.getSize();
            break;
        case "spider_eggs":
            json += ",\"beastN\":" + _actor.m.Count;
            break;
        case "kraken":
            json += ",\"beastN\":" + _actor.m.TentaclesDestroyed;
            break;
    }
    local phases = _skills.getSkillByID("effects.spider_boss_phases");
    if (phases != null && phases.getPhase() >= 2) json += ",\"beastN\":" + (6 - phases.getEliteSpawnsLeft());
    // Wounds of the mummy until its next cloud, in pairs of hitpoints.
    local wraps = _skills.getSkillByID("effects.mummy_miasma_aura");
    if (wraps != null) json += ",\"beastN\":" + (wraps.m.DamageAccumulated / 2);
    // The column a lich has marked for his storm, and which of his spells for one battle are spent.
    local storm = _skills.getSkillByID("actives.lightning_storm");
    if (storm != null && storm.m.AffectedTiles.len() != 0) json += ",\"stormX\":" + storm.m.AffectedTiles[0].SquareCoords.X;
    if (_skills.hasSkill("actives.raise_all_undead"))
    {
        local spent = ::Tactical.Entities.getFlags();
        json += ",\"lichS\":" + ((spent.getAsInt("RaiseAllUndeadUsed") != 0 ? 1 : 0) + (spent.getAsInt("GeomancyOnceUsed") != 0 ? 2 : 0));
    }
    foreach (id in ["actives.web", "actives.hex"])
    {
        local skill = _skills.getSkillByID(id);
        if (skill != null) json += ",\"coolT\":" + skill.m.Cooldown;
    }
    local sacSk = _skills.getSkillByID("actives.sacrifice_ally");
    if (sacSk != null) json += ",\"sacCd\":" + ::Math.max(0, sacSk.m.Cooldown.tointeger());
    local callSk = _skills.getSkillByID("actives.summon_reinforcements");
    if (callSk != null) json += ",\"callCd\":" + ::Math.max(0, callSk.m.Cooldown.tointeger());
    try {
        if ("EntityType" in ::Const)
        {
            local et = _actor.getType(), ET = ::Const.EntityType, ck = 0;
            if ("Cultist_Preacher" in ET && et == ET.Cultist_Preacher) ck = 1;
            else if ("Cultist_Herald" in ET && et == ET.Cultist_Herald) ck = 2;
            else if ("Cultist_Prophet" in ET && et == ET.Cultist_Prophet) ck = 3;
            else if ("Cultist_High_Priest" in ET && et == ET.Cultist_High_Priest) ck = 4;
            else if ("Cultist_Acolyte" in ET && et == ET.Cultist_Acolyte) ck = 5;
            else if ("Cultist_Fanatic" in ET && et == ET.Cultist_Fanatic) ck = 6;
            else if ("Cultist_Defiler" in ET && et == ET.Cultist_Defiler) ck = 7;
            else if ("Cultist_Sacrifice" in ET && et == ET.Cultist_Sacrifice) ck = 8;
            if (ck != 0) json += ",\"cultK\":" + ck;
        }
    } catch (eCK) {}
    if (_skills.hasSkill("effects.sacrificed_effect_enlightened")) json += ",\"enlight\":true";
    if (_actor.isPlayerControlled() && (_skills.hasSkill("background.cultist") || _skills.hasSkill("background.converted_cultist")))
        json += ",\"isCultBro\":true";
    local accIt = null;
    try { accIt = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Accessory); } catch (eAcc) {}
    local noCollarAcc = (accIt != null && accIt.getID() != "accessory.sacrificial_collar");
    if (noCollarAcc) json += ",\"noCollarAcc\":true";
    local sacBuff = _skills.getSkillByID("effects.sacrified");
    if (sacBuff != null && sacBuff.m.TurnsLeft > 0)
    {
        local rAdd = sacBuff.m.RoundAdded != null ? sacBuff.m.RoundAdded.tointeger() : 0;
        json += ",\"sacR\":[1," + sacBuff.m.TurnsLeft.tointeger() + "," + rAdd + ",0,0]";
    }
    local sacDeb = _skills.getSkillByID("effects.sacrified_enemy");
    if (sacDeb != null && sacDeb.m.TurnsLeft != 0)
    {
        local rAdd2 = sacDeb.m.RoundAdded != null ? sacDeb.m.RoundAdded.tointeger() : 0;
        local apPen = (sacDeb.m.IsHighPriest && noCollarAcc) ? 3 : 0;
        local cpNow = _actor.getCurrentProperties();
        local visPen = 5;
        if (cpNow.Vision <= 1)
        {
            local preVis = 7;
            try { preVis = _actor.getBaseProperties().Vision.tointeger(); } catch (ePV0) {}
            try {
                local hItV = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Head);
                if (hItV != null) preVis += hItV.getVision().tointeger();
            } catch (ePV1) {}
            if (_skills.hasSkill("special.night") && cpNow.IsAffectedByNight) preVis -= 2;
            visPen = ::Math.max(0, ::Math.min(5, preVis - 1));
        }
        json += ",\"sacR\":[-1," + sacDeb.m.TurnsLeft.tointeger() + "," + rAdd2 + "," + apPen + "," + visPen + "]";
    }
    local sleep = _skills.getSkillByID("effects.sleeping"), acid = _skills.getSkillByID("effects.lindwurm_acid");
    if (sleep != null) json += ",\"sleepT\":" + sleep.m.TurnsLeft;
    if (acid != null) json += ",\"acidT\":" + acid.m.TurnsLeft;
    return json;
};

// getInitiative takes fatigue and lost stamina off after the multiplier, so its parts go separately:
// value, multiplier, fatigue rate, lost stamina, turn order bonus; then Resolve and its multiplier.
F.initiativeJson <- function( _actor, _cp )
{
    local lost = ::Math.max(0, _actor.getBaseProperties().Stamina - _cp.Stamina);
    return ",\"iniV\":[" + _cp.Initiative + "," + _cp.InitiativeMult + "," + _cp.FatigueToInitiativeRate + "," + lost
        + "," + _cp.InitiativeForTurnOrderAdditional + "," + _cp.Bravery + "," + _cp.BraveryMult + "]";
};

// The part of FatigueEffectMult that comes and goes with effects the engine follows (`fat_effect_mult`).
F.trackedFatigueMult <- function( _skills )
{
    local mult = 1.0;
    if (_skills.hasSkill("effects.rf_worn_down")) mult *= 1.1;
    if (_skills.hasSkill("effects.rf_grieving_malaise")) mult *= 1.2;
    local vessel = _skills.getSkillByID("effects.bgp_vessel");
    if (vessel != null && vessel.m.Kind == 0) mult *= vessel.m.FatigueMult;
    return mult;
};

// Fatigue dealt and taken per blow, the share for any attack, and what lasts of FatigueEffectMult.
F.fatigueJson <- function( _skills, _cp )
{
    local list = [_cp.FatigueDealtPerHitMult, _cp.FatigueReceivedPerHitMult * _cp.FatigueLossOnAnyAttackMult,
        _cp.FatigueLossOnAnyAttackMult, _cp.FatigueEffectMult / this.trackedFatigueMult(_skills)];
    local json = "", plain = true;
    foreach (i, value in list)
    {
        json += (i ? "," : "") + value;
        plain = plain && ::Math.abs(value * 1000 - 1000) < 1;
    }
    return plain ? "" : ",\"fatH\":[" + json + "]";
};

// Live damage properties. The engine divides out the effects it tracks itself (`load_damage_properties`).
F.damagePropertiesJson <- function( _actor, _cp )
{
    local body = [1.0, 1.0, 1.0];
    local armor = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Body);
    local upgrade = armor != null ? armor.getUpgrade() : null;
    if (upgrade != null)
    {
        local id = upgrade.getID();
        if (id == "armor_upgrade.horn_plate") body[0] = 0.9;
        else if (id == "armor_upgrade.unhold_fur") body[1] = 0.8;
        else if (id == "armor_upgrade.additional_padding") body[2] = 0.66;
    }
    local list = [
        _cp.DamageRegularMult * _cp.DamageTotalMult, _cp.MeleeDamageMult, _cp.RangedDamageMult,
        _cp.DamageDirectAdd, _cp.DamageDirectMeleeAdd, _cp.DamageDirectRangedAdd,
        _cp.DamageReceivedTotalMult, _cp.DamageReceivedRegularMult, _cp.DamageReceivedArmorMult,
        _cp.DamageReceivedMeleeMult, _cp.DamageReceivedRangedMult, _cp.DamageReceivedDirectMult,
        _cp.DamageAgainstMult[::Const.BodyPart.Head], _cp.OffensiveReachIgnore, _cp.DefensiveReachIgnore,
        body[0], body[1], body[2], _cp.DamageDirectMult
    ];
    local json = "";
    foreach (i, value in list)
        json += (i ? "," : "") + value;
    return ",\"dmgM\":[" + json + "]";
};

F.serializeActorCoreJson <- function( _ctx )
{
    local u = _ctx.u, ut = _ctx.ut, tx = _ctx.tx, ty = _ctx.ty, isAlly = _ctx.isAlly;
    local uSk = _ctx.uSk, uFlags = _ctx.uFlags, cp = _ctx.cp;
    local _actor = _ctx.actor, _agent = _ctx.agent, rootID = _ctx.rootID, visIds = _ctx.visIds;
    local mh = u.getMainhandItem();
    local is2H = (mh != null && mh.isItemType(::Const.Items.ItemType.TwoHanded));
    local isRng = u.isArmedWithRangedWeapon();
    local priSk = this.primaryRolloutSkill(u);
    local cascade = priSk != null && priSk.getID() == "actives.cascade";
    local priAP = priSk != null ? priSk.getActionPointCost().tointeger() : (is2H ? 6 : 4);
    if (priAP <= 0) priAP = is2H ? 6 : 4;
    local priMaxR = priSk != null ? ::Math.max(1, priSk.getMaxRange()) : (isRng ? 6 : 1);
    local dMin = 25, dMax = 45;
    try {
        dMin = cp.DamageRegularMin.tointeger();
        dMax = cp.DamageRegularMax.tointeger();
    } catch (eD) {}
    if (dMax <= 1 && mh != null)
    {
        try { dMin = mh.getRegularDamage(); dMax = mh.getRegularDamageMax(); } catch (eD2) {}
    }

    local priFat = priSk != null ? priSk.getFatigueCost().tointeger() : 10;
    local priHitB = 0;
    try { if (priSk != null && "HitChanceBonus" in priSk.m) priHitB = priSk.m.HitChanceBonus.tointeger() + this.aimingBonus(this.aimingPerks(u, uSk), priSk); } catch (ePHB) {}
    local armM = 1.0, dirM = 0.30;
    if (mh != null)
    {
        try { dirM = mh.m.DirectDamageMult; } catch (eDM) {}
    }
    armM = cp.DamageArmorMult;
    local natural = this.naturalRoll(u, cp);
    if (natural != null)
    {
        dMin = natural[0].tointeger();
        dMax = natural[1].tointeger();
        armM = natural[2];
    }
    local massData = "";
    if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "getEntityMass" in ::PaleSovereign.Mounts)
    {
        local mounts = ::PaleSovereign.Mounts;
        massData = ",\"mass\":" + mounts.getEntityMass(u);
        if (mounts.isMounted(u))
        {
            massData += ",\"footMass\":" + mounts.getEntityMass(u,null,true);
        }
    }
    local s = "{\"id\":" + u.getID() + massData
        + ",\"side\":" + (isAlly ? 0 : 1)
        + ",\"x\":" + tx
        + ",\"y\":" + ty
        + ",\"hp\":" + u.getHitpoints().tointeger()
        + ",\"hpMax\":" + u.getHitpointsMax().tointeger()
        + ",\"bArm\":" + u.getArmor(::Const.BodyPart.Body).tointeger()
        + ",\"bArmMax\":" + u.getArmorMax(::Const.BodyPart.Body).tointeger()
        + ",\"hArm\":" + u.getArmor(::Const.BodyPart.Head).tointeger()
        + ",\"hArmMax\":" + u.getArmorMax(::Const.BodyPart.Head).tointeger()
        + ",\"fat\":" + u.getFatigue().tointeger()
        + ",\"fatMax\":" + u.getFatigueMax().tointeger()
        + ",\"ap\":" + u.getActionPoints().tointeger()
        + ",\"msk\":" + cp.getMeleeSkill().tointeger()
        + ",\"rsk\":" + cp.getRangedSkill().tointeger()
        + ",\"mdef\":" + cp.getMeleeDefense().tointeger()
        + ",\"rdef\":" + cp.getRangedDefense().tointeger()
        + ",\"init\":" + u.getInitiative().tointeger()
        + ",\"dMin\":" + dMin
        + ",\"dMax\":" + dMax
        + ",\"armM\":" + (::Math.round(armM * 100.0) / 100.0)
        + ",\"dirM\":" + (::Math.round(dirM * 100.0) / 100.0)
        + ",\"mor\":" + u.getMoraleState().tointeger()
        + ",\"pAp\":" + priAP
        + ",\"pFat\":" + priFat
        + ",\"pHitB\":" + priHitB
        + ",\"pMaxR\":" + priMaxR;
    local apM = u.getActionPointsMax().tointeger();
    s += ",\"apMax\":" + apM;
    // The live resolve penalty is already baked. Export the remaining duration.
    local shriek=u.getSkills().getSkillByID("effects.pale_bat_shrieked");
    if (shriek!=null) s+=",\"batSh\":"+shriek.m.TurnsLeft;
    // Gen 88 (U1): Omit `baseApMax` because `cp.ActionPoints` already includes live poison/buff/debuff
    // deltas while `getBaseProperties().ActionPoints` omits equipment/injury modifiers; Rust unbakes dynamic deltas from `apMax`.
    try {
        local brv = cp.getBravery().tointeger();
        s += ",\"brav\":" + brv;
        local vis = cp.getVision().tointeger();
        s += ",\"vis\":" + vis;
        local rch = cp.getReach().tointeger();
        s += ",\"reach\":" + rch;
        // Halved and rounded, or zeroed while disarmed: the engine needs the number before that.
        if (cp.ReachMult != 1.0) s += ",\"reachW\":" + cp.Reach.tointeger();
        local brch = u.getBaseProperties().Reach.tointeger();
        if (brch != 2) s += ",\"bReach\":" + brch;
        local frec = cp.getFatigueRecoveryRate().tointeger();
        s += ",\"fatRec\":" + frec;
        local bfrec = cp.FatigueRecoveryRate.tointeger();
        s += ",\"baseFatRec\":" + bfrec;
    } catch (eBV) {}
    if (mh == null) s += ",\"noWep\":true";
    try { if (u.isDisarmed() || u.getSkills().hasSkill("effects.disarmed")) s += ",\"isDis\":true"; } catch (eDis) {}
    try {
        if (mh != null)
        {
            local amx = mh.getAmmoMax().tointeger();
            if (amx > 0) s += ",\"ammoMax\":" + amx;
            // A fire lance burns once; its skill still says it is usable.
            if (amx > 0 && mh.getAmmo() <= 0 && !mh.isItemType(::Const.Items.ItemType.RangedWeapon)) s += ",\"burnt\":true";
        }
    } catch (eAMX) {}
    // Gen 87: Non-default surround bonus (SurroundedBonus * SurroundedBonusMult) & SurroundedDefense
    try {
        local sbMult = 1.0;
        try { sbMult = cp.SurroundedBonusMult; } catch (eSBM) {}
        local sbVal = ::Math.round(cp.SurroundedBonus * sbMult * 100.0) / 100.0;
        if (::Math.abs(sbVal - 5.0) > 0.01) s += ",\"surrB\":" + sbVal;
    } catch (eSB) {}
    try {
        local sdVal = ::Math.round(cp.SurroundedDefense * 100.0) / 100.0;
        if (::Math.abs(sdVal) > 0.01) s += ",\"surrD\":" + sdVal;
    } catch (eSD) {}
    try {
        local hcVal = 25;
        try { hcVal = cp.getHitchance(::Const.BodyPart.Head).tointeger(); } catch (eHC1) { try { hcVal = cp.HitChance[::Const.BodyPart.Head].tointeger(); } catch (eHC2) {} }
        if (hcVal != 25) s += ",\"headC\":" + hcVal;
    } catch (eHC0) {}
    if (u.isWaitActionSpent()) s += ",\"ws\":1";
    if (u.isTurnStarted()) s += ",\"turnStarted\":1";
    if (u.isTurnDone()) s += ",\"turnDone\":1";
    // Gen 87 Pillar 1: Exact turn tiles moved (`tm`) and per-actor terrain movement costs (`mvC`: [fAp,fFat,rAp,rFat,sAp,sFat])
    try {
        local tmVal = 0;
        local key = u.getID();
        // A resumed wyvern may report isTurnStarted() == false even after
        // spending AP. The ledger already carries an explicit round boundary.
        if (key in activity && activity[key].round == ::Time.getRound())
        {
            tmVal = activity[key].steps;
            if (activity[key].used) s += ",\"priorUse\":true";
        }
        local vaSkM = uSk.getSkillByID("perk.rf_vigorous_assault");
        if (vaSkM != null)
        {
            try { s += ",\"vaTiles\":" + ::Math.max(0, vaSkM.m.NumTilesMoved.tointeger()); } catch (ignoredVa) {}
            try { if (vaSkM.m.NumTilesMoved > tmVal) tmVal = vaSkM.m.NumTilesMoved.tointeger(); } catch (eTM1) {}
        }
        local spSkM = uSk.getSkillByID("perk.mastery.spear");
        if (spSkM != null)
        {
            try { if (spSkM.m.TilesMoved > tmVal) tmVal = spSkM.m.TilesMoved.tointeger(); } catch (eTM2) {}
        }
        try { if (u.m.TilesMoved > tmVal) tmVal = u.m.TilesMoved.tointeger(); } catch (eTM3) {}
        if (tmVal > 0) s += ",\"tm\":" + tmVal;
    } catch (eTM) {}
    try {
        local apC = u.getActionPointCosts();
        local ftC = u.getFatigueCosts();
        if (apC != null && ftC != null && apC.len() >= 7 && ftC.len() >= 7)
        {
            local fAp = apC[2].tointeger(), fFat = ftC[2].tointeger();
            local rAp = apC[4].tointeger(), rFat = ftC[4].tointeger();
            local sAp = apC[6].tointeger(), sFat = ftC[6].tointeger();
            s += ",\"mvC\":[" + fAp + "," + fFat + "," + rAp + "," + rFat + "," + sAp + "," + sFat + "]";
        }
        // Terrain types sharing AP costs can differ in fatigue (e.g. desert).
        if (apC != null && ftC != null) {
            local tableJson = "";
            for (local i = 0; i < 32 && i < apC.len() && i < ftC.len(); ++i) {
                local pair = "0,0";
                try { pair = "" + apC[i].tointeger() + "," + ftC[i].tointeger(); } catch (ignoredType) {}
                tableJson += (i ? "," : "") + pair;
            }
            s += ",\"mvByType\":[" + tableJson + "]";
        }
        local lFat = 4;
        try { lFat = u.getLevelFatigueCost().tointeger(); } catch (eLF) { lFat = 4; }
        s += ",\"lvlFat\":" + lFat + ",\"lvlAp\":" + u.getLevelActionPointCost().tointeger();
    } catch (eMVC) {}
    s += this.damagePropertiesJson(u, cp);
    local adaption = uSk.getSkillByID("perk.fast_adaption");
    if (adaption != null && adaption.m.Stacks > 0) s += ",\"faSt\":" + adaption.m.Stacks;
    if (cascade) s += ",\"pCascade\":true";
    local paleCombat = this.capturePaleCombatState(u);
    foreach (key, value in paleCombat)
    {
        if (key == "soulIDs")
        {
            local ids = "";
            foreach (id in value) ids += (ids.len() > 0 ? "," : "") + id.tointeger();
            s += ",\"soulIDs\":[" + ids + "]";
        }
        else s += ",\"" + key + "\":" + value.tointeger();
    }
    s += this.talentsJson(u);
    try {
        local uFac = u.getFaction().tointeger();
        if (uFac != (isAlly ? 0 : 1)) s += ",\"fac\":" + uFac;
        local uXp = u.getXPValue().tointeger();
        if (uXp != 200) s += ",\"xp\":" + uXp;
        if (u.m.MaxEnemiesThisTurn != 1) s += ",\"maxFoe\":" + u.m.MaxEnemiesThisTurn;
        if (!u.m.IsUsingZoneOfControl || !u.m.IsActingEachTurn) s += ",\"noZoc\":1";
    } catch (eFX) {}
    try {
        if (mh != null)
        {
            local wm = 0;
            if (mh.isWeaponType(::Const.Items.WeaponType.Polearm)) wm = wm | 1;
            if (mh.isWeaponType(::Const.Items.WeaponType.Cleaver)) wm = wm | 2;
            if (mh.isWeaponType(::Const.Items.WeaponType.Mace)) wm = wm | 4;
            if (mh.isWeaponType(::Const.Items.WeaponType.Hammer)) wm = wm | 8;
            if (mh.isWeaponType(::Const.Items.WeaponType.Sword)) wm = wm | 16;
            if (mh.isWeaponType(::Const.Items.WeaponType.Spear)) wm = wm | 32;
            if (mh.isWeaponType(::Const.Items.WeaponType.Flail)) wm = wm | 64;
            if (mh.isWeaponType(::Const.Items.WeaponType.Firearm)) wm = wm | 128;
            if (mh.isWeaponType(::Const.Items.WeaponType.Dagger)) wm = wm | 256;
            if (wm != 0) s += ",\"wepM\":" + wm;
            if (mh.isWeaponType(::Const.Items.WeaponType.Axe)) s += ",\"isAxe\":true";
            try {
                local wrm = mh.getRangeMax().tointeger();
                if (wrm > 0) s += ",\"wepRMax\":" + wrm;
            } catch (eWRM) {}
            try {
                local whc = mh.m.ChanceToHitHead.tointeger();
                if (whc != 0) s += ",\"wepHead\":" + whc;
            } catch (eWHC) {}
            try {
                local wda = ::Math.round(mh.m.DirectDamageAdd * 100.0).tointeger();
                if (wda != 0) s += ",\"wepDirAdd\":" + wda;
            } catch (eWDA) {}
            try {
                local wrch = 0;
                try { wrch = mh.getReach().tointeger(); } catch (eWR1) { try { wrch = mh.m.Reach.tointeger(); } catch (eWR2) {} }
                if (wrch > 0) s += ",\"wepReach\":" + wrch;
            } catch (eWRch) {}
        }
    } catch (eWM) {}
    try {
        local rchSk = uSk.getSkillByID("special.rf_reach");
        if (rchSk != null && ("HitEnemies" in rchSk.m) && rchSk.m.HitEnemies.len() > 0)
        {
            local hStr = "";
            foreach (hid in rchSk.m.HitEnemies)
            {
                if (hid in visIds) hStr += (hStr.len() > 0 ? "," : "") + hid;
            }
            if (hStr.len() > 0) s += ",\"hitIds\":[" + hStr + "]";
        }
    } catch (eRH) {}
    try {
        if ("PaleSovereign" in ::getroottable())
        {
            local uScr = ::IO.scriptFilenameByHash(u.ClassNameHash);
            local chainGroup = ::PaleSovereign.chainClass(u);
        if (chainGroup != null)
        {
            s += ",\"isSoulCol\":true";
            if (::PaleSovereign.oath() == ::PaleSovereign.Oath.Scourge && ::PaleSovereign.soulboundFull(chainGroup))
                s += ",\"soulSeatFull\":true";
        }
            if (::PaleSovereign.soulClassOfScript(uScr) != null) s += ",\"isSoulBnd\":true";
        }
    } catch (ePS) {}
    try { if (!u.isPlayerControlled()) s += ",\"nonPC\":true" + this.tasteJson(u); } catch (eNPC) {}
    // How much it draws the enemy's blows, in hundredths: a dog hardly, a priest or a herald three times as much.
    try {
        local lure = u.getCurrentProperties().TargetAttractionMult;
        if (lure != 1.0) s += ",\"tgtA\":" + ::Math.round(lure * 100).tointeger();
    } catch (eLure) {}
    // Which AI of its own moves an ally: 1 raised, 2 summoned and in formation, 3 the champion pet, 0 any other.
    try {
        if (!u.isPlayerControlled() && u.getFaction() == ::Const.Faction.PlayerAnimals && ("PaleSovereign" in ::getroottable()))
        {
            local PS = ::PaleSovereign;
            local ownAI = PS.isChampionAI(u) ? 3 : (PS.isFormationUndead(u) ? 2 : (PS.isRaisedFighter(u) ? 1 : 0));
            s += ",\"ownAI\":" + ownAI;
        }
    } catch (eOwn) {}
    if (is2H) s += ",\"is2H\":true";
    if (isRng)
    {
        s += ",\"isRng\":true";
        try {
            if (mh != null)
            {
                if (mh.isWeaponType(::Const.Items.WeaponType.Crossbow))
                {
                    s += ",\"isXbow\":true";
                    s += ",\"isLoad\":" + (mh.isLoaded() ? "true" : "false");
                }
                else if (mh.isWeaponType(::Const.Items.WeaponType.Firearm) || uSk.hasSkill("actives.fire_handgonne"))
                {
                    s += ",\"isLoad\":" + (mh.isLoaded() ? "true" : "false");
                }
                if (mh.isWeaponType(::Const.Items.WeaponType.Bow)) s += ",\"isBow\":true";
                if (mh.isWeaponType(::Const.Items.WeaponType.Throwing)) s += ",\"isThrow\":true";
                // Serialize real remaining ranged ammo (quiver + bag quivers for Bow/Xbow/Firearm; weapon ammo for Throwing)
                local remAmmo = 10;
                try {
                    if (mh.isWeaponType(::Const.Items.WeaponType.Throwing))
                    {
                        // A sling needs no ammunition: stones lie about everywhere.
                        remAmmo = mh.getAmmoMax() > 0 ? mh.getAmmo().tointeger() : 60;
                    }
                    else
                    {
                        local wantAT = -1;
                        if (mh.isWeaponType(::Const.Items.WeaponType.Bow)) wantAT = ::Const.Items.AmmoType.Arrows;
                        else if (mh.isWeaponType(::Const.Items.WeaponType.Crossbow)) wantAT = ::Const.Items.AmmoType.Bolts;
                        else if (mh.isWeaponType(::Const.Items.WeaponType.Firearm)) wantAT = ::Const.Items.AmmoType.Powder;
                        if (wantAT >= 0)
                        {
                            remAmmo = 0;
                            local eqAm = u.getItems().getItemAtSlot(::Const.ItemSlot.Ammo);
                            if (eqAm != null && eqAm.getAmmoType() == wantAT)
                                remAmmo += eqAm.getAmmo().tointeger();
                            foreach (bAm in u.getItems().getAllItemsAtSlot(::Const.ItemSlot.Bag))
                            {
                                if (bAm != null && bAm.isItemType(::Const.Items.ItemType.Ammo) && bAm.getAmmoType() == wantAT)
                                    remAmmo += bAm.getAmmo().tointeger();
                            }
                        }
                    }
                } catch (eAmS) {}
                if (remAmmo < 0) remAmmo = 0;
                if (remAmmo > 60) remAmmo = 60;
                s += ",\"ammo\":" + remAmmo;
            }
        } catch (eWT) {}
    }
    try {
        if (mh != null)
        {
            if (mh.getID().find("fencing_sword") != null || uSk.hasSkill("actives.lunge"))
                s += ",\"isFenc\":true";
            local shDmg = mh.getShieldDamage().tointeger();
            if (shDmg > 0 && shDmg != 24) s += ",\"shDmg\":" + shDmg;
        }
        local ohIt = u.getItems().getItemAtSlot(::Const.ItemSlot.Offhand);
        if (ohIt != null)
        {
            if (ohIt.getID() == "tool.throwing_net" || ohIt.getID() == "tool.reinforced_throwing_net")
                s += ",\"offNet\":true";
            try {
                local ost = ohIt.getStaminaModifier().tointeger();
                s += ",\"offStam\":" + ost;
            } catch (eOSt) {}
        }
        if (cp.StaminaMult != 1.0) s += ",\"stmM\":" + cp.StaminaMult + ",\"stmB\":" + cp.Stamina;
        if (cp.MoraleEffectMult != 1.0) s += ",\"morE\":" + cp.MoraleEffectMult;
        // 四阶圣教军光环的 50% 由引擎按站位自己算
        if (cp.RerollMoraleChance > 0)
        {
            local holy = uSk.getSkillByID("effects.pale_crusader_aura_receiver");
            if (cp.RerollMoraleChance != 50 || holy == null || holy.m.ActiveTier != 4) s += ",\"morR\":" + cp.RerollMoraleChance;
        }
        local armWt = 0;
        try {
            local hIt = u.getItems().getItemAtSlot(::Const.ItemSlot.Head);
            if (hIt != null) armWt += ::Math.abs(hIt.getStaminaModifier().tointeger());
        } catch (eAW1) {}
        try {
            local bIt = u.getItems().getItemAtSlot(::Const.ItemSlot.Body);
            if (bIt != null) armWt += ::Math.abs(bIt.getStaminaModifier().tointeger());
        } catch (eAW2) {}
        if (armWt > 0) s += ",\"armWt\":" + armWt;
        local qhSp = uSk.getSkillByID("perk.quick_hands");
        if (qhSp == null) qhSp = uSk.getSkillByID("perk.rf_hybridization");
        if (qhSp != null && qhSp.m.IsSpent) s += ",\"qhs\":1";
    } catch (eFNO) {}
    if (::BGP.hasShield(u))
    {
        s += ",\"hasSh\":true";
        try {
            local shItem = u.getItems().getItemAtSlot(::Const.ItemSlot.Offhand);
            if (shItem != null && shItem.isItemType(::Const.Items.ItemType.Shield))
            {
                // The getters already carry the fatigue penalty; the engine applies its own.
                local shM = shItem.m.MeleeDefense;
                local shR = shItem.m.RangedDefense;
                try
                {
                    // 熔铸词条只加在 getter 里，不写回底值
                    local affix = ::BBFusion.Armor.GetShieldDefBonus;
                    shM = ::Math.max(0, shM + affix(shItem, false));
                    shR = ::Math.max(0, shR + affix(shItem, true));
                } catch (eAffix) {}
                local shC = shItem.getCondition();
                if (shM != 15) s += ",\"shM\":" + shM;
                if (shR != 15) s += ",\"shR\":" + shR;
                if (shC != 32) s += ",\"shC\":" + shC;
            }
        } catch (eSh) {}
    }
    if (uFlags.has("undead")) s += ",\"isUd\":true";
    if (uFlags.has("skeleton") || u.ClassName.find("skeleton") != null) s += ",\"isSkel\":true";
    if (u.ClassName.find("zombie") != null) s += ",\"isZomb\":true";
    if (uFlags.has("pale_lich") || u.ClassName.find("lich") != null) s += ",\"isLich\":true";
    if (uFlags.has("bgp_necro_minion")) s += ",\"isSum\":true";
    if (uFlags.has("beast") || u.ClassName.find("unhold") != null || u.ClassName.find("hyena") != null || u.ClassName.find("spider") != null || u.ClassName.find("direwolf") != null) s += ",\"isBeast\":true";
    try {
        local isFB = false;
        try { isFB = ::BGP.isFriendlyBeast(u); } catch (eFB1) {
            isFB = isAlly && !uFlags.has("undead") && u.getFaction() == ::Const.Faction.PlayerAnimals;
        }
        if (isFB) s += ",\"isFBeast\":true";
    } catch (eFB) {}
    if (uSk.hasSkill("racial.unhold") || u.ClassName.find("unhold") != null) s += ",\"isUnhold\":true";
    if (uSk.hasSkill("actives.web")) s += ",\"canWeb\":true";
    if (uSk.hasSkill("actives.fling_back")) s += ",\"canFling\":true";
    if (uSk.hasSkill("actives.charge")) s += ",\"canChg\":true";
    if (uSk.hasSkill("actives.line_breaker") || uSk.hasSkill("actives.rf_line_breaker") || uSk.hasSkill("actives.rf_swordmaster_push_through")) s += ",\"canLB\":true";
    if (uSk.hasSkill("actives.rf_line_breaker_onslaught")) s += ",\"tempLB\":true";
    if (uSk.hasSkill("actives.warcry"))
    {
        s += ",\"canWC\":true";
        try {
            local wcSk = uSk.getSkillByID("actives.warcry");
            if (wcSk != null && !wcSk.isUsable()) s += ",\"wcUsed\":true";
        } catch (eWC) {}
    }
    try {
        if (mh != null)
        {
            local mhid = mh.getID();
            if (mhid.find("banner") != null || mhid.find("standard") != null)
                s += ",\"hasBan\":true";
        }
    } catch (eBn) {}
    try {
        local ipSk = uSk.getSkillByID("perk.inspiring_presence");
        if (ipSk != null)
        {
            local ipForce = false;
            try { if (ipSk.m.IsForceEnabled) ipForce = true; } catch (eIPF) {}
            s += ",\"inspPres\":" + (ipForce ? 2 : 1);
        }
        local ipBuf = uSk.getSkillByID("effects.rf_inspiring_presence_buff");
        if (ipBuf != null)
        {
            local ipAct = false;
            try { if (ipBuf.m.IsInEffect) ipAct = true; } catch (eIPA) {}
            if (ipAct)
            {
                local ipAp = 3;
                try { ipAp = ipBuf.m.BonusActionPoints.tointeger(); } catch (eIPB) {}
                if (ipAp > 0) s += ",\"inspAp\":" + ipAp;
            }
        }
    } catch (eIP) {}
    if (uSk.hasSkill("actives.horrific_scream")) s += ",\"canScream\":true";
    if (uSk.hasSkill("actives.horror")) s += ",\"canHorror\":true";
    if (uSk.hasSkill("actives.miasma")) s += ",\"canMiasma\":true";
    if (uFlags.has("IsPlayerCharacter")) s += ",\"isAvat\":true";
    if (uSk.hasSkill("perk.lone_wolf"))
    {
        s += ",\"hasLW\":true";
        try {
            local lwSk = uSk.getSkillByID("effects.lone_wolf");
            if (lwSk != null) s += ",\"lwAct\":" + (!lwSk.isHidden() ? "true" : "false");
        } catch (eLW) {}
    }
    if (uSk.hasSkill("effects.indomitable")) s += ",\"isInd\":true";
    if (uSk.hasSkill("effects.spearwall")) s += ",\"isSpw\":true";
    // terrain.swamp（近攻、近防、远防 -25%）：actor.nut 的 onMovementFinish 给每个走进沼泽的单位，没有天生免疫的单位
    try {
        local hasSwpEff = uSk.hasSkill("terrain.swamp");
        if (hasSwpEff) s += ",\"inSwp\":true";
        else if (ut.Type == ::Const.Tactical.TerrainType.Swamp) s += ",\"inSwp\":false,\"immSwp\":true";
    } catch (eSwp) {}
    try {
        local rageEff = uSk.getSkillByID("effects.berserker_rage");
        if (rageEff != null)
        {
            local rSt = 1;
            if ("m" in rageEff && "RageStacks" in rageEff.m) rSt = ::Math.max(1, rageEff.m.RageStacks.tointeger());
            else if ("m" in rageEff && "Stacks" in rageEff.m) rSt = ::Math.max(1, rageEff.m.Stacks.tointeger());
            s += ",\"rageSt\":" + rSt;
        }
    } catch (eRg) {}
    if (cp.IsImmuneToStun) s += ",\"immStun\":true";
    if (cp.IsImmuneToKnockBackAndGrab) s += ",\"immKB\":true";
    if (cp.IsImmuneToRoot) s += ",\"immRoot\":true";
    if (cp.IsImmuneToDisarm) s += ",\"immDis\":true";
    if (cp.IsImmuneToDaze) s += ",\"immDaze\":true";
    if (cp.IsImmuneToBleeding) s += ",\"immBleed\":true";
    try { if (cp.IsImmuneToPoison) s += ",\"immPois\":true"; } catch (eIPo) {}
    try { if (cp.IsImmuneToHeadshots) s += ",\"immHead\":true"; } catch (eIHd) {}
    try { if (cp.IsImmuneToFire) s += ",\"immFire\":true"; } catch (eIFi) {}
    try { if (cp.IsImmuneToSurrounding) s += ",\"immSurr\":true"; } catch (eISr) {}
    try { if (!cp.IsAffectedByReach) s += ",\"noRch\":1"; } catch (eNRc) {}
    try { s += this.statPartsJson(cp); } catch (eStF) {}
    try { s += this.initiativeJson(u, cp); } catch (eInV) {}
    try { s += this.fatigueJson(uSk, cp); } catch (eFtH) {}
    try { if (cp.IsSpecializedInShields) s += ",\"specSh\":1"; } catch (eSpS) {}
    try { if (u.m.FleeingRounds) s += ",\"fleeR\":" + u.m.FleeingRounds; } catch (eFlR) {}
    try { if (this.slipsAlways(u)) s += ",\"immZoc\":1"; } catch (eIZc) {}
    // Allies' deaths (1) and routs (2) leave them cold.
    try { local cold = (cp.IsAffectedByDyingAllies ? 0 : 1) + (cp.IsAffectedByFleeingAllies ? 0 : 2); if (cold) s += ",\"cold\":" + cold; } catch (eCld) {}
    try { if (!cp.IsAffectedByInjuries) s += ",\"immInj\":true"; } catch (eIIn) {}
    try { if (cp.IsResistantToPhysicalStatuses) s += ",\"physStRes\":true"; } catch (ePSR) {}
    if (uFlags.has("lindwurm") || u.ClassName.find("lindwurm") != null) s += ",\"isLind\":true";
    try {
        local nDur = cp.NegativeStatusEffectDuration.tointeger();
        if (nDur != 0) s += ",\"negDur\":" + nDur;
    } catch (eND) {}
    try {
        local isLegImm = !cp.IsAffectedByInjuries
            || (uFlags.has("undead") && u.m.BaseProperties.FatigueEffectMult == 0.0);
        if (!isLegImm)
        {
            try {
                local legInj = ::Const.Injury.ExcludedInjuries.get(::Const.Injury.ExcludedInjuries.Leg);
                isLegImm = (legInj.filter(@(_, _id) u.m.ExcludedInjuries.find(_id) == null).len() == 0);
            } catch (eILg2) {
                isLegImm = (cp.FatigueEffectMult <= 0.0)
                    || uSk.hasSkill("racial.ghost") || uSk.hasSkill("racial.pale_ghost")
                    || u.ClassName == "ghost" || u.ClassName == "rf_banshee"
                    || u.ClassName.find("serpent") != null || u.ClassName.find("lindwurm") != null
                    || u.ClassName.find("schrat") != null || u.ClassName.find("kraken") != null
                    || u.ClassName.find("alp") != null;
            }
        }
        if (isLegImm) s += ",\"immLeg\":true";
    } catch (eILg) {}
    s += ",\"usesFat\":" + (F.planBUsesFatigue(cp) ? "true" : "false");
    if (this.isCasterRole(u)) s += ",\"isChief\":true";
    if (uSk.hasSkill("racial.ghost") || u.ClassName == "ghost" || u.ClassName == "rf_banshee") s += ",\"isGhost\":true";
    if (uSk.hasSkill("racial.champion"))
    {
        s += ",\"isChamp\":true";
        local chSk = uSk.getSkillByID("racial.champion");
        if (chSk != null && ("IsPaleOathChampion" in chSk.m) && chSk.m.IsPaleOathChampion)
            s += ",\"paleOathChamp\":true";
    }
    if (this.isPlanBHvtCasterOrSniper(u)) s += ",\"isCaster\":true";
    if (this.isPlanBHighThreat(u)) s += ",\"isHvt\":true";
    if (uSk.hasSkill("actives.recover")) s += ",\"canRec\":true";
    if (uSk.hasSkill("actives.indomitable")) s += ",\"canInd\":true";
    if (uSk.hasSkill("actives.adrenaline")) s += ",\"canAdr\":true";
    if (uSk.hasSkill("actives.throw_net")) s += ",\"canNet\":true";
    if (uSk.hasSkill("accessory.gryphon_talon_trophy") || uSk.hasSkill("effects.gryphon_talon_trophy")) s += ",\"netTrophy\":true";
    if (uSk.hasSkill("actives.knock_out") || uSk.hasSkill("actives.strike_down")) s += ",\"canStun\":true";
    if (uSk.hasSkill("actives.disarm")) s += ",\"canDis\":true";
    if (uSk.hasSkill("actives.rotation")) s += ",\"canRot\":true";
    if (uSk.hasSkill("actives.footwork")) s += ",\"canFw\":true";
    // 骑乘时不能架矛墙
    if (uSk.hasSkill("actives.spearwall") && !("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && ::PaleSovereign.Mounts.isMounted(u))) s += ",\"canSpw\":true";
    if (uSk.hasSkill("actives.shatter") || uSk.hasSkill("actives.swing") || uSk.hasSkill("actives.rf_cleaving_swing") || uSk.hasSkill("actives.split") || uSk.hasSkill("actives.sweep") || uSk.hasSkill("actives.thresh")) s += ",\"canAoe\":true";
    if (uSk.hasSkill("actives.split") || uSk.hasSkill("actives.rf_cleaving_split") || uSk.hasSkill("actives.split_axe") || uSk.hasSkill("actives.ignite_firelance")) s += ",\"canSplit\":true";
    if (uSk.hasSkill("actives.thresh") || uSk.hasSkill("actives.round_swing")) s += ",\"canThresh\":true";
    if (uSk.hasSkill("actives.reap")) s += ",\"canReap\":true";
    if (uSk.hasSkill("actives.rf_swordmaster_charge")) s += ",\"canJug\":true";
    if (uSk.hasSkill("actives.rf_arrow_to_the_knee")) s += ",\"canKnee\":true";
    if (uSk.hasSkill("actives.rf_cover_ally")) s += ",\"canCov\":true";
    local puncture = uSk.getSkillByID("actives.puncture");
    if (puncture != null && !puncture.isHidden())
        s += ",\"canPuncture\":true,\"puAp\":" + puncture.getActionPointCost()
            + ",\"puFat\":" + puncture.getFatigueCost();
    if (uSk.hasSkill("actives.knock_back") || uSk.hasSkill("actives.repel") || uSk.hasSkill("actives.rf_pummel")) s += ",\"canKB\":true";
    if (uSk.hasSkill("actives.repel")) s += ",\"canRepel\":true";
    if (uSk.hasSkill("actives.rf_pummel")) s += ",\"canPummel\":true";
    if (uSk.hasSkill("actives.hook"))
    {
        s += ",\"canHook\":true";
        try {
            local hkSk = uSk.getSkillByID("actives.hook");
            if (hkSk != null)
                s += ",\"hkAp\":" + hkSk.getActionPointCost().tointeger() + ",\"hkFat\":" + hkSk.getFatigueCost().tointeger();
        } catch (eHk) {}
    }
    if (uSk.hasSkill("actives.rf_shield_bash")) s += ",\"canShBash\":true";
    if (uSk.hasSkill("actives.split_shield")) s += ",\"canSplitSh\":true";
    if (uSk.hasSkill("actives.rf_pocket_sand_skill"))
    {
        s += ",\"canSand\":true";
        try {
            local psSk = uSk.getSkillByID("actives.rf_pocket_sand_skill");
            if (psSk != null) s += ",\"sandU\":" + psSk.getRemainingUses().tointeger();
        } catch (ePSd) {}
    }
    if (uSk.hasSkill("actives.throw_dirt")) s += ",\"canDirt\":true";
    local mountedStep="PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && ::PaleSovereign.Mounts.isCavalry(u);
    if (!mountedStep && uSk.hasSkill("actives.rf_passing_step") || uSk.hasSkill("actives.rf_gain_ground") || uSk.hasSkill("actives.rf_move_under_cover")) s += ",\"canPass\":true";
    if (uSk.hasSkill("actives.rf_hold_steady"))
    {
        s += ",\"canHold\":true";
        try {
            local hsSk = uSk.getSkillByID("actives.rf_hold_steady");
            if (hsSk != null && hsSk.m.IsSpent) s += ",\"holdUsed\":true";
        } catch (eHSU) {}
    }
    try {
        local bzSk = uSk.getSkillByID("actives.rf_blitzkrieg");
        if (bzSk != null && bzSk.m.IsSpent) s += ",\"blitzUsed\":true";
    } catch (eBZU) {}
    try {
        local onSk = uSk.getSkillByID("actives.rf_onslaught");
        if (onSk != null && onSk.m.IsSpent) s += ",\"onsUsed\":true";
    } catch (eONU) {}
    try {
        local psSk1 = uSk.getSkillByID("actives.rf_passing_step");
        if (!mountedStep && psSk1 != null)
        {
            if (!psSk1.isHidden() && psSk1.isUsable() && psSk1.isAffordable())
                s += ",\"psRdy\":1";
            local psC = 7;
            try {
                psC = (psSk1.m.RequiredWeaponType == ::Const.Items.WeaponType.Sword ? 1 : 0)
                    | (psSk1.m.RequiredDamageType == ::Const.Damage.DamageType.Cutting ? 2 : 0)
                    | ((psSk1.m.RequiredWeaponType != null && psSk1.m.RequireOffhandFree) ? 4 : 0);
            } catch (ePSC) {}
            if (psC != 7) s += ",\"psCfg\":" + psC;
        }
    } catch (ePR1) {}
    try {
        local mcSk1 = uSk.getSkillByID("actives.rf_move_under_cover");
        if (mcSk1 != null && !mcSk1.isHidden() && mcSk1.isUsable() && mcSk1.isAffordable())
            s += ",\"mcRdy\":1";
    } catch (ePR2) {}
    try {
        local ggSk1 = uSk.getSkillByID("actives.rf_gain_ground");
        if (ggSk1 != null && !ggSk1.isHidden() && ggSk1.isUsable())
        {
            local ggList = null;
            try { ggList = ggSk1.m.ValidTiles; } catch (eGG1) {}
            if (ggList == null) { try { ggList = ggSk1.m.Tiles; } catch (eGG2) {} }
            if (ggList != null && ggList.len() > 0)
            {
                local ggBuf = "";
                local ggCnt = 0;
                foreach (ggt in ggList)
                {
                    if (ggt != null && ggt.IsEmpty)
                    {
                        ggBuf += (ggCnt > 0 ? "," : "") + "[" + ggt.SquareCoords.X + "," + ggt.SquareCoords.Y + "]";
                        if (++ggCnt >= 8) break;
                    }
                }
                if (ggCnt > 0) s += ",\"ggTiles\":[" + ggBuf + "]";
            }
        }
    } catch (ePR3) {}
    if (uSk.hasSkill("actives.hex")) s += ",\"canHex\":true";
    if (uSk.hasSkill("actives.charm")) s += ",\"canCharm\":true";
    if (uSk.hasSkill("actives.gruesome_feast")) s += ",\"canFeast\":true";
    if (uSk.hasSkill("actives.swallow_whole")) s += ",\"canSwallow\":true";
    if (uSk.hasSkill("actives.serpent_hook")) s += ",\"canSHook\":true";
    if (uSk.hasSkill("actives.grow_shield")) s += ",\"canGrowSh\":true";
    if (uSk.hasSkill("actives.tail_slam") || uSk.hasSkill("actives.tail_slam_big") || uSk.hasSkill("actives.tail_slam_split") || uSk.hasSkill("actives.tail_slam_zoc")) s += ",\"canTail\":true";
    if (uSk.hasSkill("actives.gruesome_feast") || uSk.hasSkill("actives.swallow_whole") || u.ClassName == "ghoul" || u.ClassName == "ghoul_high")
    {
        local nTier = uSk.hasSkill("actives.swallow_whole") ? 3 : 1;
        // `in` misses keys that `m` inherits.
        try { nTier = ::Math.max(nTier, ::Math.min(3, u.getSize())); } catch (eNT) {}
        s += ",\"nachT\":" + nTier;
    }
    try { s += this.monsterJson(u, uSk); } catch (ignoredMonster) {}
    if (uSk.hasSkill("actives.root")) s += ",\"canShRoot\":true";
    if (uSk.hasSkill("actives.insects") || uSk.hasSkill("actives.insect_swarm")) s += ",\"canIns\":true";
    if (uSk.hasSkill("actives.goblin_whip")) s += ",\"canGWhip\":true";
    if (uSk.hasSkill("actives.fire_handgonne")) s += ",\"canHGon\":true";
    if (uSk.hasSkill("actives.fire_mortar")) s += ",\"canMort\":true";
    if (uSk.hasSkill("actives.load_mortar")) s += ",\"canLMort\":true";
    try {
        local pounce = uSk.getSkillByID("actives.pale_rending_pounce");
        if (pounce != null && pounce.m.UsedRound == ::Time.getRound()) s += ",\"pounceSpent\":true";
    } catch (ignoredPounce) {}
    try {
        if (u.getFlags().has("bgp_rot_rescued_round") && u.getFlags().getAsInt("bgp_rot_rescued_round") == ::Time.getRound())
            s += ",\"rotResc\":true";
    } catch (ignoredRotResc) {}
    if (uSk.hasSkill("actives.riposte")) s += ",\"canRip\":true";
    try {
        local egSk = uSk.getSkillByID("actives.rf_en_garde_toggle");
        if (egSk != null) {
            try { s += ",\"egReb\":" + (egSk.m.__AdjustRebuke ? "true" : "false"); } catch (ignoredEg) {}
        }
        if (egSk != null && egSk.m.IsOn && egSk.isEnabled())
            s += ",\"hasEnG\":true";
    } catch (eEG) {}
    if (uSk.hasSkill("actives.rally_the_troops")) s += ",\"canRally\":true";
    try {
        local jsSk = uSk.getSkillByID("effects.pale_jade_shell");
        if (jsSk != null)
        {
            local jsSpent = false;
            try { jsSpent = (jsSk.m.Spent == true); } catch (eJSS) {}
            if (jsSpent) s += ",\"jShellSp\":true";
            else s += ",\"hasJShell\":true";
        }
        local juSk = uSk.getSkillByID("effects.pale_jade_undying");
        if (juSk != null)
        {
            local juSpent = false;
            try { juSpent = (juSk.m.Spent == true); } catch (eJUS) {}
            s += ",\"jUndy\":" + (juSpent ? 2 : 1);
        }
        local jgSk = uSk.getSkillByID("effects.pale_jade_guard");
        if (jgSk != null)
        {
            local jgT = 1;
            try { jgT = ::Math.max(1, jgSk.m.Turns.tointeger()); } catch (eJGT) {}
            s += ",\"hasJGuard\":true,\"jGuardT\":" + jgT;
        }
    } catch (eJS) {}
    if (uSk.hasSkill("actives.spider_bite") || uSk.hasSkill("actives.webknecht_bite")) s += ",\"canPois\":true";
    if (uSk.hasSkill("actives.decapitate")) s += ",\"canDecap\":true";
    if (uSk.hasSkill("actives.rf_take_aim")) s += ",\"canTA\":true";
    if (uSk.hasSkill("actives.aimed_shot")) s += ",\"canAim\":true";
    if (uSk.hasSkill("actives.pale_summon_skeleton"))
    {
        s += ",\"canSumS\":true";
        local remSkAct = 0;
        try {
            local sSkA = uSk.getSkillByID("actives.pale_summon_skeleton");
            if (sSkA != null)
                remSkAct = ::Math.max(0, sSkA.getFreeUses() - sSkA.m.FreeUsed);
        } catch (eFSA) {}
        s += ",\"skFree\":" + remSkAct;
    }
    if (uSk.hasSkill("actives.pale_summon_zombie"))
    {
        s += ",\"canSumZ\":true";
        local remZbAct = 0;
        try {
            local sZbA = uSk.getSkillByID("actives.pale_summon_zombie");
            if (sZbA != null)
                remZbAct = ::Math.max(0, sZbA.getFreeUses() - sZbA.m.FreeUsed);
        } catch (eFZA) {}
        s += ",\"zbFree\":" + remZbAct;
    }
    if (uSk.hasSkill("perk.bgp_necro_summon_mastery")) s += ",\"hasSumM\":true";
    local rSk = uSk.getSkillByID("actives.bgp_necro_raise");
    if (rSk != null && !rSk.isHidden())
    {
        s += ",\"canBgpRaise\":true";
        try {
            s += ",\"rAp\":" + rSk.getActionPointCost().tointeger() + ",\"rFat\":" + rSk.getFatigueCost().tointeger() + ",\"rRng\":" + rSk.getMaxRange().tointeger();
        } catch (eRR) {}
    }
    else
    {
        local rVanSk = uSk.getSkillByID("actives.raise_undead");
        if (rVanSk != null && !rVanSk.isHidden()) s += ",\"canRaise\":true";
    }
    local ceSk0 = uSk.getSkillByID("actives.bgp_corpse_explosion");
    if (ceSk0 != null && !ceSk0.isHidden()) s += ",\"canCE\":true";
    local cuSk0 = uSk.getSkillByID("actives.bgp_necro_curse_of_ages");
    if (cuSk0 != null && !cuSk0.isHidden()) s += ",\"canCurse\":true";
    local weaken = uSk.getSkillByID("actives.pale_weaken");
    if (weaken != null)
    {
        local isWkScourge = false;
        try { isWkScourge = (weaken.m.Scourge == true); } catch (eWkS) {}
        local isWkUsed = false;
        try { isWkUsed = (weaken.m.Used == true); } catch (eWkU) {}
        s += ",\"canWeaken\":true,\"wkAp\":" + weaken.getActionPointCost().tointeger()
            + ",\"wkFat\":" + weaken.getFatigueCost().tointeger()
            + ",\"wkRng\":" + weaken.getMaxRange().tointeger()
            + ",\"wkAOE\":" + (isWkScourge ? "true" : "false");
        if (isWkUsed) s += ",\"wkUsed\":true";
    }
    local weakEffect = uSk.getSkillByID("effects.pale_weaken");
    if (weakEffect != null)
        s += ",\"wkTurns\":" + weakEffect.m.Turns + ",\"wkPenalty\":" + weakEffect.m.Penalty;
    local prey = uSk.getSkillByID("effects.pale_prey");
    if (prey != null) s += ",\"preyT\":" + prey.m.Turns;
    if (::Time.getRound() <= 5 && uSk.hasSkill("effects.pale_wight_order")) s += ",\"wightOrder\":true";
    local crusAuraSk = uSk.getSkillByID("effects.pale_crusader_aura_t4");
    if (crusAuraSk != null)
    {
        local crusAuraR = 6;
        try { crusAuraR = ::Math.max(1, ::Math.min(99, crusAuraSk.getEffectiveRadius().tointeger())); } catch (eCrA) {}
        s += ",\"crusAuraR\":" + crusAuraR;
    }
    local isCrusUnit = uSk.hasSkill("racial.pale_crusader_bane_undead");
    if (!isCrusUnit)
    {
        try { if ("PaleSovereign" in ::getroottable()) isCrusUnit = ::PaleSovereign.isCrusaderActor(u); } catch (eCrU) {}
    }
    if (isCrusUnit) s += ",\"isCrus\":true";
    if (uSk.hasSkill("racial.pale_crusader_bane_undead")) s += ",\"crusBane\":true";
    try {
        local bItem = u.getItems().getItemAtSlot(::Const.ItemSlot.Body);
        if (bItem != null && bItem.getID() == "armor.pale_crusader_eternal_plate")
        {
            s += ",\"etPlate\":true";
            if ("LastMitigatedRound" in bItem.m && bItem.m.LastMitigatedRound == ::Time.getRound())
                s += ",\"etPlateUsed\":true";
        }
        local mItem = u.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
        if (uSk.hasSkill("effects.pale_crusader_dawnstar") || (mItem != null && mItem.getID() == "weapon.pale_crusader_dawnstar_sword"))
            s += ",\"dawnstar\":true";
        if (bItem != null && bItem.getID() == "armor.pale_crusader_judgement_coat")
            s += ",\"jCoat\":true";
        if (bItem != null && bItem.getID() == "armor.pale_crusader_cardinal_vestment")
            s += ",\"cardVest\":true";
    } catch (eCrItem) {}
    s += this.serializeActorRound14Json(_ctx);
    // Emit the actual per-actor status: immunity and previously granted vision matter.
    if (uSk.hasSkill("special.night") && cp.IsAffectedByNight)
    {
        s += ",\"nightAffected\":true";
        try {
            local dayProps = clone cp;
            dayProps.RangedDefense /= 0.7;
            s += ",\"nightDefDelta\":" + (dayProps.getRangedDefense().tointeger() - cp.getRangedDefense().tointeger());
        } catch (eNightDef) {}
    }
    local nvSkill = uSk.getSkillByID("actives.grant_night_vision");
    if (nvSkill != null && nvSkill.m.IsSpent) s += ",\"nvSpent\":true";
    if (u.getID() == rootID && !this.isCasterRole(u))
    {
        // Pass the executor's public assessment, including terrain memory, to the root only.
        try {
            local stepInfo = this.assessBattle(_actor, _agent);
            if (stepInfo != null && stepInfo.HoldingHighGroundDef && !this.isRangedRole(u))
                s += ",\"stepFloor\":" + stepInfo.SquadMinLvl.tointeger();
        } catch (eStepInfo) {}
    }
    local csSk = uSk.getSkillByID("actives.pale_corpse_shot");
    if (csSk != null && !csSk.isHidden())
    {
        s += ",\"canCShot\":true";
        s += ",\"csFat\":" + csSk.getFatigueCost().tointeger();
    }
    local ssSk = uSk.getSkillByID("actives.pale_soul_strike");
    if (ssSk != null && !ssSk.isHidden()) s += ",\"canSStrike\":true";
    local scSk = uSk.getSkillByID("actives.pale_soul_chain");
    if (scSk != null && !scSk.isHidden()) s += ",\"canSChain\":true";
    local sbSk = uSk.getSkillByID("actives.pale_soul_bind");
    if (sbSk != null && !sbSk.isHidden()) s += ",\"canSBind\":true";
    if (uSk.hasSkill("actives.possess_undead"))
    {
        s += ",\"canPoss\":true";
        try {
            local poSk = uSk.getSkillByID("actives.possess_undead");
            if (poSk != null)
                s += ",\"posAp\":" + poSk.getActionPointCost().tointeger() + ",\"posFat\":" + poSk.getFatigueCost().tointeger() + ",\"posRng\":" + poSk.getMaxRange().tointeger();
        } catch (ePo) {}
    }
    if (uSk.hasSkill("actives.bgp_necro_infusion")) s += ",\"canInf\":true";
    if (uSk.hasSkill("actives.bgp_necro_flesh_reforge"))
    {
        s += ",\"canReforge\":true";
        try {
            local rfSk = uSk.getSkillByID("actives.bgp_necro_flesh_reforge");
            if (rfSk != null)
                s += ",\"rfAp\":" + rfSk.getActionPointCost().tointeger() + ",\"rfFat\":" + rfSk.getFatigueCost().tointeger() + ",\"rfRng\":" + rfSk.getMaxRange().tointeger();
        } catch (eRF) {}
    }
    local hasValidUnleash = false;
    try {
        foreach (skP in uSk.m.Skills)
        {
            if (skP == null) continue;
            local pSid = skP.getID();
            if (this.isUnleashPetSkillID(pSid) && this.hasValidUnleashTile(skP, ut))
            {
                hasValidUnleash = true;
                break;
            }
        }
    } catch (eUP) {}
    if (hasValidUnleash)
    {
        s += ",\"canUnlPet\":true";
        if (this.isCasterRole(u))
        {
            local unlLSk = uSk.getSkillByID("actives.unleash_companion");
            if (this.hasValidUnleashTile(unlLSk, ut)) s += ",\"canUnlLich\":true";
        }
        s += this.serializeEquippedPetStats(u, uSk, cp);
    }
    return s;
};

// Round 14 (#149-#163): Pale Sovereign formation/jade/marrow and Crusader skills/effects/equipment fields.
F.serializeActorRound14Json <- function( _ctx )
{
    local u = _ctx.u, ut = _ctx.ut, isAlly = _ctx.isAlly, uSk = _ctx.uSk, s = "";
    local hasPale = ("PaleSovereign" in ::getroottable()) && ::PaleSovereign != null;
    local isPalePermUd = false;
    if (hasPale)
    {
        local PS = ::PaleSovereign;
        try {
            if (PS.isActive() && PS.isChief(u)) s += ",\"isPaleChief\":true";
        } catch (eR14C) {}
        try {
            if (isAlly && PS.isPaleUndeadActor(u)) s += ",\"isPaleUd\":true";
        } catch (eR14PU) {}
        try {
            isPalePermUd = (PS.isUndead(u) == true);
            if (isPalePermUd) s += ",\"isPalePermUd\":true";
        } catch (eR14PPU) {}
        try {
            if (PS.isChampionActor(u)) s += ",\"isPaleChmp\":true";
        } catch (eR14PC) {}
        try {
            if (PS.isNecroHandler(u)) s += ",\"isNecHnd\":true";
        } catch (eR14NH) {}
        try {
            s += ",\"isCrusUd\":" + (PS.isUndeadTarget(u) ? "true" : "false");
        } catch (eR14CU) {}

        // #149 Scourge Formation eligibility, unit class, and root-baked neighbor count.
        try {
            local formEff = uSk.getSkillByID("effects.pale_scourge_formation");
            if (formEff != null && formEff.isActiveFor(u))
            {
                local isArch = false;
                try { isArch = (formEff.isRangedUnit(u) == true); } catch (eSFK) {
                    try { isArch = (PS.scourgeRefineKind(u) == "archer"); } catch (eSFK2) {}
                }
                local maxD = isArch ? 2 : 1;
                local sfN = 0;
                try { sfN = ::Math.max(0, formEff.countNearbyFriendlyUndead(u, maxD).tointeger()); } catch (eSFN) {
                    if (ut != null && ("visActors" in _ctx) && _ctx.visActors != null)
                    {
                        foreach (vu in _ctx.visActors)
                        {
                            if (vu == null || ::MSU.isNull(vu) || vu.getID() == u.getID() || !vu.isAlive() || vu.isDying() || !vu.isPlacedOnMap())
                                continue;
                            if (!PS.isFriendlyUndead(vu)) continue;
                            local vt = vu.getTile();
                            if (vt != null && ut.getDistanceTo(vt) <= maxD) ++sfN;
                        }
                    }
                }
                s += ",\"sfElig\":true,\"sfArch\":" + (isArch ? "true" : "false") + ",\"sfN\":" + sfN;
            }
        } catch (eSF) {}

        // #150 Jade Leader source type, root-baked base aura flag, echo fallback, and Doom marks.
        try {
            if (uSk.hasSkill("effects.pale_jade_leader"))
            {
                local jAura = PS.leaderAura(u).tointeger();
                if (jAura > 0 && jAura <= 3) s += ",\"jLead\":" + jAura;
            }
        } catch (eJL) {}
    }

    local hasJLAura = uSk.hasSkill("effects.pale_jade_leader_aura");
    if (hasJLAura) s += ",\"jLAuraOn\":true";
    else if (isPalePermUd) s += ",\"jLAuraOn\":false";
    if (uSk.hasSkill("effects.pale_leader_echo")) s += ",\"hasLEcho\":true";
    try {
        local smEff = uSk.getSkillByID("effects.pale_shot_mark");
        if (smEff != null)
        {
            local smT = 2;
            try { smT = ::Math.max(1, smEff.m.Turns.tointeger()); } catch (eSMT) {}
            s += ",\"shotMarkT\":" + smT;
        }
    } catch (eSM) {}
    if (uSk.hasSkill("effects.pale_doom_mark")) s += ",\"doomMarkOn\":true";

    // #152 Marrow Paste DoT bitmask: bit0=bleed, bit1=acid, bit2=burn (matches pale_marrow_paste_skill.nut:64).
    try {
        local mpDotMask = 0;
        foreach (skMp in uSk.m.Skills)
        {
            if (skMp == null) continue;
            local isG = false;
            try { isG = skMp.isGarbage(); } catch (eMpG) {}
            if (isG) continue;
            local mpId = skMp.getID();
            if (mpId.find("effects.") == 0)
            {
                if (mpId.find("bleed") != null) mpDotMask = mpDotMask | 1;
                if (mpId.find("acid") != null) mpDotMask = mpDotMask | 2;
                if (mpId.find("burn") != null) mpDotMask = mpDotMask | 4;
            }
        }
        if (mpDotMask != 0) s += ",\"mpDotMask\":" + mpDotMask;
    } catch (eMp) {}

    // #153-#161 Crusader skill counters (always emit 0 / -1 when skill exists), wrath, and active effects.
    local isHighPr = false;
    try {
        local sanSk = uSk.getSkillByID("actives.pale_crusader_sanctify");
        if (sanSk != null)
        {
            local sanCd = 0;
            try { sanCd = ::Math.max(0, sanSk.m.CooldownLeft.tointeger()); } catch (eS1) {}
            try { if (sanSk.m.IsHighPriest == true) isHighPr = true; } catch (eS2) {}
            s += ",\"crSanCd\":" + sanCd;
        }
        local merSk = uSk.getSkillByID("actives.pale_crusader_mercy");
        if (merSk != null)
        {
            local merCd = 0;
            try { merCd = ::Math.max(0, merSk.m.CooldownLeft.tointeger()); } catch (eM1) {}
            s += ",\"crMerCd\":" + merCd;
        }
        local redSk = uSk.getSkillByID("actives.pale_crusader_redemption");
        if (redSk != null)
        {
            local redCd = 0, redU = 3;
            try { redCd = ::Math.max(0, redSk.m.CooldownLeft.tointeger()); } catch (eR1) {}
            try { redU = ::Math.max(0, redSk.m.UsesLeft.tointeger()); } catch (eR2) {}
            s += ",\"crRedCd\":" + redCd + ",\"crRedU\":" + redU;
        }
        local bleSk = uSk.getSkillByID("actives.pale_crusader_blessing");
        if (bleSk != null)
        {
            local bleCd = 0;
            try { bleCd = ::Math.max(0, bleSk.m.CooldownLeft.tointeger()); } catch (eB1) {}
            try { if (bleSk.m.IsHighPriest == true) isHighPr = true; } catch (eB2) {}
            s += ",\"crBleCd\":" + bleCd;
        }
        if (isHighPr) s += ",\"isHighPr\":true";
        local insSk = uSk.getSkillByID("actives.pale_crusader_inspiration");
        if (insSk != null)
        {
            local insU = 2;
            try { insU = ::Math.max(0, insSk.m.UsesLeft.tointeger()); } catch (eI1) {}
            s += ",\"crInsU\":" + insU;
        }
        local clnSk = uSk.getSkillByID("actives.pale_crusader_cleanse_ally");
        if (clnSk != null)
        {
            local clnCd = 0;
            try { clnCd = ::Math.max(0, clnSk.m.CooldownLeft.tointeger()); } catch (eC1) {}
            s += ",\"crClnCd\":" + clnCd;
        }
        local flgSk = uSk.getSkillByID("actives.pale_crusader_flagellate");
        if (flgSk != null)
        {
            local flgCd = 0;
            try { flgCd = ::Math.max(0, flgSk.m.CooldownLeft.tointeger()); } catch (eF1) {}
            s += ",\"crFlgCd\":" + flgCd;
        }
        local indSk = uSk.getSkillByID("actives.pale_crusader_indictment");
        if (indSk != null)
        {
            local indU = 2, indLR = -1, indXbow = false;
            try { indU = ::Math.max(0, indSk.m.UsesLeft.tointeger()); } catch (eInd1) {}
            try { indLR = indSk.m.LastRoundUsed.tointeger(); } catch (eInd2) {}
            try { indXbow = (indSk.isDesecratedCrossbowCast() == true); } catch (eInd3) {}
            s += ",\"crIndU\":" + indU + ",\"crIndLR\":" + indLR + ",\"crIndXbow\":" + (indXbow ? "true" : "false");
        }
        local wrathSk = uSk.getSkillByID("effects.pale_crusader_wrath");
        local smiteSk = uSk.getSkillByID("actives.pale_crusader_holy_smite");
        if (wrathSk != null || smiteSk != null)
        {
            local wSt = 0;
            if (wrathSk != null)
            {
                try { wSt = ::Math.max(0, wrathSk.m.Stacks.tointeger()); } catch (eW1) {}
                try { if (wrathSk.m.MaxStacks != 3) s += ",\"crWrathM\":" + wrathSk.m.MaxStacks.tointeger(); } catch (eW2) {}
                try { s += ",\"crWrathS\":[" + wrathSk.m.ArmorDmgPerStack + "," + wrathSk.m.InitPerStack + "]"; } catch (eW3) {}
            }
            s += ",\"crWrath\":" + wSt;
        }
    } catch (eCrSk) {}

    // Active Crusader buffs, debuffs, burns, and extra cleanse-only statuses.
    try {
        local sancE = uSk.getSkillByID("effects.pale_crusader_sanctified");
        if (sancE != null)
        {
            local t = 2;
            try { t = ::Math.max(1, sancE.m.TurnsLeft.tointeger()); } catch (e1) {}
            s += ",\"crSancT\":" + t;
        }
        local lshE = uSk.getSkillByID("effects.pale_crusader_light_shield");
        if (lshE != null)
        {
            local t = 1;
            try { t = ::Math.max(1, lshE.m.TurnsLeft.tointeger()); } catch (e2) {}
            s += ",\"crLShT\":" + t;
        }
        local baptE = uSk.getSkillByID("effects.pale_crusader_baptism_burn");
        if (baptE != null)
        {
            local t = 2;
            try { t = ::Math.max(1, baptE.m.TurnsLeft.tointeger()); } catch (e3) {}
            s += ",\"crBaptT\":" + t;
        }
        local blesE = uSk.getSkillByID("effects.pale_crusader_blessed");
        if (blesE != null)
        {
            local t = 2, m = 15;
            try { t = ::Math.max(1, blesE.m.TurnsLeft.tointeger()); } catch (e4a) {}
            try { m = ::Math.max(1, blesE.m.MeleeBonus.tointeger()); } catch (e4b) {}
            s += ",\"crBlesT\":" + t + ",\"crBlesM\":" + m;
        }
        local prayE = uSk.getSkillByID("effects.pale_crusader_holy_prayer");
        if (prayE != null)
        {
            local t = 2;
            try { t = ::Math.max(1, prayE.m.TurnsLeft.tointeger()); } catch (e5) {}
            s += ",\"crPrayT\":" + t;
        }
        local zealE = uSk.getSkillByID("effects.pale_crusader_cleansed_zeal");
        if (zealE != null)
        {
            local t = 2;
            try { t = ::Math.max(1, zealE.m.TurnsLeft.tointeger()); } catch (e6) {}
            s += ",\"crZealT\":" + t;
        }
        local fervE = uSk.getSkillByID("effects.pale_crusader_flagellate_fervor");
        if (fervE != null)
        {
            local t = 2;
            try { t = ::Math.max(1, fervE.m.TurnsLeft.tointeger()); } catch (e7) {}
            s += ",\"crFervT\":" + t;
        }
        local indE = uSk.getSkillByID("effects.pale_crusader_indicted");
        if (indE != null)
        {
            local t = 2;
            try { t = ::Math.max(1, indE.m.TurnsLeft.tointeger()); } catch (e8) {}
            s += ",\"crIndT\":" + t;
        }
        if (uSk.hasSkill("effects.poison")) s += ",\"hasGenPois\":true";
        if (uSk.hasSkill("effects.bgp_fly_swarm")) s += ",\"hasFlySwarm\":true";
        local rfdE = uSk.getSkillByID("effects.rf_dazed");
        if (rfdE != null)
        {
            local t = 1;
            try { t = ::Math.max(1, rfdE.m.TurnsLeft.tointeger()); } catch (e9) {}
            s += ",\"rfDazeT\":" + t;
        }
    } catch (eCrEff) {}

    // #163 Radiant Scepter source and baked +6 Bravery aura state (do not read m.IsActiveAura, which is false on bearer).
    try {
        if (uSk.hasSkill("effects.pale_crusader_radiant_scepter")) s += ",\"radScep\":true";
        if (uSk.hasSkill("effects.pale_crusader_radiant_scepter_buff"))
        {
            local radOn = false;
            if (ut != null && ("visActors" in _ctx) && _ctx.visActors != null)
            {
                foreach (va in _ctx.visActors)
                {
                    if (va == null || ::MSU.isNull(va) || !va.isAlive() || va.isDying() || !va.isPlacedOnMap()) continue;
                    if (!va.isAlliedWith(u)) continue;
                    local vt = va.getTile();
                    if (vt != null && va.getSkills().hasSkill("effects.pale_crusader_radiant_scepter") && ut.getDistanceTo(vt) <= 4)
                    {
                        radOn = true;
                        break;
                    }
                }
            }
            s += ",\"radScepOn\":" + (radOn ? "true" : "false");
        }
    } catch (eRad) {}

    // Champion inspiration, Druid Beast Aura, and enemy-safe Davkul Abyssal Resonance root-baked deltas.
    try {
        local chInsp = uSk.getSkillByID("effects.rf_inspired_by_champion");
        if (chInsp != null && chInsp.m.Difference > 0)
            s += ",\"champBrv\":" + (::Math.round(chInsp.m.Difference * 100.0) / 100.0);
    } catch (eChI) {}
    try {
        local drAura = uSk.getSkillByID("effects.druid_beast_aura");
        if (drAura != null && drAura.m.IsAuraActive)
            s += ",\"druidAuraOn\":true";
    } catch (eDrA) {}
    try {
        local davP = uSk.getSkillByID("perk.pale_davkul_abyssal_resonance");
        if (davP != null)
        {
            local bp = u.getBaseProperties();
            local dBrv = ::Math.floor(bp.Bravery * davP.m.BraveryRatio).tointeger();
            local dMd = ::Math.floor(bp.MeleeDefense * davP.m.MDefRatio).tointeger();
            s += ",\"davRes\":[" + davP.m.Radius.tointeger() + "," + dBrv + "," + dMd + "]";
        }
        local davE = uSk.getSkillByID("effects.pale_davkul_resonance_aura");
        if (davE != null && davE.m.Active && (davE.m.BonusBravery > 0 || davE.m.BonusMDef > 0))
            s += ",\"davResB\":[" + davE.m.BonusBravery.tointeger() + "," + davE.m.BonusMDef.tointeger() + "]";
    } catch (eDavR) {}

    return s;
};

F.serializeActorBagJson <- function( _ctx )
{
    local u = _ctx.u, uSk = _ctx.uSk, cp = _ctx.cp, s = "";
    if (u.ClassName == "ghost" || u.ClassName == "rf_banshee") s += ",\"isGhostCls\":true";
    else if (u.ClassName == "orc_berserker") s += ",\"isBerserker\":true";
    try {
        local bNet = false, bNetLight = false, bWhip = false, bPole = false, bJav = false, bTAxe = false, bDag = false, bHGon = false;
        local bNetCost = null, bDisCost = null, bNetCount = 0;
        local bBombCosts = [null, null, null, null, null, null];
        local uItemsB = u.getItems();
        local curMainS = uItemsB.getItemAtSlot(::Const.ItemSlot.Mainhand);
        local curOffS = uItemsB.getItemAtSlot(::Const.ItemSlot.Offhand);
        local needDropMainS = (curMainS != null && curMainS.getBlockedSlotType() == ::Const.ItemSlot.Offhand);
        local bagCapOkS = (!needDropMainS || curOffS == null || this.emptyBagSlots(uItemsB) > 0);
        local estActApS = this.planBBagActionAP(uSk);
        local hasFreeOffTrS = false;
        try {
            local otS = uSk.getSkillByID("perk.rf_offhand_training");
            if (otS != null && !otS.m.IsSpent) hasFreeOffTrS = true;
        } catch (eOTS) {}
        local fatMultS = 1.0, fatAddS = 0;
        try { fatMultS = cp.FatigueEffectMult.tofloat(); } catch (eFMS) { fatMultS = 1.0; }
        try { fatAddS = cp.FatigueOnSkillUse.tointeger(); } catch (eFAS) { fatAddS = 0; }
        local specThrS = false;
        try { specThrS = (cp.IsSpecializedInThrowing == true); } catch (eSTS) {}
        local usesFatS = this.planBUsesFatigue(cp);
        local function calcBagFinalFat(_baseF, _specMult) {
            if (!usesFatS) return 0;
            local raw = _baseF.tofloat() * _specMult * fatMultS + fatAddS.tofloat();
            local r10 = ::Math.round(raw * 10.0) / 10.0;
            local c = ::Math.ceil(r10).tointeger();
            return c < 0 ? 0 : c;
        }
        local equipBombM = 0;
        local slingBombM = 0;
        local bagBombM = 0;
        local bagBombLightM = 0;
        foreach (bPair in [
            [1, "actives.throw_fire_bomb", "actives.sling_fire_bomb", "actives.rf_sling_fire_bomb"],
            [2, "actives.throw_daze_bomb", "actives.sling_daze_bomb", "actives.rf_sling_daze_bomb"],
            [4, "actives.throw_smoke_bomb", "actives.sling_smoke_bomb", "actives.rf_sling_smoke_bomb"],
            [8, "actives.throw_acid_flask", "actives.sling_acid_flask", "actives.rf_sling_acid_flask"],
            [16, "actives.throw_holy_water", "actives.sling_holy_water", "actives.rf_sling_holy_water"]
        ])
        {
            local bs1 = uSk.getSkillByID(bPair[1]);
            local bs2 = uSk.getSkillByID(bPair[2]);
            local bs3 = uSk.getSkillByID(bPair[3]);
            local hasThrowB = (bs1 != null && !bs1.isHidden() && bs1.isUsable());
            local hasSlingB = ((bs2 != null && !bs2.isHidden() && bs2.isUsable())
                || (bs3 != null && !bs3.isHidden() && bs3.isUsable()));
            if (hasThrowB || hasSlingB)
            {
                equipBombM = equipBombM | bPair[0];
                if (hasSlingB)
                {
                    slingBombM = slingBombM | bPair[0];
                    equipBombM = equipBombM | 32;
                }
            }
        }
        local gcEqSk = uSk.getSkillByID("actives.rf_throw_grave_chill_bomb");
        if (gcEqSk != null && !gcEqSk.isHidden() && gcEqSk.isUsable())
            equipBombM = equipBombM | 128;
        local bagSlotArr = [], grantPlan=null;
        try { grantPlan=this.weaponGrantPlan(u); } catch (ignoreGrant) {}
        foreach (bi in u.getItems().getAllItemsAtSlot(::Const.ItemSlot.Bag))
        {
            if (bi == null) continue;
            local bid = bi.getID();
            local biLight = false;
            try { biLight = (bi.getStaminaModifier().tointeger() > -10); } catch (eBiL) {}
            local bSubS = -1;
            if (bid.find("fire_bomb") != null) { bagBombM = bagBombM | 1; if (biLight) bagBombLightM = bagBombLightM | 1; bSubS = 0; }
            else if (bid.find("daze_bomb") != null) { bagBombM = bagBombM | 2; if (biLight) bagBombLightM = bagBombLightM | 2; bSubS = 1; }
            else if (bid.find("smoke_bomb") != null) { bagBombM = bagBombM | 4; if (biLight) bagBombLightM = bagBombLightM | 4; bSubS = 2; }
            else if (bid.find("acid_flask") != null) { bagBombM = bagBombM | 8; if (biLight) bagBombLightM = bagBombLightM | 8; bSubS = 3; }
            else if (bid.find("holy_water") != null) { bagBombM = bagBombM | 16; if (biLight) bagBombLightM = bagBombLightM | 16; bSubS = 4; }
            else if (bid.find("grave_chill_bomb") != null) { bagBombM = bagBombM | 128; if (biLight) bagBombLightM = bagBombLightM | 128; bSubS = 5; }
            if (bSubS >= 0 && bagCapOkS)
            {
                try {
                    local swBS = [];
                    if (needDropMainS) swBS.push(curMainS);
                    if (curOffS != null) swBS.push(curOffS);
                    swBS.push(bi);
                    if (uItemsB.isActionAffordable(swBS))
                    {
                        local swBAp = uItemsB.getActionCost(swBS).tointeger();
                        local skBAp = (hasFreeOffTrS && biLight && !needDropMainS && curOffS == null) ? 0 : estActApS;
                        local skBFat = calcBagFinalFat(20, (bSubS == 5 && specThrS) ? 0.75 : 1.0);
                        local prevBC = bBombCosts[bSubS];
                        if (prevBC == null || (swBAp + skBAp) < (prevBC[0] + prevBC[1])
                            || ((swBAp + skBAp) == (prevBC[0] + prevBC[1]) && skBFat < prevBC[2]))
                        {
                            bBombCosts[bSubS] = [swBAp, skBAp, skBFat];
                        }
                    }
                } catch (eBBC) {}
            }
            local isP = (bid.find("billhook") != null || bid.find("pike") != null || bid.find("pole") != null);
            local isJ = (bid.find("javelin") != null || bid.find("throwing_axe") != null);
            local isD = (bid.find("dagger") != null || bid.find("rondel") != null || bid.find("qatal") != null);
            local isW = (bid.find("whip") != null);
            local isHG = bid.find("handgonne") != null;
            try { if (!isP && bi.isWeaponType(::Const.Items.WeaponType.Polearm)) isP = true; } catch (eBP1) {}
            try { if (!isJ && bi.isWeaponType(::Const.Items.WeaponType.Throwing)) isJ = true; } catch (eBP2) {}
            try { if (!isD && bi.isWeaponType(::Const.Items.WeaponType.Dagger)) isD = true; } catch (eBP3) {}
            try { if (!isHG && bi.isWeaponType(::Const.Items.WeaponType.Firearm) && ::MSU.isIn("isLoaded",bi,true)) isHG = true; } catch (eBP4) {}
            if (bid == "tool.throwing_net" || bid == "tool.reinforced_throwing_net")
            {
                bNet = true; ++bNetCount;
                if (biLight) bNetLight = true;
                if (bagCapOkS)
                {
                    try {
                        local swNS = [];
                        if (needDropMainS) swNS.push(curMainS);
                        if (curOffS != null) swNS.push(curOffS);
                        swNS.push(bi);
                        if (uItemsB.isActionAffordable(swNS))
                        {
                            local swNAp = uItemsB.getActionCost(swNS).tointeger();
                            local skNAp = (hasFreeOffTrS && biLight && !needDropMainS && curOffS == null) ? 0 : estActApS;
                            local skNFat = calcBagFinalFat(25, specThrS ? 0.75 : 1.0);
                            if (bNetCost == null || (swNAp + skNAp) < (bNetCost[0] + bNetCost[1])
                                || ((swNAp + skNAp) == (bNetCost[0] + bNetCost[1]) && skNFat < bNetCost[2]))
                            {
                                bNetCost = [swNAp, skNAp, skNFat];
                            }
                        }
                    } catch (eBNC) {}
                }
            }
            if (isW)
            {
                bWhip = true;
                try {
                    local needDropOffS = (curOffS != null && bi.getBlockedSlotType() == ::Const.ItemSlot.Offhand);
                    local bagCapWhipOk = (!needDropOffS || curMainS == null || this.emptyBagSlots(uItemsB) > 0);
                    if (bagCapWhipOk)
                    {
                        local swDS = [];
                        if (curMainS != null) swDS.push(curMainS);
                        if (needDropOffS) swDS.push(curOffS);
                        swDS.push(bi);
                        if (uItemsB.isActionAffordable(swDS))
                        {
                            local swWAp = uItemsB.getActionCost(swDS).tointeger();
                            local skWFat = this.planBWhipFatigue(cp, uSk, bi, needDropOffS ? null : curOffS);
                            if (bDisCost == null || (swWAp + estActApS) < (bDisCost[0] + bDisCost[1])
                                || ((swWAp + estActApS) == (bDisCost[0] + bDisCost[1]) && skWFat < bDisCost[2]))
                            {
                                bDisCost = [swWAp, estActApS, skWFat];
                            }
                        }
                    }
                } catch (eBDC) {}
            }
            if (!bPole && isP) bPole = true;
            if (!bJav && isJ) bJav = true;
            if (!bTAxe && bid.find("throwing_axe") != null) bTAxe = true;
            if (!bDag && isD) bDag = true;
            local hgLoaded = false;
            if (isHG)
            {
                try { if (bi.isLoaded()) { bHGon = true; hgLoaded = true; } } catch (eBHL) {}
            }
            // Gen 87 Pillar 1: Capture top-2 real swappable bag weapons (`[kind,ap,fat,rmin,rmax,hitb,dMin,dMax,armPct,dirPct,ammo,bfl,types,reach]`)
            local bKind = 0;
            if (isHG) bKind = 4;
            else if (isP) bKind = 1;
            else if (isJ) bKind = 2;
            else if (isD) bKind = 3;
            else if (isW) bKind = 5;
            else {
                try { if (bi.isItemType(::Const.Items.ItemType.Weapon)) bKind = 6; } catch (eBW) {}
            }
            if (bKind > 0 && bagSlotArr.len() < 2)
            {
                local bdMin = 30, bdMax = 45, bArmP = 100, bDirP = 30, bAmmo = 0;
                local bIs2H = 0, bIsRng = 0, bAp = 4, bFat = 10, bRMin = 1, bRMax = 1, bHitB = 0;
                try { bdMin = bi.getRegularDamage().tointeger(); } catch (eBD1) { try { bdMin = bi.m.RegularDamage.tointeger(); } catch (eBD1b) {} }
                try { bdMax = bi.getRegularDamageMax().tointeger(); } catch (eBD2) { try { bdMax = bi.m.RegularDamageMax.tointeger(); } catch (eBD2b) {} }
                try { bArmP = ::Math.round(bi.m.ArmorDamageMult * 100.0).tointeger(); } catch (eBA1) { try { bArmP = ::Math.round(bi.getArmorDamageMult() * 100.0).tointeger(); } catch (eBA2) {} }
                try { bDirP = ::Math.round(bi.m.DirectDamageMult * 100.0).tointeger(); } catch (eBDr) {}
                try { bAmmo = bi.getAmmo().tointeger(); } catch (eBAm) {}
                try { if (bi.isItemType(::Const.Items.ItemType.TwoHanded)) bIs2H = 1; } catch (eB2) {}
                try { if (bi.isItemType(::Const.Items.ItemType.RangedWeapon)) bIsRng = 1; } catch (eBR) {}
                // A throwing spear counts no missiles: it is one (2H slings also have AmmoMax == 0).
                local isTSpear = false;
                try { isTSpear = (bKind == 2 && bid.find("sling") == null && (bid.find("throwing_spear") != null || (bIs2H == 0 && bi.getAmmoMax() == 0))); } catch (eTSp) {}
                if (isTSpear) bAmmo = 1;
                if (bKind == 1) { bAp = 5; bFat = 12; bRMin = 1; bRMax = 2; bHitB = 5; bIs2H = 1; }
                else if (bKind == 2) { bAp = 4; bFat = isTSpear ? 12 : 10; bRMin = 2; bRMax = 4; bHitB = (bid.find("throwing_axe") != null) ? 15 : 20; bIsRng = 1; }
                else if (bKind == 3) { bAp = 4; bFat = 12; bRMin = 1; bRMax = 1; }
                else if (bKind == 4) { bAp = 3; bFat = 4; bRMin = 1; bRMax = 2; bIs2H = 1; bIsRng = 1; }
                else if (bKind == 5) { bAp = 4; bFat = 12; bRMin = 1; bRMax = 3; }
                else if (bIs2H == 1) { bAp = 6; bFat = 15; }
                local bfl = (bIs2H ? 1 : 0) | (bIsRng ? 2 : 0) | (hgLoaded ? 4 : 0) | (bKind == 4 ? 8 : 0) | (isTSpear ? 64 : 0);
                local bGrant="{}", quote={ap=null,fat=null,reduce=null};
                try { bGrant=this.handGrantJson(u,bi,grantPlan,false,quote); } catch (ignoreItemGrant) {}
                if (bi.isWeaponType(::Const.Items.WeaponType.Bow)) bfl = bfl | 20; // Bows are ready without a reload.
                if (bi.isWeaponType(::Const.Items.WeaponType.Crossbow)) bfl = bfl | 32;
                if ((bfl & 48)!=0 || bKind==4)
                {
                    try {
                        if ((bfl & 48)!=0 && ::MSU.isIn("isLoaded",bi,true) && bi.isLoaded()) bfl = bfl | 4;
                        local need = (bfl & 16)!=0 ? ::Const.Items.AmmoType.Arrows :
                            (bfl & 32)!=0 ? ::Const.Items.AmmoType.Bolts : ::Const.Items.AmmoType.Powder;
                        local reserve = 0, quiver = u.getItems().getItemAtSlot(::Const.ItemSlot.Ammo);
                        if (quiver!=null && quiver!=-1 && quiver.getAmmoType()==need) reserve+=quiver.getAmmo();
                        foreach (ammoItem in u.getItems().getAllItemsAtSlot(::Const.ItemSlot.Bag))
                            if (ammoItem!=null && ammoItem.isItemType(::Const.Items.ItemType.Ammo) && ammoItem.getAmmoType()==need)
                                reserve+=ammoItem.getAmmo();
                        bAmmo=::Math.min(60,reserve.tointeger());
                        if ((bfl & 48)!=0)
                        {
                            bfl=bfl | 2;
                            bRMax=bi.getRangeMax();
                            bAp=(bfl & 32)!=0 ? 3 : 4;
                            bFat=(bfl & 32)!=0 ? 5 : 15;
                        }
                    } catch (ignoreReserve) {}
                }
                if (quote.ap!=null) bAp=quote.ap;
                if (quote.fat!=null && (bKind==4 || (bfl & 48)!=0 || bIsRng==0)) bFat=quote.fat;
                if (quote.reduce!=null && bFat>0)
                {
                    local r=quote.reduce, discount=::BBFusion.value(r.Stats,"FAT");
                    bFat=::Math.max(0,bFat-(r.Version>=3?discount: ::BBFusion.change(bFat,discount)));
                }
                local bTypes = 0, bReach = -1;
                try { bTypes = this.weaponTypeBits(bi); } catch (eBTy) {}
                try { bReach = bi.m.Reach.tointeger(); } catch (eBRe) {}
                bagSlotArr.push("[" + bKind + "," + bAp + "," + bFat + "," + bRMin + "," + bRMax + "," + bHitB + "," + bdMin + "," + bdMax + "," + bArmP + "," + bDirP + "," + bAmmo + "," + bfl + "," + bTypes + "," + bReach + "," + this.channelWeaponJson(u, bi) + "," + bi.getInstanceID() + "," + bGrant + "]");
            }
        }
        local onlyInBagM = bagBombM & (~(equipBombM & 159));
        if (bNet)
        {
            s += ",\"bagNet\":true,\"bagNets\":" + bNetCount;
            if (bNetLight) s += ",\"bagNetLight\":true";
            if (bNetCost != null) s += ",\"bagNetC\":[" + bNetCost[0] + "," + bNetCost[1] + "," + bNetCost[2] + "]";
            else s += ",\"bagNetC\":[-2,0,0]";
        }
        if (bWhip)
        {
            s += ",\"bagWhip\":true";
            if (bDisCost != null) s += ",\"bagDisC\":[" + bDisCost[0] + "," + bDisCost[1] + "," + bDisCost[2] + "]";
            else s += ",\"bagDisC\":[-2,0,0]";
            if (u.getID() == _ctx.rootID) {
                local ids = "";
                if (bDisCost != null && !u.isDisarmed() && !uSk.hasSkill("effects.disarmed")
                    && uSk.getSkillByID("actives.disarm") == null
                    && u.getActionPoints() >= bDisCost[0] + bDisCost[1]
                    && (!usesFatS || u.getFatigue() + bDisCost[2] <= u.getFatigueMax()))
                    foreach (target in this.planBDisarmTargets(u.getTile(), cp, _ctx.visActors))
                        ids += (ids.len() ? "," : "") + target.getID();
                s += ",\"bagDisTargets\":[" + ids + "]";
            }
        }
        if (onlyInBagM != 0)
        {
            local bmParts = [];
            local bmBits = [1, 2, 4, 8, 16, 128];
            for (local bsi = 0; bsi < 6; ++bsi)
            {
                if ((onlyInBagM & bmBits[bsi]) != 0 && bBombCosts[bsi] != null)
                {
                    local bc = bBombCosts[bsi];
                    bmParts.push("[" + bsi + "," + bc[0] + "," + bc[1] + "," + bc[2] + "]");
                }
            }
            // Always emit `bagBombCM` whenever `onlyInBagM != 0` (even as `[]`) so Rust distinguishes
            // "currently unswappable bag bomb" from a legacy client omitting quotes.
            local bmBuf = "";
            foreach (bmi, bms in bmParts) bmBuf += (bmi > 0 ? "," : "") + bms;
            s += ",\"bagBombCM\":[" + bmBuf + "]";
        }
        if (bPole) s += ",\"bagPole\":true";
        if (bJav) s += ",\"bagJav\":true";
        if (bTAxe) s += ",\"bagTAxe\":true";
        if (bDag) s += ",\"bagDag\":true";
        if (bHGon) s += ",\"bagHGon\":true";
        local bombM = equipBombM | bagBombM | (onlyInBagM != 0 ? 64 : 0);
        if (bombM != 0) s += ",\"bombs\":" + bombM;
        if (slingBombM != 0) s += ",\"slingBombs\":" + slingBombM;
        if (onlyInBagM != 0) s += ",\"bagBombs\":" + onlyInBagM;
        if (bagBombLightM != 0) s += ",\"bagBombLight\":" + bagBombLightM;
        if (bagSlotArr.len() > 0)
        {
            try { s += ",\"handGrant\":"+this.handGrantJson(u,curMainS,grantPlan,true); } catch (ignoreHandGrant) {}
            local bsBuf = "";
            foreach (bi2, bsItem in bagSlotArr) bsBuf += (bi2 > 0 ? "," : "") + bsItem;
            s += ",\"bagSlots\":[" + bsBuf + "]";
        }
    } catch (eBg) {}
    if (uSk.hasSkill("perk.battle_forged")) s += ",\"hasBF\":true";
    if (uSk.hasSkill("perk.nimble"))
    {
        s += ",\"hasNim\":true";
        try {
            local nSk = uSk.getSkillByID("perk.nimble");
            if (nSk != null)
                s += ",\"nimHp\":" + (::Math.round(nSk.getHitpointsDamage() * 1000.0) / 1000.0) + ",\"nimArm\":" + (::Math.round(nSk.getArmorDamage() * 1000.0) / 1000.0);
        } catch (eNim) {}
    }
    return s;
};
