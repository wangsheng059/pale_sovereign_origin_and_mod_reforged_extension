// 亡灵主宰骑兵系统 P1：亡骑冲锋的路径规划与两段结算（§3.4、§3.5、§7、§7.1）。
// 流程：起步 → 逐段位移与沿途反应 → 落点矛墙 → 迎刺 → 冲撞（必中）→ 重判目标 → 武器段 → 附效与收尾。
// 每一段之后都重新核对人马、武器和目标。上下文只有一份：M.Battle.Charge。
local S = ::PaleSovereign, M = S.Mounts;

// 冲锋允许踏入的地形。林地、沼泽由家族开关控制；山石、水面一律禁行
M.ChargeTerrain <- {};
foreach (type in [::Const.Tactical.TerrainType.PavedGround, ::Const.Tactical.TerrainType.FlatGround, ::Const.Tactical.TerrainType.RoughGround, ::Const.Tactical.TerrainType.Sand])
    M.ChargeTerrain[type] <- true;

// 铁蹄冲阵的士气检定对这些状态无效（被祝圣者）
M.MoraleImmuneEffects <- ["effects.pale_crusader_blessed"];

M.ChargeDelay <- { Step = 60, Impact = 80, Resolve = 320, Finish = 260 };

// ───────────────────────── 资格 ─────────────────────────
// 冲锋的武器段：法杖固定用魂火敲击，其余取武器自身最省行动点的单体近战攻击
M.getChargeAttack <- function( _actor )
{
    local weapon = this.getMainhandMelee(_actor);
    if (weapon == null)
        return null;
    if (weapon.getID().find("weapon.pale_staff") == 0)
        return _actor.getSkills().getSkillByID("actives.pale_soul_strike");
    local skill = _actor.getSkills().getAttackOfOpportunity();
    if (skill == null)
        return null;
    local attack = this.describeAttack(skill, _actor);
    return attack.Slot == "main" && attack.Melee ? skill : null;
};

// 返回不能冲锋的原因；null 表示可以
M.getChargeBlock <- function( _actor )
{
    local state = this.getState(_actor);
    if (state == null || !state.Riding)
        return "没有骑乘";
    if (state.Family.Charge == null)
        return state.Family.Name + "不能冲锋";
    local cooldown = this.chargeCooldownLeft(state);
    if (cooldown > 0)
        return "还需 " + cooldown + " 回合";
    if (state.Locked || state.Turn.Charged)
        return "本回合已冲锋";
    if (state.Turn.Wheeled)
        return "本回合已用过回马";
    if (state.Turn.Disengaged)
        return "本回合已主动脱离接战";
    local properties = _actor.getCurrentProperties();
    if (properties.IsRooted)
        return "被网住";
    if (properties.IsStunned)
        return "被击晕";
    if (this.getChargeAttack(_actor) == null)
        return "需要主手近战武器";
    if (_actor.isPlacedOnMap() && _actor.getTile().hasZoneOfControlOtherThan(_actor.getAlliedFactions()))
        return "已接战";
    return null;
};

// ───────────────────────── 路径 ─────────────────────────
M.canChargeInto <- function( _actor, _family, _from, _to )
{
    if (!_to.IsEmpty || ::Math.abs(_to.Level - _from.Level) > 1 || _actor.isPlayerControlled() && !_to.IsVisibleForPlayer)
        return false;
    local charge = _family.Charge, terrain = ::Const.Tactical.TerrainType;
    return _to.Type in this.ChargeTerrain || _to.Type == terrain.Forest && charge.Forest || _to.Type == terrain.Swamp && charge.Swamp;
};

// 从 _origin 出发走一条线。_turnAt 为第几步（从 0 起）改用 _newDir，-1 表示不转
M.traceCharge <- function( _actor, _family, _origin, _dir, _length, _turnAt, _newDir )
{
    local path = [], tile = _origin, dir = _dir;
    for (local i = 0; i < _length; ++i)
    {
        if (i == _turnAt)
            dir = _newDir;
        if (!tile.hasNextTile(dir))
            return null;
        local next = tile.getNextTile(dir);
        if (!this.canChargeInto(_actor, _family, tile, next))
            return null;
        path.push(next);
        tile = next;
    }
    return { Path = path, Dir = dir };
};

M.countHostilesAround <- function( _actor, _tile )
{
    local count = 0;
    for (local i = 0; i < 6; ++i)
        if (_tile.hasNextTile(i))
        {
            local next = _tile.getNextTile(i);
            if (next.IsOccupiedByActor && next.getEntity().isAlive() && !next.getEntity().isAlliedWith(_actor))
                ++count;
        }
    return count;
};

// 对一名目标列出全部合法方案，好的在前。
// 方案：{ Target, TargetTile, Landing, Path, Distance, Turned, Zones, Hazard, Brace, Pincer, Ram, Braced, Score }
M.planCharge <- function( _actor, _targetTile, _origin = null )
{
    local plans = [], state = this.getState(_actor);
    if (state == null || state.Family.Charge == null || !_targetTile.IsOccupiedByActor)
        return plans;
    local target = _targetTile.getEntity(), attack = this.getChargeAttack(_actor);
    if (!target.isAlive() || !target.isAttackable() || target.isAlliedWith(_actor) || attack == null)
        return plans;
    local origin = _origin == null ? _actor.getTile() : _origin;
    local family = state.Family, charge = family.Charge, range = this.chargeRange(state), allies = _actor.getAlliedFactions();
    local zonesAllowed = charge.IgnoreZoneOfControl ? 99 : charge.PassZones + state.Mount.PassZones + (this.hasPerk(_actor, "Hooves") ? 1 : 0);
    local walkers = this.getPincerWalkers(_actor, target), brace = this.canBrace(target, _actor);
    if (origin.getDistanceTo(_targetTile) > range + 1)
        return plans;

    for (local dir = 0; dir < 6; ++dir)
        for (local length = 2; length <= range; ++length)
        {
            local turns = [[-1, dir]];
            if (charge.Turn != "none")
                for (local at = charge.Turn == "last" ? length - 1 : 1; at < length; ++at)
                {
                    turns.push([at, (dir + 1) % 6]);
                    turns.push([at, (dir + 5) % 6]);
                }
            foreach (turn in turns)
            {
                local line = this.traceCharge(_actor, family, origin, dir, length, turn[0], turn[1]);
                if (line == null)
                    continue;
                local landing = line.Path.top();
                if (landing.getDistanceTo(_targetTile) != 1 || ::Math.abs(landing.Level - _targetTile.Level) > 1)
                    continue;
                // 目标须在冲锋方向的正前或前侧 60°，不能冲过头再回身打
                local facing = (landing.getDirectionTo(_targetTile) - line.Dir + 6) % 6;
                if (facing != 0 && facing != 1 && facing != 5 || !attack.onVerifyTarget(landing, _targetTile))
                    continue;
                local zones = 0;
                for (local i = 0; i < length - 1; ++i)
                    if (line.Path[i].getZoneOfControlCountOtherThan(allies) > 0)
                        ++zones;
                if (zones > zonesAllowed)
                    continue;
                local startled = this.isStartledAt(_actor, landing) && !this.isStartledAt(_actor, origin);
                local pincer = this.isPincer(walkers, target, landing), hazard = charge.IgnoreSpearwall ? 0 : this.countSpearwalls(_actor, landing);
                local input = this.ramInput(_actor, state, length, turn[0] >= 0, startled);
                local ram = this.ram(input);
                input.Braced = true;
                local plan = {
                    Target = target, TargetTile = _targetTile, Landing = landing, Path = line.Path, Distance = length, Turned = turn[0] >= 0,
                    TurnAt = turn[0], Startled = startled, Zones = zones, Hazard = hazard, Brace = brace, Pincer = pincer, Ram = ram, Braced = this.ram(input), Score = 0
                };
                plan.Score = ram.Total * 10 + (pincer ? 30 : 0) - hazard * 150 - (charge.IgnoreZoneOfControl ? 0 : zones * 80) - this.countHostilesAround(_actor, landing) * 15 - length;
                plans.push(plan);
            }
        }
    plans.sort(@(_a, _b) _b.Score <=> _a.Score);
    return plans;
};

M.ramInput <- function( _actor, _state, _distance, _turned, _startled )
{
    return {
        Family = _state.Mount.Family, Tier = _state.Mount.Tier, Distance = _distance, WheelBonus = this.hasWheelBonus(_state),
        Turned = _turned, Startled = _startled, Hooves = this.hasPerk(_actor, "Hooves"), Weight = this.getWeight(_actor), Braced = false,
        ExtraRam = _state.Mount.ExtraRam
    };
};

M.hasWheelBonus <- @(_state) _state.WheelUntil != null && ::Time.getRound() <= _state.WheelUntil;

M.countSpearwalls <- function( _actor, _tile )
{
    local count = 0;
    for (local i = 0; i < 6; ++i)
        if (_tile.hasNextTile(i))
        {
            local next = _tile.getNextTile(i);
            if (next.IsOccupiedByActor && !next.getEntity().isAlliedWith(_actor) && next.getEntity().getSkills().hasSkill("effects.spearwall"))
                ++count;
        }
    return count;
};

// ───────────────────────── 夹击 ─────────────────────────
M.canPin <- function( _walker, _target )
{
    return _walker.isAlive() && !_walker.isDying() && _walker.isPlacedOnMap() && _walker.isExertingZoneOfControl() && this.isWalker(_walker)
        && _walker.getMoraleState() != ::Const.MoraleState.Fleeing && !_walker.getCurrentProperties().IsStunned
        && _walker.getTile().getDistanceTo(_target.getTile()) == 1 && ::Math.abs(_walker.getTile().Level - _target.getTile().Level) <= 1;
};

// 冲锋发起前已经牵制住目标的友方步兵
M.getPincerWalkers <- function( _actor, _target )
{
    local out = [], tile = _target.getTile();
    for (local i = 0; i < 6; ++i)
    {
        if (!tile.hasNextTile(i))
            continue;
        local next = tile.getNextTile(i);
        if (!next.IsOccupiedByActor)
            continue;
        local other = next.getEntity();
        if (other.getID() != _actor.getID() && other.isAlliedWith(_actor) && this.canPin(other, _target))
            out.push(::MSU.asWeakTableRef(other));
    }
    return out;
};

M.isPincer <- function( _walkers, _target, _landing )
{
    local id = _target.getID();
    if (id in this.Battle.PincerRounds && this.Battle.PincerRounds[id] == ::Time.getRound())
        return false;
    local tile = _target.getTile(), mine = tile.getDirectionTo(_landing);
    foreach (walker in _walkers)
    {
        if (::MSU.isNull(walker) || !this.canPin(walker, _target))
            continue;
        local gap = ::Math.abs(tile.getDirectionTo(walker.getTile()) - mine);
        if (::Math.min(gap, 6 - gap) >= 2)
            return true;
    }
    return false;
};

// ───────────────────────── 迎刺 ─────────────────────────
M.getBraceSkill <- function( _defender )
{
    local best = null;
    foreach (skill in _defender.getSkills().m.Skills)
    {
        if (skill.isGarbage() || !skill.isActive() || !skill.isAttack() || !skill.isTargeted() || skill.isIgnoredAsAOO() || skill.isRanged() || skill.getMinRange() > 1)
            continue;
        local attack = this.describeAttack(skill, _defender);
        if (attack.Slot != "main" || !attack.Spear || !attack.Piercing || !skill.isUsable())
            continue;
        if (best == null || skill.getActionPointCost() < best.getActionPointCost())
            best = skill;
    }
    return best;
};

// 贴身判定只看另一名存活敌对单位，正在冲来的骑兵不算
M.canBrace <- function( _defender, _charger )
{
    if (!this.isBracing(_defender) || !this.isSpear(this.getMainhandMelee(_defender)) || !_defender.isPlacedOnMap())
        return false;
    local id = _defender.getID();
    if (id in this.Battle.BraceRounds && this.Battle.BraceRounds[id] == ::Time.getRound())
        return false;
    if (_defender.getCurrentProperties().IsStunned || _defender.getMoraleState() == ::Const.MoraleState.Fleeing || !_defender.m.IsActingEachTurn || !_defender.m.IsUsingZoneOfControl)
        return false;
    local tile = _defender.getTile();
    for (local i = 0; i < 6; ++i)
    {
        if (!tile.hasNextTile(i))
            continue;
        local next = tile.getNextTile(i);
        if (!next.IsOccupiedByActor || ::Math.abs(next.Level - tile.Level) > 1)
            continue;
        local other = next.getEntity();
        if (other.getID() != _charger.getID() && other.isAlive() && !other.isDying() && !other.isAlliedWith(_defender))
            return false;
    }
    return this.getBraceSkill(_defender) != null;
};

// ───────────────────────── 执行 ─────────────────────────
M.isChargerFit <- function( _charge )
{
    local rider = _charge.Rider;
    if (::MSU.isNull(rider) || !rider.isAlive() || rider.isDying() || !rider.isPlacedOnMap() || !_charge.State.Riding)
        return false;
    local properties = rider.getCurrentProperties();
    return !properties.IsStunned && !properties.IsRooted && this.getMainhandMelee(rider) != null;
};

M.isTargetFit <- function( _charge )
{
    local target = _charge.Target;
    return !::MSU.isNull(target) && target.isAlive() && !target.isDying() && target.isPlacedOnMap() && target.getID() == _charge.TargetID
        && !target.isAlliedWith(_charge.Rider) && _charge.Rider.getTile().getDistanceTo(target.getTile()) == 1;
};

// 冲锋出手即视为用掉首个付费技能，返还不转给武器段
M.spendFirstSkill <- function( _rider )
{
    local fresh = _rider.getSkills().getSkillByID("perk.rf_fresh_and_furious");
    if (fresh != null)
    {
        fresh.m.IsSpent = true;
        fresh.m.UsedSkillAPCost = 0;
    }
};

M.startCharge <- function( _skill, _rider, _plan )
{
    local state = this.getState(_rider), round = ::Time.getRound();
    local charge = {
        Skill = _skill, Container = _rider.getSkills(), Rider = _rider, State = state, Target = _plan.Target, TargetID = _plan.Target.getID(), Plan = _plan,
        Tiles = [_rider.getTile()], Stops = [], Next = 0, Phase = "move",
        Walkers = this.getPincerWalkers(_rider, _plan.Target), WheelBonus = this.hasWheelBonus(state),
        Pincer = false, Reacted = {}, Braced = false, Repelled = false,
        WeaponRolled = false, WeaponHit = false, WasStaggered = false, DeathCharge = false, DeathRide = false,
        Blocked = false, Control = null, Killed = false, Ram = null, Trample = 0,
        PaidAP = _rider.getActionPoints()
    };
    foreach (tile in _plan.Path)
        charge.Tiles.push(tile);
    // 停留点：转向处、敌方控制区内的格子、落点。Tiles 的下标比 Path 多 1
    local last = charge.Tiles.len() - 1, crossesZones = !state.Family.Charge.IgnoreZoneOfControl;
    for (local i = 1; i <= last; ++i)
        if (i == last || i == _plan.TurnAt || crossesZones && charge.Tiles[i].getZoneOfControlCountOtherThan(_rider.getAlliedFactions()) > 0)
            charge.Stops.push(i);

    state.ChargeRound = round;
    state.WheelUntil = null;
    state.Turn.Charged = true;
    state.Locked = true;
    state.Exposed = true;
    this.spendFirstSkill(_rider);
    _rider.getSkills().add(::new("scripts/skills/effects/pale_mounted_charge_lock_effect"));
    this.Battle.Charge = charge;
    charge.Container.setBusy(true);
    this.emit("charge.start", { Charge = charge });
    this.log(_rider, "策马冲向" + ::Const.UI.getColorizedEntityName(_plan.Target));
    this.spawnChargeDust(charge);
    this.moveCharge(charge);
    return true;
};

M.spawnChargeDust <- function( _charge )
{
    foreach (tile in _charge.Tiles)
        if (tile.IsVisibleForPlayer)
            foreach (dust in ::Const.Tactical.DustParticles)
                ::Tactical.spawnParticleEffect(false, dust.Brushes, tile, dust.Delay, dust.Quantity * 0.5, dust.LifeTimeQuantity * 0.5, dust.SpawnRate, dust.Stages);
};

M.scheduleCharge <- function( _charge, _delay, _step )
{
    ::Time.scheduleEvent(::TimeUnit.Virtual, _delay, function( _tag )
    {
        // 战斗结束或已中止的冲锋不再继续
        if (M.Battle.Charge == _charge)
            M[_step](_charge);
    }, null);
};

M.teleportRider <- function( _charge, _tile, _step )
{
    local rider = _charge.Rider, state = _charge.State;
    rider.setCurrentMovementType(::Const.Tactical.MovementType.Default);
    this.Battle.FreeMove = rider.getID();
    state.OwnTeleport = true;
    ::Tactical.getNavigator().teleport(rider, _tile, function( _entity, _tag )
    {
        M.Battle.FreeMove = null;
        state.OwnTeleport = false;
        M.scheduleCharge(_charge, M.ChargeDelay.Step, _step);
    }, null, false, 2.0);
};

M.moveCharge <- function( _charge )
{
    this.teleportRider(_charge, _charge.Tiles[_charge.Stops[_charge.Next]], "arriveCharge");
};

M.hostilesAt <- function( _actor )
{
    local out = [], tile = _actor.getTile();
    for (local i = 0; i < 6; ++i)
        if (tile.hasNextTile(i))
        {
            local next = tile.getNextTile(i);
            if (next.IsOccupiedByActor && !next.getEntity().isAlliedWith(_actor))
                out.push(next.getEntity());
        }
    return out;
};

M.arriveCharge <- function( _charge )
{
    local rider = _charge.Rider, rules = _charge.State.Family.Charge, index = _charge.Stops[_charge.Next], isLast = index == _charge.Tiles.len() - 1;
    if (!this.isChargerFit(_charge))
        return this.endCharge(_charge);
    // 踏入控制区：矛墙先反应
    if (!rules.IgnoreSpearwall)
        foreach (enemy in this.hostilesAt(rider))
        {
            if (enemy.getID() in _charge.Reacted || !enemy.onMovementInZoneOfControl(rider, true))
                continue;
            _charge.Reacted[enemy.getID()] <- "spearwall";
            local isHit = enemy.onAttackOfOpportunity(rider, true);
            if (rider.isAlive())
                rider.setCurrentMovementType(::Const.Tactical.MovementType.Default);
            if (!this.isChargerFit(_charge))
                return this.endCharge(_charge);
            if (isHit && !rules.IgnorePushback)
                return this.repelCharge(_charge, index);
        }
    if (!isLast)
    {
        // 穿出控制区：照常受借机攻击。命中不拦停，但人马失能立即中止
        if (!rules.IgnoreZoneOfControl)
            foreach (enemy in this.hostilesAt(rider))
            {
                if (enemy.getID() in _charge.Reacted || !enemy.onMovementInZoneOfControl(rider, false))
                    continue;
                _charge.Reacted[enemy.getID()] <- "opportunity";
                enemy.onAttackOfOpportunity(rider, false);
                if (rider.isAlive())
                    rider.setCurrentMovementType(::Const.Tactical.MovementType.Default);
                if (!this.isChargerFit(_charge))
                    return this.endCharge(_charge);
            }
        ++_charge.Next;
        return this.moveCharge(_charge);
    }
    if (!this.isTargetFit(_charge))
        return this.endCharge(_charge);
    this.braceCharge(_charge);
    if (!this.isChargerFit(_charge) || !this.isTargetFit(_charge))
        return this.endCharge(_charge);
    this.scheduleCharge(_charge, this.ChargeDelay.Impact, "ramCharge");
};

// 被矛墙打回：沿来路退到最近的空格，起点保底；冲撞和武器段都取消
M.repelCharge <- function( _charge, _index )
{
    _charge.Repelled = true;
    this.log(_charge.Rider, "被矛墙逼退，冲锋落空");
    for (local i = _index - 1; i >= 0; --i)
        if (_charge.Tiles[i].IsEmpty)
            return this.teleportRider(_charge, _charge.Tiles[i], "endCharge");
    this.endCharge(_charge);
};

M.braceCharge <- function( _charge )
{
    local target = _charge.Target, rider = _charge.Rider;
    if (target.getID() in _charge.Reacted || !this.canBrace(target, rider))
        return;
    local previous = this.Battle.Reaction;
    this.Battle.Reaction = { Type = "brace", Defender = target, Target = rider };
    this.log(target, "挺矛迎刺");
    local isHit = this.getBraceSkill(target).useForFree(rider.getTile());
    this.Battle.Reaction = previous;
    if (isHit)
        _charge.Braced = true;
};

M.makeHit <- function( _damage, _direct )
{
    local hit = clone ::Const.Tactical.HitInfo;
    hit.DamageRegular = _damage;
    hit.DamageArmor = _damage;
    hit.DamageDirect = _direct;
    hit.BodyPart = ::Const.BodyPart.Body;
    hit.BodyDamageMult = 1.0;
    hit.FatalityChanceMult = 0.0;
    hit.PaleMountPhysical <- true;
    hit.PaleMountFixed <- true;
    return hit;
};

// 第一段：冲撞。必中、打身体、不乘攻击倍率，也不算武器命中
M.ramCharge <- function( _charge )
{
    if (!this.isChargerFit(_charge) || !this.isTargetFit(_charge))
        return this.endCharge(_charge);
    local rider = _charge.Rider, target = _charge.Target, plan = _charge.Plan;
    local input = this.ramInput(rider, _charge.State, plan.Distance, plan.Turned, plan.Startled);
    input.WheelBonus = _charge.WheelBonus;
    input.Braced = _charge.Braced;
    _charge.Ram = this.ram(input);
    _charge.Phase = "ram";
    _charge.WasStaggered = target.getSkills().hasSkill("effects.staggered");
    this.emit("charge.ram", { Charge = _charge });
    if (_charge.Ram.Total > 0)
    {
        ::Tactical.getShaker().shake(target, rider.getTile(), 3);
        this.log(rider, "冲撞" + ::Const.UI.getColorizedEntityName(target) + "，造成 [b]" + _charge.Ram.Total + "[/b] 点冲击（距离 " + _charge.Ram.Distance + "、坐骑 " + _charge.Ram.Tier + "、重量 " + _charge.Ram.Weight + "）");
        local hit = this.makeHit(_charge.Ram.Total, 0.2);
        hit.Injuries = ::Const.Injury.BluntBody;
        hit.InjuryThresholdMult = 1.0;
        target.onDamageReceived(rider, _charge.Skill, hit);
    }
    this.scheduleCharge(_charge, this.ChargeDelay.Impact, "strikeCharge");
};

// 第二段：重新核对双方后，主攻击免费执行一次。目标已坠马则自动按步兵结算
M.strikeCharge <- function( _charge )
{
    local rider = _charge.Rider;
    if (!this.isChargerFit(_charge) || !this.isTargetFit(_charge))
        return this.endCharge(_charge);
    local skill = this.getChargeAttack(rider), target = _charge.Target;
    if (skill == null)
        return this.endCharge(_charge);
    local juggernaut = rider.getSkills().getSkillByID("perk.bgp_iron_juggernaut");
    if (juggernaut != null)
    {
        // 铁蹄冲阵已把重量计入冲撞，两者只取其一
        juggernaut.m.IsCharged = !this.hasPerk(rider, "Hooves") && !_charge.Plan.Turned;
        juggernaut.m.IsChargeAttack = false;
    }
    local ride = rider.getSkills().getSkillByID("perk.pale_sb_death_ride"), rideReady = ride != null && !ride.m.Used;
    _charge.Phase = "weapon";
    _charge.Pincer = this.isPincer(_charge.Walkers, target, rider.getTile());
    skill.useForFree(target.getTile());
    _charge.DeathRide = rideReady && ride.m.Used;
    // 连枷三连击等招式分几次落下，等它们全部结算
    this.scheduleCharge(_charge, this.ChargeDelay.Resolve, "resolveCharge");
};

M.resolveCharge <- function( _charge )
{
    _charge.Phase = "resolve";
    if (_charge.WeaponHit && this.isChargerFit(_charge))
        this.applyChargeEffects(_charge);
    this.scheduleCharge(_charge, this.ChargeDelay.Finish, "endCharge");
};

// ───────────────────────── 命中附效 ─────────────────────────
M.applyChargeEffects <- function( _charge )
{
    local rider = _charge.Rider, target = _charge.Target, state = _charge.State, rules = state.Family.Charge, tier = state.Mount.Tier;
    local landing = rider.getTile(), push = null;
    local alive = function() { return !::MSU.isNull(target) && target.isAlive() && !target.isDying() && target.isPlacedOnMap(); };

    if (alive())
    {
        local skills = target.getSkills();
        if (rules.Stagger)
            skills.add(::new("scripts/skills/effects/staggered_effect"));
        if (rules.Chill)
            skills.add(::new("scripts/skills/effects/rf_grave_chill_effect"));
        if (rules.Bleed && !target.getCurrentProperties().IsImmuneToBleeding)
        {
            local bleed = ::new("scripts/skills/effects/pale_mounted_bleed_effect");
            bleed.m.Damage = this.WolfBleed[tier];
            skills.add(bleed);
        }
        if (rules.Push > 0)
            push = this.planChargePush(_charge, rules.Push);
    }
    // 践踏：附伤，不是第二次武器命中
    if (alive() && this.hasPerk(rider, "Trample") && _charge.Plan.Distance >= rules.TrampleMin)
    {
        local range = this.TrampleDamage[tier];
        _charge.Trample = ::Math.rand(range[0], range[1]);
        target.onDamageReceived(rider, _charge.Skill, this.makeHit(_charge.Trample, 0.3));
        this.log(rider, "践踏" + ::Const.UI.getColorizedEntityName(target) + "，造成 [b]" + _charge.Trample + "[/b] 点冲击");
    }
    // 击晕和茫然只取一种，击晕优先
    if (alive())
    {
        local stun = _charge.Blocked && rules.StunOnBlock || _charge.DeathCharge && (_charge.WasStaggered || _charge.Blocked);
        if (stun && !target.getCurrentProperties().IsImmuneToStun)
        {
            _charge.Control = "stun";
            target.getSkills().add(::new("scripts/skills/effects/stunned_effect"));
        }
        else if (_charge.Trample > 0 && _charge.Blocked && !target.getSkills().hasSkill("effects.stunned") && !target.getSkills().hasSkill("effects.dazed"))
        {
            _charge.Control = "daze";
            local daze = ::new("scripts/skills/effects/dazed_effect");
            target.getSkills().add(daze);
            if (!daze.isGarbage())
                daze.m.TurnsLeft = 1;
        }
        this.emit("charge.hit", { Charge = _charge });
    }
    this.checkChargeMorale(_charge, landing);
    if (push != null && alive())
        this.pushChargeTarget(_charge, push);
};

M.addFatigue <- function( _actor, _amount )
{
    _actor.setFatigue(::Math.min(_actor.getFatigueMax(), _actor.getFatigue() + _amount));
};

// 返回可推到的格子；推不动时按免疫、受阻、骑兵分别处理
M.planChargePush <- function( _charge, _tiles )
{
    local target = _charge.Target, properties = target.getCurrentProperties();
    if (properties.IsRooted)
    {
        this.addFatigue(target, 10);
        return null;
    }
    if (this.hasPhysicalMount(target))
    {
        this.resolvePull(target);
        return null;
    }
    if (properties.IsImmuneToKnockBackAndGrab)
    {
        this.addFatigue(target, 10);
        return null;
    }
    local start = target.getTile(), dir = _charge.Rider.getTile().getDirectionTo(start), tile = start;
    if (_tiles == 1)
    {
        foreach (offset in [0, 5, 1])
        {
            local way = (dir + offset) % 6;
            if (start.hasNextTile(way) && start.getNextTile(way).IsEmpty && start.getNextTile(way).Level - start.Level <= 1)
                return start.getNextTile(way);
        }
        _charge.Blocked = true;
        this.addFatigue(target, 10);
        return null;
    }
    for (local i = 0; i < _tiles; ++i)
    {
        if (!tile.hasNextTile(dir) || !tile.getNextTile(dir).IsEmpty || tile.getNextTile(dir).Level - tile.Level > 1)
        {
            _charge.Blocked = true;
            break;
        }
        tile = tile.getNextTile(dir);
    }
    return tile.ID == start.ID ? null : tile;
};

M.pushChargeTarget <- function( _charge, _tile )
{
    local target = _charge.Target, rider = _charge.Rider, skills = target.getSkills();
    foreach (id in ["effects.shieldwall", "effects.spearwall", "effects.riposte"])
        skills.removeByID(id);
    this.log(rider, "撞退了" + ::Const.UI.getColorizedEntityName(target));
    local fall = ::Math.max(0, ::Math.abs(_tile.Level - target.getTile().Level) - 1) * ::Const.Combat.FallingDamage, skill = _charge.Skill;
    target.setCurrentMovementType(::Const.Tactical.MovementType.Involuntary);
    ::Tactical.getNavigator().teleport(target, _tile, function( _entity, _tag )
    {
        if (fall <= 0 || !_entity.isAlive() || _entity.isDying())
            return;
        local hit = clone ::Const.Tactical.HitInfo;
        hit.DamageRegular = fall;
        hit.DamageFatigue = ::Const.Combat.FatigueReceivedPerHit;
        hit.DamageDirect = 1.0;
        hit.BodyPart = ::Const.BodyPart.Body;
        hit.BodyDamageMult = 1.0;
        _entity.onDamageReceived(rider, skill, hit);
    }, null, true);
};

// 铁蹄冲阵、亡骑冲阵 −10，夹击轻度检定；同一主目标只做最严的一次
M.checkChargeMorale <- function( _charge, _landing )
{
    local rider = _charge.Rider, round = ::Time.getRound(), hooves = this.hasPerk(rider, "Hooves"), checked = {}, queue = [];
    local ready = function( _entity )
    {
        local id = _entity.getID();
        if (!hooves || id in M.Battle.MoraleRounds && M.Battle.MoraleRounds[id] == round)
            return false;
        foreach (effect in M.MoraleImmuneEffects)
            if (_entity.getSkills().hasSkill(effect))
                return false;
        return true;
    };
    if (this.isTargetFit(_charge))
    {
        local target = _charge.Target, isHooves = ready(target);
        if (isHooves || _charge.DeathRide)
            queue.push([target, -10, isHooves]);
        else if (_charge.Pincer)
            queue.push([target, 0, false]);
        checked[target.getID()] <- true;
    }
    if (hooves)
        for (local i = 0; i < 6; ++i)
        {
            if (!_landing.hasNextTile(i) || !_landing.getNextTile(i).IsOccupiedByActor)
                continue;
            local other = _landing.getNextTile(i).getEntity();
            if (other.isAlive() && !other.isDying() && !other.isAlliedWith(rider) && !(other.getID() in checked) && ready(other))
                queue.push([other, -10, true]);
        }
    foreach (entry in queue)
    {
        if (entry[2])
            this.Battle.MoraleRounds[entry[0].getID()] <- round;
        entry[0].checkMorale(-1, entry[1]);
    }
};

// ───────────────────────── 收尾 ─────────────────────────
M.endCharge <- function( _charge )
{
    if (this.Battle.Charge != _charge)
        return;
    _charge.Phase = "end";
    local rider = _charge.Rider, target = _charge.Target;
    _charge.Killed = ::MSU.isNull(target) || !target.isAlive() || target.isDying();
    // 任何一段致死都算实体冲锋击杀，只发一次；与同次击杀的其他返还取高
    if (_charge.Killed && _charge.Ram != null && this.isChargerFit(_charge) && this.hasPerk(rider, "Trample"))
    {
        _charge.State.Locked = false;
        rider.getSkills().removeByID(this.LockID);
        local gained = ::Math.max(0, rider.getActionPoints() - _charge.PaidAP);
        if (gained < 2)
            rider.setActionPoints(::Math.min(rider.getActionPointsMax(), rider.getActionPoints() + 2 - gained));
        this.log(rider, "踏过倒下的敌人，可以继续行动");
    }
    this.emit("charge.end", { Charge = _charge });
    this.Battle.Charge = null;
    this.Battle.FreeMove = null;
    _charge.State.OwnTeleport = false;
    if (!::MSU.isNull(_charge.Container))
        _charge.Container.setBusy(false);
    if (!::MSU.isNull(rider) && rider.isAlive() && !rider.isDying())
    {
        rider.getSkills().update();
        rider.setDirty(true);
    }
    this.refreshRiders();
};
