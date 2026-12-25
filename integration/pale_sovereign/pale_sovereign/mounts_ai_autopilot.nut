// 自动战斗（Plan A）接入骑兵：
//   我方骑手与敌方骑手用同一套骑兵 AI，不再被当成步兵去抢地形、补位、压阵；
//   步行弟兄按骑兵的冲锋距离估算威胁，被骑兵盯上时先架矛墙、拽马、斩马，再谈等待和走位。
// Plan B（Rust 后端）会推演坐骑、冲锋与斩马，但没有替骑手选动作的候选；骑乘期间不为骑手请求它，下马后照旧。
local S = ::PaleSovereign, M = S.Mounts, AI = M.AI;

// 步兵阵型走位：骑手另有蓄势与冲锋的走法，跟着步兵抢坡、补位只会丢掉冲锋通道
AI.InfantryModes <- {};
foreach (mode in ["vanguard_move", "uphill_bait", "cohesive_advance", "ranged_bait_step", "opening_terrain", "terrain_anchor", "polearm_row2", "reach2_pre_surround", "spearwall"])
    AI.InfantryModes[mode] <- true;
// 骑手原地蓄势时仍可执行的动作：离开火场毒雾、换回主武器、投网一类，都不会把他带进接战
AI.HoldModes <- {};
foreach (mode in ["hazard_step", "reequip_main", "switch_melee", "unbag_net", "throw_net", "planb_recover", "indomitable"])
    AI.HoldModes[mode] <- true;
// 反骑动作已选定时让路的步兵行为：等一等或换个位置，骑兵就冲过来了
AI.YieldModes <- { wait = true };
foreach (mode, yes in AI.InfantryModes)
    AI.YieldModes[mode] <- true;

AI.isFrontlineBlocked <- function( _behavior, _hold, _own )
{
    local mode = _behavior.m.Mode;
    if (mode != null && mode in this.InfantryModes)
        return true;
    return _own > 0.0 || _hold && !(mode != null && mode in this.HoldModes);
};

// 敌方骑手本回合或下次行动能否冲到 _tile。_soon 为真时把“冷却只剩一回合”也算进来
AI.canRiderChargeTile <- function( _foe, _tile, _soon = false )
{
    if (!_soon && M.isArenaChargeLocked())
        return false;
    local state = M.getState(_foe);
    if (state == null || !state.Riding || state.Family.Charge == null || !_foe.isAlive() || !_foe.isPlacedOnMap() || _foe.getMoraleState() == ::Const.MoraleState.Fleeing)
        return false;
    local weapon = M.getMainhandMelee(_foe), tile = _foe.getTile(), properties = _foe.getCurrentProperties();
    if (weapon == null || properties.IsRooted || properties.IsStunned || M.chargeCooldownLeft(state) > (_soon ? 1 : 0) || tile.hasZoneOfControlOtherThan(_foe.getAlliedFactions()))
        return false;
    local cost = M.chargeCost(state, _foe), ap = _soon ? _foe.getActionPointsMax() : _foe.getActionPoints();
    local riderSpare = _foe.getFatigueMax() - _foe.getFatigue() + (_soon ? this.getRecovery(_foe) : 0) - cost.RiderFatigue;
    local mountSpare = M.getMountFatigueAvailable(_foe) + (_soon ? M.getMountFatigueRec(_foe) : 0) - cost.MountFatigue;
    local distance = tile.getDistanceTo(_tile);
    if (ap < cost.AP || riderSpare < 0 || mountSpare < 0)
        return false;
    return distance >= 2 && distance <= M.chargeRange(state) + 1 + ::Math.min((ap - cost.AP) / 2, mountSpare / 2);
};

// 自动战斗已决定全队守线等敌人上来：骑手跟着守，不单独冲出去
AI.isSquadHolding <- function( _actor )
{
    // 宠物骑兵一直由电脑控制，跟着方阵行动，同样听全队的
    if (!this.HasPlanA || !this.isUnderAutopilot(_actor) && !("isFormationUndead" in S && S.isFormationUndead(_actor)) || !::Autopilot.conf("bgpSmartFrontline"))
        return false;
    local cache = this.cacheFor(_actor);
    try { return ::BGP.Autopilot.Frontline.assessBattle(_actor, cache != null && cache.Behavior != null ? cache.Behavior.getAgent() : _actor.getAIAgent()).HoldLine == true; }
    catch (e) { return false; }
};

AI.HasPlanA <- "BGP" in ::getroottable() && "Autopilot" in ::BGP && ::BGP.Autopilot != null && "Frontline" in ::BGP.Autopilot;
if (AI.HasPlanA)
{
    local front = ::BGP.Autopilot.Frontline;
    local wrap = function( _name, _make )
    {
        if (_name in front)
            front[_name] = _make(front[_name]);
        else
            ::logWarning("[亡灵主宰·骑兵AI] 自动战斗缺少接口 " + _name + "，对应的骑兵判断不生效");
    };
    // 没有骑兵的战斗里原样返回，不增加开销
    local active = @() M.Battle != null && M.Battle.HasRiders;

    wrap("shouldQueryPlanB", @(_original) function( _actor, _agent )
    {
        return M.isMounted(_actor) ? null : _original.call(this, _actor, _agent);
    });

    // 站在这一格会不会被敌人打到：骑兵按冲锋距离算，不是按走两步算
    wrap("canEnemyMeleeThreatenTile", @(_original) function( _foe, _tile )
    {
        return _original.call(this, _foe, _tile) || active() && _foe != null && _tile != null && !::MSU.isNull(_foe) && AI.canRiderChargeTile(_foe, _tile);
    });

    // 无视矛墙的冲锋者：战猪顶着矛墙照冲，地狱犬不触发矛墙
    wrap("countLocalUnengagedChargers", @(_original) function( _actor, _enemies, _range )
    {
        local count = _original.call(this, _actor, _enemies, _range);
        if (!active())
            return count;
        foreach (foe in _enemies)
        {
            local state = M.getState(foe), rules = state != null && state.Riding ? state.Family.Charge : null;
            if (rules != null && (rules.IgnorePushback || rules.IgnoreSpearwall) && _actor.getTile().getDistanceTo(foe.getTile()) <= _range && AI.canRiderChargeTile(foe, _actor.getTile(), true))
                ++count;
        }
        return count;
    });

    // 下回合之前会不会挨打：还没贴身、但冲得到自己的骑兵也算
    wrap("hasThreatBeforeNextTurn", @(_original) function( _actor, _enemies )
    {
        local ret = _original.call(this, _actor, _enemies);
        if (active())
            foreach (foe in _enemies)
                if (_actor.getTile().getDistanceTo(foe.getTile()) >= 2 && AI.actsBeforeNextTurn(foe, _actor) && AI.canRiderChargeTile(foe, _actor.getTile(), foe.isTurnDone()))
                {
                    ++ret.Count;
                    if (!foe.isTurnDone())
                        ++ret.UrgentThisRound;
                    ret.MaxHit = ::Math.max(ret.MaxHit, this.enemyEffectiveHitOn(foe, _actor));
                }
        return ret;
    });

    // 会把人撞退、撞晕的骑兵即将冲来：提前开不屈
    wrap("hasIncomingChargerWithin", @(_original) function( _actor, _enemies, _maxDist )
    {
        if (_original.call(this, _actor, _enemies, _maxDist))
            return true;
        if (active())
            foreach (foe in _enemies)
            {
                local state = M.getState(foe);
                if (state != null && state.Riding && state.Family.Charge != null && state.Family.Charge.Push > 0 && !foe.isTurnDone() && AI.canRiderChargeTile(foe, _actor.getTile()))
                    return true;
            }
        return false;
    });

    // 投网、集火挑目标：网住蓄势待冲的骑兵，等于废掉一次冲锋，还能让队友上前拽马、斩马
    wrap("enemyEliteScore", @(_original) function( _foe, _info = null )
    {
        local score = _original.call(this, _foe, _info);
        if (score <= 0.0 || !active() || M.getNetBlock(_foe) != null)
            return score;
        local state = M.getState(_foe);
        if (!AI.isChargeCapable(_foe))
            return score;
        return score + (M.chargeCooldownLeft(state) <= 1 && !_foe.getTile().hasZoneOfControlOtherThan(_foe.getAlliedFactions()) ? 1.10 : 0.45);
    });

    wrap("foeOffenseThreat", @(_original) function( _foe )
    {
        local threat = _original.call(this, _foe), state = active() && _foe != null && !::MSU.isNull(_foe) ? M.getState(_foe) : null;
        if (state != null && AI.isChargeCapable(_foe) && M.chargeCooldownLeft(state) <= 1)
            threat = ::Math.minf(2.40, threat * 1.20);
        return threat;
    });
}
