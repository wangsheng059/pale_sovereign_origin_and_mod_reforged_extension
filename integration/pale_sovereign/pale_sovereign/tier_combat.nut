local S = ::PaleSovereign;

S.tierActorOnMap <- function( _actor )
{
    return !::MSU.isNull(_actor) && _actor.isAlive() && !_actor.isDying() && _actor.isPlacedOnMap();
};

S.applyTierStatus <- function( _actor, _kind )
{
    local effect = ::new(this.SkillDir + "effects/pale_tier_status");
    effect.configure(_kind);
    _actor.getSkills().add(effect);
};

S.applyTierStagger <- function( _actor )
{
    local skills = _actor.getSkills();
    skills.add(::new("scripts/skills/effects/staggered_effect"));
    if (!_actor.isTurnStarted() && !_actor.isTurnDone())
    {
        ::Tactical.TurnSequenceBar.pushEntityBack(_actor.getID());
    }
    else
    {
        local status = skills.getSkillByID("effects.staggered");
        if (status != null)
            status.m.PaleLastRound <- ::Tactical.TurnSequenceBar.getCurrentRound() + 1;
    }
};

S.burstUndead <- function( _burst )
{
    if (this.Battle != _burst.Battle || !::Tactical.isActive() || _burst.Blast == null)
        return;
    local center = _burst.Tile;
    local corpse = ::BGP.Necro.getCorpse(center);
    if (corpse == null || corpse == _burst.Previous || ::BGP.Necro.isPendingResurrection(corpse)
        || ::BGP.Necro.isGuardCorpse(corpse))
        return;

    local blast = _burst.Blast;
    ::BGP.Necro.removeCorpse(center);
    ::BGP.Necro.spawnBloodbath(center);
    this.playBattleArt("burst", center, 15, 1.3);
    if (_burst.Name != "")
        ::Tactical.EventLog.log(_burst.Name + "的尸体轰然炸开，腐液溅满了四周。");

    local visited = {};
    foreach (nearby in this.area(center))
    {
        foreach (tile in this.area(nearby))
        {
            if (tile.ID in visited)
                continue;
            visited[tile.ID] <- true;
            if (!tile.IsOccupiedByActor)
                continue;

            local target = tile.getEntity();
            if (!this.tierActorOnMap(target) || target.isAlliedWith(_burst.Faction))
                continue;
            ::BGP.Necro.applyBlast(null, _burst.Skill, target, 2 * blast.Blunt, 1.0,
                ::Const.Injury.BluntBody, ::Const.Injury.BluntHead, ::Const.Damage.DamageType.Blunt);
            ::BGP.Necro.applyBlast(null, _burst.Skill, target, 2 * blast.Cutting, _burst.ArmorEfficiency,
                ::Const.Injury.CuttingBody, ::Const.Injury.CuttingHead, ::Const.Damage.DamageType.Cutting);
            if (this.tierActorOnMap(target))
            {
                this.applyTierStagger(target);
                try { target.checkMorale(-1, -::BGP.Necro.WillScale.BlastMorale(_burst.Will)); } catch (e) {}
            }
        }
    }
};

S.refreshDeadCommand <- function()
{
    if (this.Battle == null || !::Tactical.isActive())
        return;
    // 1.6.32 尸妖王（冠军宠物，不在名册里）也能发出号令
    local commanders = [];
    foreach (faction in ::Tactical.Entities.getAllInstances())
        foreach (actor in faction)
            if (S.tierActorOnMap(actor) && actor.getSkills().hasSkill("effects.pale_dead_command"))
                commanders.push(actor);
    if (commanders.len() == 0 && !("HadDeadCommand" in this.Battle))
        return;
    this.Battle.HadDeadCommand <- true;

    foreach (faction in ::Tactical.Entities.getAllInstances())
    {
        foreach (actor in faction)
        {
            if (!this.tierActorOnMap(actor))
                continue;
            local hasStatus = actor.getSkills().hasSkill("effects.pale_dead_command_status");
            local inRange = false;
            foreach (king in commanders)
            {
                if (actor.isAlliedWith(king) && actor.getTile().getDistanceTo(king.getTile()) <= 4 && this.isPaleUndeadActor(actor))
                {
                    inRange = true;
                    break;
                }
            }
            if (inRange && !hasStatus)
                this.applyTierStatus(actor, "dead_command");
            else if (!inRange && hasStatus)
                actor.getSkills().removeByID("effects.pale_dead_command_status");
        }
    }
    if (commanders.len() == 0)
        delete this.Battle.HadDeadCommand;
};

S.Mod.hook("scripts/skills/skill_container", function(q)
{
    q.m.PaleStenchRound <- -1;

    q.onCombatStarted = @(__original) function()
    {
        this.m.PaleStenchRound = -1;
        __original();
        S.refreshDeadCommand();
    };

    q.onMovementFinished = @(__original) function()
    {
        __original();
        S.refreshDeadCommand();
    };

    q.onTurnStart = @(__original) function()
    {
        __original();
        if (S.Battle == null)
            return;
        S.refreshDeadCommand();
        local actor = this.getActor();
        if (!S.tierActorOnMap(actor) || this.m.PaleStenchRound == ::Time.getRound())
            return;
        foreach (tile in S.area(actor.getTile()))
        {
            if (S.isEnemy(actor, tile) && tile.getEntity().getSkills().hasSkill("effects.pale_stench_aura"))
            {
                this.m.PaleStenchRound = ::Time.getRound();
                actor.setFatigue(::Math.min(actor.getFatigueMax(), actor.getFatigue() + 8));
                S.applyTierStatus(actor, "stench");
                actor.setDirty(true);
                break;
            }
        }
    };
});

S.Mod.hook("scripts/entity/tactical/actor", function(q)
{
    q.getTurnOrderInitiative = @(__original) function()
    {
        if (S.Battle != null)
        {
            local stagger = this.getSkills().getSkillByID("effects.staggered");
            if (stagger != null && "PaleLastRound" in stagger.m
                && stagger.m.PaleLastRound >= ::Tactical.TurnSequenceBar.getCurrentRound())
                return -100000;
        }
        return __original();
    };
});

S.Mod.hook("scripts/entity/tactical/player", function(q)
{
    q.onDeath = @(__original) function( _killer, _skill, _tile, _fatality )
    {
        local background = S.getUndeadBackground(this);
        local bound = S.isSoulbound(this);
        if (background == null || (!background.m.PaleGhost && (background.m.PaleRanged || (background.m.PaleTier < 2 && !bound))))
            return __original(_killer, _skill, _tile, _fatality);

        local appearance = this.getItems().getAppearance();
        local before = { Corpse = appearance.Corpse, Head = appearance.HideCorpseHead, Hair = appearance.HideHair, Beard = appearance.HideBeard };
        appearance.HideHair = true;
        appearance.HideBeard = true;
        local skeleton = background.m.PaleSkeleton;
        local isGhost = background.m.PaleGhost;
        local isHeadless = S.isHeadlessRider(this);
        local ghostBody = null;
        local ghostBrush = null;
        local ghostHead = null;
        local ghostHeadBrush = null;
        local hadCorpseBefore = false;
        local prevCorpse = null;
        local unplacedBefore = 0;
        local effectiveFatality = _fatality;
        if (isGhost)
        {
            if (_tile != null)
            {
                hadCorpseBefore = _tile.IsCorpseSpawned;
                if (hadCorpseBefore && _tile.Properties.has("Corpse"))
                    prevCorpse = _tile.Properties.get("Corpse");
            }
            try
            {
                if (::Tactical.Entities != null && "UnplacedCorpses" in ::Tactical.Entities.m)
                    unplacedBefore = ::Tactical.Entities.m.UnplacedCorpses.len();
            }
            catch (e) {}
            // Swap both body and head to guaranteed "_dead"-backed brushes before vanilla onDeath runs,
            // preventing missing-brush errors on two-layer pure-spirit sprites.
            ghostBody = this.getSprite("body");
            ghostBrush = ghostBody.HasBrush ? ghostBody.getBrush().Name : null;
            if (ghostBrush == null || !::doesBrushExist(ghostBrush + "_dead"))
                ghostBody.setBrush("bust_naked_body_01");
            ghostHead = this.getSprite("head");
            ghostHeadBrush = (ghostHead.HasBrush && ("Name" in ghostHead.getBrush())) ? ghostHead.getBrush().Name : null;
            if (ghostHeadBrush == null || !::doesBrushExist(ghostHeadBrush + "_dead"))
                ghostHead.setBrush("bgpu_bust_head_01");
            appearance.HideCorpseHead = true;
            // Suppress gore/decapitation flying heads on ethereal spirits (preserve Unconscious if rolled).
            if (effectiveFatality == ::Const.FatalityType.Decapitated || effectiveFatality == ::Const.FatalityType.Smashed)
                effectiveFatality = ::Const.FatalityType.None;
        }
        else if (isHeadless)
        {
            // Headless Rider has no skull: suppress decapitation/smashed flying-head animations and hide corpse head.
            appearance.HideCorpseHead = true;
            if (effectiveFatality == ::Const.FatalityType.Decapitated || effectiveFatality == ::Const.FatalityType.Smashed)
                effectiveFatality = ::Const.FatalityType.None;
            local curBody = this.getSprite("body");
            local curBodyName = curBody.HasBrush ? curBody.getBrush().Name : null;
            if (curBodyName == null || !::doesBrushExist(curBodyName + "_dead"))
                curBody.setBrush("bust_naked_body_01");
            this.getSprite("head").setBrush("bgpu_bust_head_01");
        }
        else if ((skeleton && !bound) || _fatality == ::Const.FatalityType.Decapitated || _fatality == ::Const.FatalityType.Smashed)
        {
            // Use the engine's separate corpse layers for skeletons and detached heads.
            this.getSprite("body").setBrush(skeleton ? "bust_skeleton_body_01" : "bust_naked_body_01");
            this.getSprite("head").setBrush(skeleton ? "bust_skeleton_head" : "bgpu_bust_head_01");
        }
        else
        {
            // The generated corpse brush includes the head.
            appearance.HideCorpseHead = true;
        }
        // The engine derives its arrow and javelin overlays from this name.
        appearance.Corpse = "bust_naked_body_01_dead";
        local result = __original(_killer, _skill, _tile, effectiveFatality);
        appearance.Corpse = before.Corpse;
        appearance.HideCorpseHead = before.Head;
        appearance.HideHair = before.Hair;
        appearance.HideBeard = before.Beard;
        if (ghostBrush != null && ghostBody.getBrush().Name != ghostBrush)
            ghostBody.setBrush(ghostBrush);
        if (ghostHeadBrush != null && ghostHead != null && ghostHead.getBrush().Name != ghostHeadBrush)
            ghostHead.setBrush(ghostHeadBrush);

        if (isGhost)
        {
            // Spirits dissipate completely on death: zero corpse left on ground, impossible for any necromancer
            // (mentor, player, or enemy) to resurrect or explode, while preserving equipped weapon drops on tile.
            local scrubGhostCorpse = function( _c )
            {
                if (_c == null || typeof _c != "table")
                    return;
                if (_tile != null && _fatality != ::Const.FatalityType.Unconscious)
                {
                    try
                    {
                        if ("Items" in _c && _c.Items != null && ("getAllItems" in _c.Items) && _c.Items.getAllItems().len() > 0)
                            _c.Items.dropAll(_tile, _killer, false);
                    }
                    catch (e) {}
                }
                try { _c.IsResurrectable = false; } catch (e) {}
                try { _c.IsConsumable = false; } catch (e) {}
                try { _c.Type = ""; } catch (e) {}
                try { _c.PaleGhostDissipated <- true; } catch (e) {}
                try { ::BGP.Necro.consumeCorpse(_c); } catch (e) {}
            };

            if (_tile != null)
            {
                local curCorpse = _tile.Properties.has("Corpse") ? _tile.Properties.get("Corpse") : null;
                if (curCorpse != null && curCorpse != prevCorpse)
                {
                    scrubGhostCorpse(curCorpse);
                    ::BGP.Necro.removeCorpse(_tile);
                }
                else if (hadCorpseBefore)
                {
                    try
                    {
                        if (::Tactical.Entities != null && "UnplacedCorpses" in ::Tactical.Entities.m)
                        {
                            local unplaced = ::Tactical.Entities.m.UnplacedCorpses;
                            for (local i = unplaced.len() - 1; i >= unplacedBefore; --i)
                            {
                                scrubGhostCorpse(unplaced[i]);
                                unplaced.remove(i);
                            }
                        }
                    }
                    catch (e) {}
                }
                // Spawn ethereal dissipation mist and sound.
                try
                {
                    if ("GhostParticles" in ::Const.Tactical)
                    {
                        for (local i = 0; i < ::Const.Tactical.GhostParticles.len(); ++i)
                        {
                            local p = ::Const.Tactical.GhostParticles[i];
                            ::Tactical.spawnParticleEffect(false, p.Brushes, _tile, p.Delay, p.Quantity, p.LifeTimeQuantity, p.SpawnRate, p.Stages);
                        }
                    }
                    else
                    {
                        local mist = {
                            Delay = 0,
                            Quantity = 16,
                            LifeTimeQuantity = 16,
                            SpawnRate = 120,
                            Brushes = ["bust_ghost_fog_02"],
                            Stages = [
                                { LifeTimeMin = 0.6, LifeTimeMax = 1.0, ColorMin = ::createColor("ffffff90"), ColorMax = ::createColor("9bd8ff90"), ScaleMin = 0.55, ScaleMax = 0.9, RotationMin = 0, RotationMax = 359, VelocityMin = 20, VelocityMax = 75, DirectionMin = ::createVec(-1.0, -0.4), DirectionMax = ::createVec(1.0, 1.0), SpawnOffsetMin = ::createVec(-18, -18), SpawnOffsetMax = ::createVec(18, 18), ForceMin = ::createVec(0, 0), ForceMax = ::createVec(0, 0) },
                                { LifeTimeMin = 0.4, LifeTimeMax = 0.6, ColorMin = ::createColor("ffffff00"), ColorMax = ::createColor("9bd8ff00"), ScaleMin = 0.9, ScaleMax = 1.35, RotationMin = 0, RotationMax = 359, VelocityMin = 10, VelocityMax = 35, DirectionMin = ::createVec(-1.0, -0.4), DirectionMax = ::createVec(1.0, 1.0), ForceMin = ::createVec(0, 0), ForceMax = ::createVec(0, 0) }
                            ]
                        };
                        ::Tactical.spawnParticleEffect(false, mist.Brushes, _tile, mist.Delay, mist.Quantity, mist.LifeTimeQuantity, mist.SpawnRate, mist.Stages);
                    }
                }
                catch (e) {}
                try
                {
                    local sfx = ::Math.rand(0, 1) == 0 ? "sounds/enemies/ghost_death_01.wav" : "sounds/enemies/ghost_death_02.wav";
                    ::Sound.play(sfx, ::Const.Sound.Volume.Actor * 0.95, _tile.Pos);
                }
                catch (e) {}
            }
        }
        return result;
    };
});

// A raised roster member keeps its living head brush. Some tier corpses include the head in the body layer.
S.Mod.hook("scripts/entity/tactical/enemies/zombie", function(q)
{
    q.onDeath = @(__original) function( _killer, _skill, _tile, _fatality )
    {
        local head = this.getSprite("head");
        if (_tile == null || !head.HasBrush || head.getBrush().Name.find("pale_") != 0 || this.doesBrushExist(head.getBrush().Name + "_dead"))
            return __original(_killer, _skill, _tile, _fatality);

        local appearance = this.getItems().getAppearance();
        if (_fatality == ::Const.FatalityType.Decapitated || _fatality == ::Const.FatalityType.Smashed)
        {
            this.getSprite("body").setBrush("bust_naked_body_01");
            head.setBrush("bgpu_bust_head_01");
        }
        else
            appearance.HideCorpseHead = true;
        appearance.Corpse = "bust_naked_body_01_dead";
        return __original(_killer, _skill, _tile, _fatality);
    };
});

S.Mod.hook("scripts/skills/skill", function(q)
{
    q.MV_onAttackRolled = @(__original) function( _info )
    {
        __original(_info);
        if (S.Battle == null || !this.isAttack() || _info.Target.isAlliedWith(_info.User))
            return;
        local charge = _info.User.getSkills().getSkillByID("effects.pale_death_charge");
        if (charge != null && charge.m.ChargeReady)
        {
            charge.m.ChargeReady = false;
            _info.PropertiesForUse.DamageTotalMult *= 1.3;
            _info.PaleDeathCharge <- true;
        }
    };

    q.onScheduledTargetHit = @(__original) function( _info )
    {
        __original(_info);
        local headlessWhiff = S.HeadlessMissLast != null && S.HeadlessMissLast.Frame == ::Time.getFrame()
            && _info.TargetEntity != null && !::MSU.isNull(_info.TargetEntity)
            && S.HeadlessMissLast.TargetID == _info.TargetEntity.getID();
        if (!headlessWhiff && "MV_AttackInfo" in _info && _info.MV_AttackInfo != null && "PaleDeathCharge" in _info.MV_AttackInfo
            && S.tierActorOnMap(_info.TargetEntity))
            S.applyTierStagger(_info.TargetEntity);
    };
});

// A natural cleaver attack qualifies for the Reforged cleaver group while using no item.
foreach (perk in ["perk_mastery_cleaver", "perk_rf_sanguinary", "perk_rf_mauler"])
{
    S.Mod.hook("scripts/skills/perks/" + perk, function(q)
    {
        q.isSkillValid = @(__original) function( _skill )
        {
            return _skill.getID() == "actives.pale_rending_pounce" || __original(_skill);
        };
    });
}

// Gen 90 Step 0.1(D) Bug #1: Non-weapon body attacks (e.g. pale_heavy_stomp, pale_rending_pounce) and disarmed
// attacks must NEVER degrade mainhand weapon durability in vanilla weapon::onDamageDealt.
S.Mod.hook("scripts/items/weapons/weapon", function(q)
{
    q.onDamageDealt = @(__original) function( _target, _skill, _hitInfo )
    {
        if (_hitInfo != null && "PaleHeadlessMiss" in _hitInfo && _hitInfo.PaleHeadlessMiss)
            return;
        if (_skill == null || !_skill.m.IsWeaponSkill)
            return;
        local c = this.getContainer();
        local actor = (c != null && !::MSU.isNull(c)) ? c.getActor() : null;
        if (actor != null && !::MSU.isNull(actor) && actor.isDisarmed())
            return;
        return __original(_target, _skill, _hitInfo);
    };
});

// Gen 90 Step 0.1(D) Bug #3: Prevent Reforged 1H Mace double_grip::onTargetHit from applying Dazed on non-weapon body attacks.
S.Mod.hookTree("scripts/skills/special/double_grip", function(q)
{
    q.onTargetHit = @(__original) function( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
    {
        if (_skill == null || !_skill.m.IsWeaponSkill)
            return;
        return __original(_skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor);
    };
});
