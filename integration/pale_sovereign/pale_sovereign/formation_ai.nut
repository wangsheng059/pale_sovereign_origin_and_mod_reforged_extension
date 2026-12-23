local S = ::PaleSovereign;
::MSU.AI.addBehavior("PaleFormation", "Pale.Formation", ::Const.AI.Behavior.Order.EngageMelee, ::Const.AI.Behavior.Score.Attack);
// Run Phase-1 Undead Wait & Champion Rotation BEFORE Shieldwall & Attacks.
::MSU.AI.addBehavior("PaleUndeadWait", "Pale.UndeadWait", 18, ::Const.AI.Behavior.Score.Attack);
::MSU.AI.addBehavior("PaleChampionRotation", "Pale.ChampionRotation", 20, ::Const.AI.Behavior.Score.Attack);

S.applyAggressiveSummonAI <- function( _actor )
{
    if (_actor == null || ::MSU.isNull(_actor))
        return;
    local agent = null;
    try { agent = _actor.getAIAgent(); } catch (e) { agent = null; }
    if (agent == null)
        return;
    local p = null;
    try { p = agent.getProperties(); } catch (e1) { p = null; }
    if (p == null)
    {
        try { p = agent.m.Properties; } catch (e2) { p = null; }
    }
    if (p == null)
        return;
    p.OverallDefensivenessMult = 0.0;
    p.OverallFormationMult = 0.0;
    p.OverallMagnetismMult = 0.0;
    p.EngageTargetMultipleOpponentsMult = 0.0;
    p.EngageTargetAlreadyBeingEngagedMult = 0.35;
    p.EngageTargetArmedWithRangedWeaponMult = 1.25;
    p.EngageLockDownTargetMult = 1.5;
    p.EngageOnBadTerrainPenaltyMult = 0.0;
    p.EngageAgainstSpearwallMult = 0.0;
    p.EngageAgainstSpearwallWithShieldwallMult = 0.0;
    p.PreferCarefulEngage = false;
    p.PreferWait = false;
    try {
        if (!agent.hasKnownOpponent() && agent.getStrategy() != null)
            agent.getStrategy().compileKnownOpponents();
    } catch (e2) {}
};

S.isFormationUndead <- function(actor)
{
    return this.Battle != null && !::MSU.isNull(actor) && actor.getFaction() == ::Const.Faction.PlayerAnimals
        && actor.isAlive() && !actor.isDying() && actor.isPlacedOnMap() && !actor.isPlayerControlled()
        && (actor.getFlags().has("PaleFormationSummon") || this.isChampionAI(actor));
};

S.fieldBrothers <- function()
{
    return ::World.getPlayerRoster().getAll().filter(@(_, b) b.getFaction() == ::Const.Faction.Player
        && b.isAlive() && !b.isDying() && b.isPlacedOnMap());
};

S.markFormationContact <- function(tile)
{
    this.Battle.CompanyContact = true;
    this.Battle.ContactTile <- tile;
};

S.enemyBesideBrother <- function(bro, tile)
{
    foreach (nearby in this.area(tile)) {
        if (nearby.ID == tile.ID || !nearby.IsOccupiedByActor || ::Math.abs(nearby.Level - tile.Level) > 1) continue;
        local foe = nearby.getEntity();
        if (!foe.isAlliedWith(bro) && foe.isAlive() && !foe.isDying() && foe.isAttackable()) return nearby;
    }
    return null;
};

S.noteFormationContact <- function(actor, tile)
{
    if (this.Battle == null || this.Battle.CompanyContact || tile == null || !actor.isAlive() || actor.isDying()) return;
    local player = ::Const.Faction.Player;
    // Gen 63 (#7): Require `undead` flag so unleashed non-undead warhounds never flip `CompanyContact = true` prematurely,
    // while allied undead (including Champion pets and summoned undead) engaging enemies do unlock formation summons.
    local isAlliedUndead = (actor.getFaction() == ::Const.Faction.PlayerAnimals && actor.getFlags().has("undead"));
    if (actor.getFaction() != player && actor.isAlliedWith(player) && !isAlliedUndead) return;
    local brothers = this.fieldBrothers();
    if (actor.getFaction() == player || isAlliedUndead) {
        if (actor.getFaction() == player) {
            foreach (bro in brothers) if (bro.getID() == actor.getID()) {
                local contact = this.enemyBesideBrother(bro, tile);
                if (contact != null) this.markFormationContact(contact);
                return;
            }
        } else if (brothers.len() > 0) {
            local group = this.formationGroup(brothers);
            if (group.Anchor != null && tile.getDistanceTo(group.Anchor) <= 6) {
                local contact = this.enemyBesideBrother(actor, tile);
                if (contact != null) this.markFormationContact(contact);
            }
            return;
        }
    } else if (actor.isAttackable()) {
        foreach (bro in brothers) {
            local at = bro.getTile();
            if (tile.getDistanceTo(at) == 1 && ::Math.abs(at.Level - tile.Level) <= 1) {
                this.markFormationContact(tile);
                return;
            }
        }
        if (brothers.len() > 0) {
            local group = this.formationGroup(brothers);
            foreach (u in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.PlayerAnimals)) {
                if (u == null || ::MSU.isNull(u) || !u.isAlive() || u.isDying() || !u.isPlacedOnMap() || !u.getFlags().has("undead")) continue;
                local ut = u.getTile();
                if (group.Anchor != null && ut.getDistanceTo(group.Anchor) <= 6
                    && tile.getDistanceTo(ut) == 1 && ::Math.abs(ut.Level - tile.Level) <= 1) {
                    this.markFormationContact(tile);
                    return;
                }
            }
        }
    }
};

S.Mod.hook("scripts/entity/tactical/actor", function(q) {
    q.onMovementStep = @(__original) function(tile, levelDifference) {
        local ret = __original(tile, levelDifference);
        if (ret) S.noteFormationContact(this, tile);
        return ret;
    };
    q.onMovementFinish = @(__original) function(tile) {
        local ret = __original(tile);
        if (this.isPlacedOnMap()) S.noteFormationContact(this, this.getTile());
        return ret;
    };
});
S.Mod.hook("scripts/skills/skill", function(q) {
    q.MV_onAttackRolled = @(__original) function(info) {
        if (S.Battle != null && !S.Battle.CompanyContact && this.isAttack()
            && info.User != null && info.Target != null && info.User.isPlacedOnMap() && info.Target.isPlacedOnMap()
            && !info.User.isAlliedWith(info.Target)
            && ((!this.isRanged() && info.User.getTile().getDistanceTo(info.Target.getTile()) <= 2)
                || this.getID() == "actives.throw_golem")) {
            local player = info.User.getFaction() == ::Const.Faction.Player ? info.User : info.Target;
            if (player.getFaction() == ::Const.Faction.Player) {
                foreach (bro in S.fieldBrothers()) if (bro.getID() == player.getID()) { S.markFormationContact(info.Target.getTile()); break; }
            } else {
                local alliedUndead = (info.User.getFaction() == ::Const.Faction.PlayerAnimals && info.User.getFlags().has("undead"))
                    ? info.User
                    : ((info.Target.getFaction() == ::Const.Faction.PlayerAnimals && info.Target.getFlags().has("undead")) ? info.Target : null);
                if (alliedUndead != null) {
                    local foeTile = (alliedUndead.getID() == info.User.getID()) ? info.Target.getTile() : info.User.getTile();
                    S.markFormationContact(foeTile);
                }
            }
        }
        return __original(info);
    };
});

// The largest local group sets the line. A lone scout does not drag the escort out of formation.
S.formationGroup <- function(brothers)
{
    local anchor = null, bestCount = 0, bestTotal = 100000;
    foreach (bro in brothers) {
        local tile = bro.getTile(), count = 0, total = 0;
        foreach (other in brothers) {
            local d = tile.getDistanceTo(other.getTile());
            if (d <= 3) ++count;
            total += d;
        }
        if (count > bestCount || (count == bestCount && total < bestTotal)) {
            anchor = tile; bestCount = count; bestTotal = total;
        }
    }
    local tiles = [];
    foreach (bro in brothers) if (anchor.getDistanceTo(bro.getTile()) <= 3) tiles.push(bro.getTile());
    return { Anchor = anchor, Tiles = tiles };
};

S.formationThreats <- function(agent, group)
{
    local threats = [];
    foreach (entry in agent.getKnownOpponents()) {
        local foe = entry.Actor;
        if (::MSU.isNull(foe) || !foe.isAlive() || foe.isDying() || !foe.isPlacedOnMap() || !foe.isAttackable()
            || foe.isAlliedWith(agent.getActor()) || foe.isHiddenToPlayer() || !foe.getTile().IsVisibleForPlayer) continue;
        local at = foe.getTile(), front = 99;
        foreach (tile in group.Tiles) front = ::Math.min(front, tile.getDistanceTo(at));
        local isRng = false;
        try { isRng = foe.isArmedWithRangedWeapon(); } catch (eFR) {}
        threats.push({ Tile = at, Front = front, IsRanged = isRng, IsFogMem = false });
    }
    // Gen 87 Pillar 0A: When all foes slip into Fog of War, reuse the 3-round public ObsEnemies memory
    // so Barrow Guard & skill-summoned formation undead retain threat direction instead of scattering.
    if (threats.len() == 0) {
        try {
            if ("BGP" in ::getroottable() && "Autopilot" in ::BGP && "Frontline" in ::BGP.Autopilot) {
                local st = ::BGP.Autopilot.Frontline.battleState();
                if (st != null && ("ObsEnemies" in st) && st.ObsEnemies != null) {
                    local curR = ::Time.getRound();
                    foreach (eid, rec in st.ObsEnemies) {
                        if (rec == null || (curR - rec.Round) > 3) continue;
                        if (!::Tactical.isValidTileSquare(rec.X, rec.Y)) continue;
                        local mt = ::Tactical.getTileSquare(rec.X, rec.Y);
                        if (mt == null) continue;
                        local front = 99;
                        foreach (tile in group.Tiles) front = ::Math.min(front, tile.getDistanceTo(mt));
                        local isRng = ("IsRanged" in rec) ? rec.IsRanged : false;
                        threats.push({ Tile = mt, Front = front, IsRanged = isRng, IsFogMem = true });
                    }
                }
            }
        } catch (eFM) {}
    }
    return threats;
};

S.formationLead <- function(tile, threats)
{
    local lead = 0;
    foreach (enemy in threats) lead = ::Math.max(lead, enemy.Front - tile.getDistanceTo(enemy.Tile));
    return lead;
};

S.isChampionWeaponAI <- function( _actor )
{
    if (_actor == null || ::MSU.isNull(_actor) || _actor.isPlayerControlled()
        || _actor.getFaction() != ::Const.Faction.PlayerAnimals)
        return false;
    if (this.isChampionAI(_actor))
        return true;
    local cName = "";
    try { cName = _actor.ClassName; } catch (e) { cName = ""; }
    return typeof cName == "string" && (cName == "bgp_pet_skeleton_light"
        || cName == "bgp_pet_skeleton_medium"
        || cName == "bgp_pet_skeleton_heavy"
        || cName == "bgp_pet_skeleton_heavy_polearm"
        || cName == "bgp_pet_skeleton_medium_polearm"
        || cName.find("bgp_pet_rf_skeleton_") == 0
        || cName.find("bgp_pet_rr_skeleton_") == 0);
};

// Complete melee weapon skill behaviors missing from vanilla skeleton_melee_agent (which only ships 12 behaviors).
// Attached strictly to player-side Barrow Guard / Lich King / skeleton coffin pets so enemy skeletons remain untouched.
S.ChampionExtraWeaponBehaviors <- [
    { Class = "ai_attack_thresh",      Script = "scripts/ai/tactical/behaviors/ai_attack_thresh" },
    { Class = "ai_attack_splitshield", Script = "scripts/ai/tactical/behaviors/ai_attack_splitshield" },
    { Class = "ai_attack_crush_armor", Script = "scripts/ai/tactical/behaviors/ai_attack_crush_armor" },
    { Class = "ai_attack_knock_out",   Script = "scripts/ai/tactical/behaviors/ai_attack_knock_out" },
    { Class = "ai_attack_lash",        Script = "scripts/ai/tactical/behaviors/ai_attack_lash" },
    { Class = "ai_attack_gash",        Script = "scripts/ai/tactical/behaviors/ai_attack_gash" },
    { Class = "ai_attack_puncture",    Script = "scripts/ai/tactical/behaviors/ai_attack_puncture" },
    { Class = "ai_attack_deathblow",   Script = "scripts/ai/tactical/behaviors/ai_attack_deathblow" },
    { Class = "ai_drag",               Script = "scripts/ai/tactical/behaviors/ai_drag" },
    { Class = "ai_line_breaker",       Script = "scripts/ai/tactical/behaviors/ai_line_breaker" },
    { Class = "ai_distract",           Script = "scripts/ai/tactical/behaviors/ai_distract" },
    { Class = "ai_defend_spearwall",   Script = "scripts/ai/tactical/behaviors/ai_defend_spearwall" },
    { Class = "ai_defend_riposte",     Script = "scripts/ai/tactical/behaviors/ai_defend_riposte" },
    { Class = "ai_rf_attack_lunge",    Script = "scripts/ai/tactical/behaviors/ai_rf_attack_lunge" }
];

S.ensureChampionWeaponBehaviors <- function( _agent, _actor )
{
    if (_agent == null || !this.isChampionWeaponAI(_actor))
        return false;

    local hasClass = {};
    foreach (b in _agent.m.Behaviors)
        if (b != null) hasClass[b.ClassName] <- b;

    local added = false;
    foreach (entry in this.ChampionExtraWeaponBehaviors)
    {
        if (entry.Class in hasClass)
            continue;
        if (entry.Class == "ai_rf_attack_lunge" && (!::Hooks.hasMod("mod_reforged") || !("RF_AttackLunge" in ::Const.AI.Behavior.ID)))
            continue;
        try
        {
            local beh = ::new(entry.Script);
            if (beh != null && _agent.getBehavior(beh.getID()) == null)
            {
                _agent.addBehavior(beh);
                hasClass[entry.Class] <- beh;
                added = true;
            }
        }
        catch (e) {}
    }

    // Ensure none of the weapon behaviors are muted (BehaviorMult == 0.0) and guard against
    // ai_rf_attack_lunge's per-evaluation BehaviorMult[EngageMelee] *= 0.1 decay on skeleton_melee_agent.
    try
    {
        local bm = _agent.m.Properties.BehaviorMult;
        if (bm != null)
        {
            foreach (cls, beh in hasClass)
            {
                if (cls == "ai_attack_split" || cls == "ai_attack_swing" || cls == "ai_attack_reap" || cls == "ai_attack_decapitate"
                    || cls == "ai_attack_thresh" || cls == "ai_attack_splitshield" || cls == "ai_attack_crush_armor"
                    || cls == "ai_attack_knock_out" || cls == "ai_attack_lash" || cls == "ai_attack_gash"
                    || cls == "ai_attack_puncture" || cls == "ai_attack_deathblow" || cls == "ai_drag"
                    || cls == "ai_line_breaker" || cls == "ai_distract" || cls == "ai_defend_spearwall"
                    || cls == "ai_defend_riposte" || cls == "ai_rf_attack_lunge")
                {
                    local bid = beh.getID();
                    if (bid >= 0 && bid < bm.len() && bm[bid] <= 0.0)
                        bm[bid] = 1.0;
                }
            }
            if ("RF_AttackLunge" in ::Const.AI.Behavior.ID)
            {
                local lid = ::Const.AI.Behavior.ID.RF_AttackLunge;
                local eid = ::Const.AI.Behavior.ID.EngageMelee;
                if (lid < bm.len() && eid < bm.len() && bm[lid] > 1.5 && bm[eid] < 0.5)
                {
                    bm[lid] = 1.0;
                    bm[eid] = 1.0;
                }
            }
        }
    }
    catch (eBM) {}

    return added;
};

S.Mod.hook("scripts/ai/tactical/agents/zombie_agent", function(q) {
    q.onUpdate = @(__original) function() {
        local ret = __original();
        local actor = this.getActor();
        if (actor != null && !::MSU.isNull(actor) && actor.getFlags().has("PaleAggressiveSummon"))
            S.applyAggressiveSummonAI(actor);
        return ret;
    };
});

S.Mod.hook("scripts/ai/tactical/agent", function(q) {
    q.onTurnStarted = @(__original) function() {
        local actor = this.getActor();
        if (actor != null && !::MSU.isNull(actor) && actor.getFlags().has("PaleAggressiveSummon"))
            S.applyAggressiveSummonAI(actor);
        local added = false;
        if (S.isFormationUndead(actor) && this.getBehavior(::Const.AI.Behavior.ID.PaleFormation) == null) {
            this.addBehavior(::new("scripts/ai/pale_formation_move"));
            added = true;
        }
        if (S.isFormationUndead(actor) && this.getBehavior(::Const.AI.Behavior.ID.PaleUndeadWait) == null) {
            this.addBehavior(::new("scripts/ai/pale_undead_wait"));
            added = true;
        }
        if ((S.isChampionAI(actor) || S.isFormationUndead(actor)) && actor.getSkills().hasSkill("actives.rotation")
            && this.getBehavior(::Const.AI.Behavior.ID.PaleChampionRotation) == null) {
            this.addBehavior(::new("scripts/ai/pale_champion_rotation"));
            added = true;
        }
        if (S.ensureChampionWeaponBehaviors(this, actor))
            added = true;
        if (added) this.finalizeBehaviors();
        return __original();
    };
    q.sortBehaviors = @(__original) function() {
        local actor = this.getActor();
        // Gen 63 (#6B): Dynamic scout-clearance reset for `CompanyContact` in Rounds 1-5 when early vanguard hounds die
        // while the main enemy body (>= 4 active enemies) is still >= 4 hexes from our formation!
        if (S.isFormationUndead(actor) && S.Battle.CompanyContact && ::Autopilot.conf("bgpSmartFrontline")
            && ::Time.getRound() <= 5 && !::Tactical.Entities.isEnemyRetreating() && !::Tactical.State.isAutoRetreat()) {
            local brothers = S.fieldBrothers();
            if (brothers.len() > 0) {
                local anyContact = false;
                foreach (bro in brothers) {
                    if (S.enemyBesideBrother(bro, bro.getTile()) != null) { anyContact = true; break; }
                }
                if (!anyContact) {
                    foreach (u in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.PlayerAnimals)) {
                        if (u == null || ::MSU.isNull(u) || !u.isAlive() || u.isDying() || !u.isPlacedOnMap() || !u.getFlags().has("undead")) continue;
                        if (S.enemyBesideBrother(u, u.getTile()) != null) { anyContact = true; break; }
                    }
                }
                if (!anyContact) {
                    local group = S.formationGroup(brothers);
                    local threats = S.formationThreats(this, group);
                    local minFront = 99;
                    local visThreatCnt = 0;
                    foreach (th in threats) {
                        if (("IsFogMem" in th) && th.IsFogMem) continue;
                        ++visThreatCnt;
                        if (th.Front < minFront) minFront = th.Front;
                    }
                    if (visThreatCnt >= 4 && minFront >= 4)
                        S.Battle.CompanyContact = false;
                }
            }
        }
        if (S.isFormationUndead(actor) && !S.Battle.CompanyContact && actor.isPlacedOnMap()
            && actor.getMoraleState() != ::Const.MoraleState.Fleeing && !::Tactical.State.isAutoRetreat()) {
            local brothers = S.fieldBrothers();
            foreach (bro in brothers) {
                local contact = S.enemyBesideBrother(bro, bro.getTile());
                if (contact != null) { S.markFormationContact(contact); break; }
            }
            if (!S.Battle.CompanyContact && brothers.len() > 0) {
                local group = S.formationGroup(brothers);
                foreach (u in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.PlayerAnimals)) {
                    if (u == null || ::MSU.isNull(u) || !u.isAlive() || u.isDying() || !u.isPlacedOnMap() || !u.getFlags().has("undead")) continue;
                    if (group.Anchor != null && u.getTile().getDistanceTo(group.Anchor) <= 6) {
                        local contact = S.enemyBesideBrother(u, u.getTile());
                        if (contact != null) { S.markFormationContact(contact); break; }
                    }
                }
            }
            // Gen 60: If Lich King ALREADY has an enemy in same-turn step+strike reach while a weaker summon or Shieldbearer screens within 2 tiles,
            // unlock Lich King immediately so Lich King attacks instead of standing passively!
            local allowChampStrikeNow = false;
            if (!S.Battle.CompanyContact && ::Autopilot.conf("bgpSmartFrontline") && S.isChampionAI(actor)) {
                local F = ::BGP.Autopilot.Frontline;
                local holdRidgeLock = false;
                try {
                    local fInf = F.assessBattle(actor, this);
                    if (fInf != null && (("HoldingHighGroundDef" in fInf && fInf.HoldingHighGroundDef)
                        || (fInf.OpeningPlan != null && fInf.OpeningPlan.Mode == "FALLBACK_REAR")))
                        holdRidgeLock = true;
                } catch (eHR) {}
                local enemies = F.collectEnemies(actor, this);
                local atk = F.cheapestMeleeSkill(actor);
                if (atk != null && !holdRidgeLock) {
                    local myT = actor.getTile();
                    local maxStepTiles = ::Math.max(0, ((actor.getActionPoints() - atk.getActionPointCost()) / 2).tointeger());
                    foreach (foe in enemies) {
                        if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                        local ft = foe.getTile();
                        if (myT.getDistanceTo(ft) <= maxStepTiles + atk.getMaxRange()) {
                            local hasScreen = false;
                            foreach (u in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.PlayerAnimals)) {
                                if (u != null && !::MSU.isNull(u) && u.isAlive() && u.isPlacedOnMap() && !S.isChampionAI(u) && u.getTile().getDistanceTo(ft) <= 2) {
                                    hasScreen = true; break;
                                }
                            }
                            if (!hasScreen) {
                                foreach (bro in brothers) {
                                    if (::BGP.hasShield(bro) && bro.getTile().getDistanceTo(ft) <= 2) { hasScreen = true; break; }
                                }
                            }
                            if (hasScreen) { allowChampStrikeNow = true; break; }
                        }
                    }
                }
            }
            if (!S.Battle.CompanyContact && !allowChampStrikeNow && this.getBehavior(::Const.AI.Behavior.ID.PaleFormation) != null) {
                local hasAdjFoe = (S.enemyBesideBrother(actor, actor.getTile()) != null);
                foreach (b in this.m.Behaviors) {
                    if (b.getScore() <= 0) continue;
                    switch (b.ClassName) {
                        case "pale_formation_move": case "pale_undead_wait": case "pale_champion_rotation": case "ai_idle": case "ai_break_free": case "ai_recover":
                        case "ai_defend_shieldwall": case "ai_defend_spearwall": case "ai_defend_riposte":
                        case "ai_attack_bow": case "ai_attack_crossbow": case "ai_attack_handgonne": continue;
                        case "ai_attack_default":
                            local bSk = null;
                            try { bSk = b.m.Skill; } catch (eBSk) { bSk = null; }
                            if (bSk != null && b.m.TargetTile != null && (bSk.isRanged()
                                || actor.getTile().getDistanceTo(b.m.TargetTile) == 1)) continue;
                            break;
                        case "ai_attack_split": case "ai_attack_swing": case "ai_attack_thresh":
                        case "ai_attack_reap": case "ai_attack_decapitate": case "ai_attack_splitshield":
                        case "ai_attack_crush_armor": case "ai_attack_knock_out": case "ai_attack_lash":
                        case "ai_attack_gash": case "ai_attack_puncture": case "ai_attack_deathblow":
                        case "ai_drag": case "ai_distract":
                            if (hasAdjFoe) continue;
                            break;
                    }
                    b.m.Score = 0;
                }
            }
        }
        // Calibrate evaluated melee AoE / shield-shatter scores against championAttackScore-inflated ai_attack_default
        // for Barrow Guard / Lich King / skeleton coffin pets, without ever overriding higher-priority rescue/defense behaviors.
        if (::Autopilot.conf("bgpSmartFrontline") && S.isChampionWeaponAI(actor)) {
            local atkDef = this.getBehavior(::Const.AI.Behavior.ID.AttackDefault);
            local atkDefScore = atkDef != null ? atkDef.getScore() : 0.0;
            if (atkDefScore > 0.0) {
                local nonAtkCeiling = null;
                foreach (b in this.m.Behaviors) {
                    if (b == null || b.getScore() <= atkDefScore) continue;
                    switch (b.ClassName) {
                        case "pale_champion_rotation":
                        case "pale_undead_wait":
                        case "pale_formation_move":
                        case "ai_defend_shieldwall":
                        case "ai_break_free":
                            if (nonAtkCeiling == null || b.m.Score < nonAtkCeiling)
                                nonAtkCeiling = b.m.Score;
                            break;
                    }
                }
                foreach (b in this.m.Behaviors) {
                    if (b == null || b.getScore() <= 0.0) continue;
                    local targetSc = null;
                    switch (b.ClassName) {
                        case "ai_attack_split":
                        case "ai_attack_swing":
                        case "ai_attack_thresh":
                        case "ai_attack_reap":
                            if (b.m.Score <= atkDefScore)
                                targetSc = atkDefScore * 1.04 + ::Math.maxf(0.0, b.m.Score - 400.0) * 0.08;
                            break;
                        case "ai_attack_splitshield":
                            if (b.m.Score >= 1180.0 && b.m.Score <= atkDefScore)
                                targetSc = atkDefScore * 1.02;
                            break;
                    }
                    if (targetSc != null) {
                        if (nonAtkCeiling != null)
                            targetSc = ::Math.minf(targetSc, nonAtkCeiling - 1.0);
                        if (targetSc > b.m.Score)
                            b.m.Score = targetSc;
                    }
                }
            }
        }
        return __original();
    };
});

// Smart Shieldwall discipline for Lich King & summoned/raised shield skeletons:
// Healthy Lich King facing only 1 regular enemy swings TWICE instead of wasting 4 AP on Shieldwall;
// rooted undead with no melee adjacent break free FIRST instead of wasting 4 AP on Shieldwall.
S.Mod.hook("scripts/ai/tactical/behaviors/ai_defend_shieldwall", function(q) {
    q.onEvaluate = @(__original) function(_entity) {
        if (::Autopilot.conf("bgpSmartFrontline") && _entity.getFaction() == ::Const.Faction.PlayerAnimals
            && (S.isChampionAI(_entity) || S.isRaisedFighter(_entity) || S.isFormationUndead(_entity))) {
            local F = ::BGP.Autopilot.Frontline;
            local enemies = F.collectEnemies(_entity, this.getAgent());
            local meleeAdj = F.countDangerousMeleeAdjacent(_entity, enemies);
            if (_entity.getCurrentProperties().IsRooted && meleeAdj == 0)
                return ::Const.AI.Behavior.Score.Zero;
            local hpPct = _entity.getHitpointsPct();
            local isChamp = S.isChampionAI(_entity);
            local isTrueLich = isChamp && (::BGP.Champion.isGuard(_entity)
                || _entity.getSkills().hasSkill("effects.pale_barrow_dread")
                || S.isLich(S.mainPet()));
            local activeE = 0;
            foreach (e in enemies) if (e.getMoraleState() != ::Const.MoraleState.Fleeing) ++activeE;
            // Gen 60: Promoted Lich King NEVER raises 0-ZoC Shieldwall (which freezes movement instead of attacking!),
            // while early non-immortal small pets (e.g. bgp_pet_skeleton_light) and shield skeletons may brace when pressed.
            if (meleeAdj == 0) {
                if (isTrueLich) return ::Const.AI.Behavior.Score.Zero;
                if (activeE <= 3 && hpPct >= 0.50) return ::Const.AI.Behavior.Score.Zero;
                local within2 = F.countDangerousMeleeWithin(_entity, enemies, 2);
                if (within2 < 2) return ::Const.AI.Behavior.Score.Zero;
            } else {
                // Turn-order discipline: if ZERO adjacent/reach enemies can attack before our next turn starts, skip Shieldwall and attack!
                if (F.hasThreatBeforeNextTurn(_entity, enemies).Count == 0)
                    return ::Const.AI.Behavior.Score.Zero;
                if (!isChamp && activeE <= 3 && hpPct >= 0.50)
                    return ::Const.AI.Behavior.Score.Zero;
            }
            // Gen 77 (#1 `G77LichTieredSW`): Threat-tiered Lich King Shieldwall discipline.
            // Suppress Shieldwall against weak mobs when able to attack; prioritize Shieldwall against
            // elite melee threats or heavy ranged focus (>=3) when Infused or AP >= 8 and HP <= 88%.
            if (F.FeatureSwitches.G77LichTieredSW && isTrueLich && meleeAdj >= 1) {
                local highThrAdj = 0;
                local myTileSW = _entity.getTile();
                local rangedFocusLich = 0;
                foreach (ef in enemies) {
                    if (ef.getMoraleState() == ::Const.MoraleState.Fleeing || ef.getCurrentProperties().IsStunned) continue;
                    local eft = ef.getTile();
                    local dSW = myTileSW.getDistanceTo(eft);
                    if (ef.isArmedWithRangedWeapon()) {
                        if (dSW <= 7 && eft.getZoneOfControlCountOtherThan(ef.getAlliedFactions()) == 0) {
                            local mhR = ef.getMainhandItem();
                            if (mhR != null && F.hasUsableRangedAmmo(ef, mhR))
                                ++rangedFocusLich;
                        }
                        continue;
                    }
                    if (dSW == 1 && ::Math.abs(myTileSW.Level - eft.Level) <= 1) {
                        local cName = ef.ClassName;
                        local isEliteSW = ef.getSkills().hasSkill("racial.champion")
                            || cName == "desert_devil" || cName == "executioner" || cName == "nomad_leader"
                            || cName == "rf_zombie_hero" || cName == "rf_zombie_hero_bodyguard"
                            || cName == "knight" || cName == "rf_knight_anointed" || cName == "hedge_knight"
                            || cName == "swordmaster" || cName == "orc_warlord" || cName == "orc_berserker"
                            || cName == "barbarian_champion" || cName == "unhold" || cName == "lindwurm"
                            || cName == "assassin" || F.isHeavyMeleeThreat(ef);
                        if (isEliteSW) ++highThrAdj;
                    }
                }
                local atkL = F.cheapestMeleeSkill(_entity);
                local canAdjAtkL = atkL != null && F.hasAdjacentTarget(_entity, atkL, enemies) && _entity.getActionPoints() >= atkL.getActionPointCost();
                if (highThrAdj == 0 && rangedFocusLich < 3 && hpPct > 0.35 && canAdjAtkL)
                    return ::Const.AI.Behavior.Score.Zero;
                if ((highThrAdj >= 1 || rangedFocusLich >= 3)
                    && (_entity.getSkills().hasSkill("effects.bgp_necro_infusion") || _entity.getActionPoints() >= 8)
                    && hpPct <= 0.88) {
                    local origSc = __original(_entity);
                    if (origSc > 0) {
                        ++F.Perf.G77LichSW;
                        return ::Math.maxf(origSc, ::Const.AI.Behavior.Score.Attack * 1.45);
                    }
                    return origSc;
                }
            }
            // Gen 60 Offense-First Lich King: ONLY for promoted Lich King / Eternal Guard (`isTrueLich`);
            // Day-2 mortal small pets (bgp_pet_skeleton_light) are allowed to raise Shieldwall when engaged!
            if (isTrueLich && meleeAdj >= 1 && hpPct >= (activeE <= 4 ? 0.32 : 0.42)) {
                local atk = F.cheapestMeleeSkill(_entity);
                if (atk != null && F.hasAdjacentTarget(_entity, atk, enemies) && _entity.getActionPoints() >= atk.getActionPointCost())
                    return ::Const.AI.Behavior.Score.Zero;
                if (activeE <= 3 && hpPct >= 0.50)
                    return ::Const.AI.Behavior.Score.Zero;
            }
            if (meleeAdj == 1) {
                local need = isTrueLich ? (hpPct <= 0.42) : (isChamp ? (hpPct <= 0.65 || (_entity.getHitpointsMax() <= 65 && _entity.getActionPoints() <= 5)) : (hpPct <= 0.45));
                if (!need) return ::Const.AI.Behavior.Score.Zero;
            }
        }
        return __original(_entity);
    };
});

// Suppress vanilla ai_defend_rotation on Lich King when smart AI is enabled so ONLY our Shieldwall-safe PaleChampionRotation controls Lich King's Rotation.
// Note: ai_defend_rotation.onEvaluate is a Squirrel generator (uses yield), so we MUST hook evaluate(), NOT onEvaluate().
S.Mod.hook("scripts/ai/tactical/behaviors/ai_defend_rotation", function(q) {
    q.evaluate = @(__original) function(_entity) {
        if (::Autopilot.conf("bgpSmartFrontline") && S.isChampionAI(_entity)) {
            this.m.Thread = null;
            this.m.TargetTile = null;
            this.m.Score = 0;
            return true;
        }
        return __original(_entity);
    };
});

// Suppress Reforged RF_CoverAlly on Lich King and summoned/raised undead: costs 4 AP + 20 Fatigue and nerfs caster's own MSk/MDef
// while Lich King already uses PaleChampionRotation to rescue Mentor cleanly!
S.Mod.hook("scripts/ai/tactical/behaviors/ai_rf_cover_ally", function(q) {
    q.onEvaluate = @(__original) function(_entity) {
        if (::Autopilot.conf("bgpSmartFrontline") && _entity.getFaction() == ::Const.Faction.PlayerAnimals
            && (S.isChampionAI(_entity) || S.isRaisedFighter(_entity) || S.isFormationUndead(_entity)))
            return ::Const.AI.Behavior.Score.Zero;
        return __original(_entity);
    };
});
