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

// The companion class is more reliable than its weapon at spawn: equipment is
// restored later, and a disarmed fighter can draw another weapon mid-turn.
S.isChampionWeaponAI <- function(actor)
{
    if (actor==null || ::MSU.isNull(actor) || actor.getFaction()!=::Const.Faction.PlayerAnimals
        || actor.isPlayerControlled()) return false;
    local name=actor.ClassName;
    if (name.find("bgp_pet_")!=0) return false;
    local np=::BGP.NecroPet;
    local path=::BGP.Necro.WrapperDir+"bgp_undead_"+name.slice("bgp_pet_".len());
    if (!(path in np.Types)) return false;
    local kind=np.Types[path];
    if (!(kind in np.TypeDefs)) return false;
    local def=np.TypeDefs[kind];
    // Hollenhunde are registered as undead for binding but fight as hounds.
    return def.Category!="beast" && def.Short!="rf_hollenhund";
};

::MSU.AI.addBehavior("PalePetWeapon", "Pale.PetWeapon", ::Const.AI.Behavior.Order.AttackDefault+1, ::Const.AI.Behavior.Score.Attack);

::MSU.AI.addBehavior("PalePetAssault", "Pale.PetAssault", ::Const.AI.Behavior.Order.AttackDefault+2, ::Const.AI.Behavior.Score.Attack);

// Only replace Darkflight on a released companion that has its own planner.
// Hostile vampires and player-controlled blood soulbound keep their own AI.
S.Mod.hook("scripts/ai/tactical/behaviors/ai_darkflight", function(q)
{
    q.evaluate = @(__original) function(a)
    {
        if (a.getFaction()==::Const.Faction.PlayerAnimals && S.isChampionWeaponAI(a)
            && this.getAgent().getBehavior(::Const.AI.Behavior.ID.PalePetAssault)!=null)
        {
            this.m.Score=0;
            return true;
        }
        return __original(a);
    };
});

// Reforged excludes four weapon decisions by agent ancestry (zombies and
// orcs). Give just those decisions pet-local IDs. Never edit the exclusion
// table or the behavior arrays of an enemy sharing the same agent class.
S.PetWeaponAliases <- {};
foreach (id in ["Puncture","Riposte","Gash","Decapitate"])
{
    local key="PalePet"+id;
    ::MSU.AI.addBehavior(key,"Pale.Pet"+id,::Const.AI.Behavior.Order.AttackDefault,::Const.AI.Behavior.Score.Attack);
    S.PetWeaponAliases[::Const.AI.Behavior.ID[id]] <- ::Const.AI.Behavior.ID[key];
}
S.petWeaponID <- function(agent,id)
{
    if (!(id in this.PetWeaponAliases) || !("Reforged" in ::getroottable())) return id;
    local rules=::Reforged.AI.ExcludedBehaviors, obj=agent;
    while ("SuperName" in obj)
    {
        if (obj.ClassName in rules && rules[obj.ClassName].find(id)!=null)
            return this.PetWeaponAliases[id];
        obj=obj[obj.SuperName];
    }
    return id;
};

// 0 = reference hit, 1 = situational alternate, 2 = weapon-specific attack
// with no compatible native evaluator. Never write into global PossibleSkills.
S.PetWeaponIDs <- {};
foreach(i,names in [
    "stab slash slash_lightning cleave chop assault whip thrust impale strike hammer overhead_strike bash prong flail pound cascade batter crumble smite cudgel execute split_man poleaxe_attack estoc_stab rf_flail_pole rf_great_cleave rf_heavy_cleave rf_voulge_cleave rf_sword_thrust",
    "gash rf_gouge lash hail rf_lash_pole decapitate exesword_decapitate crush_armor demolish_armor knock_out strike_down disarm rf_deep_impact puncture deathblow",
    "knock_over ph_scalpel_stab ph_vivisect pale_lance_thrust pale_lance_poke ph_whack ph_magic_bonk ph_spin_to_win pale_dark_swarm drums_of_war nem_barbarian_drum"])
    foreach (id in ::split(names," ")) S.PetWeaponIDs["actives."+id] <- i;

// Keep the unit's racial/casting agent. Add missing decisions, never the skills
// themselves. A kit change does not require replacing or reinitializing the agent.
S.ChampionExtraWeaponBehaviors <- [];
foreach (name in ::split("ai_attack_default ai_attack_special ai_attack_split ai_attack_swing ai_attack_reap ai_attack_thresh "
    +"ai_attack_decapitate ai_attack_splitshield ai_attack_crush_armor ai_attack_knock_out ai_attack_lash "
    +"ai_attack_gash ai_attack_puncture ai_attack_deathblow ai_defend_knock_back ai_line_breaker ai_distract "
    +"ai_defend_shieldwall ai_defend_spearwall ai_defend_riposte ai_attack_bow ai_attack_handgonne "
    +"ai_attack_throw_net ai_throw_bomb ai_reload ai_switchto_melee ai_switchto_ranged ai_engage_melee ai_engage_ranged "
    +"ai_rf_attack_lunge ai_rf_attack_perforate ai_rf_follow_up ai_attack_heavy_sling ai_catch_enemy ai_rattle_enemy"," "))
    S.ChampionExtraWeaponBehaviors.push({Class=name, Script="scripts/ai/tactical/behaviors/"+name});
S.ChampionExtraWeaponBehaviors.push({Class="pale_pet_weapon",Script="scripts/ai/pale_pet_weapon"});

S.ensureChampionWeaponBehaviors <- function(agent,actor)
{
    if (agent==null || !this.isChampionWeaponAI(actor)) return false;
    local ids=::Const.AI.Behavior.ID, seen={}, slots={}, changed=false;
    foreach (b in agent.m.Behaviors)
        if (b!=null) { seen[b.ClassName] <- b; slots[b.getID()] <- b; }
    local optional={ai_rf_attack_lunge="RF_AttackLunge",ai_rf_attack_perforate="RF_AttackPerforate",
        ai_rf_follow_up="RF_FollowUp",ai_attack_heavy_sling="ModDavkulHeavySling",
        ai_catch_enemy="ModDavkulMancatcherCatch",ai_rattle_enemy="ModDavkulMancatcherRattle"};
    local bm=agent.m.Properties.BehaviorMult;
    foreach (row in this.ChampionExtraWeaponBehaviors)
    {
        local cls=row.Class;
        if (cls in optional && !(optional[cls] in ids)) continue;
        local b=cls in seen?seen[cls]:null;
        if (b==null)
        {
            b=::new(row.Script);
            local bid=this.petWeaponID(agent,b.getID());
            b.m.ID=bid;
            // Some agents replace Reload with ai_rr_reload under the same ID.
            if (bid in slots) b=slots[bid];
            else
            {
                agent.addBehavior(b);
                slots[bid] <- b;
                changed=true;
            }
        }
        local id=b.getID();
        if (id>=0 && id<bm.len() && bm[id]<=0.0) bm[id]=1.0;
    }
    if (actor.getSkills().hasSkill("actives.darkflight") && !("pale_pet_assault" in seen))
    {
        agent.addBehavior(::new("scripts/ai/pale_pet_assault"));
        changed=true;
    }
    return changed;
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
            // Preserve the mounted evaluator's legal charge, approach or
            // disengagement. It already observes the company's hold order.
            local riding = S.GuardAI.stage(actor)=="rider";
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
                    if (riding && b.ClassName=="ai_pale_mounted_charge"
                        && S.Mounts.AI.mayOverrideFormation(actor,{Priority=b.m.Priority,Mode=b.m.Mode,Landing=b.m.LandingTile})) continue;
                    switch (b.ClassName) {
                        case "pale_formation_move": case "pale_undead_wait": case "pale_champion_rotation": case "ai_idle": case "ai_break_free": case "ai_recover":
                        case "ai_defend_shieldwall": case "ai_defend_spearwall": case "ai_defend_riposte":
                        case "ai_attack_bow": case "ai_attack_crossbow": case "ai_attack_handgonne": continue;
                        case "ai_attack_default": case "pale_pet_weapon":
                            local bSk = null;
                            try { bSk = b.m.Skill; } catch (eBSk) { bSk = null; }
                            if (bSk != null && b.m.TargetTile != null && (bSk.isRanged()
                                || actor.getTile().getDistanceTo(b.m.TargetTile) == 1
                                || (riding && bSk.isAffordable() && bSk.isUsableOn(b.m.TargetTile)))) continue;
                            break;
                        case "ai_attack_split": case "ai_attack_swing": case "ai_attack_thresh":
                        case "ai_attack_reap": case "ai_attack_decapitate": case "ai_attack_splitshield":
                        case "ai_attack_crush_armor": case "ai_attack_knock_out": case "ai_attack_lash":
                        case "ai_attack_gash": case "ai_attack_puncture": case "ai_attack_deathblow":
                        case "ai_drag": case "ai_distract": case "ai_attack_special":
                        case "ai_rf_attack_perforate": case "ai_rf_attack_lunge":
                            if (hasAdjFoe) continue;
                            break;
                    }
                    b.m.Score = 0;
                }
            }
        }
        // Calibrate evaluated melee AoE / shield-shatter scores against championAttackScore-inflated ai_attack_default
        // for weapon users without overriding rescue or defensive behaviors.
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
                        case "pale_pet_weapon":
                            if (b.m.Edge>1.08 && b.m.Score<=atkDefScore)
                                targetSc=atkDefScore*::Math.minf(1.25,1.01+0.09*(b.m.Edge-1.0));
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
        // The landing secured a real hit. Prefer a safe cleave or a
        // stronger weapon alternative, otherwise keep the reserved strike.
        local ret=__original();
        if (actor!=null && !::MSU.isNull(actor) && actor.getFaction()==::Const.Faction.PlayerAnimals)
        {
            local follow=this.getBehavior(::Const.AI.Behavior.ID.PalePetAssault);
            if (follow!=null && follow.m.Plan!=null && follow.m.Score>0)
            {
                local chosen=follow, attack=0.0;
                foreach (b in this.m.Behaviors)
                {
                    if (b==null || b.m.Score<=0 || b==follow) continue;
                    if (b.ClassName=="ai_break_free" || b.ClassName=="ai_flee" || b.ClassName=="ai_retreat")
                        return ret;
                    if (!follow.m.Spent)
                    {
                        // A stronger immediate option can still win. The
                        // weighted picker must not spend the reserved AP
                        // on a second move or on a lower-scoring curse.
                        if (b.m.Score>=follow.m.Score && b.ClassName!="ai_engage_melee"
                            && b.ClassName!="ai_engage_ranged") return ret;
                        continue;
                    }
                    if (b.ClassName!="pale_pet_weapon" && b.ClassName!="ai_attack_split"
                        && b.ClassName!="ai_attack_swing" && b.ClassName!="ai_attack_reap") continue;
                    if (b.m.Score>attack && b.m.Score>=300) { attack=b.m.Score;chosen=b; }
                }
                foreach (b in this.m.Behaviors)
                    if (b!=null && b!=chosen && b.ClassName!="ai_idle" && b.m.Score>0) b.m.Score=0;
                this.m.SortedBehaviors.sort(@(x,y) y.getScore()<=>x.getScore());
            }
        }
        return ret;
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
            local isTrueLich = isChamp && S.Mounts.AI.isLichKing(_entity);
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
