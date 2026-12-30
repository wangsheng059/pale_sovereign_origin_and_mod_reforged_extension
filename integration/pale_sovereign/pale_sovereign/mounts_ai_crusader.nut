// 圣教军骑手的主动技能取舍：圣击、毁灭一击、激励、怜悯，与冲锋、普通攻击按同一把尺子比较（设计方案 §6.4、§13.10）。
// 原来这四个技能各自给固定分数，不看目标，也不看用完还冲不冲得动：够行动点冲锋时可能先去激励一个用不上的队友，
// 该先砍一刀攒圣怒时却直接把两层圣怒花掉。骑乘期间改由这里统一决定；下马后仍走 ai_pale_crusader_*。
local S = ::PaleSovereign, M = S.Mounts, AI = M.AI;

AI.Crusader <- {
    SmiteID = "actives.pale_crusader_holy_smite", InspireID = "actives.pale_crusader_inspiration", MercyID = "actives.pale_crusader_mercy",
    BlowIDs = ["actives.bgp_devastating_blow", "actives.bgp_devastating_sweep"],
    // 骑乘期间由本文件接管的通用行为
    Behaviors = { ai_pale_crusader_holy_smite = true, ai_pale_crusader_inspiration = true, ai_pale_crusader_mercy = true, ai_pale_crusader_devastating_blow = true },
    Debuffs = { ["effects.sleeping"] = 0.90, ["effects.dazed"] = 0.35, ["effects.rf_dazed"] = 0.35, ["effects.bleeding"] = 0.30, ["effects.spider_poison"] = 0.25, ["effects.goblin_poison"] = 0.25, ["effects.poison"] = 0.25 },
    MaxRatio = 2.6
};

// 免死狂热期间不掉血、回合一过就倒下：不留体力，不顾风险，也不等待
// The camera yields between deciding and using a skill. Never apply a stored
// action to the next occupant of a tile. Sanctify may target an unoccupied corpse.
AI.crusaderTargetValid <- function(actor,plan)
{
    local tile=plan.TargetTile, sk=plan.Skill;
    if (!this.isEntityValid(actor) || actor.getCurrentProperties().IsStunned || tile==null ||
        sk==null || ::MSU.isNull(sk) || sk.isGarbage() || sk.isHidden() || !sk.isUsable() || !sk.isAffordable()) return false;
    if (plan.PaleTargetID>=0)
    {
        if (!tile.IsOccupiedByActor) return false;
        local t=this.unwrap(tile.getEntity());
        if (!this.isEntityValid(t) || t.getID()!=plan.PaleTargetID || t.isAlliedWith(actor)!=plan.PaleAlly) return false;
        if (!plan.PaleAlly && !this.isTileVisibleForAI(actor,tile)) return false;
    }
    else if (tile.IsOccupiedByActor || !("isPurifiableCorpseTile" in sk) || !sk.isPurifiableCorpseTile(tile)) return false;
    return sk.isUsableOn(tile);
};

// Prayer grants three AP immediately to a unit that has not yet acted. Count
// fatigue and range before valuing the extra attack.
AI.prayerFollowUp <- function(ally)
{
    if (!this.isEntityValid(ally) || ally.isTurnDone() || ally.getCurrentProperties().IsStunned
        || ally.getMoraleState()==::Const.MoraleState.Fleeing || ally.getSkills().hasSkill("effects.disarmed")) return false;
    local attack=M.getChargeAttack(ally);
    if (attack==null || attack.isRanged() || attack.isHidden()) return false;
    local ap=ally.getActionPoints(), cost=::Math.max(1,attack.getActionPointCost()+ally.getCurrentProperties().AdditionalActionPointCost);
    local fat=::Math.max(1,attack.getFatigueCost()), room=ally.getFatigueMax()-ally.getFatigue();
    local normal=::Math.min(ap/cost,room/fat), boosted=::Math.min((ap+3)/cost,::Math.min(ally.getFatigueMax(),room+22)/fat);
    if (boosted<=normal) return false;
    local origin=ally.getTile();
    for (local i=0;i<6;++i)
    {
        if (!origin.hasNextTile(i)) continue;
        local tile=origin.getNextTile(i);
        if (!tile.IsOccupiedByActor || !this.isTileVisibleForAI(ally,tile)) continue;
        local foe=this.unwrap(tile.getEntity());
        if (this.isEntityValid(foe) && !foe.isAlliedWith(ally) && foe.isAttackable() && attack.isUsableOn(tile)) return true;
    }
    return false;
};

AI.isAllIn <- function( _actor )
{
    local skills = _actor.getSkills();
    return skills.hasSkill("effects.pale_crusader_undying_frenzy") || skills.hasSkill("effects.bgp_undying_frenzy") && _actor.getHitpoints() <= 5;
};

AI.getReadySkill <- function( _actor, _id )
{
    local skill = _actor.getSkills().getSkillByID(_id);
    return skill == null || skill.isHidden() || !skill.isUsable() || !skill.isAffordable() || M.getSkillBlock(skill) != null ? null : skill;
};

// 一次出手的命中与伤害。超出对方剩余生命的部分不算
AI.getSkillHurt <- function( _skill, _foe )
{
    local hit = 50, raw = 35.0, armor = 0.0, left = _foe.getHitpoints();
    try
    {
        hit = _skill.getHitchance(_foe);
        local expected = _skill.getExpectedDamage(_foe);
        raw = expected.HitpointDamage + expected.DirectDamage;
        armor = expected.ArmorDamage;
    }
    catch (e) {}
    if (::Elemental.enabled())
    {
        local a=_skill.getContainer().getActor(), v=::Elemental.scoreBlow(a,_foe,_skill,raw,armor);
        return { Hit=hit*0.01,Raw=v.HP,Damage=::Elemental.previewValue(v,_foe) };
    }
    return { Hit = hit * 0.01, Raw = raw, Damage = ::Math.minf(raw, left) + armor * 0.35 };
};

// 以普通攻击为 1 倍，把 _dealt 点预期伤害换算成行为价值
AI.getDealtValue <- function( _behavior, _actor, _foe, _swing, _dealt )
{
    local usual = 25.0;
    if (_swing != null)
    {
        local normal = this.memo(_actor, "swing:" + _foe.getID(), @() AI.getSkillHurt(_swing, _foe));
        usual = normal.Damage * normal.Hit;
    }
    local worth = this.memo(_actor, "target:" + _foe.getID(), @() AI.querySafeTargetValue(_behavior, _actor, _foe, _swing));
    return worth <= 0.0 ? 0.0 : ::Math.maxf(0.4, worth) * ::Math.minf(this.Crusader.MaxRatio, _dealt / ::Math.maxf(8.0, usual));
};

AI.makeCrusaderOption <- function( _mode, _skill, _target, _value )
{
    local tile = _target.getTile();
    return {
        Mode = _mode, Key = _mode + ":" + _skill.getID() + ":" + tile.ID, Skill = _skill, SkillID = _skill.getID(), Target = _target, TargetID = _target.getID(),
        TargetTile = tile, StepTile = null, LandingTile = null, Plan = null, Score = ::Const.AI.Behavior.Score.Attack * _value, Priority = "normal", PaidAP = _skill.getActionPointCost()
    };
};

// ───────────────────────── 圣击 ─────────────────────────
// 圣伤不看护甲，双手武器用它还比普通攻击省 2 点行动点。圣怒每次命中攒一层：两下都挥得动时先砍再圣击，收益更高
AI.scoreHolySmite <- function( _behavior, _actor, _enemies, _swing, _consider )
{
    local skill = this.getReadySkill(_actor, this.Crusader.SmiteID);
    if (skill == null)
        return;
    local room = _actor.getFatigueMax() - _actor.getFatigue(), origin = _actor.getTile();
    local both = _swing != null && _actor.getActionPoints() >= _swing.getActionPointCost() + skill.getActionPointCost() && room >= _swing.getFatigueCost() + skill.getFatigueCost();
    foreach (foe in _enemies)
    {
        if (origin.getDistanceTo(foe.getTile()) != 1 || !skill.isUsableOn(foe.getTile()))
            continue;
        local undead = S.isUndeadTarget(foe), holy = ::Elemental.enabled() ? 0 : 16, blow = this.getSkillHurt(skill, foe), left = foe.getHitpoints();
        local kills = blow.Raw + holy >= left && blow.Hit >= 0.45;
        if (both && !kills)
            continue;
        local dealt = blow.Damage + ::Math.maxf(0.0, ::Math.minf(holy, left - blow.Raw));
        if (undead && !kills && !foe.getSkills().hasSkill("effects.pale_crusader_baptism_burn"))
            dealt += ::Math.minf(20.0*(::Elemental.enabled()?1.0-::Elemental.sheet(foe).Values[6]*0.01:1.0),::Math.maxf(0.0,left-blow.Raw-holy))*0.8;
        local value = this.getDealtValue(_behavior, _actor, foe, _swing, dealt * blow.Hit) * (kills ? 1.35 : 1.0) + 0.10 * blow.Hit;
        _consider(this.makeCrusaderOption("crusader_strike", skill, foe, value - this.getFatiguePrice(_actor, skill.getFatigueCost())));
    }
};

// ───────────────────────── 毁灭一击 / 横扫 ─────────────────────────
// 除了伤害，还会把主目标和它身后的敌人震退、震晕：身边只剩它一个时，等于替下回合清出冲锋通道
AI.scoreDevastatingBlow <- function( _behavior, _actor, _role, _enemies, _swing, _consider )
{
    local origin = _actor.getTile(), adjacent = M.countAdjacentEnemies(_actor);
    foreach (id in this.Crusader.BlowIDs)
    {
        local skill = this.getReadySkill(_actor, id);
        if (skill == null)
            continue;
        foreach (foe in _enemies)
        {
            local tile = foe.getTile();
            if (origin.getDistanceTo(tile) != 1 || !skill.isUsableOn(tile))
                continue;
            local blow = this.getSkillHurt(skill, foe), value = this.getDealtValue(_behavior, _actor, foe, _swing, blow.Damage * blow.Hit);
            if (blow.Raw >= foe.getHitpoints() && blow.Hit >= 0.45)
                value *= 1.35;
            if (skill.m.IsSweep)
            {
                local sides = skill.getSweepTiles(_actor, tile), extraTargets = 0;
                foreach (side in sides)
                {
                    if (!this.isTileVisibleForAI(_actor,side)) continue;
                    ++extraTargets;
                    local other = side.getEntity(), extra = this.getSkillHurt(skill, other);
                    value += this.getDealtValue(_behavior, _actor, other, _swing, extra.Damage * extra.Hit) * 0.9;
                    if (extra.Raw>=other.getHitpoints()) value+=extra.Hit*(other.isTurnDone()?0.3:0.7);
                }
                if (!extraTargets) continue;
            }
            // 震荡波不看命中：一半机会晕眩，少挨它下一轮的攻击
            local shaken = [foe], properties = foe.getCurrentProperties();
            foreach (behind in skill.getBehindTiles(_actor, tile))
                if (behind.IsOccupiedByActor && this.isTileVisibleForAI(_actor,behind) && !behind.getEntity().isAlliedWith(_actor) && behind.getEntity().isAttackable())
                    shaken.push(behind.getEntity());
            foreach (unit in shaken)
                if (!unit.getCurrentProperties().IsImmuneToStun && !unit.getCurrentProperties().IsStunned)
                    value += 0.5 * this.Tactics.DamageValue * this.getExpectedHurt(unit, _actor) * 1.5;
            if (adjacent == 1 && !properties.IsImmuneToKnockBackAndGrab && !properties.IsRooted && this.getChargeOutlook(_actor, _role, skill.getFatigueCost()).Ready)
                value += 0.35;
            _consider(this.makeCrusaderOption("crusader_strike", skill, foe, value - this.getFatiguePrice(_actor, skill.getFatigueCost())));
        }
    }
};

// ───────────────────────── 激励 ─────────────────────────
// 圣祈给 2 回合的 +3 行动点和 +15 近战技能，每场只有两次：要给马上就要交手、多 3 点行动点正好多出一刀的人
AI.getInspirationValue <- function( _ally )
{
    local swing = M.getChargeAttack(_ally);
    if (swing == null || _ally.isArmedWithRangedWeapon() || _ally.getMoraleState() == ::Const.MoraleState.Fleeing || _ally.getCurrentProperties().IsStunned)
        return 0.0;
    local tile = _ally.getTile(), foe = null, distance = 99;
    foreach (enemy in this.Cache.Enemies)
    {
        local d = tile.getDistanceTo(enemy.getTile());
        if (d < distance && enemy.getMoraleState() != ::Const.MoraleState.Fleeing)
        {
            distance = d;
            foe = enemy;
        }
    }
    if (foe == null)
        return 0.0;
    local ap = _ally.getActionPointsMax(), cost = ::Math.max(1, swing.getActionPointCost()), swings = ap / cost, extra = (ap + 3) / cost - swings;
    local reach = (ap + 3 - cost) / 2 + swing.getMaxRange(), state = M.getState(_ally);
    if (state != null && state.Riding && state.Family.Charge != null && M.chargeCooldownLeft(state) <= 1)
        reach = ::Math.max(reach, M.chargeRange(state) + 2);
    local timing = distance <= reach ? 1.0 : distance <= reach + 3 ? 0.55 : 0.0;
    if (timing == 0.0)
        return 0.0;
    local room = _ally.getFatigueMax() - _ally.getFatigue() + 22, hurt = this.getExpectedHurt(_ally, foe);
    if (room < swing.getFatigueCost() * (swings + extra))
        timing *= 0.6;
    local value = this.Tactics.DamageValue * hurt * 2.0 * timing * (extra + swings * 0.20);
    if (_ally.getFatiguePct() >= 0.5)
        value += 0.25;
    if (_ally.getMoraleState() < ::Const.MoraleState.Steady)
        value += 0.20;
    if (this.prayerFollowUp(_ally)) value+=0.65;
    return _ally.isTurnDone() ? value * 0.82 : value;
};

AI.scoreInspiration <- function( _behavior, _actor, _role, _baseline, _swing, _consider )
{
    local skill = this.getReadySkill(_actor, this.Crusader.InspireID);
    if (skill == null)
        return;
    local left = _actor.getActionPoints() - skill.getActionPointCost(), origin = _actor.getTile(), price = this.getFatiguePrice(_actor, skill.getFatigueCost());
    local room = _actor.getFatigueMax() - _actor.getFatigue() - skill.getFatigueCost(), keeps = true;
    // 放完之后自己还冲得动、砍得动，就先激励；否则把失去的那一下算进代价
    local outlook = this.getChargeOutlook(_actor, _role);
    if (M.getChargeBlock(_actor) == null && outlook.Ready && (left < outlook.Cost.AP || room < outlook.Cost.Fatigue))
    {
        price += this.isLineHolding(_actor) ? 0.25 : 0.90;
        keeps = false;
    }
    if (_swing != null && _baseline != null && _baseline.Score > 0.0 && (left < _swing.getActionPointCost() || room < _swing.getFatigueCost()))
    {
        price += _baseline.Score / ::Const.AI.Behavior.Score.Attack;
        keeps = false;
    }
    foreach (ally in this.Cache.Allies)
    {
        local distance = origin.getDistanceTo(ally.Tile);
        if (distance > skill.getMaxRange() || distance < 1 || ally.Actor.getSkills().hasSkill("effects.pale_crusader_holy_prayer") || !skill.isUsableOn(ally.Tile))
            continue;
        local option = this.makeCrusaderOption("crusader_aid", skill, ally.Actor, this.getInspirationValue(ally.Actor) - price);
        option.First <- keeps && option.Score >= ::Const.AI.Behavior.Score.Attack * 0.55;
        _consider(option);
    }
};

// ───────────────────────── 怜悯 ─────────────────────────
// 对亡灵必中：13 点即时加两回合各 20 点，全都无视护甲，打重甲亡灵往往比单手武器砍一刀更疼
AI.scoreMercy <- function( _behavior, _actor, _enemies, _swing, _consider )
{
    local skill = this.getReadySkill(_actor, this.Crusader.MercyID);
    if (skill == null)
        return;
    local origin = _actor.getTile(), price = this.getFatiguePrice(_actor, skill.getFatigueCost());
    foreach (ally in this.Cache.Allies)
    {
        local distance = origin.getDistanceTo(ally.Tile), value = 0.0;
        if (distance < 1 || distance > skill.getMaxRange() || !skill.isUsableOn(ally.Tile))
            continue;
        foreach (id, worth in this.Crusader.Debuffs)
            if (ally.Actor.getSkills().hasSkill(id))
                value += id == "effects.sleeping" && ally.Actor.isTurnDone() ? worth * 0.5 : worth;
        if (value > 0.0)
            _consider(this.makeCrusaderOption("crusader_aid", skill, ally.Actor, value + 0.07 * M.countHostilesAround(ally.Actor, ally.Tile) + (1.0 - ally.Actor.getHitpointsPct()) * 0.3 - price));
    }
    foreach (foe in _enemies)
    {
        local tile = foe.getTile(), distance = origin.getDistanceTo(tile), left = foe.getHitpoints();
        if (distance < 1 || distance > skill.getMaxRange() || !S.isUndeadTarget(foe) || !this.isTileVisibleForAI(_actor, tile) || !skill.isUsableOn(tile))
            continue;
        local mult=::Elemental.enabled()?1.0-::Elemental.sheet(foe).Values[6]*0.01:1.0;
        local dealt=::Math.minf(left,(13.0+(foe.getSkills().hasSkill("effects.pale_crusader_baptism_burn")?0:20*0.85))*mult);
        _consider(this.makeCrusaderOption("crusader_strike", skill, foe, this.getDealtValue(_behavior, _actor, foe, _swing, dealt) * (left <= 13 ? 1.35 : left <= 33 ? 1.15 : 1.0) - price));
    }
};

// 返回评分最高的主动技能方案。First 为真时应当先于冲锋和普通攻击使用
AI.findBestCrusaderOption <- function( _behavior, _actor, _role, _baseline, _enemies, _failedKeys, _diag )
{
    if (!_role.IsCrusader || !_role.IsMounted)
        return null;
    local swing = M.getChargeAttack(_actor), best = null;
    local consider = function( _option )
    {
        ++_diag.CandidatesCount;
        if (_option.Score <= 0.0 || _failedKeys != null && _option.Key in _failedKeys || best != null && _option.Score <= best.Score)
            return;
        best = _option;
    };
    this.scoreHolySmite(_behavior, _actor, _enemies, swing, consider);
    this.scoreDevastatingBlow(_behavior, _actor, _role, _enemies, swing, consider);
    this.scoreInspiration(_behavior, _actor, _role, _baseline, swing, consider);
    this.scoreMercy(_behavior, _actor, _enemies, swing, consider);
    return best;
};

// 冲完还剩 4 点行动点、武器一命中圣怒就够两层：落地能接一记圣击
AI.getSmiteFollowUp <- function( _actor, _apLeft, _fatigueLeft )
{
    local skill = _actor.getSkills().getSkillByID(this.Crusader.SmiteID);
    if (skill == null || _apLeft < skill.getActionPointCost() || _fatigueLeft < skill.getFatigueCost())
        return 0;
    local wrath = skill.getWrath();
    return wrath != null && wrath.m.Stacks >= 1 ? 28 : 0;
};
