// 贴身时打谁、用哪招（设计方案 §6.4、§13.10）。骑手都用；步兵只在场上有骑兵时用，自动战斗的步行弟兄另有一套估值，不走这里。
// 原版按各招自己的分数加权抽签：同样是 4 点行动点，能把还没动手的敌人打晕的一招，和普通一砍常被当成差不多。
// 这里把每招对每个目标折成同一种伤害来比：打掉多少、离打死还差多少、打死或打晕之后对方少还手多少、体力花得值不值。
local S = ::PaleSovereign, M = S.Mounts, AI = M.AI;

AI.Strike <- {
    // 单体招式。多目标横扫、位移、缴械另有原版行为评估，不在这里比
    SkillIDs = {},
    StunChance = { ["actives.knock_out"] = 75, ["actives.strike_down"] = 75, ["actives.cudgel"] = 50 },
    // 已经由本文件比较过的原版行为
    Behaviors = { ai_attack_default = true, ai_attack_knock_out = true, ai_attack_crush_armor = true, ai_attack_decapitate = true, ai_attack_splitshield = true },
    HookID = "actives.rf_hook_shield",
    SplitID = "actives.split_shield",
    ShieldRounds = 2.0,      // 砸碎的盾按之后几回合的围攻计价
    RiderThreat = 1.3,       // 还骑着马的敌人几乎每两回合多一次冲撞
    ArcherFloor = 20.0,      // 射手的威胁至少算这么多
    HookLater = 1.0,         // 第一次钩盾，按之后还能白钩几回合计价
    Progress = 3.5,          // 打掉对方一条命的几成，就算提前省下几成的还手，按 3.5 回合折算
    ImpactID = "actives.rf_deep_impact",
    StunThreat = 1.25,       // 对方会挑最好打的人打，按打自己来估偏低
    StunOpening = 0.15,      // 被晕的人失去触及优势，后面每一刀多出来的命中
    KillPending = 1.8,       // 对方这一轮还没动手时，打死他多省的回合
    MaxGain = 1.5            // 相对原先选定那一击，评分最多抬高到几倍，免得盖过冲锋和回马的比较
};
foreach (id in ["stab", "slash", "chop", "cleave", "bash", "hammer", "thrust", "impale", "strike", "overhead_strike", "smite", "prong", "flail", "pound", "crush_armor", "demolish_armor",
    "knock_out", "strike_down", "cudgel", "decapitate", "execute", "exesword_decapitate", "split_man", "split_axe", "gash", "deathblow", "cascade", "hail", "rupture", "batter", "crumble", "rf_deep_impact", "rf_heavy_cleave", "pale_lance_poke"])
    AI.Strike.SkillIDs["actives." + id] <- true;

// 这一击打死对方的机会
AI.getKillChance <- function( _actor, _skill, _foe )
{
    local blow = this.getBlow(_actor, _skill, _foe);
    return blow.Hit * ::Math.maxf(0.0, ::Math.minf(1.0, (blow.Raw * 1.0 / ::Math.max(1, _foe.getHitpoints()) - 0.75) / 0.5));
};

// 射手对我方全队平均每回合射得出多少伤害。每三回合重估一次
AI.getSquadShotThreat <- function( _foe, _actor )
{
    local book = M.Battle.ShotThreat, id = _foe.getID(), round = ::Time.getRound();
    if (id in book && round - book[id].Round < 3)
        return book[id].Value;
    local sum = this.getShotThreat(_foe, _actor), count = 1;
    foreach (ally in this.cacheFor(_actor).Allies)
    {
        sum += this.getShotThreat(_foe, ally.Actor);
        if (++count >= 8)
            break;
    }
    book[id] <- { Round = round, Value = sum / count };
    return sum / count;
};
// 对一个目标，每回合平均射得出多少伤害
AI.getShotThreat <- function( _foe, _actor )
{
    local best = 0.0, ap = _foe.getActionPointsMax();
    foreach (skill in _foe.getSkills().m.Skills)
    {
        if (skill == null || skill.isGarbage() || !skill.isActive() || !skill.isAttack() || !skill.isTargeted() || !skill.isRanged() || skill.isHidden())
            continue;
        try
        {
            local expected = skill.getExpectedDamage(_actor), isSlow = skill.getID() == "actives.shoot_bolt" || skill.getID() == "actives.shoot_stake" || skill.getID() == "actives.fire_handgonne";
            local hurt = (expected.HitpointDamage + expected.DirectDamage + expected.ArmorDamage * 0.35) * skill.getHitchance(_actor) * 0.01;
            best = ::Math.maxf(best, hurt * (isSlow ? 1 : ::Math.max(1, ::Math.min(3, ap / ::Math.max(1, skill.getActionPointCost())))));
        }
        catch (e) {}
    }
    return best;
};
// 对方一回合能还手多少伤害
AI.getTurnThreat <- function( _foe, _actor )
{
    if (_foe.getMoraleState() == ::Const.MoraleState.Fleeing)
        return 0.0;
    local swing = _foe.getSkills().getAttackOfOpportunity(), hurt = 40.0, cost = 4;
    if (swing != null)
    {
        hurt = this.getExpectedHurt(_foe, _actor);
        cost = ::Math.max(1, swing.getActionPointCost());
    }
    local threat = hurt * ::Math.max(1, ::Math.min(2, _foe.getActionPointsMax() / cost));
    // 还骑着马的，几乎每两回合还有一次冲撞
    if (this.isChargeCapable(_foe))
        threat *= this.Strike.RiderThreat;
    // 射手按真射得出的伤害算：亡灵不怕箭，弩手对他们远不如一个长柄兵要命
    if (_foe.isArmedWithRangedWeapon())
        return ::Math.maxf(this.Strike.ArcherFloor, ::Math.maxf(threat * 0.5, this.getSquadShotThreat(_foe, _actor)));
    return this.isHighValueBackliner(_foe) ? ::Math.maxf(threat, 55.0) : threat;
};

// 同一次评估里，一招打一个人的命中和伤害只算一遍
AI.getBlow <- function( _actor, _skill, _foe )
{
    return this.memo(_actor, "blow:" + _skill.getID() + ":" + _foe.getID(), @() AI.getSkillHurt(_skill, _foe));
};

// 打掉对方几成的命，就等于提前省下几成的还手。先集火威胁大、又啃得动的
AI.getFocusWorth <- function( _actor, _foe, _dealt )
{
    local tough = ::Math.max(1, _foe.getHitpoints()) + 0.35 * (_foe.getArmor(::Const.BodyPart.Body) + _foe.getArmor(::Const.BodyPart.Head));
    return ::Math.minf(1.0, _dealt / tough) * this.memo(_actor, "threat:" + _foe.getID(), @() AI.getTurnThreat(_foe, _actor));
};
// 这一招打这个目标值多少，单位是伤害
AI.getStrikeWorth <- function( _actor, _skill, _foe )
{
    local id = _foe.getID(), blow = this.getBlow(_actor, _skill, _foe), left = ::Math.max(1, _foe.getHitpoints()), properties = _foe.getCurrentProperties();
    local threat = this.memo(_actor, "threat:" + id, @() AI.getTurnThreat(_foe, _actor));
    local tough = left + 0.35 * (_foe.getArmor(::Const.BodyPart.Body) + _foe.getArmor(::Const.BodyPart.Head));
    local dealt = blow.Hit * blow.Damage, kill = blow.Hit * ::Math.maxf(0.0, ::Math.minf(1.0, (blow.Raw * 1.0 / left - 0.75) / 0.5));
    local isOut = properties.IsStunned || _foe.getSkills().hasSkill("effects.stunned");
    local worth = dealt + ::Math.minf(1.0, dealt / tough) * threat * this.Strike.Progress + kill * (threat * (_foe.isTurnDone() || isOut ? 1.0 : this.Strike.KillPending) + 10.0);
    local stun = _skill.getID() in this.Strike.StunChance ? this.Strike.StunChance[_skill.getID()] : 0;
    try { stun = _skill.m.StunChance; } catch (e) {}
    if (stun > 0 && _skill.getID() in this.Strike.StunChance && _actor.getCurrentProperties().IsSpecializedInMaces)
        stun = ::Math.max(stun, 100);
    // 还有队友等着打同一个人
    local tile = _foe.getTile(), helpers = 0;
    foreach (ally in this.cacheFor(_actor).Allies)
        if (!ally.Ranged && !ally.Actor.isTurnDone() && ally.Tile.getDistanceTo(tile) == 1 && S.Flight.sameLayer(ally.Actor, _foe))
            ++helpers;
    if (stun > 0 && !isOut && !properties.IsImmuneToStun)
    {
        local swing = M.getChargeAttack(_actor), follow = 0.0;
        if (swing != null)
        {
            follow = this.getBlow(_actor, swing, _foe).Damage * ((_actor.getActionPoints() - _skill.getActionPointCost()) / ::Math.max(1, swing.getActionPointCost()) + helpers * 1.7) * this.Strike.StunOpening;
        }
        worth += blow.Hit * ::Math.min(100, stun) * 0.01 * (1.0 - kill) * (threat * this.Strike.StunThreat + 10.0 + follow);
    }
    // 深层冲击：掉多少成血，之后就少多少成伤害和技能
    if (_skill.getID() == this.Strike.ImpactID)
        worth += blow.Hit * (1.0 - kill) * ::Math.minf(1.0, blow.Raw * 1.0 / left) * threat * this.Strike.Progress;
    // 对方开着还击，打空了要挨一刀
    if (!isOut && _foe.getSkills().hasSkill("effects.riposte") && _actor.getTile().getDistanceTo(_foe.getTile()) == 1)
        worth -= (1.0 - blow.Hit) * this.memo(_actor, "hurt:" + id, @() AI.getExpectedHurt(_foe, _actor));
    // 合力更快打死
    worth *= 1.0 + 0.05 * ::Math.min(3, helpers);
    worth *= this.counterCavalryFactor(_actor, _foe, _skill);
    if (_foe.getMoraleState() == ::Const.MoraleState.Fleeing)
        worth *= 0.5;
    return worth - this.getFatiguePrice(_actor, _skill.getFatigueCost()) / this.Tactics.DamageValue;
};

// 钩开或砸碎盾牌值多少：之后每一刀多出来的命中，自己和贴着他、还没动手的队友都算。钩开只到他下次行动为止，砸碎是永久的
AI.getShieldWorth <- function( _actor, _skill, _foe, _swing, _more )
{
    local shield = _foe.getOffhandItem();
    if (shield == null || shield == -1 || !_foe.isArmedWithShield())
        return 0.0;
    local blow = this.getBlow(_actor, _swing, _foe), tile = _foe.getTile(), skills = _foe.getSkills(), fresh = 0, around = 1;
    if (blow.Hit <= 0.0 || blow.Hit >= 0.93)
        return 0.0;
    foreach (ally in this.cacheFor(_actor).Allies)
        if (!ally.Ranged && ally.Tile.getDistanceTo(tile) == 1 && ally.Actor.getMoraleState() != ::Const.MoraleState.Fleeing)
        {
            ++around;
            if (!ally.Actor.isTurnDone())
                ++fresh;
        }
    // 每多一成命中，多打的伤害和提前打死他的好处一起涨
    local perHit = ::Math.maxf(0.0, this.getStrikeWorth(_actor, _swing, _foe) + this.getFatiguePrice(_actor, _swing.getFatigueCost()) / this.Tactics.DamageValue) / blow.Hit, bonus = shield.getMeleeDefenseBonus();
    if (_skill.getID() == this.Strike.HookID)
    {
        local chance = 0.5;
        try { chance = _skill.getHitchance(_foe) * 0.01; } catch (e) {}
        local drop = skills.hasSkill("effects.shieldwall") ? bonus * 1.0 : bonus * 0.75, step = ::Math.minf(0.95 - blow.Hit, drop * 0.01) * perHit, gain = step * (_more + fresh * 1.7);
        // 钩中过的人，之后每回合再钩都退还行动点：第一次钩也是在给后面几回合铺路
        if (_skill.m.LastTargetID != _foe.getID())
            gain += step * (1.7 + (around - 1) * 1.7) * this.Strike.HookLater * ::Math.maxf(0.0, 1.0 - blow.Raw * blow.Hit * (_more + fresh * 1.7) / ::Math.max(1, _foe.getHitpoints()));
        return chance * gain - this.getFatiguePrice(_actor, _skill.getFatigueCost()) / this.Tactics.DamageValue;
    }
    local damage = _actor.getMainhandItem().getShieldDamage() * 1.0;
    if (_actor.getSkills().hasSkill("perk.mastery.axe"))
        damage *= 1.5;
    if (skills.hasSkill("perk.shield_expert"))
        damage *= 0.5;
    if (damage <= 0.0)
        return 0.0;
    local hits = ::Math.max(1, ::Math.ceil(shield.getCondition() / damage).tointeger());
    if (hits > 2)
        return 0.0;
    // 人都快死了就不必砸盾
    local rounds = ::Math.minf(this.Strike.ShieldRounds, _foe.getHitpoints() / ::Math.maxf(1.0, blow.Raw * blow.Hit * 1.7 * around));
    return ::Math.minf(0.95 - blow.Hit, bonus * 0.01) * perHit * (_more + fresh * 1.7 + around * 1.7 * rounds) / hits - this.getFatiguePrice(_actor, _skill.getFatigueCost()) / this.Tactics.DamageValue;
};

AI.findBestStrikeOption <- function( _behavior, _actor, _role, _baseline, _enemies, _failedKeys, _diag )
{
    if (_role.IsRanged || _baseline.BestSkill == null || _baseline.Score <= 0.0 || _baseline.BestSkill.isRanged())
        return null;
    local origin = _actor.getTile(), ap = _actor.getActionPoints(), room = _actor.getFatigueMax() - _actor.getFatigue(), swing = M.getChargeAttack(_actor), entries = [], filler = 0.0, dealt = 0.0, usual = null, plain = null;
    foreach (skill in _actor.getSkills().m.Skills)
    {
        if (skill == null || skill.isGarbage() || !skill.isActive() || !skill.isAttack() || !skill.isTargeted() || skill.isRanged() || skill.isHidden() || !skill.isUsable() || !skill.isAffordable()
            || M.getSkillBlock(skill) != null)
            continue;
        local id = skill.getID(), isSwing = swing != null && id == swing.getID();
        if (!(id in this.Strike.SkillIDs) && !isSwing)
            continue;
        foreach (foe in _enemies)
        {
            local tile = foe.getTile(), distance = origin.getDistanceTo(tile);
            if (distance < skill.getMinRange() || distance > skill.getMaxRange() || !skill.isUsableOn(tile) || this.querySafeTargetValue(_behavior, _actor, foe, skill) <= 0.0)
                continue;
            local worth = this.getStrikeWorth(_actor, skill, foe);
            entries.push({ Skill = skill, Foe = foe, Worth = worth });
            if ((isSwing || id == "actives.pale_lance_poke") && worth > filler)
            {
                local blow = this.getBlow(_actor, skill, foe);
                filler = worth;
                dealt = blow.Hit * blow.Damage;
            }
            if (id == _baseline.BestSkill.getID() && foe.getID() == _baseline.BestTarget.getID())
                usual = { Skill = skill, Worth = worth };
            if (plain == null || worth > plain.Worth)
                plain = { Skill = skill, Worth = worth };
        }
    }
    if (entries.len() == 0)
        return null;
    // 原先选定的那一击不在比较之列（例如砸盾）时，拿最好的普通一击当基准
    if (usual == null)
        usual = plain;
    if (swing != null)
        foreach (id in [this.Strike.HookID, this.Strike.SplitID])
        {
            local skill = this.getReadySkill(_actor, id);
            if (skill == null)
                continue;
            foreach (foe in _enemies)
            {
                local tile = foe.getTile(), distance = origin.getDistanceTo(tile);
                if (distance < skill.getMinRange() || distance > skill.getMaxRange() || distance > swing.getMaxRange() || !skill.isUsableOn(tile))
                    continue;
                local paid = id == this.Strike.HookID && !skill.m.IsSpent && skill.m.LastTargetID == foe.getID() ? 0 : skill.getActionPointCost();
                local more = ::Math.max(0, ::Math.min((ap - paid) / ::Math.max(1, swing.getActionPointCost()), (room - skill.getFatigueCost()) / ::Math.max(1, swing.getFatigueCost())));
                local worth = this.getShieldWorth(_actor, skill, foe, swing, more);
                if (worth > 0.0)
                    entries.push({ Skill = skill, Foe = foe, Worth = worth, Paid = paid });
            }
        }
    // 出完这一招，剩下的行动点和体力还够补几刀
    local total = function( _skill, _worth, _paid )
    {
        if (swing == null)
            return _worth;
        local more = ::Math.min((ap - _paid) / ::Math.max(1, swing.getActionPointCost()), (room - _skill.getFatigueCost()) / ::Math.max(1, swing.getFatigueCost()));
        return _worth + ::Math.max(0, more) * ::Math.maxf(0.0, filler) * 0.9;
    };
    local best = null, bar = total(usual.Skill, usual.Worth, usual.Skill.getActionPointCost());
    foreach (entry in entries)
    {
        local tile = entry.Foe.getTile(), key = "strike:" + entry.Skill.getID() + ":" + tile.ID, value = total(entry.Skill, entry.Worth, "Paid" in entry ? entry.Paid : entry.Skill.getActionPointCost());
        ++_diag.CandidatesCount;
        if (_failedKeys != null && key in _failedKeys || best != null && value <= best.Value)
            continue;
        best = { Entry = entry, Tile = tile, Key = key, Value = value };
    }
    if (best == null)
        return null;
    // 体力见底时各招都不划算，也还是挑最省的一招，不退回抽签
    local gain = best.Value <= 0.0 ? 1.0 : bar <= 0.0 ? this.Strike.MaxGain : ::Math.maxf(1.0, ::Math.minf(this.Strike.MaxGain, best.Value / bar));
    return {
        Mode = "strike", Key = best.Key, Skill = best.Entry.Skill, SkillID = best.Entry.Skill.getID(), Target = best.Entry.Foe, TargetID = best.Entry.Foe.getID(), TargetTile = best.Tile,
        StepTile = null, LandingTile = null, Plan = null, Score = _baseline.Score * gain, Priority = "normal", PaidAP = "Paid" in best.Entry ? best.Entry.Paid : best.Entry.Skill.getActionPointCost(),
        Worth = best.Entry.Worth, Filler = filler, Fatigue = best.Entry.Skill.getFatigueCost(), Dealt = dealt, Kill = this.getKillChance(_actor, best.Entry.Skill, best.Entry.Foe)
    };
};

// 单体招式已经比较过，不再抽签。横扫、破盾这类没比过的招式，只有原版自己就更看好时才让它出手
AI.settleStrike <- function( _agent, _behavior )
{
    local compared = 0.0, other = 0.0;
    foreach (b in _agent.m.Behaviors)
        if (b != _behavior && b.m.Score > 0.0 && b.ClassName.find("ai_attack") == 0)
        {
            if (b.ClassName in this.Strike.Behaviors)
                compared = ::Math.maxf(compared, b.m.Score * 1.0);
            else
                other = ::Math.maxf(other, b.m.Score * 1.0);
        }
    local keepOther = other > compared;
    foreach (b in _agent.m.Behaviors)
        if (b != _behavior && b.m.Score > 0.0 && b.ClassName.find("ai_attack") == 0 && (b.ClassName in this.Strike.Behaviors || !keepOther))
            b.m.Score = 0;
    if (keepOther)
        _behavior.m.Score = 0;
};
