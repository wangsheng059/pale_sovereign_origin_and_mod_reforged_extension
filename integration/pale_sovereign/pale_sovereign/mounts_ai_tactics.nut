// 亡灵主宰骑兵系统：骑兵与反骑的回合级战术（设计方案 §6.4、§10.3）。
// mounts_ai.nut 负责给单个动作打分；本文件负责“这一回合到底该干什么”：
//   骑手：等敌人走近再冲、退到冲得起来的位置蓄势、出手后回马，不再把满冷却的冲锋走丢在接战里；
//   步兵：把耐久过半以下的骑手拽下马、用矛墙迎住即将冲来的骑兵、接敌时优先扑向骑兵。
// 全部战役、全部阵营共用，不得包在 ::PaleSovereign.isActive() 里。
local S = ::PaleSovereign, M = S.Mounts, AI = M.AI;

AI.Tactics <- {
    EngageFactor = 0.95,     // 本回合就能走过去砍到人的价值，相对一次满距冲锋
    StageFloor = 0.22,       // 蓄势价值低于此值就不再等，照常接敌
    StageStale = 0.35,       // 每多空等一回合，蓄势价值扣减
    StageStaleLine = 0.06,   // 本方步兵阵线还没接敌时的扣减
    StageFloorContact = 0.60,// 本方步兵已经打起来时，蓄势至少要值这么多，否则直接参战
    StageBarren = 0.25,      // 这回合冲不成的静止目标，下回合多半还是冲不成
    StageChecks = 6,         // 最有希望的几格实际试走冲锋路线，走得通就不打上面的折扣
    ChargeTarget = 1.15,     // 冲锋评分里目标本身的价值占几成
    ChargeKill = 0.95,       // 冲锋把目标打死的额外价值
    ChargeFocus = 2.5,       // 冲锋削弱一个还能还手的敌人，按省下几回合还手计价
    LineGap = 0.30,          // 冲锋落点每脱离阵线一格的风险
    LoneRisk = 0.10,         // 落点附近每多一个没人接应得住的敌人的风险
    LineGapStage = 0.10,     // 蓄势格每脱离阵线一格的扣减
    EngageContact = 1.30,    // 队友已经在打：这回合就砍得到人时，退开重冲等于白丢一回合出手，按这个倍数比较
    StageGain = 0.06,        // 换位至少要多赚这么多才动
    StageAgain = 0.35,       // 同一回合第二次换位的门槛
    JoinFactor = 0.70,       // 本方步兵已接敌，本回合只够走到位、下回合再砍的价值
    FatigueDamage = 2.0,     // 体力吃紧时，每点疲劳折合少打的伤害
    ReloadWorth = 20.0,      // 重弩、火枪先装填再退，最多容忍多挨这么多伤害
    DamageValue = 0.014,     // 每点预期伤害折合的价值，与冲锋评分同一口径
    WaitContact = 0.35,      // 原地等待时被贴身的概率上限
    Pursue = 0.90,           // 自由步兵朝骑手逼近的概率
    PursueOther = 0.35,      // 身边另有更近目标时
    PursueIdle = 0.12        // 上一回合原地没动的守军
};

// 能让骑兵按 §3.3 判定坠马的步兵位移技能
AI.PullSkillIDs <- {};
foreach (id in ["actives.hook", "actives.repel", "actives.knock_back", "actives.serpent_hook", "actives.rf_swordmaster_kick", "actives.bp_aug.monk_kick", "actives.rf_net_pull"])
    AI.PullSkillIDs[id] <- true;

// ───────────────────────── 单次评估缓存 ─────────────────────────
// 友军名单、逐目标命中在一次评估内不会变，避免每个落点都重扫全场
AI.Cache <- null;

AI.openCache <- function( _behavior, _actor, _enemies )
{
    local allies = [], walkerContact = false, line = 0;
    foreach (list in ::Tactical.Entities.getAllInstances())
        foreach (unit in list)
        {
            local ally = this.unwrap(unit);
            if (!this.isEntityValid(ally) || ally.getID() == _actor.getID() || !ally.isAlliedWith(_actor))
                continue;
            local isWalker = M.isWalker(ally);
            allies.push({ Actor = ally, Tile = ally.getTile(), Walker = isWalker, Ranged = ally.isArmedWithRangedWeapon() });
            if (isWalker && !allies.top().Ranged && ally.getMoraleState() != ::Const.MoraleState.Fleeing)
                ++line;
        }
    // 射程两格的步兵隔一格就在交手，所以两格内有敌人即算接敌；骑手贴住敌人才算
    local known = this.collectKnownEnemies(_behavior, _actor, _enemies), contact = false;
    foreach (ally in allies)
    {
        if (ally.Ranged || ally.Actor.getMoraleState() == ::Const.MoraleState.Fleeing)
            continue;
        foreach (foe in known)
        {
            local distance = foe.getTile().getDistanceTo(ally.Tile);
            if (distance > (ally.Walker ? 2 : 1))
                continue;
            contact = true;
            walkerContact = walkerContact || ally.Walker;
            break;
        }
        if (walkerContact)
            break;
    }
    this.Cache = { ActorID = _actor.getID(), Behavior = _behavior, Allies = allies, WalkerContact = walkerContact, Contact = contact, Line = line, Enemies = known, Weapon = {}, Hit = {}, Value = {}, Memo = {}, Foes = null, Coming = null };
    if (this.PlanA.controls(_actor))
        this.Cache.PlanASurvey <- { Values = {}, Visible = _enemies };
    return this.Cache;
};

// Current tactical profiles require a public contact for player units.
// Opposing agents keep their original list, including concealed allies.
AI.collectKnownEnemies <- function( _behavior, _actor, _visible )
{
    local out = clone _visible, seen = {}, agent = _behavior != null ? _behavior.getAgent() : null;
    if (agent == null)
        return out;
    foreach (foe in _visible)
        seen[foe.getID()] <- true;
    local isOurs = this.isPlayerAlliedFaction(_actor);
    foreach (entry in agent.getKnownOpponents())
    {
        local foe = this.unwrap(entry.Actor);
        if (!this.isEntityValid(foe) || foe.getID() in seen || foe.isAlliedWith(_actor)
            || (isOurs && (!foe.isDiscovered() || !this.mayTrackCurrentOpponent(_actor, foe))) || !foe.isAttackable())
            continue;
        seen[foe.getID()] <- true;
        out.push(foe);
    }
    return out;
};

AI.closeCache <- function()
{
    this.Cache = null;
};

AI.cacheFor <- function( _actor )
{
    return this.Cache != null && this.Cache.ActorID == _actor.getID() ? this.Cache : null;
};

// 同一次评估里反复用到的落点与目标数据只算一次
AI.memo <- function( _actor, _key, _make )
{
    local cache = this.cacheFor(_actor);
    if (cache == null)
        return _make();
    if (!(_key in cache.Memo))
        cache.Memo[_key] <- _make();
    return cache.Memo[_key];
};

// Only the current player's evaluation reuses these previews. Execution,
// previews of another actor and subsequent decisions read live equipment.
AI.previewSwing <- function( actor )
{
    local cache = this.cacheFor(actor);
    if (cache == null || !("PlanASurvey" in cache)) return M.getChargeAttack(actor);
    local view = cache.PlanASurvey;
    if (!("Swing" in view)) view.Swing <- M.getChargeAttack(actor);
    return view.Swing;
};

AI.previewChargeCost <- function( state, actor )
{
    local cache = this.cacheFor(actor);
    if (cache == null || !("PlanASurvey" in cache)) return M.chargeCost(state, actor);
    local view = cache.PlanASurvey;
    if (!("Cost" in view)) view.Cost <- M.chargeCost(state, actor);
    return view.Cost;
};

// Keep the strongest initial impact for each landing.
AI.planBestPerLanding <- function( _actor, _targetTile, _origin )
{
    local seen = {}, out = [];
    foreach (plan in M.planCharge(_actor, _targetTile, _origin))
        if (!(plan.Landing.ID in seen))
        {
            seen[plan.Landing.ID] <- true;
            out.push(plan);
        }
    return out;
};

// ───────────────────────── 敌人动向预测 ─────────────────────────
// 除 _actor 外，是否已有我方单位把它牵制在控制区里
AI.isHeldByOthers <- function( _foe, _actor )
{
    local tile = _foe.getTile();
    for (local i = 0; i < 6; ++i)
    {
        if (!tile.hasNextTile(i))
            continue;
        local next = tile.getNextTile(i);
        if (!next.IsOccupiedByActor || ::Math.abs(next.Level - tile.Level) > 1)
            continue;
        local other = next.getEntity();
        if (other.getID() != _actor.getID() && !other.isAlliedWith(_foe) && other.isAlive() && other.hasZoneOfControl())
            return true;
    }
    return false;
};

// 从现在到 _actor 的下一次行动之间，_foe 还会不会行动
AI.actsBeforeNextTurn <- function( _foe, _actor )
{
    if (!_foe.isTurnDone())
        return true;
    return _foe.getTurnOrderInitiative() > _actor.getTurnOrderInitiative();
};

AI.getRecovery <- function( _actor )
{
    try { return ::Math.max(0, _actor.getCurrentProperties().getFatigueRecoveryRate()); }
    catch (e) { return 15; }
};

// 一回合最多能走几格平地（骑乘时按坐骑下回合可用疲劳算）
AI.getWalkTiles <- function( _actor )
{
    local fatigue = M.isMounted(_actor)
        ? (M.getMountFatigueMax(_actor) - ::Math.max(0, M.getMountFatigue(_actor) - M.getMountFatigueRec(_actor)))
        : (_actor.getFatigueMax() - ::Math.max(0, _actor.getFatigue() - this.getRecovery(_actor)));
    return ::Math.max(0, ::Math.min(_actor.getActionPointsMax() / 2, fatigue / 2));
};

// 记住每名敌人上回合站在哪，用来分辨“正在压上”和“据守不动”
AI.rememberFoe <- function( _foe )
{
    if (!("AIMemory" in M.Battle))
        M.Battle.AIMemory <- {};
    local memory = M.Battle.AIMemory, id = _foe.getID(), round = ::Time.getRound(), tileID = _foe.getTile().ID;
    if (!(id in memory))
        memory[id] <- { Round = round, Tile = tileID, Idle = 0 };
    local entry = memory[id];
    if (entry.Round != round)
    {
        entry.Idle = entry.Tile == tileID ? entry.Idle + 1 : 0;
        entry.Round = round;
        entry.Tile = tileID;
    }
    return entry.Idle;
};

// 逐名敌人的威胁画像，每次评估只算一次
AI.profileFoes <- function( _behavior, _actor, _role )
{
    local cache = this.cacheFor(_actor);
    if (cache.Foes != null)
        return cache.Foes;
    local out = [];
    foreach (foe in cache.Enemies)
    {
        local idle = this.rememberFoe(foe), properties = foe.getCurrentProperties(), tile = foe.getTile();
        local isFleeing = foe.getMoraleState() == ::Const.MoraleState.Fleeing, isRanged = foe.isArmedWithRangedWeapon();
        local isHeld = this.isHeldByOthers(foe, _actor);
        local isFree = !isFleeing && !isRanged && !isHeld && !properties.IsRooted && !properties.IsStunned && foe.hasZoneOfControl();
        local pursue = 0.0, nearest = 99;
        foreach (ally in cache.Allies)
            nearest = ::Math.min(nearest, ally.Tile.getDistanceTo(tile));
        if (isFree && this.actsBeforeNextTurn(foe, _actor))
            pursue = idle >= 1 ? this.Tactics.PursueIdle : this.Tactics.Pursue;
        local weapon = M.getMainhandMelee(foe), isLong = weapon != null && weapon.getRangeMax() >= 2;
        local swing = foe.getSkills().getAttackOfOpportunity();
        out.push({
            Actor = foe, ID = foe.getID(), Tile = tile, Fleeing = isFleeing, Ranged = isRanged, Held = isHeld, Free = isFree, Pursue = pursue, NearestAlly = nearest,
            Walk = isFree ? this.getWalkTiles(foe) : 0, Reach = isLong ? 2 : 1, SwingAP = swing != null ? swing.getActionPointCost() : 4,
            Backliner = this.isHighValueBackliner(foe), Weight = this.getTargetWeight(_behavior, _actor, foe)
        });
    }
    cache.Foes = out;
    return out;
};

// 冲锋对这名敌人的吸引力，0.25–1.6，供站位比较，不用于最终出手评分
AI.getTargetWeight <- function( _behavior, _actor, _foe )
{
    local cache = this.cacheFor(_actor), id = _foe.getID();
    if (cache != null && id in cache.Value)
        return cache.Value[id];
    local value = this.querySafeTargetValue(_behavior, _actor, _foe, AI.previewSwing(_actor));
    value = ::Math.maxf(0.25, ::Math.minf(1.2, 0.45 + value * 0.5));
    if (this.isHighValueBackliner(_foe))
        value += 0.25;
    if (_foe.getMoraleState() == ::Const.MoraleState.Fleeing)
        value *= 0.4;
    if (M.isBracing(_foe) && !this.isHeldByOthers(_foe, _actor))
        value *= 0.7;
    if (cache != null)
        cache.Value[id] <- value;
    return value;
};

// ───────────────────────── 冲锋前景 ─────────────────────────
// 下一次行动时能不能冲：冷却、骑手疲劳、坐骑疲劳、行动点。_extraFatigue 为本回合骑手再花的疲劳，_extraMountFat 为坐骑再花的疲劳
AI.getChargeOutlook <- function( _actor, _role, _extraFatigue = 0, _extraMountFat = 0 )
{
    local out = { Ready = false, Range = 0, Steps = 0, Cost = null };
    local state = _role.State;
    if (!_role.IsMounted || state.Family.Charge == null || _role.IsRanged || AI.previewSwing(_actor) == null)
        return out;
    if (M.chargeCooldownLeft(state) > 1)
        return out;
    local cost = AI.previewChargeCost(state, _actor);
    local riderFat = ::Math.max(0, _actor.getFatigue() + _extraFatigue - this.getRecovery(_actor));
    local riderSpare = _actor.getFatigueMax() - riderFat - cost.RiderFatigue;
    local mountFat = ::Math.max(0, state.MountFat + _extraMountFat - state.MountFatRec);
    local mountSpare = state.MountFatMax - mountFat - cost.MountFatigue;
    if (riderSpare < 0 || mountSpare < 0 || _actor.getActionPointsMax() < cost.AP)
        return out;
    out.Ready = true;
    out.Cost = cost;
    out.Range = M.chargeRange(state);
    local budget = _actor.getActionPointsMax() - cost.AP;
    // 轻骑前两格各返 1 点
    if (M.isLight(_actor))
        budget += ::Math.min(2, budget / 2);
    out.Steps = ::Math.max(0, ::Math.min(3, ::Math.min(budget / 2, mountSpare / 2)));
    return out;
};

// 与目标相距 _distance 时，下一次行动冲得有多值（满距为 1）
AI.getBandValue <- function( _outlook, _distance )
{
    if (_distance < 3 || _distance > _outlook.Range + 1 + _outlook.Steps)
        return 0.0;
    local length = ::Math.min(_outlook.Range, _distance - 1);
    return 0.45 + 0.55 * (length - 1) / ::Math.max(1, _outlook.Range - 1);
};

// 该格朝敌方一侧能不能放马跑起来
AI.getLaneFactor <- function( _actor, _role, _tile, _foes )
{
    local family = _role.State.Family, checked = {}, open = 0, total = 0;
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
            if (M.traceCharge(_actor, family, _tile, way, 2, -1, way) != null)
                ++open;
        }
    }
    return total == 0 ? 1.0 : 0.30 + 0.70 * ::Math.minf(1.0, open * 1.6 / total);
};

// 站在 _tile 结束本回合，下次行动冲锋的期望价值与被贴身的概率
// _floor：已有更好的格子时，乐观估计都追不上就不再查冲锋通道
// _barren：本回合冷却、行动点都够却找不到值得冲的路线，静止目标按已证伪处理；传 "check" 时从这一格实际试走冲锋路线，走得通的照原值算
AI.evaluateStageTile <- function( _actor, _role, _tile, _outlook, _foes, _floor = -99.0, _barren = false )
{
    local best = 0.0, sum = 0.0, free = 1.0, exposure = 0.0;
    foreach (foe in _foes)
    {
        local distance = _tile.getDistanceTo(foe.Tile), chance = foe.Pursue;
        if (chance > 0.0 && foe.NearestAlly + 1 < distance)
            chance = ::Math.minf(chance, this.Tactics.PursueOther);
        local closed = ::Math.max(1, distance - foe.Walk);
        local value = this.getBandValue(_outlook, distance) * (1.0 - chance) + this.getBandValue(_outlook, closed) * chance;
        value *= foe.Weight;
        if (_barren && foe.Pursue <= this.Tactics.PursueIdle && distance <= _outlook.Range + 1 + _outlook.Steps)
        {
            if (_barren != "check" || M.planCharge(_actor, foe.Tile, _tile).len() == 0)
                value *= this.Tactics.StageBarren;
        }
        sum += value;
        best = ::Math.maxf(best, value);
        if (distance <= 1 && foe.Free)
            free = 0.0;
        else if (chance > 0.0 && closed <= 1)
            free *= 1.0 - chance;
        // 能走过来并砍到我
        if (foe.Free && distance <= foe.Reach + ::Math.max(0, foe.Actor.getActionPointsMax() - foe.SwingAP) / 2)
            exposure += 0.07 * chance;
        if (foe.Ranged && distance <= 7)
            exposure += 0.06;
    }
    local gain = (best + 0.12 * ::Math.minf(3.0, sum - best)) * free, rest = _tile.Level * 0.03 - exposure;
    if (gain + rest <= _floor)
        return { Value = _floor, Contact = 1.0 - free };
    return { Value = gain * this.getLaneFactor(_actor, _role, _tile, _foes) + rest, Contact = 1.0 - free };
};

// 本回合可以走到的空格（不进控制区），带实际行动点与疲劳
AI.collectReachable <- function( _behavior, _actor, _maxDepth, _from = null, _ap = null, _fatigue = null )
{
    local origin = _from != null ? _from : _actor.getTile(), allies = _actor.getAlliedFactions(), out = [], best = {}, levels = _actor.getMaxTraversibleLevels();
    local costs = _actor.getActionPointCosts(), fatigues = _actor.getFatigueCosts(), levelAP = _actor.getLevelActionPointCost(), levelFatigue = _actor.getLevelFatigueCost();
    local ap = _ap != null ? _ap : _actor.getActionPoints();
    local fatigue = _fatigue != null ? _fatigue : (M.isMounted(_actor) ? M.getMountFatigueAvailable(_actor) : (_actor.getFatigueMax() - _actor.getFatigue()));
    local queue = [{ Tile = origin, AP = 0, Fatigue = 0, Depth = 0 }], index = 0;
    best[origin.ID] <- 0;
    while (index < queue.len() && queue.len() < 160)
    {
        local current = queue[index++];
        if (current.Depth >= _maxDepth)
            continue;
        for (local i = 0; i < 6; ++i)
        {
            if (!current.Tile.hasNextTile(i))
                continue;
            local next = current.Tile.getNextTile(i);
            if (!next.IsEmpty || ::Math.abs(next.Level - current.Tile.Level) > levels || next.hasZoneOfControlOtherThan(allies))
                continue;
            local step = this.computeStepAP(current.Tile, next, costs, levelAP, _actor);
            if (step <= 0)
                continue;
            local totalAP = current.AP + step, totalFatigue = current.Fatigue + fatigues[next.Type] + ::Math.max(0, next.Level - current.Tile.Level) * levelFatigue;
            if (totalAP > ap || totalFatigue > fatigue || next.ID in best && best[next.ID] <= totalAP)
                continue;
            local isNew = !(next.ID in best);
            best[next.ID] <- totalAP;
            local entry = { Tile = next, AP = totalAP, Fatigue = totalFatigue, Depth = current.Depth + 1 };
            queue.push(entry);
            if (isNew && !this.hasNegativeTile(_behavior, next, _actor))
                out.push(entry);
        }
    }
    return out;
};

// 落点周围的敌我对比：两格内能打到我的自由近战，减去能接应的友军（已在附近的，和本回合还能跟着冲的骑手）
// Price retaliation before the rider can act again. Reuse the result for every route to this hex.
AI.landingPressure <- function( actor, landing, air, fragile )
{
    local cache = this.cacheFor(actor);
    if (cache == null) return 0.0;
    local player = AI.PlanA.controls(actor);
    local pressure = player ? AI.PlanA.netRisk(actor, landing, air) * (air ? (fragile ? 1.10 : 0.78) : 0.30) : 0.0;
    foreach (foe in cache.Enemies)
    {
        if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || foe.getCurrentProperties().IsStunned
            || !this.actsBeforeNextTurn(foe, actor) || !this.isTileVisibleForAI(actor, foe.getTile())) continue;
        local dist = landing.getDistanceTo(foe.getTile());
        if (dist > 3) continue;
        local skills = foe.getSkills();
        if (!player && !foe.isTurnDone() && dist <= 2 && (skills.hasSkill("actives.throw_net") || skills.hasSkill(this.SkillIDs.Web))
            && M.getNetBlock(actor) == null)
            pressure += air ? 0.60 : 0.26;
        if (air != S.Flight.isAirborne(foe) || (!air && ::Math.abs(landing.Level - foe.getTile().Level) > 1)) continue;
        local weapon = M.getMainhandMelee(foe);
        if (weapon == null || dist > weapon.getRangeMax()) continue;
        local mult = 1.0;
        if (!air && M.isWalker(foe))
        {
            if (M.isBracing(foe))
                mult += 0.85;
            if (fragile && (skills.hasSkill(M.SlayID) || skills.hasSkill("actives.hook") || skills.hasSkill("actives.repel")))
                mult += 1.25;
        }
        if (dist == 1 && weapon.getRangeMax() == 1 && mult == 1.0) continue;
        pressure += 0.19 * mult * (foe.isTurnDone() ? 0.65 : 1.0);
    }
    return ::Math.minf(1.45, pressure);
};

AI.countUnsupported <- function( _behavior, _actor, _role, _landing )
{
    local cache = this.cacheFor(_actor);
    if (cache == null)
        return 0;
    local threats = 0, support = 0;
    foreach (foe in this.profileFoes(_behavior, _actor, _role))
        if (!foe.Fleeing && !foe.Ranged && !foe.Held && _landing.getDistanceTo(foe.Tile) <= 2)
            ++threats;
    foreach (ally in cache.Allies)
    {
        local distance = ally.Tile.getDistanceTo(_landing), state = M.getState(ally.Actor);
        if (distance <= 2)
            ++support;
        else if (this.isChargeCapable(ally.Actor) && !ally.Actor.isTurnDone() && M.chargeCooldownLeft(state) == 0
            && distance <= M.chargeRange(state) + 2 && !ally.Tile.hasZoneOfControlOtherThan(ally.Actor.getAlliedFactions()))
            ++support;
    }
    return ::Math.max(0, threats - 1 - support);
};

// 夹击配合：自己先落在目标这一侧，还没行动的骑手就能从对面冲成侧背或正背夹击。每个目标每轮只有一次夹击。
// 只在几个落点差不多时起作用：队友多打的约十点伤害，抵不上绕到敌阵另一侧挨围攻
AI.getPincerSetup <- function( _actor, _target, _landing )
{
    local cache = this.cacheFor(_actor), id = _target.getID(), tile = _target.getTile();
    if (cache == null || id in M.Battle.PincerRounds && M.Battle.PincerRounds[id] == ::Time.getRound())
        return 0.0;
    local mine = tile.getDirectionTo(_landing), best = 0.0;
    foreach (ally in cache.Allies)
    {
        local state = M.getState(ally.Actor);
        if (state == null || !state.Riding || state.Family.Charge == null || ally.Ranged || ally.Actor.isTurnDone() || M.chargeCooldownLeft(state) > 0)
            continue;
        if (ally.Tile.getDistanceTo(tile) > M.chargeRange(state) + 2 || ally.Tile.hasZoneOfControlOtherThan(ally.Actor.getAlliedFactions()))
            continue;
        local gap = ::Math.abs(tile.getDirectionTo(ally.Tile) - mine);
        gap = ::Math.min(gap, 6 - gap);
        best = ::Math.maxf(best, gap == 3 ? 0.10 : gap == 2 ? 0.07 : 0.0);
    }
    return best;
};

// ───────────────────────── 骑射手 ─────────────────────────
// 射几箭、射完退到哪，都折成伤害来比：多射一箭多打多少，站在那里到下次行动前预计多挨多少

// 射手在这一格结束回合，预计多挨的伤害。够不着他的步兵多半转头去砍别人，全队少挨的要打折；被贴住还要花行动点脱身
AI.getArcherHarm <- function( _actor, _foes, _tile )
{
    return this.memo(_actor, "harm:" + _tile.ID, function()
    {
        local harm = 0.0, pin = _actor.getSkills().hasSkill(M.WheelID) ? 6.0 : 14.0;
        if (AI.PlanA.controls(_actor) && M.isMounted(_actor))
        {
            local flying = S.Flight.isAirborne(_actor);
            local net = AI.PlanA.netRisk(_actor, _tile, flying);
            if (net > 0.0) harm += net * (flying ? S.Flight.calcFullFallDamage(_actor) + 12.0 : 13.0);
        }
        foreach (foe in _foes)
        {
            if (!foe.Free || foe.Pursue <= 0.0)
                continue;
            local cross = !S.Flight.sameLayer(_actor, foe.Actor);
            if (cross && (S.Flight.isAirborne(_actor) || !S.Flight.AI.canFlyerThreatenTile(foe.Actor, _tile, true)))
                continue;
            local target = foe.Actor, distance = _tile.getDistanceTo(foe.Tile), steps = ::Math.max(0, distance - foe.Reach);
            local swings = steps <= foe.Walk ? ::Math.min(2, ::Math.max(0, target.getActionPointsMax() - steps * 2) / ::Math.max(1, foe.SwingAP)) * 1.0 : 0.0;
            if (AI.canRiderChargeTile(target, _tile, true))
                swings = ::Math.maxf(swings, 1.5);
            if (swings == 0.0 && distance - foe.Walk > 1)
                continue;
            local chance = foe.NearestAlly + 1 < distance ? ::Math.minf(foe.Pursue, AI.Tactics.PursueOther) : foe.Pursue;
            local hurt = swings == 0.0 ? 0.0 : AI.memo(_actor, "hurt:" + foe.ID, @() AI.getExpectedHurt(target, _actor));
            harm += chance * (swings * hurt * (foe.NearestAlly <= 2 ? 0.40 : 0.85) + pin);
        }
        return harm;
    });
};

// 轻骑每回合前两格各返还 1 点，折成能多走的行动点
AI.getStrideAP <- function( _actor, _ap )
{
    local state = M.getState(_actor);
    return state != null && state.Riding && M.isLight(_actor) ? _ap + ::Math.min(::Math.max(0, 2 - state.Turn.Refunded), _ap / 2) : _ap;
};

// 从 _from 带着 _ap 点行动点继续走，最少会挨多少
AI.getExitHarm <- function( _behavior, _actor, _foes, _from, _ap, _fatigue )
{
    local lowest = this.getArcherHarm(_actor, _foes, _from), ap = this.getStrideAP(_actor, _ap);
    if (ap >= 2 && _fatigue >= 2 && lowest > 0.0 && !_from.hasZoneOfControlOtherThan(_actor.getAlliedFactions()))
        foreach (entry in this.collectReachable(_behavior, _actor, 4, _from, ap, _fatigue))
            lowest = ::Math.minf(lowest, this.getArcherHarm(_actor, _foes, entry.Tile));
    return lowest;
};

// 站着能射时的完整盘算：哪种射法、射谁、射几箭，还是不再射、先退
AI.getArcherPlan <- function( _behavior, _actor, _role, _baseline, _enemies )
{
    return this.memo(_actor, "archer_plan", function()
    {
        local out = { Shot = null, Styles = 0, Here = 0.0, Leave = 0.0, Tiles = [] }, origin = _actor.getTile(), weapon = _actor.getMainhandItem();
        if (!_role.IsRanged || _role.IsLichKing || weapon == null || !weapon.isItemType(::Const.Items.ItemType.RangedWeapon) || origin.hasZoneOfControlOtherThan(_actor.getAlliedFactions()))
            return null;
        local foes = AI.profileFoes(_behavior, _actor, _role), ap = _actor.getActionPoints(), room = _actor.getFatigueMax() - _actor.getFatigue();
        local mountRoom = M.isMounted(_actor) ? M.getMountFatigueAvailable(_actor) : room;
        if (S.Flight.isAirborne(_actor)) mountRoom = ::Math.max(0, mountRoom - S.Flight.getHoverFatigue(_actor));
        out.Here = AI.getArcherHarm(_actor, foes, origin);
        out.Leave = out.Here;
        if (out.Here > 0.0 && ap >= 2 && !_actor.getCurrentProperties().IsRooted)
            out.Tiles = AI.collectReachable(_behavior, _actor, 4, origin, AI.getStrideAP(_actor, ap), mountRoom);
        // 射完 _ap、_moveRoom 还剩这么多时，能退到的最安全的格子（骑乘时移动耗坐骑疲劳，与射箭疲劳独立）
        local exit = function( _ap, _moveRoom )
        {
            local lowest = out.Here, stride = AI.getStrideAP(_actor, _ap);
            foreach (entry in out.Tiles)
                if (entry.AP <= stride && entry.Fatigue <= _moveRoom)
                    lowest = ::Math.minf(lowest, AI.getArcherHarm(_actor, foes, entry.Tile));
            return lowest;
        };
        out.Leave = exit(ap, mountRoom);
        foreach (skill in _actor.getSkills().m.Skills)
        {
            if (skill == null || skill.isGarbage() || !skill.isActive() || !skill.isAttack() || !skill.isRanged() || !skill.isTargeted() || skill.isHidden() || !skill.isUsable() || !skill.isAffordable()
                || skill.getItem() == null || !::MSU.isEqual(skill.getItem(), weapon))
                continue;
            ++out.Styles;
            local cost = ::Math.max(1, skill.getActionPointCost()), fatigue = skill.getFatigueCost(), most = _role.IsHeavyReloadRanged || "isLoaded" in weapon ? 1 : ::Math.min(ap / cost, room / ::Math.max(1, fatigue)), pick = null;
            foreach (foe in _enemies)
            {
                local tile = foe.getTile(), distance = origin.getDistanceTo(tile);
                if (distance < skill.getMinRange() || distance > skill.getMaxRange() + origin.Level || !skill.isUsableOn(tile))
                    continue;
                // Keep target value independent of the order of quick and aimed shot in the skill list.
                local blow = AI.getSkillHurt(skill, foe), worth = AI.memo(_actor, "shot:" + foe.getID(),
                    @() AI.querySafeTargetValue(_behavior, _actor, foe, _baseline.BestSkill != null && _baseline.BestSkill.isRanged() ? _baseline.BestSkill : skill));
                local dealt = blow.Damage * blow.Hit * ::Math.maxf(0.6, ::Math.minf(1.6, worth / 0.8)) * (blow.Raw >= foe.getHitpoints() && blow.Hit >= 0.45 ? 1.35 : 1.0);
                if (S.Flight.isAirborne(foe) && S.Flight.AI.isGoblinBatRider(_actor, _role)) dealt *= 1.35;
                if (foe.getSkills().hasSkill("actives.orc_shaman_skull_crack")) dealt *= 1.28;
                if (!foe.isTurnDone() && blow.Raw >= foe.getHitpoints()) dealt *= 1.18;
                if (pick == null || dealt > pick.Dealt)
                    pick = { Foe = foe, Tile = tile, Dealt = dealt };
            }
            if (pick == null)
                continue;
            for (local count = 1; count <= ::Math.max(1, most); ++count)
            {
                local after = exit(ap - cost * count, M.isMounted(_actor) ? mountRoom : room - fatigue * count);
                // Keep an escape when a cheaper shot can leave the pursuer outside melee range.
                local exposed = ::Math.maxf(0.0, after - out.Leave);
                local value = pick.Dealt * count - AI.getFatiguePrice(_actor, fatigue * count) / AI.Tactics.DamageValue
                    - after - ::Math.minf(18.0, exposed * 0.85);
                if (out.Shot == null || value > out.Shot.Value)
                    out.Shot = { Skill = skill, Foe = pick.Foe, Tile = pick.Tile, Count = count, Value = value };
            }
        }
        return out;
    });
};

// 弓有速射和瞄准两种射法：按这一整回合的收益选，不交给原版抽签
AI.findArcherShot <- function( _behavior, _actor, _role, _baseline, _enemies, _failedKeys, _diag )
{
    local plan = this.getArcherPlan(_behavior, _actor, _role, _baseline, _enemies);
    if (plan == null || plan.Shot == null || plan.Styles < 1)
        return null;
    local shot = plan.Shot, key = "archer_shot:" + shot.Skill.getID() + ":" + shot.Tile.ID;
    ++_diag.CandidatesCount;
    if (_failedKeys != null && key in _failedKeys || _role.State.Turn.ShotUsed && shot.Value < -plan.Leave)
        return null;
    return {
        Mode = "archer_shot", Key = key, Skill = shot.Skill, SkillID = shot.Skill.getID(), Target = shot.Foe, TargetID = shot.Foe.getID(), TargetTile = shot.Tile, StepTile = null, LandingTile = null,
        Plan = null, Score = ::Math.maxf(::Const.AI.Behavior.Score.Attack, _baseline.Score * 1.05), Priority = "normal", PaidAP = shot.Skill.getActionPointCost()
    };
};

// 射过之后，再射不如退：退到追兵砍不着、下回合又射得到人的格子
AI.findArcherRetreat <- function( _behavior, _actor, _role, _masterCtx, _baseline, _enemies, _failedKeys, _diag )
{
    if (!_role.IsRanged || !_role.State.Turn.ShotUsed || _actor.getActionPoints() < 2)
        return null;
    local plan = this.getArcherPlan(_behavior, _actor, _role, _baseline, _enemies);
    if (plan == null || plan.Here - plan.Leave < 4.0 || plan.Shot != null && plan.Shot.Value >= -plan.Leave)
        return null;
    local foes = this.profileFoes(_behavior, _actor, _role), ap = _actor.getActionPoints(), range = _actor.getMainhandItem().getRangeMax(), best = null;
    // 重弩和火枪移动后就不能装填：装填完剩下的行动点也退得开时，先装填再退
    local reload = !_role.IsHeavyReloadRanged || _role.State.Turn.Moved ? null : this.getReadySkill(_actor, "actives.reload_bolt");
    if (reload == null && _role.IsHeavyReloadRanged && !_role.State.Turn.Moved)
        reload = this.getReadySkill(_actor, "actives.reload_handgonne");
    if (reload != null && this.getExitHarm(_behavior, _actor, foes, _actor.getTile(), ap - reload.getActionPointCost(), M.isMounted(_actor) ? M.getMountFatigueAvailable(_actor) : (_actor.getFatigueMax() - _actor.getFatigue() - reload.getFatigueCost())) - plan.Leave < this.Tactics.ReloadWorth)
        return null;
    foreach (entry in plan.Tiles)
    {
        local key = "move_only:archer_retreat:" + entry.Tile.ID, gain = plan.Here - this.getArcherHarm(_actor, foes, entry.Tile);
        if (entry.AP > ap || gain < 4.0 || _failedKeys != null && key in _failedKeys)
            continue;
        ++_diag.CandidatesCount;
        local nearest = 99, support = 99;
        foreach (foe in foes)
            if (!foe.Fleeing)
                nearest = ::Math.min(nearest, entry.Tile.getDistanceTo(foe.Tile));
        foreach (ally in this.cacheFor(_actor).Allies)
            support = ::Math.min(support, ally.Tile.getDistanceTo(entry.Tile));
        local moveFatPrice = M.isMounted(_actor) ? this.getMountFatiguePrice(_actor, entry.Fatigue) : this.getFatiguePrice(_actor, entry.Fatigue);
        local value = gain + entry.Tile.Level * 3.0 - ::Math.max(0, nearest - range) * 6.0 - (support < 99 ? ::Math.max(0, support - 4) * 3.0 : 0.0) - entry.AP * 0.3 - moveFatPrice / this.Tactics.DamageValue;
        if (value > 3.0 && (best == null || value > best.Value))
            best = { Tile = entry.Tile, Value = value, Key = key, AP = entry.AP };
    }
    if (best == null)
        return null;
    return {
        Mode = "move_only", Key = best.Key, Skill = null, SkillID = "move_archer_retreat", Target = null, TargetID = -1, TargetTile = best.Tile, StepTile = best.Tile, LandingTile = best.Tile,
        Plan = null, Score = ::Math.maxf(::Const.AI.Behavior.Score.Attack * (0.9 + best.Value * this.Tactics.DamageValue), _baseline.Score * 1.06), Priority = "normal", PaidAP = best.AP
    };
};

// 本方步兵阵线还在、没接敌，而敌人正在走过来：骑手跟着阵线等，不单独出击。两边都不动时最多等两回合
AI.isLineHolding <- function( _actor )
{
    local cache = this.cacheFor(_actor), state = M.getState(_actor);
    if (cache == null || cache.Line < 2 || cache.WalkerContact)
        return false;
    if (cache.Coming == null)
    {
        local moving = 0, total = 0;
        foreach (foe in cache.Enemies)
        {
            if (foe.isArmedWithRangedWeapon() || foe.getMoraleState() == ::Const.MoraleState.Fleeing)
                continue;
            ++total;
            if (this.rememberFoe(foe) == 0)
                ++moving;
        }
        cache.Coming = moving * 2 >= total && total > 0 || this.isSquadHolding(_actor);
    }
    local held = state != null && "AIStage" in state && state.AIStage.Round >= ::Time.getRound() - 1 ? state.AIStage.Count : 0;
    return held < (cache.Coming ? 4 : 2);
};

// 步兵阵线还在、又没接敌：骑手该跟着阵线走，不该先一头扎进敌群。返回该格离最近近战步兵的超距格数
AI.getLineGap <- function( _actor, _tile )
{
    local cache = this.cacheFor(_actor);
    if (cache == null || !this.isLineHolding(_actor))
        return 0;
    local nearest = 99;
    foreach (ally in cache.Allies)
        if (ally.Walker && !ally.Ranged)
            nearest = ::Math.min(nearest, ally.Tile.getDistanceTo(_tile));
    return ::Math.max(0, ::Math.min(4, nearest - 3));
};

// ───────────────────────── 骑手回合规划：等待 / 蓄势 / 坚守 ─────────────────────────
// 返回 { Option, Hold }。Hold 为真时本回合不让原版接敌行为把骑手走进控制区
AI.planRiderTurn <- function( _behavior, _actor, _role, _masterCtx, _bestCharge, _failedKeys, _diag )
{
    local out = { Option = null, Hold = false }, state = _role.State, origin = _actor.getTile(), known = this.cacheFor(_actor).Enemies;
    if (state.Turn.Wheeled)
        out.Hold = true;   // 刚抽身，走回去等于白费
    if (!_role.IsMounted || _role.IsRanged || _role.Caster!=null || state.Family.Charge == null || known.len() == 0)
        return out;
    if (_actor.getCurrentProperties().IsRooted || origin.hasZoneOfControlOtherThan(_actor.getAlliedFactions()))
        return out;
    if (this.isAllIn(_actor))
        return out;
    // 导师有危险时，尸妖王按 §10.3 的护卫优先级行动，不参与蓄势
    if (_role.IsLichKing && _masterCtx.ThreatLevel >= 2)
        return out;
    local outlook = this.getChargeOutlook(_actor, _role);
    if (!outlook.Ready)
    {
        _diag.RejectedReasons.push("charge_not_ready");
        return out;
    }

    local round = ::Time.getRound(), foes = this.profileFoes(_behavior, _actor, _role), T = this.Tactics;
    if (!("AIStage" in state))
        state.AIStage <- { Round = -1, Count = 0 };
    // 阵线未接敌时等得住；骑兵独自作战时不空等
    local idled = state.AIStage.Round >= round - 1 ? state.AIStage.Count : 0;
    local stale = idled * (this.isLineHolding(_actor) ? T.StageStaleLine : T.StageStale);
    local scoreBase = ::Const.AI.Behavior.Score.Attack, chargeScore = _bestCharge != null ? _bestCharge.Score : 0.0;

    // 1. 等待：还有自由敌人没动，让他们先把行动点花在走路上，步兵也先贴上去
    local riderFatLeft = _actor.getFatigueMax() - _actor.getFatigue();
    local mountFatLeft = M.getMountFatigueAvailable(_actor);
    local readyNow = !M.isArenaChargeLocked() && M.chargeCooldownLeft(state, _actor) == 0 && riderFatLeft >= outlook.Cost.RiderFatigue && mountFatLeft >= outlook.Cost.MountFatigue && _actor.getActionPoints() >= outlook.Cost.AP;
    local canWait = readyNow && !state.Turn.Wheeled && !_actor.isWaitActionSpent() && ::Tactical.TurnSequenceBar.canEntityWait(_actor);
    local playerPlan = this.HasPlanA && this.isPlayerAlliedFaction(_actor);
    if (canWait && playerPlan && ::BGP.Autopilot.Frontline.losesWaitWindow(_actor)) canWait = false;
    if (canWait && !this.isEntityValid(this.findMentorInDanger(_masterCtx)))
    {
        local unacted = 0, contact = 1.0;
        foreach (foe in foes)
            if (!foe.Fleeing && !foe.Actor.isTurnDone())
            {
                if (!playerPlan || (foe.Free && foe.Walk > 0 && !foe.Actor.getCurrentProperties().IsStunned
                    && !foe.Actor.getCurrentProperties().IsRooted && foe.Actor.getActionPoints() >= 2)) ++unacted;
                if (foe.Free && foe.Pursue > 0.0 && origin.getDistanceTo(foe.Tile) - foe.Walk <= 1)
                    contact *= 1.0 - (foe.NearestAlly + 1 < origin.getDistanceTo(foe.Tile) ? T.PursueOther : foe.Pursue);
            }
        local helpers = 0;
        foreach (ally in this.cacheFor(_actor).Allies)
            if (ally.Walker && !ally.Ranged && !ally.Actor.isTurnDone()
                && (!playerPlan || (ally.Actor.getID() != _actor.getID() && ally.Actor.getActionPoints() >= 2
                    && !ally.Actor.getCurrentProperties().IsRooted && !ally.Actor.getCurrentProperties().IsStunned)))
                ++helpers;
        local bar = scoreBase * (helpers > 0 ? 1.35 : 1.0);
        local key = "wait:" + round;
        if (unacted > 0 && 1.0 - contact <= T.WaitContact && chargeScore < bar && !(_failedKeys != null && key in _failedKeys))
        {
            out.Hold = true;
            out.Option = {
                Mode = "wait", Key = key, Skill = null, SkillID = "wait_for_charge", Target = null, TargetID = -1, TargetTile = origin,
                StepTile = null, LandingTile = null, Plan = null, Score = ::Math.maxf(scoreBase * 1.1, chargeScore + 1.0), Priority = "normal", PaidAP = 0
            };
            return out;
        }
    }
    if (_bestCharge != null)
        return out;

    // 2. 蓄势：换到下回合冲得起来、又不容易被贴身的格子
    local here = this.evaluateStageTile(_actor, _role, origin, outlook, foes, -99.0, readyNow);
    local bestTile = null, bestValue = here.Value - stale, bestEntry = null;
    if (_actor.getActionPoints() >= 2)
    {
        local fatigueRoom = M.getMountFatigueAvailable(_actor) + M.getMountFatigueRec(_actor) - outlook.Cost.MountFatigue;
        local mentorTile = _role.IsLichKing && _masterCtx.HasMentor ? _masterCtx.MentorTile : null, hopes = [], hasIdle = false;
        foreach (foe in foes)
            hasIdle = hasIdle || foe.Pursue <= T.PursueIdle;
        foreach (entry in this.collectReachable(_behavior, _actor, 4))
        {
            // 走完以后下回合仍要付得起冲锋疲劳
            if (entry.Fatigue > fatigueRoom || mentorTile != null && entry.Tile.getDistanceTo(mentorTile) > 4)
                continue;
            if (_failedKeys != null && "move_only:stage:" + entry.Tile.ID in _failedKeys)
                continue;
            local price = stale + entry.AP * 0.008, allyDistance = 99;
            foreach (ally in this.cacheFor(_actor).Allies)
                allyDistance = ::Math.min(allyDistance, ally.Tile.getDistanceTo(entry.Tile));
            if (allyDistance >= 6 && allyDistance < 99)
                price += 0.05 * (allyDistance - 5);
            price += T.LineGapStage * this.getLineGap(_actor, entry.Tile);
            if (readyNow && hasIdle)
                hopes.push({ Entry = entry, Price = price, Hope = this.evaluateStageTile(_actor, _role, entry.Tile, outlook, foes, bestValue + price, false).Value - price });
            local value = this.evaluateStageTile(_actor, _role, entry.Tile, outlook, foes, bestValue + stale, readyNow).Value - price;
            // 本回合已经换过位的，除非明显更好，否则不来回走
            if (value > bestValue + (bestEntry == null ? (state.Turn.Moved ? T.StageAgain : T.StageGain) : 0.0))
            {
                bestValue = value;
                bestEntry = entry;
                bestTile = entry.Tile;
            }
        }
        // 敌人站着没动、这回合从这里冲不成：换个角度也许就冲得成，挑最有希望的几格实际试走
        hopes.sort(@(_a, _b) _b.Hope <=> _a.Hope);
        foreach (i, hope in hopes)
        {
            local bar = bestValue + (bestEntry == null ? (state.Turn.Moved ? T.StageAgain : T.StageGain) : 0.0);
            if (i >= T.StageChecks || hope.Hope <= bar)
                break;
            local value = this.evaluateStageTile(_actor, _role, hope.Entry.Tile, outlook, foes, -99.0, "check").Value - hope.Price;
            if (value > bar)
            {
                bestValue = value;
                bestEntry = hope.Entry;
                bestTile = hope.Entry.Tile;
            }
        }
    }

    // 3. 和“走过去直接砍”比较（走路耗坐骑疲劳，挥武器耗骑手疲劳）
    local swing = AI.previewSwing(_actor), engage = 0.0;
    if (swing != null && riderFatLeft >= swing.getFatigueCost() && mountFatLeft >= 2)
    {
        local steps = ::Math.max(0, _actor.getActionPoints() - swing.getActionPointCost()) / 2;
        local walk = ::Math.max(0, _actor.getActionPoints()) / 2, contact = this.cacheFor(_actor).Contact;
        foreach (foe in foes)
        {
            local distance = origin.getDistanceTo(foe.Tile);
            if (distance <= steps + swing.getMaxRange())
                engage = ::Math.maxf(engage, foe.Weight * (contact ? T.EngageContact : T.EngageFactor));
            else if (contact && (foe.Held || foe.Pursue <= T.PursueIdle) && distance <= walk + swing.getMaxRange())
                engage = ::Math.maxf(engage, foe.Weight * T.JoinFactor);
        }
    }
    if (bestValue < (this.cacheFor(_actor).Contact ? T.StageFloorContact : T.StageFloor) || bestValue <= engage)
    {
        _diag.RejectedReasons.push("stage_low:" + bestValue + "/" + engage);
        return out;
    }
    out.Hold = true;
    if (state.AIStage.Round != round)
    {
        // 连续两回合都在蓄势才算空等
        state.AIStage.Count = state.AIStage.Round == round - 1 ? state.AIStage.Count + 1 : 0;
        state.AIStage.Round = round;
    }
    if (bestTile != null)
        out.Option = {
            Mode = "move_only", Key = "move_only:stage:" + bestTile.ID, Skill = null, SkillID = "move_stage_charge", Target = null, TargetID = -1, TargetTile = bestTile,
            StepTile = bestTile, LandingTile = bestTile, Plan = null, Score = scoreBase * (0.9 + bestValue), Priority = "normal", PaidAP = bestEntry.AP
        };
    return out;
};

AI.findMentorInDanger <- function( _masterCtx )
{
    return _masterCtx.HasMentor && _masterCtx.ThreatLevel >= 2 ? _masterCtx.Mentor : null;
};

// _foe 对 _actor 平砍一刀的预期伤害（护甲损耗按三成半折算）
// 疲劳的机会成本：花完以后越接近上限越贵，低于上限三成五时不计
AI.getFatiguePrice <- function( _actor, _fatigue )
{
    if (_fatigue <= 0 || this.isAllIn(_actor))
        return 0.0;
    local limit = ::Math.max(1, _actor.getFatigueMax()), after = (_actor.getFatigue() + _fatigue) * 1.0 / limit;
    return _fatigue * this.Tactics.FatigueDamage * this.Tactics.DamageValue * ::Math.minf(1.0, ::Math.maxf(0.0, (after - 0.35) / 0.40));
};

// 坐骑疲劳的机会成本（同阶曲线，基于坐骑独立疲劳池）
AI.getMountFatiguePrice <- function( _actor, _mountFatigue )
{
    if (_mountFatigue <= 0 || !M.isMounted(_actor) || this.isAllIn(_actor))
        return 0.0;
    local limit = ::Math.max(1, M.getMountFatigueMax(_actor)), after = (M.getMountFatigue(_actor) + _mountFatigue) * 1.0 / limit;
    return _mountFatigue * this.Tactics.FatigueDamage * this.Tactics.DamageValue * ::Math.minf(1.0, ::Math.maxf(0.0, (after - 0.35) / 0.40));
};

AI.getExpectedHurt <- function( _foe, _actor )
{
    local swing = _foe.getSkills().getAttackOfOpportunity();
    if (swing == null)
        return 0.0;
    local hit = 50, hurt = 35.0;
    try
    {
        hit = swing.getHitchance(_actor);
        local expected = swing.getExpectedDamage(_actor);
        hurt = expected.HitpointDamage + expected.DirectDamage + expected.ArmorDamage * 0.35;
    }
    catch (e) {}
    return hurt * hit * 0.01;
};

// ───────────────────────── 回马 ─────────────────────────
// 近战骑手什么时候值得抽身：下回合能再冲、陷在人堆里、坐骑快撑不住。能先砍一刀的一律先砍
// 只管自动战斗（Plan A）的骑手和我方亡灵宠物骑手，敌人不受影响：回马以后下回合坐骑体力或冷却仍不够冲锋，处境又不危险，就别白花体力。
// 残血、坐骑快到能被拽下来的线、被三人以上围住时，照样可以抽身保命
AI.isWheelWasted <- function( _actor, _state, _outlook )
{
    if (_outlook.Ready || !this.isFriendlyAIRider(_actor) || _actor.getHitpointsPct() < 0.4)
        return false;
    if (_state.Record.Dur * 100 < (M.pullRule(_state).Threshold + 10) * _state.Record.DurMax)
        return false;
    return M.bog(_state.Family.Reach, M.countAdjacentEnemies(_actor), _state.Mount.BogTolerance, M.hasPerk(_actor, "Combat")).Level < 2;
};

AI.scoreMeleeWheel <- function( _behavior, _actor, _role, _baseline, _skill, _destinations )
{
    local state = _role.State, ap = _actor.getActionPoints(), wheelAP = _skill.getActionPointCost();
    local wheelMountFat = ("getMountFatigueCost" in _skill) ? _skill.getMountFatigueCost() : (M.isLight(_actor) ? M.MountFatWheelLight : M.MountFatWheelHeavy);
    // 上次回马换来的冲锋加成还没用掉就又想跑：避免无意义反复拉扯
    if (M.hasWheelBonus(state) || this.isAllIn(_actor))
        return null;
    local room = _actor.getFatigueMax() - _actor.getFatigue(), mountRoom = M.getMountFatigueAvailable(_actor), swing = AI.previewSwing(_actor);
    local canSwing = swing != null && _baseline != null && _baseline.Score > 0.0;
    if (canSwing && ap >= swing.getActionPointCost() + wheelAP && room >= swing.getFatigueCost() && mountRoom >= wheelMountFat)
        return null;
    local recovery = this.getRecovery(_actor), after = ::Math.max(0, _actor.getFatigue() - recovery);
    local outlook = this.getChargeOutlook(_actor, _role, 0, wheelMountFat);
    if (this.isWheelWasted(_actor, state, outlook))
        return null;
    // 抽身后连下回合的普通攻击都挥不动，就别抽
    if (!outlook.Ready && swing != null && after + swing.getFatigueCost() > _actor.getFatigueMax())
        return null;

    local foes = this.profileFoes(_behavior, _actor, _role), origin = _actor.getTile(), adjacent = [], value = 0.0;
    foreach (foe in foes)
    {
        if (origin.getDistanceTo(foe.Tile) != 1)
            continue;
        adjacent.push({ Foe = foe, Hurt = foe.Fleeing ? 0.0 : this.getExpectedHurt(foe.Actor, _actor) });
        if (foe.Backliner)
            value -= 0.55;   // 好不容易咬住射手和施法者，不松口
    }
    local bog = M.bog(state.Family.Reach, adjacent.len(), state.Mount.BogTolerance, M.hasPerk(_actor, "Combat"));
    if (bog.Level >= 2)
        value += 0.25 + 0.15 * (bog.Level - 2);
    if (state.Record.Dur * 100 < (M.pullRule(state).Threshold + 10) * state.Record.DurMax)
        value += 0.25;
    // 残血时少挨一刀更值钱
    local worth = this.Tactics.DamageValue * (_actor.getHitpointsPct() < 0.4 ? 1.6 : 1.0), best = null;
    foreach (dest in _destinations)
    {
        local total = value;
        // 对手追上来要花行动点：按少挨的刀数折算预期伤害。已被友军缠住的，多半转头去砍友军
        foreach (entry in adjacent)
        {
            local foe = entry.Foe, ap = foe.Actor.getActionPointsMax(), steps = ::Math.max(0, dest.getDistanceTo(foe.Tile) - foe.Reach);
            local before = ap / ::Math.max(1, foe.SwingAP), after = foe.Free ? ::Math.max(0, ap - steps * 2) / ::Math.max(1, foe.SwingAP) : 0;
            // 身边另有我方目标的敌人只会换个人打，全队少挨不了几刀
            total += (before - after) * entry.Hurt * worth * (foe.Held ? 0.20 : foe.NearestAlly <= 2 ? 0.40 : 0.85);
        }
        if (outlook.Ready)
            total += 1.15 * this.evaluateStageTile(_actor, _role, dest, outlook, foes).Value;
        total += (dest.Level - origin.Level) * 0.08;
        total -= this.getMountFatiguePrice(_actor, wheelMountFat);
        if (canSwing)
            total -= _baseline.Score / ::Const.AI.Behavior.Score.Attack;
        if (total > 0.30 && (best == null || total > best.Value))
            best = { Tile = dest, Value = total };
    }
    return best;
};

// ───────────────────────── 步兵：拽下马 ─────────────────────────
// 把这名骑手打下马折合多少点伤害：失去冲锋、触及与机动，眩晕一回合，还没行动的连本回合一起丢掉
// Compare disabling a rider now with ordinary damage. Wild animals do not read enemy cooldowns.
AI.counterCavalryFactor <- function( actor, target, skill )
{
    local mounted = M.isCavalry(target);
    if (!mounted && (!this.HasPlanA || !this.isPlayerAlliedFaction(actor))) return 1.0;
    if (target.getMoraleState() == ::Const.MoraleState.Fleeing
        || S.Flight.isSoloFlyer(actor) || !actor.isPlacedOnMap() || !target.isPlacedOnMap())
        return 1.0;
    local bonus = 1.0;
    if ((mounted || S.Flight.isAirborne(target) || target.getSkills().hasSkill("actives.orc_shaman_skull_crack")
        || target.getSkills().hasSkill("actives.pale_flamewing_breath")) && AI.PlanA.controls(actor))
        bonus = AI.PlanA.targetFactor(actor, target, skill);
    if (!mounted) return bonus;

    local state = M.getState(target), air = S.Flight.isAirborne(target);
    local props = target.getCurrentProperties(), value = 1.0;
    local imminent = !target.isTurnDone() && !props.IsStunned && !props.IsRooted;
    local ranged = skill != null && skill.isRanged();
    if (M.isAntiCavalryThrowing(skill))
        value += 0.22;
    if (state == null || !state.Riding)
        return value + (imminent && !target.isEngagedInMelee() ? 0.10 : 0.0);

    if (imminent)
    {
        if (target.isArmedWithRangedWeapon())
            value += air ? 0.24 : 0.14;
        else if (this.isChargeCapable(target) && M.chargeCooldownLeft(state, target) == 0 && !state.Turn.Charged
            && !state.Turn.Wheeled && !state.Turn.Disengaged && !target.getTile().hasZoneOfControlOtherThan(target.getAlliedFactions()))
        {
            local ready = this.memo(actor, "ready_rider:" + target.getID(), function()
            {
                local cost = M.chargeCost(state, target);
                return cost != null && target.getActionPoints() >= cost.AP && M.getMountFatigueAvailable(target) >= cost.MountFatigue
                    && target.getFatigueMax() - target.getFatigue() >= cost.RiderFatigue && !M.isLanceBroken(M.getMainhandMelee(target));
            });
            if (ready)
            {
                value += 0.18;
                if (S.Flight.isAirborne(actor))
                    value += air ? 0.20 : 0.10;
                else if (!air || S.Flight.canDiveChargeThisTurn(target))
                    value += 0.12;
            }
        }
    }
    // Falling and losing an unspent turn are valuable even against a rider with full body armor.
    if (M.hasPhysicalMount(target))
    {
        local frac = state.Record.Dur * 1.0 / ::Math.max(1, state.Record.DurMax);
        if (frac <= 0.35) value += (air ? 0.38 : 0.20) + (imminent && !state.Mount.KeepAP ? 0.10 : 0.0);
        else if (frac <= 0.55 && air && !ranged) value += 0.16;
        if (!air && state.Exposed && M.isBracing(actor)) value += 0.12;
    }
    return ::Math.minf(1.70, value) * bonus;
};

AI.getDismountWorth <- function( _foe )
{
    local state = M.getState(_foe), worth = 45 + state.Mount.Tier * 8;
    if (this.isChargeCapable(_foe) && M.chargeCooldownLeft(state) <= 1)
        worth += 15;
    if (!_foe.isTurnDone() && !state.Mount.KeepAP)
        worth += 30;
    return worth;
};

// 坐骑能冲、手里又有近战武器才冲得起来：拿弓、弩、投矛的骑手不算冲锋威胁
AI.isChargeCapable <- function( _foe )
{
    local state = M.getState(_foe);
    return state != null && state.Riding && state.Family.Charge != null && !_foe.isArmedWithRangedWeapon() && M.getMainhandMelee(_foe) != null;
};

// 附近有没有本回合还能动手的友军，带着能把他拽下马的技能
AI.hasPullerNear <- function( _actor, _foe )
{
    local tile = _foe.getTile();
    foreach (ally in this.collectAllies(_actor))
    {
        if (ally.isTurnDone() || ally.getTile().getDistanceTo(tile) > 3 || !M.isWalker(ally)
            || !S.Flight.sameLayer(ally, _foe) || ally.getCurrentProperties().IsStunned
            || ally.getMoraleState() == ::Const.MoraleState.Fleeing)
            continue;
        foreach (id, yes in this.PullSkillIDs)
        {
            local skill = ally.getSkills().getSkillByID(id);
            if (skill != null && !skill.isHidden() && skill.isUsable() && skill.isAffordable()
                && this.isTileVisibleForAI(ally, tile) && skill.isUsableOn(tile)) return true;
        }
    }
    return false;
};

// 钩、推、踢对耐久跌破门槛的骑手直接判坠马。原版 AI 见到位移免疫就不会用，这里补上
AI.findBestUnhorseOption <- function( _behavior, _actor, _role, _masterCtx, _baseline, _enemies, _failedKeys, _diag )
{
    if (!_role.IsWalker || _role.IsCavalry)
        return null;
    local origin = _actor.getTile(), best = null, scoreBase = ::Const.AI.Behavior.Score.Attack;
    foreach (skill in _actor.getSkills().m.Skills)
    {
        if (skill.isGarbage() || !skill.isActive() || !(skill.getID() in this.PullSkillIDs) || skill.isHidden() || !skill.isUsable() || !skill.isAffordable())
            continue;
        foreach (foe in _enemies)
        {
            if (!M.hasPhysicalMount(foe))
                continue;
            local state = M.getState(foe), rule = M.pullRule(state), tile = foe.getTile(), distance = origin.getDistanceTo(tile);
            if (state.Record.Dur * 100 >= rule.Threshold * state.Record.DurMax && state.Record.Dur > rule.Loss)
                continue;
            if (distance < skill.getMinRange() || distance > skill.getMaxRange() || !this.isTileVisibleForAI(_actor, tile) || !skill.isUsableOn(tile))
                continue;
            local key = "unhorse:" + skill.getID() + ":" + tile.ID;
            if (_failedKeys != null && key in _failedKeys)
                continue;
            ++_diag.CandidatesCount;
            // 一击能杀就不必拽
            if (_baseline != null && _baseline.LethalTarget != null && _baseline.LethalTarget.getID() == foe.getID() && _baseline.HitChance >= 60)
                continue;
            local hit = 100;
            if (skill.isUsingHitchance())
                try { hit = skill.getHitchance(foe); } catch (e) { hit = 50; }
            if (hit < 30)
                continue;
            local gain = this.getDismountWorth(foe) * this.Tactics.DamageValue;
            if (_masterCtx.HasMentor && foe.getID() in _masterCtx.DirectThreatIDs)
                gain += 0.60;
            local score = scoreBase * (0.35 + gain * hit * 0.01);
            if (_baseline != null && score <= _baseline.Score || best != null && score <= best.Score)
                continue;
            best = {
                Mode = "unhorse", Key = key, Skill = skill, SkillID = skill.getID(), Target = foe, TargetID = foe.getID(), TargetTile = tile,
                StepTile = null, LandingTile = null, Plan = null, Score = score, Priority = "normal", PaidAP = skill.getActionPointCost()
            };
        }
    }
    return best;
};

// ───────────────────────── 步兵：矛墙迎骑 ─────────────────────────
// 矛墙只刺走进身边六格的人。站着不动就打得到的距离（两格武器）用不着走进来
AI.getStandingReach <- function( _foe )
{
    local weapon = _foe.getMainhandItem(), reach = 1;
    if (weapon == null)
        return reach;
    foreach (skill in _foe.getSkills().m.Skills)
    {
        if (skill == null || skill.isGarbage() || !skill.isActive() || !skill.isAttack() || skill.isRanged() || skill.isHidden())
            continue;
        if (skill.getItem() != null && ::MSU.isEqual(skill.getItem(), weapon))
            reach = ::Math.max(reach, skill.getMaxRange());
    }
    return reach;
};

// 站在 _tile 上时，_foe 过来会不会先碰到队友：两格内有队友离他更近，而且大致挡在两人之间
AI.isBehindAlly <- function( _actor, _tile, _foe, _allies )
{
    local to = _foe.getTile(), far = _tile.getDistanceTo(to);
    // 屏幕上的格子是压扁的，纵向乘 1.732 才是正六边形
    local fx = (to.Pos.X - _tile.Pos.X).tofloat(), fy = (to.Pos.Y - _tile.Pos.Y) * 1.732;
    foreach (ally in _allies)
    {
        if (ally.getID() == _actor.getID() || !ally.isPlacedOnMap() || ally.getMoraleState() == ::Const.MoraleState.Fleeing)
            continue;
        local spot = ally.getTile(), gap = spot.getDistanceTo(_tile);
        if (gap == 0 || gap > 2 || spot.getDistanceTo(to) >= far)
            continue;
        local ax = (spot.Pos.X - _tile.Pos.X).tofloat(), ay = (spot.Pos.Y - _tile.Pos.Y) * 1.732, along = ax * fx + ay * fy;
        // 夹角 45 度以内（余弦平方 0.49）
        if (along > 0.0 && along * along >= 0.49 * (ax * ax + ay * ay) * (fx * fx + fy * fy))
            return true;
    }
    return false;
};

// 下次行动前冲得到这一带、又怕矛墙的骑兵
AI.collectWallThreats <- function( _actor, _enemies )
{
    local tile = _actor.getTile(), out = [];
    foreach (foe in _enemies)
    {
        local state = M.getState(foe);
        if (!this.isChargeCapable(foe) || state.Family.Charge.IgnoreSpearwall || foe.getMoraleState() == ::Const.MoraleState.Fleeing)
            continue;
        if (!this.actsBeforeNextTurn(foe, _actor) || foe.getCurrentProperties().IsStunned
            || foe.getCurrentProperties().IsRooted || foe.getTile().hasZoneOfControlOtherThan(foe.getAlliedFactions()))
            continue;
        local soon = foe.isTurnDone();
        if (M.chargeCooldownLeft(state, foe) > (soon ? 1 : 0) || (!soon && M.getChargeBlock(foe) != null)
            || (S.Flight.isAirborne(foe) && !soon && !S.Flight.canDiveChargeThisTurn(foe)))
            continue;
        if (tile.getDistanceTo(foe.getTile()) <= M.chargeRange(state, foe) + 3)
            out.push(foe);
    }
    return out;
};

AI.isWallUseful <- function( _actor, _tile, _foe, _allies )
{
    local distance = _tile.getDistanceTo(_foe.getTile());
    if (S.Flight.isAirborne(_foe))
        return distance >= 2 && S.Flight.AI.canFlyerThreatenTile(_foe, _tile, _foe.isTurnDone());
    return distance >= 2 && distance > this.getStandingReach(_foe) && !this.isBehindAlly(_actor, _tile, _foe, _allies);
};

// 现在能不能架矛；这一回合走得到也砍得到人时不架，直接贴上去：贴住的骑兵冲不起来
AI.getWallSkill <- function( _actor, _role, _baseline )
{
    if (!_role.IsWalker || _role.IsCavalry || _actor.getSkills().hasSkill("effects.spearwall"))
        return null;
    local skill = _actor.getSkills().getSkillByID("actives.spearwall"), tile = _actor.getTile();
    if (skill == null || skill.isHidden() || !skill.isUsable() || !skill.isAffordable())
        return null;
    if (tile.hasZoneOfControlOtherThan(_actor.getAlliedFactions()) || _baseline != null && _baseline.Score > 0.0)
        return null;
    local swing = AI.previewSwing(_actor);
    local stride = swing == null ? 0 : ::Math.max(0, _actor.getActionPoints() - swing.getActionPointCost()) / 2 + swing.getMaxRange();
    foreach (foe in this.cacheFor(_actor).Enemies)
        if (foe.getMoraleState() != ::Const.MoraleState.Fleeing && S.Flight.sameLayer(_actor, foe) && tile.getDistanceTo(foe.getTile()) <= stride)
            return null;
    return skill;
};

// 矛墙护着谁：长柄手没有盾，又常站到最前面，最怕被冲；弓手离得远，排在后面
AI.WallGuard <- { Polearm = 0.35, Ranged = 0.08, Other = 0.04 };

AI.collectWards <- function( _actor, _threats )
{
    local out = [];
    foreach (ally in this.collectAllies(_actor))
    {
        if (!ally.isPlacedOnMap() || ally.getMoraleState() == ::Const.MoraleState.Fleeing || M.isMounted(ally))
            continue;
        local tile = ally.getTile(), exposed = false;
        foreach (foe in _threats)
            if (tile.getDistanceTo(foe.getTile()) <= M.chargeRange(M.getState(foe)) + 3)
            {
                exposed = true;
                break;
            }
        if (!exposed)
            continue;
        local ranged = ally.isArmedWithRangedWeapon(), pole = !ranged && this.getStandingReach(ally) >= 2;
        if (S.Flight.isAirborne(ally)) continue;
        local weight = M.isMentor(ally) ? 0.65 : pole ? this.WallGuard.Polearm : ranged ? this.WallGuard.Ranged : this.WallGuard.Other;
        local landings = {};
        // A dive bypasses intervening infantry. Count the actual landing hexes a wall would intercept.
        foreach (foe in _threats)
        {
            if (!S.Flight.isAirborne(foe) || !this.canRiderChargeTile(foe, tile, foe.isTurnDone())) continue;
            foreach (p in M.planCharge(foe, tile, foe.getTile()))
                if (p.ChargeMode == "dive" && p.Hazard == 0) landings[p.Landing.ID] <- p.Landing;
        }
        out.push({ Tile = tile, Pole = pole, Weight = weight, Landings = landings });
    }
    return out;
};

// 站在 _tile 架矛值多少：拦得住几名骑兵，护得住几个人。拦不住谁时为 null
AI.rateWallSpot <- function( _actor, _tile, _threats, _allies, _wards )
{
    local stopped = 0, guard = 0.0, poles = 0;
    foreach (foe in _threats)
        if (this.isWallUseful(_actor, _tile, foe, _allies))
            ++stopped;
    if (stopped == 0)
        return null;
    foreach (ward in _wards)
    {
        local gap = ward.Tile.getDistanceTo(_tile), share = 0.0;
        if (gap == 0 || gap > 2)
            continue;
        foreach (foe in _threats)
        {
            // lead > 0：比他更靠近这名骑兵
            local lead = ward.Tile.getDistanceTo(foe.getTile()) - _tile.getDistanceTo(foe.getTile());
            share = ::Math.maxf(share, gap == 1 ? (lead >= 0 ? 1.0 : 0.4) : (lead >= 1 ? 0.6 : 0.0));
        }
        if ("Landings" in ward && ward.Landings.len() > 0)
        {
            local covered = 0;
            foreach (landing in ward.Landings)
                if (_tile.getDistanceTo(landing) <= 1 && ::Math.abs(landing.Level - _tile.Level) <= 1) ++covered;
            share = 1.5 * covered / ward.Landings.len();
        }
        guard += ward.Weight * share;
        if (ward.Pole && share >= 0.6)
            ++poles;
    }
    return { Poles = poles, Guard = guard, Value = 0.95 + 0.20 * ::Math.min(3, stopped) + ::Math.minf(0.60, guard) };
};

// 在原地或走几步（留够架矛的行动点）能站到的最好位置。长柄手在外面、一个都护不到时，先用整回合的行动点跟到他身边：
// 这回合架不了矛，但还能迎刺，也不会一个人冲到最前面
AI.planWall <- function( _behavior, _actor, _skill, _enemies )
{
    return this.memo(_actor, "wall_plan", function()
    {
        local threats = AI.collectWallThreats(_actor, _enemies);
        if (threats.len() == 0)
            return null;
        local origin = _actor.getTile(), allies = AI.collectAllies(_actor), wards = AI.collectWards(_actor, threats), best = null;
        local spots = [{ Tile = origin, AP = 0 }];
        spots.extend(AI.collectReachable(_behavior, _actor, 3, null, _actor.getActionPoints() - _skill.getActionPointCost(), _actor.getFatigueMax() - _actor.getFatigue() - _skill.getFatigueCost()));
        foreach (spot in spots)
        {
            local rate = AI.rateWallSpot(_actor, spot.Tile, threats, allies, wards);
            if (rate == null)
                continue;
            local value = rate.Value - (spot.AP > 0 ? 0.06 + 0.02 * spot.AP : 0.0);
            if (best == null || value > best.Value)
                best = { Tile = spot.Tile, AP = spot.AP, Value = value, Guard = rate.Guard, Poles = rate.Poles };
        }
        // A starting guard cannot take a mounted hit in the open just to
        // reach a distant polearm. Keep the best affordable spearwall tile.
        if (_actor.getFaction()==::Const.Faction.PlayerAnimals && "GuardAI" in S && S.GuardAI.stage(_actor)=="guard")
            return best;
        if (best != null && best.Poles > 0)
            return best;
        local alone = false;
        foreach (ward in wards)
            alone = alone || ward.Pole && ward.Tile.getDistanceTo(origin) <= 6;
        if (!alone)
            return best;
        best = null;
        foreach (spot in AI.collectReachable(_behavior, _actor, 4))
        {
            local rate = AI.rateWallSpot(_actor, spot.Tile, threats, allies, wards);
            if (rate != null && rate.Poles > 0 && (best == null || rate.Value - 0.02 * spot.AP > best.Value))
                best = { Tile = spot.Tile, AP = spot.AP, Value = rate.Value - 0.02 * spot.AP, Guard = rate.Guard, Poles = rate.Poles };
        }
        return best;
    });
};

// 原版只有整队处于防守战略时才会架矛墙。面对已就绪、够得着自己的骑兵，进攻方的矛手同样该停下来架
AI.findBestSpearwallOption <- function( _behavior, _actor, _role, _masterCtx, _baseline, _enemies, _failedKeys, _diag )
{
    local skill = this.getWallSkill(_actor, _role, _baseline);
    if (skill == null || _failedKeys != null && "spearwall" in _failedKeys)
        return null;
    local tile = _actor.getTile(), plan = this.planWall(_behavior, _actor, skill, _enemies);
    if (plan == null || plan.Tile.ID != tile.ID)
        return null;
    ++_diag.CandidatesCount;
    // 队友在稍远处已经打起来，自己身边又没有要紧的人：少等一会儿
    local joined = 0.0;
    if (plan.Guard < this.WallGuard.Ranged)
        foreach (foe in this.cacheFor(_actor).Enemies)
            if (foe.getMoraleState() != ::Const.MoraleState.Fleeing && tile.getDistanceTo(foe.getTile()) <= 6 && this.isHeldByOthers(foe, _actor))
            {
                joined = 0.40;
                break;
            }
    // 连着几回合架矛都没等到人来，越等越不值
    local id = _actor.getID(), idle = id in M.Battle.IdleWalls && M.Battle.IdleWalls[id].Round == ::Time.getRound() - 1 ? M.Battle.IdleWalls[id].Count : 0;
    return {
        Mode = "spearwall", Key = "spearwall", Skill = skill, SkillID = skill.getID(), Target = null, TargetID = -1, TargetTile = tile,
        StepTile = null, LandingTile = null, Plan = null, Score = ::Const.AI.Behavior.Score.Attack * ::Math.maxf(0.2, plan.Value - joined - 0.25 * ::Math.min(3, idle)),
        Priority = "normal", PaidAP = skill.getActionPointCost()
    };
};

// 换个位置才护得住人：先走过去，再架矛
AI.findWallStep <- function( _behavior, _actor, _role, _baseline, _enemies, _failedKeys, _diag )
{
    local skill = this.getWallSkill(_actor, _role, _baseline), plan = skill == null ? null : this.planWall(_behavior, _actor, skill, _enemies);
    if (plan == null || plan.AP == 0)
        return null;
    local key = "move_only:wall_step:" + plan.Tile.ID;
    if (_failedKeys != null && key in _failedKeys)
        return null;
    ++_diag.CandidatesCount;
    return {
        Mode = "move_only", Key = key, Skill = null, SkillID = "move_wall_step", Target = null, TargetID = -1, TargetTile = plan.Tile, StepTile = plan.Tile, LandingTile = plan.Tile,
        Plan = null, Score = ::Const.AI.Behavior.Score.Attack * plan.Value, Priority = "normal", PaidAP = plan.AP
    };
};

// ───────────────────────── 行为仲裁 ─────────────────────────
// 原版会在得分达到最高分四分之一的行为里按权重抽签，精算过的冲锋常被抽没。
// 骑手和已经选定反骑动作的步兵改为择优：选中本系统动作时清掉其余候选。
AI.resolvePick <- function( _agent, _behavior, _saved )
{
    local actor = this.unwrap(_agent.getActor());
    if (!this.isEntityValid(actor))
        return false;
    local state = M.getState(actor), isRiding = state != null && state.Riding, changed = false;
    if ("FH" in S && "commitSpecial" in S.FH)
    {
        if (S.FH.commitSpecial(_agent,actor,_behavior)) return true;
        changed=S.FH.holdFront(_agent,actor);
    }
    if (isRiding && this.Casters.resolve(_agent,actor,_behavior)) return true;
    if (!isRiding && _saved.Score <= 0.0)
        return changed;
    // 圣教军骑手的主动技能已由 mounts_ai_crusader.nut 统一比较过
    if (isRiding)
        foreach (b in _agent.m.Behaviors)
            if (b.m.Score > 0.0 && b.ClassName in this.Crusader.Behaviors)
            {
                b.m.Score = 0;
                changed = true;
            }

    // 阵型锁、Plan B 原子指令都没有骑兵模型，不能替骑手作主
    if (_saved.Score > 0.0 && _behavior.m.Score <= 0.0 && this.mayOverrideFormation(actor, _saved))
    {
        _behavior.m.Score = _saved.Score;
        changed = true;
        // 放行以后就照骑手自己的打算走，不再和方阵挪步抽签
        foreach (b in _agent.m.Behaviors)
            if (b.m.Score > 0.0 && (b.ClassName == "pale_formation_move" || b.ClassName == "pale_undead_wait"))
                b.m.Score = 0;
    }
    local own = _behavior != null ? _behavior.m.Score : 0.0;
    // 再射几箭、还是先退，已逐一比较过，普通射击不再参与抽签
    if (isRiding && own > 0.0 && (_behavior.m.Mode == "archer_shot" || _behavior.m.SkillID == "move_archer_retreat"))
        foreach (b in _agent.m.Behaviors)
            if (b.m.Score > 0.0 && b.ClassName.find("ai_attack") == 0)
            {
                b.m.Score = 0;
                changed = true;
            }
    if (isRiding)
    {
        local isMelee = !actor.isArmedWithRangedWeapon(), hold = _saved.Hold && _saved.Round == ::Time.getRound() || state.Turn.Wheeled;
        // 砍得到人就先砍：骑手的疲劳要留给下一次冲锋。残血时才允许架盾压过出手
        local strike = 0.0;
        if (isMelee)
            foreach (b in _agent.m.Behaviors)
                if (b.m.Score > 0.0 && b.ClassName.find("ai_attack") == 0)
                    strike = ::Math.maxf(strike, b.m.Score * 1.0);
        local isHurt = actor.getHitpointsPct() < 0.4;
        // 选好了要砍谁：不为了摆架势放弃出手，被两人以上贴住时才考虑还击
        local isStriking = own > 0.0 && _behavior.m.Mode == "strike" && !isHurt, isFlanked = isStriking && M.countAdjacentEnemies(actor) >= 2;
        foreach (b in _agent.m.Behaviors)
        {
            if (b == _behavior || b.m.Score <= 0.0)
                continue;
            local name = b.ClassName;
            if (name == "bgp_autopilot_frontline" && (b.m.Mode == "spearwall" || isMelee && state.Family.Charge != null && this.isFrontlineBlocked(b, hold, own))
                || hold && isMelee && (name == "ai_engage_melee" || name == "ai_defend" || name == "ai_roam")
                || name == "ai_engage_melee" && isMelee && this.isPointlessApproach(actor, b)
                || name == "ai_defend_shieldwall" && (strike > 0.0 && !isHurt || !this.canAffordStance(actor, b))
                || (name == "ai_defend_riposte" || name == "ai_defend_knock_back") && !isHurt && b.m.Score < strike
                || isStriking && (name == "ai_defend_knock_back" || name == "ai_rf_cover_ally" || name == "ai_defend_riposte" && !isFlanked))
            {
                b.m.Score = 0;
                changed = true;
            }
        }
    }
    if (isRiding && actor.isArmedWithRangedWeapon() && this.muteArcherMoves(_agent, actor, _behavior))
        changed = true;
    if (own > 0.0 && _behavior.m.Priority != "sky_hunt" && (_behavior.m.Mode == "strike" || _behavior.m.Priority == "turn"))
    {
        this.settleStrike(_agent, _behavior);
        own = _behavior.m.Score;
        changed = true;
    }
    if (own <= 0.0)
        return changed;
    if (_behavior.m.Priority == "anti_forced_landing" || _behavior.m.Priority == "mentor_emergency" || _behavior.m.Priority == "sky_hunt")
    {
        foreach (other in _agent.m.Behaviors)
            if (other != _behavior && other.ClassName != "ai_idle" && other.m.Score > 0)
                other.m.Score = 0;
        return true;
    }
    if (!isRiding && this.isUnderAutopilot(actor))
        foreach (b in _agent.m.Behaviors)
            if (b.m.Score > 0.0 && b.ClassName == "bgp_autopilot_frontline" && b.m.Mode != null && b.m.Mode in this.YieldModes)
            {
                b.m.Score = 0;
                changed = true;
            }

    local top = 0.0, protectedTop = 0.0;
    foreach (b in _agent.m.Behaviors)
        if (b != _behavior)
        {
            // 我方选定的动作已把“走过去接敌”比较在内，不再让它的虚高得分插队
            if (b.ClassName == "ai_engage_melee")
                continue;
            local sc = b.m.Score * 1.0;
            top = ::Math.maxf(top, sc);
            if (b.ClassName == "bgp_autopilot_frontline" && b.m.Mode != null && "ProtectedFrontlineModes" in this
                && b.m.Mode in this.ProtectedFrontlineModes)
                protectedTop = ::Math.maxf(protectedTop, sc);
        }
    if (own < top)
    {
        if (isRiding && protectedTop > own)
        {
            _behavior.m.Score = 0;
            return true;
        }
        // 明显不如普通动作时退出抽签，免得低分动作被抽中。冲锋、切骑枪与出招除外
        if (isRiding && own < top * 0.9 && _behavior.m.Mode != "charge" && _behavior.m.Mode != "move_charge" && _behavior.m.Mode != "strike" && _behavior.m.Mode != "switch_lance")
        {
            _behavior.m.Score = 0;
            return true;
        }
        return changed;
    }
    foreach (b in _agent.m.Behaviors)
        if (b != _behavior && b.m.Score > 0.0 && b.ClassName != "ai_idle")
            b.m.Score = 0;
    return true;
};

// 骑射手站着就有靶子时，不让普通的远程走位和自动战斗的放风筝先挪一步再射
AI.ArcherMoves <- {};
foreach (mode in ["ranged_bait_step", "flat_retreat_kite", "ranged_pre_step", "backline_kite", "cohesive_advance", "terrain_anchor", "opening_terrain", "dynamic_melee_move", "safe_approach"])
    AI.ArcherMoves[mode] <- true;
AI.muteArcherMoves <- function( _agent, _actor, _behavior )
{
    local id = _actor.getID(), changed = false;
    if (!(id in this.LastDecisions) || this.LastDecisions[id].Round != ::Time.getRound() || !this.LastDecisions[id].StandShot)
        return false;
    foreach (b in _agent.m.Behaviors)
        if (b.m.Score > 0.0 && (b.ClassName == "ai_engage_ranged" || b.ClassName == "bgp_autopilot_frontline" && b.m.Mode in this.ArcherMoves))
        {
            b.m.Score = 0;
            changed = true;
        }
    return changed;
};

// 走进控制区却没有行动点出手，只会先挨一轮打；咬射手、施法者和追杀逃兵除外
AI.isPointlessApproach <- function( _actor, _behavior )
{
    local dest = null, swing = AI.previewSwing(_actor);
    try { dest = _behavior.m.TargetTile; } catch (e) { dest = null; }
    if (dest == null || swing == null)
        return false;
    local ap = _actor.getActionPoints(), steps = _actor.getTile().getDistanceTo(dest);
    if (steps * 2 > ap || ap - steps * 2 >= swing.getActionPointCost())
        return false;
    local contact = false;
    for (local i = 0; i < 6; ++i)
    {
        if (!dest.hasNextTile(i))
            continue;
        local next = dest.getNextTile(i);
        if (!next.IsOccupiedByActor || ::Math.abs(next.Level - dest.Level) > 1)
            continue;
        local foe = next.getEntity();
        if (foe.isAlliedWith(_actor) || !foe.isAlive())
            continue;
        // 射手、溃兵、已被友军缠住的和原地不动的敌人，贴上去不算白走
        if (this.isHighValueBackliner(foe) || foe.getMoraleState() == ::Const.MoraleState.Fleeing || this.isHeldByOthers(foe, _actor) || this.rememberFoe(foe) >= 1)
            return false;
        contact = contact || foe.hasZoneOfControl();
    }
    return contact;
};

AI.mayOverrideFormation <- function( _actor, _saved )
{
    if (_saved.Priority == "mentor_emergency" || _saved.Priority == "mentor_intercept" || _saved.Priority == "lance_switch")
        return true;
    // A stationary spell, throw or weapon swap does not break the formation of a raised pet.
    if (_saved.Mode == "flyer_skill" || _saved.Mode == "counter_net"
        || (_saved.Priority == "sky_hunt" && (_saved.Mode == "swap_antiair" || _saved.Mode == "strike")))
        return true;
    if (S.Flight.isSoloFlyer(_actor) && (_saved.Priority == "anti_kite" || _saved.Mode == "strike" || _saved.Mode == "eagle_mark"))
        return true;
    if (!M.isMounted(_actor))
        return false;
    if (!("isFormationUndead" in S) || !S.isFormationUndead(_actor))
        return true;
    // Ranged actions and an urgent descent do not break the coffin pet's leash.
    if (_saved.Priority == "anti_forced_landing" || _saved.Mode == "land" || _saved.Mode == "archer_shot"
        || _saved.Mode == "eagle_mark" || _saved.Mode == "mount_web"
        || _saved.Mode == "mount_bite" || _saved.Mode == "mount_devour")
        return true;
    // 接战前的阵型亡灵骑手：放行等待，以及落点贴着本阵的蓄势和冲锋，免得队友的骑兵已经就位、宠物骑兵还落在后面。
    // 尸妖王仍护着导师与本阵，但放行等待及导师 4 格内的贴阵冲锋，避免开战前被锁死在原地丢掉冲锋。
    if (this.isLichKing(_actor))
    {
        if (_saved.Mode == "wait")
            return true;
        if (_saved.Mode=="move_only" && _saved.Landing!=null && !this.isSquadHolding(_actor)
            && "GuardAI" in S && S.GuardAI.stage(_actor)=="rider")
        {
            local leader=this.findMentor(_actor);
            return this.isEntityValid(leader) && _saved.Landing.getDistanceTo(leader.getTile())<=3
                && this.countAlliesNear(_actor,_saved.Landing,3)>=2
                && !_saved.Landing.hasZoneOfControlOtherThan(_actor.getAlliedFactions());
        }
        if ((_saved.Mode == "charge" || _saved.Mode == "move_charge") && _saved.Landing != null)
        {
            local mentor = this.findMentor(_actor);
            if (this.isEntityValid(mentor) && _saved.Landing.getDistanceTo(mentor.getTile()) > 4)
                return false;
            return this.countAlliesNear(_actor, _saved.Landing, 4) >= 2;
        }
        return false;
    }
    if (_saved.Mode == "wait")
        return true;
    if (_saved.Landing == null || _saved.Mode != "charge" && _saved.Mode != "move_charge" && (_saved.Mode != "move_only" || this.isSquadHolding(_actor)))
        return false;
    return this.countAlliesNear(_actor, _saved.Landing, 4) >= 2;
};

// 架盾会不会让下回合冲不起来
AI.canAffordStance <- function( _actor, _behavior )
{
    local role = this.getRoleProfile(_actor), cost = 20;
    try { cost = _behavior.m.Skill.getFatigueCost(); } catch (e) { cost = 20; }
    return !this.getChargeOutlook(_actor, role).Ready || this.getChargeOutlook(_actor, role, cost).Ready;
};
