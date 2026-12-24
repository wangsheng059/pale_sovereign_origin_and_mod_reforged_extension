// 贴身之后这一回合怎么打：砍几刀、放不放坐骑去咬、砍完要不要抽身再冲（设计方案 §13.22）。敌我近战骑手共用。
// 出刀、撕咬、回马原来各用各的分数，咬一口的分总压过回马，两手武器的骑手砍完就站着挨打，冲锋冷却好了也用不上。
// 这里先把整回合的几种打法折成同一种伤害比出最好的一种，再决定眼下先做哪一步。
local S = ::PaleSovereign, M = S.Mounts, AI = M.AI;

AI.Turn <- {
    Life = 1.0,              // 自己少挨 1 点伤害，折合多打出多少
    LifeHurt = 1.6,          // 生命低于四成时
    Later = 0.8,             // 下一回合的好处折现
    Stay = 0.85,             // 留在原地，下回合对手多半还在眼前
    Chase = 0.65,            // 下回合冲不起来，只能走过去砍
    RamGain = 1.25,          // 冲撞伤害连同提前打死对方的好处
    BlowGain = 1.3,          // 一刀的伤害连同提前打死对方的好处
    LeaveBackliner = 40.0,   // 松开已经贴住的射手、施法者
    Shared = 0.5,            // 够得着我的敌人，身边还有别人可打
    Surround = 0.06,         // 每多一个贴身敌人，各人的命中跟着涨
    ChargeHurt = 32.0,       // 被骑手冲一次，比平砍多挨的
    MinTotal = 4.0           // 整回合收益低于这个数就不硬凑
};

// 从现在到自己下次行动之前，这名敌人还能动几回：本轮没动的算一次，先手比我高的下一轮又抢先一次
AI.countTurnsBeforeMine <- function( _foe, _actor )
{
    return (_foe.isTurnDone() ? 0 : 1) + (_foe.getTurnOrderInitiative() > _actor.getTurnOrderInitiative() ? 1 : 0);
};

// 在这一格结束回合，到下次行动前预计多挨多少伤害
AI.getRiderHarm <- function( _actor, _foes, _tile )
{
    return this.memo(_actor, "peril:" + _tile.ID, function()
    {
        local origin = _actor.getTile(), near = 0, now = 0, harm = 0.0, allies = AI.cacheFor(_actor).Allies;
        foreach (foe in _foes)
            if (!foe.Fleeing)
            {
                near += _tile.getDistanceTo(foe.Tile) == 1 ? 1 : 0;
                now += origin.getDistanceTo(foe.Tile) == 1 ? 1 : 0;
            }
        local crowd = ::Math.maxf(0.7, 1.0 + AI.Turn.Surround * (near - now));
        foreach (foe in _foes)
        {
            local target = foe.Actor, properties = target.getCurrentProperties();
            if (foe.Fleeing || foe.Ranged || properties.IsStunned)
                continue;
            local turns = AI.countTurnsBeforeMine(target, _actor);
            if (turns == 0)
                continue;
            local distance = _tile.getDistanceTo(foe.Tile), steps = ::Math.max(0, distance - foe.Reach), chance = 0.0, extra = 0.0;
            local swings = ::Math.min(2, ::Math.max(0, target.getActionPointsMax() - steps * 2) / ::Math.max(1, foe.SwingAP)) * 1.0;
            if (steps == 0)
            {
                chance = 0.95;
                foreach (ally in allies)
                    if (ally.Tile.getDistanceTo(foe.Tile) <= foe.Reach)
                    {
                        chance = AI.Turn.Shared;
                        break;
                    }
            }
            else if (properties.IsRooted)
                continue;
            else
            {
                // 要走过来才打得到：身边有别人可打、被别人缠住的，多半不追
                chance = foe.Held || foe.NearestAlly <= foe.Reach ? 0.12 : foe.NearestAlly + 1 < distance ? AI.Tactics.PursueOther : AI.Tactics.Pursue;
                local state = M.getState(target);
                if (!foe.Held && distance >= 2 && AI.isChargeCapable(target) && M.chargeCooldownLeft(state) <= (target.isTurnDone() ? 1 : 0) && distance <= M.chargeRange(state) + 2)
                {
                    swings = ::Math.maxf(swings, 1.5);
                    extra = AI.Turn.ChargeHurt;
                }
                else if (foe.Walk > 0 && steps > foe.Walk)
                    continue;
            }
            if (swings <= 0.0)
                continue;
            harm += chance * (1.0 + 0.7 * (turns - 1)) * (swings * AI.memo(_actor, "hurt:" + foe.ID, @() AI.getExpectedHurt(target, _actor)) * crowd + extra);
        }
        return harm;
    });
};

// 坐骑咬这个目标值多少：与 getStrikeWorth 同一单位，另计毒伤、霜牙和坐骑疲劳
AI.getBiteWorth <- function( _actor, _role, _skill, _foe )
{
    local worth = this.getStrikeWorth(_actor, _skill, _foe), blow = this.getBlow(_actor, _skill, _foe), skills = _foe.getSkills();
    if (_skill.getID() == this.SkillIDs.SerpentBite)
    {
        if (this.canEnvenom(_foe))
            worth += blow.Hit * (::Math.minf(20.0, ::Math.maxf(0.0, _foe.getHitpoints() - blow.Raw)) * 1.3 + 4.0);
    }
    else if (_role.MountID == "undead_direwolf" && !_foe.isTurnDone())
        worth += blow.Hit * 5.0;
    else if (_role.MountID == "tamed_direwolf" && (skills.hasSkill("effects.bleeding") || skills.hasSkill("effects.pale_mounted_bleed")))
        worth += blow.Hit * blow.Damage * 0.25;
    return worth - this.getMountFatiguePrice(_actor, _skill.getMountFatigueCost()) / this.Tactics.DamageValue;
};

AI.canEnvenom <- function( _foe )
{
    return !_foe.getCurrentProperties().IsImmuneToPoison && !_foe.getSkills().hasSkill("effects.pale_mount_serpent_venom_status");
};

AI.findBite <- function( _behavior, _actor, _role, _enemies, _failedKeys, _diag )
{
    local origin = _actor.getTile(), best = null;
    foreach (id in [this.SkillIDs.Bite, this.SkillIDs.SerpentBite])
    {
        local skill = _actor.getSkills().getSkillByID(id);
        if (skill == null || skill.isHidden() || !skill.isUsable() || !skill.isAffordable() || M.getSkillBlock(skill) != null)
            continue;
        foreach (foe in _enemies)
        {
            local tile = foe.getTile(), distance = origin.getDistanceTo(tile), key = "mount_bite:" + id + ":" + tile.ID;
            if (distance < skill.getMinRange() || distance > skill.getMaxRange() || _failedKeys != null && key in _failedKeys || !this.isTileVisibleForAI(_actor, tile) || !skill.isUsableOn(tile)
                || this.querySafeTargetValue(_behavior, _actor, foe, skill) <= 0.0)
                continue;
            ++_diag.CandidatesCount;
            local worth = this.getBiteWorth(_actor, _role, skill, foe);
            if (best == null || worth > best.Worth)
                best = { Skill = skill, Foe = foe, Tile = tile, Key = key, Worth = worth, AP = skill.getActionPointCost(), MountFatigue = skill.getMountFatigueCost() };
        }
    }
    return best;
};

// 抽身值多少：少挨的打，加上下回合能重新冲一次，减去留在原地继续砍的收益
AI.findWheel <- function( _behavior, _actor, _role, _strike, _bite )
{
    local cache = this.cacheFor(_actor), state = _role.State, skill = _actor.getSkills().getSkillByID(M.WheelID);
    // 上次回马换来的冲锋加成还没用掉就又想跑：避免无意义反复拉扯
    if (skill == null || !("WheelTiles" in cache) || cache.WheelTiles.len() == 0 || M.hasWheelBonus(state) || this.isAllIn(_actor))
        return null;
    local T = this.Turn, foes = this.profileFoes(_behavior, _actor, _role), origin = _actor.getTile(), swing = M.getChargeAttack(_actor);
    local mountFatigue = skill.getMountFatigueCost(), most = _actor.getActionPointsMax(), swingAP = swing != null ? ::Math.max(1, swing.getActionPointCost()) : 99;
    local outlook = this.getChargeOutlook(_actor, _role, _strike != null ? _strike.Fatigue : 0, mountFatigue);
    if (this.isWheelWasted(_actor, state, outlook))
        return null;
    local fresh = _actor.getFatigueMax() - ::Math.max(0, _actor.getFatigue() - this.getRecovery(_actor));
    // 抽身后连下回合的普通攻击都挥不动，就别抽
    if (!outlook.Ready && swing != null && fresh < swing.getFatigueCost())
        return null;
    // 下回合的一刀只按打得出的伤害算：眼前这一刀的估价里含着打死对方的好处，不能回回都算
    local blow = _strike != null ? ::Math.maxf(12.0, ::Math.minf(80.0, _strike.Dealt * T.BlowGain)) : 25.0, nip = _bite != null ? ::Math.maxf(0.0, _bite.Worth) : 0.0;
    // 一回合从头打起值多少：能砍几刀，剩下的行动点够不够再咬一口
    local full = function( _ap, _first )
    {
        local swings = ::Math.min(_ap / swingAP, ::Math.max(0, fresh) / ::Math.max(1, swing != null ? swing.getFatigueCost() : 1));
        return _first + blow * (swings > 1 ? 1.0 + 0.9 * (swings - 1) : swings) + (_ap - swings * swingAP >= 3 ? nip : 0.0);
    };
    local stay = T.Stay * full(most, 0.0), life = _actor.getHitpointsPct() < 0.4 ? T.LifeHurt : T.Life, bound = 0.0, best = null;
    foreach (foe in foes)
        if (foe.Backliner && !foe.Fleeing && origin.getDistanceTo(foe.Tile) == 1)
            bound += T.LeaveBackliner;
    local again = 0.0;
    if (outlook.Ready)
        again = full(most - outlook.Cost.AP, blow + T.RamGain * this.memo(_actor, "ram", @() M.ram(M.ramInput(_actor, state, ::Math.min(3, outlook.Range), false, false, 0)).Total));
    local here = this.getRiderHarm(_actor, foes, origin);
    foreach (tile in cache.WheelTiles)
    {
        local next = T.Chase * full(most - 2, 0.0);
        if (outlook.Ready)
            next = ::Math.maxf(next, this.evaluateStageTile(_actor, _role, tile, outlook, foes).Value * again);
        local value = life * (here - this.getRiderHarm(_actor, foes, tile)) + T.Later * (next - stay) - bound + (tile.Level - origin.Level) * 4.0;
        if (best == null || value > best.Worth)
            best = {
                Skill = skill, Tile = tile, Key = "wheel_about:" + M.WheelID + ":" + tile.ID, Worth = value, AP = skill.getActionPointCost(), MountFatigue = mountFatigue,
                Note = "挨打 " + here + "→" + this.getRiderHarm(_actor, foes, tile) + " 下回合 " + stay + "→" + next + (outlook.Ready ? "" : " 冲不了")
            };
    }
    if (best != null)
        best.Worth -= this.getMountFatiguePrice(_actor, mountFatigue) / this.Tactics.DamageValue;
    return best;
};

// 比出这一回合最好的打法，返回眼下该做的一步。_scores 是这几类动作原先的最高评分，用来和冲锋、技能、原版行为比较
AI.planMeleeTurn <- function( _behavior, _actor, _role, _strike, _score, _enemies, _failedKeys, _diag )
{
    if (!_role.IsMounted || _role.IsRanged)
        return null;
    local bite = this.findBite(_behavior, _actor, _role, _enemies, _failedKeys, _diag), wheel = this.findWheel(_behavior, _actor, _role, _strike, bite);
    if (this.DebugLog && wheel == null && M.countAdjacentEnemies(_actor) > 0)
    {
        local skill = _actor.getSkills().getSkillByID(M.WheelID), cache = this.cacheFor(_actor);
        ::logInfo("[亡灵主宰·骑兵AI]   不回马 id=" + _actor.getID() + " " + (skill == null || skill.isHidden() ? "不会" : skill.getBlock() != null ? skill.getBlock() : !skill.isAffordable() ? "行动点不够" : !("WheelTiles" in cache) || cache.WheelTiles.len() == 0 ? "没有空格" : M.hasWheelBonus(_role.State) ? "加成还没用" : "体力不够"));
    }
    if (bite == null && wheel == null)
        return null;
    local ap = _actor.getActionPoints(), room = _actor.getFatigueMax() - _actor.getFatigue(), mountRoom = M.getMountFatigueAvailable(_actor), swing = M.getChargeAttack(_actor), best = null;
    foreach (i, hasBite in [false, true])
        foreach (j, hasWheel in [false, true])
        {
            if (hasBite && bite == null || hasWheel && wheel == null)
                continue;
            local left = ap - (hasBite ? bite.AP : 0) - (hasWheel ? wheel.AP : 0), value = (hasBite ? bite.Worth : 0.0) + (hasWheel ? wheel.Worth : 0.0), count = 0;
            if (left < 0 || mountRoom < (hasBite ? bite.MountFatigue : 0) + (hasWheel ? wheel.MountFatigue : 0))
                continue;
            if (_strike != null && _strike.Worth > 0.0 && _strike.PaidAP <= left && _strike.Fatigue <= room)
            {
                count = 1;
                if (swing != null)
                    count += ::Math.max(0, ::Math.min((left - _strike.PaidAP) / ::Math.max(1, swing.getActionPointCost()), (room - _strike.Fatigue) / ::Math.max(1, swing.getFatigueCost())));
                // 头一刀多半能打死人时，后面几刀不会再有同样的收获
                value += _strike.Worth + (count - 1) * 0.9 * (::Math.maxf(0.0, _strike.Filler) * (1.0 - _strike.Kill) + _strike.Dealt * _strike.Kill);
            }
            if (best == null || value > best.Value)
                best = { Value = value, Count = count, Bite = hasBite, Wheel = hasWheel };
        }
    if (this.DebugLog)
        ::logInfo("[亡灵主宰·骑兵AI]   整回合 id=" + _actor.getID() + " 刀=" + (_strike != null ? _strike.Worth + "/" + _strike.Filler : "-") + " 咬=" + (bite != null ? bite.Worth : "-") + " 回马=" + (wheel != null ? wheel.Worth + "(" + wheel.Note + ")" : "-")
            + " 取=" + (best != null ? best.Value + ":" + best.Count + (best.Bite ? "咬" : "") + (best.Wheel ? "回" : "") : "-") + " 坐骑余力=" + mountRoom);
    if (best == null || best.Value < this.Turn.MinTotal)
        return null;
    // 先咬还是先砍：白送的一口、咬得死的、墓骑先上毒的，先咬
    local pick = null;
    if (best.Bite && (best.Count == 0 || bite.AP == 0 || this.getBlow(_actor, bite.Skill, bite.Foe).Raw >= bite.Foe.getHitpoints()
        || bite.Skill.getID() == this.SkillIDs.SerpentBite && this.canEnvenom(bite.Foe) && _actor.getSkills().hasSkill("effects.pale_necropolis_ride")))
    {
        pick = { Mode = "mount_bite", Key = bite.Key, Skill = bite.Skill, Target = bite.Foe, Tile = bite.Tile, AP = bite.AP };
    }
    else if (best.Count > 0)
        return _strike;
    else
    {
        pick = { Mode = "wheel_about", Key = wheel.Key, Skill = wheel.Skill, Target = null, Tile = wheel.Tile, AP = wheel.AP };
    }
    return {
        Mode = pick.Mode, Key = pick.Key, Skill = pick.Skill, SkillID = pick.Skill.getID(), Target = pick.Target, TargetID = pick.Target != null ? pick.Target.getID() : -1, TargetTile = pick.Tile,
        StepTile = null, LandingTile = pick.Target != null ? null : pick.Tile, Plan = null, Score = ::Math.maxf(::Const.AI.Behavior.Score.Attack, _score), Priority = "turn", PaidAP = pick.AP
    };
};

// 冲完落地剩下的行动点还能换来什么：再砍一刀，或让坐骑咬一口。与 getStrikeWorth 同一单位
AI.getChargeFollowUp <- function( _behavior, _actor, _role, _plan, _outcome, _ap, _fatigue, _mountFatigue )
{
    local best = 0.0, extra = 0.0, landing = _plan.Landing, targetID = _plan.Target.getID(), foes = this.profileFoes(_behavior, _actor, _role);
    local options = [], swing = M.getChargeAttack(_actor);
    if (swing != null && _ap >= swing.getActionPointCost() && _fatigue >= swing.getFatigueCost())
        options.push({ Skill = swing, Bite = false, Free = false });
    foreach (id in [this.SkillIDs.Bite, this.SkillIDs.SerpentBite])
    {
        local skill = _actor.getSkills().getSkillByID(id);
        if (skill == null || skill.isHidden() || M.getSkillBlock(skill) != null || _mountFatigue < skill.getMountFatigueCost())
            continue;
        // 狂暴地狱狼冲锋后白送一口
        local free = id == this.SkillIDs.Bite && _role.MountID == "frenzied_hellwolf";
        if (free || _ap >= skill.getActionPointCost())
            options.push({ Skill = skill, Bite = true, Free = free });
    }
    foreach (option in options)
    {
        local worth = 0.0;
        foreach (foe in foes)
        {
            local distance = landing.getDistanceTo(foe.Tile);
            if (distance < option.Skill.getMinRange() || distance > option.Skill.getMaxRange())
                continue;
            local value = option.Bite ? this.getBiteWorth(_actor, _role, option.Skill, foe.Actor) : this.getStrikeWorth(_actor, option.Skill, foe.Actor);
            // 冲锋本身就可能把目标打死
            if (foe.ID == targetID)
                value *= 1.0 - _outcome.LethalChance;
            worth = ::Math.maxf(worth, value);
        }
        if (option.Free)
            extra += worth;
        else
            best = ::Math.maxf(best, worth);
    }
    return best + extra;
};
