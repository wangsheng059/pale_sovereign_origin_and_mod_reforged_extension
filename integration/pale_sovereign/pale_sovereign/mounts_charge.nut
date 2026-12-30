// 亡灵主宰骑兵系统 P1：骑兵冲锋的路径规划与两段结算（§3.4、§3.5、§7、§7.1）。
// 流程：起步 → 逐段位移与沿途反应 → 落点矛墙 → 迎刺 → 冲撞（必中）→ 重判目标 → 武器段 → 附效与收尾。
// 每一段之后都重新核对人马、武器和目标。上下文只有一份：M.Battle.Charge。
local S = ::PaleSovereign, M = S.Mounts;

// 冲锋允许踏入的地形。林地、沼泽由种类开关控制；山石、水面一律禁行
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
    if (skill != null)
    {
        local attack = this.describeAttack(skill, _actor);
        local offhand=_actor.getItems().getItemAtSlot(::Const.ItemSlot.Offhand);
        if (attack.Slot == "main" && attack.Melee && (offhand==null || !offhand.isItemType(::Const.Items.ItemType.Weapon)))
            return skill;
    }
    // Dual-wielding (including Huge 2H+2H or 2H+1H) can cause getAttackOfOpportunity() to return an
    // offhand weapon skill when the offhand has lower AP or precedes the mainhand in m.Skills.
    // Fall back to the cheapest valid mainhand melee AoO skill in container order.
    local best = null, bestAP = 9999;
    foreach (sk in _actor.getSkills().m.Skills)
    {
        if (sk == null || sk.isGarbage() || !sk.isAttack() || sk.isRanged() || sk.isIgnoredAsAOO() || !sk.isUsingHitchance() || !sk.isUsable())
            continue;
        local desc = this.describeAttack(sk, _actor);
        if (desc.Slot != "main" || !desc.Melee)
            continue;
        local ap = sk.getActionPointCost();
        if (best == null || ap < bestAP)
        {
            best = sk;
            bestAP = ap;
        }
    }
    return best;
};

// 返回不能冲锋的原因；null 表示可以
M.getChargeBlock <- function( _actor )
{
    local state = this.getState(_actor);
    if (state == null || !state.Riding)
        return "没有骑乘";
    if (state.Family.Charge == null)
        return state.Family.Name + "不能冲锋";
    if (this.isArenaChargeLocked())
        return "竞技场第 1 回合禁止冲锋";
    local cooldown = this.chargeCooldownLeft(state, _actor);
    if (cooldown > 0)
        return "还需 " + cooldown + " 回合";
    if (state.Turn.Charged)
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
    if (this.isLanceBroken(this.getMainhandMelee(_actor)))
        return "骑枪已折断，需切换备用武器";
    local mountFat = this.getChargeMountFatigue(_actor, false);
    if (this.getMountFatigueAvailable(_actor) < mountFat)
        return this.mountTiredText(_actor, mountFat);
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
    return _family.ID=="mammoth" && _to.Type!=terrain.Impassable && _to.Type!=terrain.DeepWater && this.mammothSnow(_to) || _to.Type in this.ChargeTerrain || _to.Type == terrain.Forest && charge.Forest || _to.Type == terrain.Swamp && charge.Swamp;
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
    local cachedRam = null;
    local plans = [], state = this.getState(_actor);
    if (state == null || state.Family.Charge == null || !_targetTile.IsOccupiedByActor)
        return plans;
    local target = _targetTile.getEntity(), attack = this.getChargeAttack(_actor);
    if (!target.isAlive() || !target.isAttackable() || target.isAlliedWith(_actor) || attack == null || state.Family.ID=="mammoth" && S.Flight.isAirborne(target))
        return plans;
    local origin = _origin == null ? _actor.getTile() : _origin;
    local family = state.Family, charge = family.Charge, range = this.chargeRange(state), allies = _actor.getAlliedFactions();
    local zonesAllowed = charge.IgnoreZoneOfControl ? 99 : charge.PassZones + state.Mount.PassZones + (this.hasPerk(_actor, "Hooves") ? 1 : 0);
    local walkers = this.getPincerWalkers(_actor, target), brace = this.canBrace(target, _actor);
    // 冲锋路线从不回头，起点到目标的距离只可能是 length 或 length + 1，其余长度与方向不必试走
    local distance = origin.getDistanceTo(_targetTile);
    if (distance > range + 1)
        return plans;

    for (local dir = 0; dir < 6; ++dir)
        for (local length = ::Math.max(2, distance - 1); length <= ::Math.min(range, distance); ++length)
        {
            if (!origin.hasNextTile(dir) || origin.getNextTile(dir).getDistanceTo(_targetTile) > length)
                continue;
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
                local pincerTier = this.getPincerTier(walkers, target, landing), pincer = pincerTier > 0, hazard = charge.IgnoreSpearwall ? 0 : this.countSpearwalls(_actor, landing);
                if (cachedRam == null) cachedRam = this.ramInput(_actor,state,length,false,false,0,target);
                local input = clone cachedRam;
                input.Distance = length;
                input.Turned = turn[0] >= 0;
                input.Startled = startled;
                input.PincerTier = pincerTier;
                local ram = this.ram(input);
                input.Braced = true;
                local plan = {
                    Target = target, TargetTile = _targetTile, Landing = landing, Path = line.Path, Distance = length, Turned = turn[0] >= 0,
                    TurnAt = turn[0], Startled = startled, Zones = zones, Hazard = hazard, Brace = brace, Pincer = pincer, PincerTier = pincerTier,
                    Ram = ram, Braced = this.ram(input), Score = 0
                };
                plan.Score = ram.Total * 10 + (pincerTier == 2 ? 60 : (pincerTier == 1 ? 30 : 0)) - hazard * 150 - (charge.IgnoreZoneOfControl ? 0 : zones * 80) - this.countHostilesAround(_actor, landing) * 15 - length;
                plans.push(plan);
            }
        }
    plans.sort(@(_a, _b) _b.Score <=> _a.Score);
    return plans;
};

// 冲速按付清骑手武器 1 技能疲劳后的主动值，再扣除起冲前坐骑已累积疲劳计算（净主动值，最低 0）。
M.IsChargePaid <- false;   // 本次冲锋的骑手疲劳已扣、冲锋尚未登记的一小段（技能 onUse 内）
M.getChargeInitiative <- function( _actor, _state )
{
    if (_actor == null || ::MSU.isNull(_actor))
        return 0;
    local actor = _actor instanceof ::WeakTableRef ? _actor.get() : _actor, charge = this.Battle.Charge, fatigue = actor.m.Fatigue, ret = 0;
    if (!this.IsChargePaid && (charge == null || !::MSU.isEqual(charge.Rider, actor)))
    {
        local atk = this.getChargeAttack(actor);
        if (atk != null)
            actor.m.Fatigue = fatigue + this.calcChargeRiderFatigue(atk.getFatigueCost(), actor);
    }
    try { ret = actor.getInitiative(); } catch (e) { ret = 0; }
    actor.m.Fatigue = fatigue;
    return ret;
};

M.getChargeMountFatigueForRam <- function( _actor, _state )
{
    local charge = this.Battle.Charge;
    if (charge != null && ::MSU.isEqual(charge.Rider, _actor) && "StartMountFat" in charge)
        return charge.StartMountFat;
    return _state != null && "MountFat" in _state ? _state.MountFat : 0;
};

M.hasWightCaptainChargeMass <- function( _actor )
{
    if (_actor == null || ::MSU.isNull(_actor))
        return false;
    if (!("isActive" in S) || !S.isActive() || !("followerLevel" in S) || S.followerLevel("wight_captain") < 4)
        return false;
    local faction = -1;
    try { faction = _actor.getFaction(); } catch (e) {}
    return _actor.isPlayerControlled() || faction == ::Const.Faction.Player || faction == ::Const.Faction.PlayerAnimals;
};

M.getChargeEffectiveMass <- function( _actor, _load = null )
{
    local mass = this.getEntityMass(_actor, _load);
    if (mass > 0 && this.hasWightCaptainChargeMass(_actor))
        mass = mass * 110 / 100;
    return mass;
};

M.ramInput <- function( _actor, _state, _distance, _turned, _startled, _pincerTier = 0, _target = null )
{
    local init = this.getChargeInitiative(_actor, _state);
    local mountFat = this.getChargeMountFatigueForRam(_actor, _state);
    local soul = "soulStride" in S ? S.soulStride(_actor) : null;
    local bonus = _actor.getSkills().hasSkill("trait.pale_soul_33") ? 1.15 : 1.0;
    if (soul != null)
    {
        soul.stride();
        local moved = this.Battle != null && this.Battle.Charge != null && this.Battle.Charge.Rider.getID() == _actor.getID();
        bonus *= 1.0 + 0.1 * ::Math.min(2, (soul.m.StrideSteps + (moved ? 0 : _distance)) / 2);
    }
    if ("FH" in S && "tuskPauldrons" in S.FH && S.FH.tuskPauldrons(_actor)) bonus*=1.10;
    local saddle = this.getArmorDef(_state), load = this.getLoadWeight(_actor);
    return this.collisionTarget({
        ChargeMode = S.Flight.isAirborne(_actor) ? "air" : "ground",
        TraitRecord = _state.Record, TargetHpPct = _target==null ? 0.0 : _target.getHitpointsPct(),
        RideImpact = (_actor.getSkills().hasSkill("trait.pale_skel_tight_rein")?5:0)
            + (_actor.getSkills().hasSkill("trait.pale_sb_knight_old_steed")?6:0),
        SoulImpact = bonus, MountID = _state.Mount.ID, AttackerMass = this.getChargeEffectiveMass(_actor,load),
        Range = this.chargeRange(_state, _actor), SaddleWeight = saddle != null ? this.saddlePenalty(saddle) : 0,
        Family = _state.Mount.Family, Tier = _state.Mount.Tier, Distance = _distance, WheelBonus = this.hasWheelBonus(_state),
        Turned = _turned, Startled = _startled, Hooves = this.hasPerk(_actor, "Hooves"), Weight = load, IsHeavy = !this.isLight(_actor), Braced = false,
        ExtraRam = _state.Mount.ExtraRam, Initiative = init, MountFatigue = mountFat, PincerTier = _pincerTier
    }, _target);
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

// ───────────────────────── 背冲 / 夹击 ─────────────────────────
// Tier 0: 无；Tier 1: 120° 侧背；Tier 2: 180° 正背（宽松几何 max(gap) == 3）。
M.PincerRules <- [
    { Tier = 0, Label = "", Hit = 0, RamMult = 1.0, ShieldIgnorePct = 0, Morale = 0, MoraleHooves = 0 },
    { Tier = 1, Label = "120° 侧背", Hit = 5, RamMult = 1.25, ShieldIgnorePct = 25, Morale = -10, MoraleHooves = -18 },
    { Tier = 2, Label = "180° 正背", Hit = 10, RamMult = 1.50, ShieldIgnorePct = 50, Morale = -15, MoraleHooves = -22 }
];

// Target's active shield MeleeDefense (incl. Shieldwall bonus, excluding defense already ignored by _skill).
M.getTargetShieldDefense <- function( _target, _skill = null )
{
    if (_target == null || ::MSU.isNull(_target))
        return 0;
    local shield = null;
    try { shield = _target.getItems().getItemAtSlot(::Const.ItemSlot.Offhand); } catch (eS) { shield = null; }
    if (shield == null || shield == -1 || !shield.isItemType(::Const.Items.ItemType.Shield))
        return 0;
    try
    {
        if (shield.getCondition() <= 0)
            return 0;
    }
    catch (eC) {}
    local props = _target.getCurrentProperties();
    local isSpec = props != null && props.IsSpecializedInShields;
    local baseDef = 0;
    try { baseDef = shield.getMeleeDefenseBonus(); }
    catch (eB)
    {
        try { baseDef = ::Math.floor(shield.getMeleeDefense() * (isSpec ? 1.25 : 1.0)); }
        catch (eB2) { baseDef = 0; }
    }
    if (baseDef < 0)
        baseDef = 0;
    if (baseDef > 0 && _target.getSkills().hasSkill("effects.rf_hooked_shield"))
        baseDef = ::Math.max(0, baseDef - ::Math.floor(baseDef * 0.75));
    local skillIgnoresShield = false;
    if (_skill != null)
    {
        try { skillIgnoresShield = !_skill.m.IsShieldRelevant; } catch (eIR) { skillIgnoresShield = false; }
    }
    local total = skillIgnoresShield ? 0 : baseDef;
    local sw = _target.getSkills().getSkillByID("effects.shieldwall");
    if (sw != null)
    {
        local skillIgnoresSW = false;
        if (_skill != null)
        {
            try
            {
                local it = _skill.getItem();
                if (it != null && !::MSU.isNull(it) && it.getItemProperty() == ::Const.Items.Property.IgnoresShieldwall)
                    skillIgnoresSW = true;
            }
            catch (eISW) {}
        }
        if (!skillIgnoresSW)
        {
            local swDef = 0;
            try
            {
                local probe = ::Const.CharacterProperties.getClone();
                probe.IsSpecializedInShields = isSpec;
                probe.MeleeDefense = 0;
                sw.onUpdate(probe);
                swDef = ::Math.max(0, probe.MeleeDefense);
            }
            catch (eSW)
            {
                local adj = 0;
                try { adj = sw.getBonus(); } catch (eSW2) { adj = 0; }
                swDef = ::Math.floor(baseDef + adj);
            }
            total += swDef;
        }
    }
    return total.tointeger();
};

M.getPincerBonus <- function( _tier, _target = null, _skill = null )
{
    local t = typeof _tier == "integer" ? _tier : (_tier ? 1 : 0);
    if (t < 0) t = 0;
    else if (t > 2) t = 2;
    local rule = this.PincerRules[t];
    local shieldDef = (t > 0 && _target != null) ? this.getTargetShieldDefense(_target, _skill) : 0;
    local shieldBypass = (t > 0 && shieldDef > 0) ? this.floor(shieldDef * rule.ShieldIgnorePct * 0.01).tointeger() : 0;
    return {
        Tier = rule.Tier,
        Label = rule.Label,
        Hit = rule.Hit,
        RamMult = rule.RamMult,
        ShieldIgnorePct = rule.ShieldIgnorePct,
        ShieldDef = shieldDef,
        ShieldBypass = shieldBypass,
        Morale = rule.Morale,
        MoraleHooves = rule.MoraleHooves
    };
};

// 友方步兵与友方骑兵均计入牵制者（须存活、施加控制区、未眩晕/溃逃且高度差 <= 1）
M.canPin <- function( _ally, _target )
{
    return _ally.isAlive() && !_ally.isDying() && _ally.isPlacedOnMap() && _ally.isExertingZoneOfControl()
        && _ally.getMoraleState() != ::Const.MoraleState.Fleeing && !_ally.getCurrentProperties().IsStunned
        && _ally.getTile().getDistanceTo(_target.getTile()) == 1 && ::Math.abs(_ally.getTile().Level - _target.getTile().Level) <= 1;
};

// 冲锋发起前已经牵制住目标的友方单位（步兵与骑兵均计入）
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

// 取所有合法牵制友军的最大夹角：gap == 2 -> 1 (120° 侧背)，gap == 3 -> 2 (180° 正背)，不叠加
M.getPincerTier <- function( _walkers, _target, _landing )
{
    local id = _target.getID();
    if (id in this.Battle.PincerRounds && this.Battle.PincerRounds[id] == ::Time.getRound())
        return 0;
    local tile = _target.getTile(), mine = tile.getDirectionTo(_landing), best = 0;
    foreach (walker in _walkers)
    {
        if (::MSU.isNull(walker) || !this.canPin(walker, _target))
            continue;
        local rawGap = ::Math.abs(tile.getDirectionTo(walker.getTile()) - mine);
        local gap = ::Math.min(rawGap, 6 - rawGap);
        if (gap > best)
            best = gap;
    }
    return best >= 3 ? 2 : (best == 2 ? 1 : 0);
};

M.isPincer <- function( _walkers, _target, _landing )
{
    return this.getPincerTier(_walkers, _target, _landing) > 0;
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
        if (other.getID() != _charger.getID() && other.isAlive() && !other.isDying() && !other.isAlliedWith(_defender)
            && (!("Flight" in S) || !S.Flight.isEnabled() || S.Flight.sameLayer(_defender, other)))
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

M.isDiveCharge <- function( _charge )
{
    return _charge != null && ("ChargeMode" in _charge) && _charge.ChargeMode == "dive";
};

M.startCharge <- function( _skill, _rider, _plan )
{
    local state = this.getState(_rider), round = ::Time.getRound();
    local atkSk = this.getChargeAttack(_rider);
    local paidRiderFat = _skill != null ? _skill.getFatigueCost() : 0;
    local paidWeaponFat = atkSk != null ? ::Math.min(paidRiderFat, atkSk.getFatigueCost()) : 0;
    local charge = {
        Skill = _skill, Container = _rider.getSkills(), Rider = _rider, State = state, Target = _plan.Target, TargetID = _plan.Target.getID(), Plan = _plan,
        ChargeMode = "ChargeMode" in _plan ? _plan.ChargeMode : "ground",
        Tiles = [_rider.getTile()], Stops = [], Next = 0, Phase = "move",
        Walkers = this.getPincerWalkers(_rider, _plan.Target), WheelBonus = this.hasWheelBonus(state),
        Pincer = false, PincerTier = 0, Reacted = {}, Braced = false, Repelled = false,
        WeaponRolled = false, WeaponHit = false, WasStaggered = false, DeathCharge = false, DeathRide = false,
        Blocked = false, Control = null, Killed = false, Ram = null, Trample = 0,
        LanceWearApplied = false,
        PaidAP = _rider.getActionPoints(),
        StartMountFat = state.MountFat,
        StartRange = this.chargeRange(state, _rider),
        PaidRiderFat = paidRiderFat,
        PaidWeaponFat = paidWeaponFat
    };
    this.addMountFatigue(_rider, this.getChargeMountFatigue(_rider, false));
    foreach (tile in _plan.Path)
        charge.Tiles.push(tile);
    // 停留点：转向处、敌方控制区内的格子、落点。Tiles 的下标比 Path 多 1
    local last = charge.Tiles.len() - 1, crossesZones = !state.Family.Charge.IgnoreZoneOfControl;
    // Compute before emitting charge.start and requesting the first teleport. An occupied
    // intermediate tile can be crossed on the other layer but is never a legal stop.
    if (charge.ChargeMode == "ground")
        for (local i = 1; i < last; ++i)
        {
            local tile = charge.Tiles[i];
            if (!tile.IsOccupiedByActor && (i == _plan.TurnAt || crossesZones && tile.getZoneOfControlCountOtherThan(_rider.getAlliedFactions()) > 0))
                charge.Stops.push(i);
        }
    charge.Stops.push(last);

    state.ChargeRound = round;
    state.WheelUntil = null;
    state.Turn.Charged = true;
    state.Locked = false;
    state.Exposed = true;
    this.spendFirstSkill(_rider);
    this.Battle.Charge = charge;
    if (!state.Temporary && _rider.isAlliedWithPlayer() && !("FH" in S && "inContest" in S.FH && S.FH.inContest()))
    {
        this.rememberRider(state.Record,_rider);
        state.Record.Charges <- ("Charges" in state.Record?state.Record.Charges:0)+1;
        charge.Career <- state.Record;
    }
    charge.Container.setBusy(true);
    this.emit("charge.start", { Charge = charge });
    this.log(_rider, "策马冲向" + ::Const.UI.getColorizedEntityName(_plan.Target));
    this.spawnChargeDust(charge);
    this.moveCharge(charge);
    return true;
};

M.spawnChargeDust <- function( _charge )
{
    if ("ChargeMode" in _charge && _charge.ChargeMode != "ground")
        return;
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
    this.Traits.arrival(_charge,index);
    local stride = "soulStride" in S ? S.soulStride(rider) : null;
    if (stride != null)
    {
        local before = stride.stride();
        local after = stride.stride(index - (_charge.Next == 0 ? 0 : _charge.Stops[_charge.Next - 1]));
        if (before == 0 && after > 0 && _charge.PaidRiderFat > 0)
        {
            local saved = ::Math.round(_charge.PaidRiderFat * 0.2).tointeger();
            rider.setFatigue(::Math.max(0, rider.getFatigue() - saved));
            _charge.PaidRiderFat -= saved;
            _charge.PaidWeaponFat = ::Math.round(_charge.PaidWeaponFat * 0.8).tointeger();
        }
    }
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
            if (isHit && !rules.IgnorePushback && !S.Flight.resistsWallRepel(rider, "ChargeMode" in _charge ? _charge.ChargeMode : "ground"))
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
    _charge.PincerTier = _charge.Braced ? 0 : this.getPincerTier(_charge.Walkers, target, rider.getTile());
    _charge.Pincer = _charge.PincerTier > 0;
    if (_charge.PincerTier > 0)
        this.Battle.PincerRounds[target.getID()] <- ::Time.getRound();
    local input = this.ramInput(rider, _charge.State, plan.Distance, plan.Turned, plan.Startled, _charge.PincerTier, target);
    // A diver has already landed, so its current range is no longer the
    // denominator used to scale the starting run's mass and speed.
    if ("ChargeMode" in _charge)
        input.ChargeMode <- _charge.ChargeMode;
    if ("StartRange" in _charge && _charge.ChargeMode != "ground")
        input.Range = _charge.StartRange;
    input.WheelBonus = _charge.WheelBonus;
    input.Braced = _charge.Braced;
    _charge.Ram = this.ram(input);
    _charge.Phase = "ram";
    _charge.WasStaggered = target.getSkills().hasSkill("effects.staggered");
    this.emit("charge.ram", { Charge = _charge });
    if (_charge.Ram.Total > 0)
    {
        ::Tactical.getShaker().shake(target, rider.getTile(), 3);
        local pDesc = _charge.Ram.PincerTier > 0 ? ("，" + this.PincerRules[_charge.Ram.PincerTier].Label + " +" + (_charge.Ram.PincerTier == 2 ? "50%" : "25%")) : "";
        this.log(rider, "冲撞" + ::Const.UI.getColorizedEntityName(target) + "，造成 [b]" + _charge.Ram.Total + "[/b] 点冲击（距离 " + _charge.Ram.Distance + "、坐骑 " + _charge.Ram.Tier + "、质量 " + _charge.Ram.Weight + "、冲速 " + _charge.Ram.Speed + (_charge.Ram.MassModPct >= 0 ? "" : "，" + this.collisionText(_charge.Ram.MassModPct)) + pDesc + "）");
        local hit = this.makeHit(_charge.Ram.Total, 0.2);
        hit.FH_Ram <- true;
        hit.FH_HolyRam <- (_charge.State.Mount.ID=="unicorn" && !this.isDiveCharge(_charge)) ||
            (_charge.State.Mount.ID=="sanctum_gryphon" && this.isDiveCharge(_charge));
        this.Traits.impact(_charge,hit);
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
        // 冲撞已计入负重，钢铁重压的蓄势伤害不再叠加
        juggernaut.m.IsCharged = false;
        juggernaut.m.IsChargeAttack = false;
    }
    local ride = rider.getSkills().getSkillByID("perk.pale_sb_death_ride"), rideReady = ride != null && !ride.m.Used;
    _charge.Phase = "weapon";
    // Preserve PincerTier already locked when entering ramCharge (do not re-check against PincerRounds).
    if (_charge.Ram == null && !_charge.Pincer)
    {
        _charge.PincerTier = this.getPincerTier(_charge.Walkers, target, rider.getTile());
        _charge.Pincer = _charge.PincerTier > 0;
    }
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
    local groundFlyer = (!("ChargeMode" in _charge) || _charge.ChargeMode == "ground") && S.Flight.isFlyingMount(state.Mount.ID);
    local alive = function() { return !::MSU.isNull(target) && target.isAlive() && !target.isDying() && target.isPlacedOnMap(); };
    local mainWep = this.getMainhandMelee(rider);
    if (this.isLance(mainWep))
    {
        this.applyLanceChargeWear(rider, mainWep);
        local isNether = false;
        try { isNether = mainWep.m.IsPaleNetherLance == true; } catch (eNL) { isNether = false; }
        if (isNether && alive())
            target.getSkills().add(::new("scripts/skills/effects/rf_grave_chill_effect"));
    }

    if (alive())
    {
        local skills = target.getSkills();
        if (!groundFlyer && rules.Stagger)
            skills.add(::new("scripts/skills/effects/staggered_effect"));
        if (!groundFlyer && rules.Chill)
            skills.add(::new("scripts/skills/effects/rf_grave_chill_effect"));
        if (rules.Bleed && !target.getCurrentProperties().IsImmuneToBleeding)
        {
            local bleed = ::new("scripts/skills/effects/pale_mounted_bleed_effect");
            bleed.m.Damage = this.WolfBleed[tier];
            skills.add(bleed);
        }
        if (!groundFlyer && rules.Push > 0)
        {
            if (state.Family.ID=="mammoth") S.FH.mammothPush(rider,target,_charge.Skill,_charge);
            else push = this.planChargePush(_charge, rules.Push);
        }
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
    }
    // Rider-side hit effects also apply on a lethal weapon strike.
    this.emit("charge.hit", { Charge = _charge });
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
    local fall = ("Flight" in S && S.Flight.isAirborne(target)) ? 0
        : ::Math.max(0, ::Math.abs(_tile.Level - target.getTile().Level) - 1) * ::Const.Combat.FallingDamage, skill = _charge.Skill;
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

// 背冲士气：120° −10（含铁蹄 −18），180° −15（含铁蹄 −22）；无背冲时铁蹄/亡骑冲阵 −10；邻敌仅铁蹄 −10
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
        local pTier = ("PincerTier" in _charge) ? _charge.PincerTier : (_charge.Pincer ? 1 : 0);
        if (pTier > 0)
        {
            local rule = this.PincerRules[pTier];
            local pen = isHooves ? rule.MoraleHooves : rule.Morale;
            queue.push([target, pen, isHooves]);
        }
        else if (isHooves || _charge.DeathRide)
            queue.push([target, -10, isHooves]);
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
    if ("FH_Moving" in _charge && _charge.FH_Moving && ::Tactical.getNavigator().IsTravelling)
    {
        this.scheduleCharge(_charge, this.ChargeDelay.Finish, "endCharge");
        return;
    }
    _charge.Phase = "end";
    local rider = _charge.Rider, target = _charge.Target;
    // If the charge was aborted/repelled or ram-killed before the weapon swing occurred,
    // refund only the unswung weapon-1 fatigue (base rider charge exertion and mount gallop fatigue stay spent).
    local refundFat = "PaidWeaponFat" in _charge ? _charge.PaidWeaponFat : ("PaidRiderFat" in _charge ? _charge.PaidRiderFat : 0);
    if (!_charge.WeaponRolled && refundFat > 0 && !::MSU.isNull(rider) && rider.isAlive() && !rider.isDying())
    {
        // 技能报价里已经乘过 FatigueEffectMult，扣多少退多少
        rider.setFatigue(::Math.max(0, rider.getFatigue() - refundFat));
    }
    _charge.Killed = ::MSU.isNull(target) || !target.isAlive() || target.isDying();
    if ("Career" in _charge && _charge.ChargeMode=="dive" && _charge.Killed && (_charge.Ram!=null || _charge.WeaponHit))
    {
        local rec=_charge.Career;
        rec.DiveKills <- ("DiveKills" in rec?rec.DiveKills:0)+1;
        delete _charge.Career;
    }
    // 任何一段致死都算实体冲锋击杀，只发一次；与同次击杀的其他返还取高
    if (_charge.Killed && _charge.Ram != null && this.isChargerFit(_charge) && this.hasPerk(rider, "Trample"))
    {
        local gained = ::Math.max(0, rider.getActionPoints() - _charge.PaidAP);
        if (gained < 2)
            rider.setActionPoints(::Math.min(rider.getActionPointsMax(), rider.getActionPoints() + 2 - gained));
        this.log(rider, "踏过倒下的敌人，重整冲势");
    }
    if ("soulStride" in S && !::MSU.isNull(rider) && (_charge.Ram != null || _charge.WeaponRolled))
    {
        local stride = S.soulStride(rider);
        if (stride != null) stride.m.StrideSteps = 0;
    }
    this.Traits.finishCharge(_charge);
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

// Pure read-only authoritative weapon-phase hitchance at _plan.Landing (zero map mutation, zero RNG).
// Shared by pale_mounted_charge.getHitchance / MV_getHitchance (right native tooltip) and mounts_ui.nut (left HUD).
M.getChargeWeaponHitchance <- function( _actor, _targetEntity, _plan = null )
{
    if (_actor == null || ::MSU.isNull(_actor) || _targetEntity == null || ::MSU.isNull(_targetEntity) || !_targetEntity.isAttackable())
        return 0;
    if (_actor instanceof ::WeakTableRef) _actor = _actor.get();
    if (_targetEntity instanceof ::WeakTableRef) _targetEntity = _targetEntity.get();

    local attack = this.getChargeAttack(_actor);
    if (attack == null)
        return 0;

    local prevPreview = this.IsPreviewingCharge;
    this.IsPreviewingCharge = true;
    local propsUse = null, propsDef = null;
    try
    {
        propsUse = _actor.getSkills().buildPropertiesForUse(attack, _targetEntity);
        propsDef = _targetEntity.getSkills().buildPropertiesForDefense(_actor, attack);
    }
    catch (eP)
    {
        this.IsPreviewingCharge = prevPreview;
        return 0;
    }
    this.IsPreviewingCharge = prevPreview;

    // 1. Capture any Reforged Reach MeleeSkill bonus applied at origin so we can recompute exact Reach at Landing.
    local rfReach = _actor.getSkills().getSkillByID("special.rf_reach");
    local originReachBonus = 0;
    if (rfReach != null)
    {
        try { originReachBonus = rfReach.m.CurrBonus; } catch (eR1) { originReachBonus = 0; }
    }

    local state = this.getState(_actor);
    local landing = (_plan != null && "Landing" in _plan && _plan.Landing != null) ? _plan.Landing : null;
    local originTile = _actor.isPlacedOnMap() ? _actor.getTile() : null;
    local targetTile = _targetEntity.isPlacedOnMap() ? _targetEntity.getTile() : null;

    if (landing != null && targetTile != null)
    {
        // 1a. Adjust attacker Reach from origin-tile mount reach to landing-tile mount reach (bog + startled + ignoresMountReach).
        if (state != null && state.Riding && !attack.isRanged())
        {
            local ignores = this.ignoresMountReach(attack, _actor, _targetEntity);
            local originMountReach = ignores ? 0 : this.getMountedBonus(_actor).Reach;
            local hostilesAtLanding = this.countHostilesAround(_actor, landing);
            local bogAtLanding = this.bog(state.Family.Reach, hostilesAtLanding, state.Mount.BogTolerance, this.hasPerk(_actor, "Combat"),state.Record);
            local startled = ("Startled" in _plan) && _plan.Startled;
            local landingMountReach = ignores ? 0 : ::Math.max(0, bogAtLanding.Reach - (startled && bogAtLanding.Reach > 0 ? 1 : 0));
            propsUse.Reach += (landingMountReach - originMountReach);
        }

        // 1b. Recompute Reforged Reach MeleeSkill modifier at Landing (distance 1 => guaranteed line-of-sight).
        if (rfReach != null && !attack.isRanged())
        {
            propsUse.MeleeSkill -= originReachBonus;
            local userAffected = false;
            local targetAffected = false;
            try { userAffected = propsUse.IsAffectedByReach; } catch (eR2) { userAffected = false; }
            try { targetAffected = propsDef.IsAffectedByReach; } catch (eR3) { targetAffected = false; }
            if (userAffected && targetAffected)
            {
                local diff = propsUse.getReach() - propsDef.getReach();
                if (diff > 0)
                {
                    local defIgnore = 0;
                    try { defIgnore = propsDef.DefensiveReachIgnore; } catch (eR4) { defIgnore = 0; }
                    diff = ::Math.max(0, diff - defIgnore);
                }
                else if (diff < 0)
                {
                    local hitAlready = false;
                    try { hitAlready = rfReach.m.HitEnemies.find(_targetEntity.getID()) != null; } catch (eR5) { hitAlready = false; }
                    if (hitAlready)
                        diff = 0;
                    local offIgnore = 0;
                    try { offIgnore = propsUse.OffensiveReachIgnore; } catch (eR6) { offIgnore = 0; }
                    diff = ::Math.min(0, diff + offIgnore);
                }
                if (diff != 0)
                {
                    local perReach = 5;
                    try { perReach = ::Reforged.Reach.BonusPerReach; } catch (eR7) { perReach = 5; }
                    local bonus = 0;
                    local absDiff = ::Math.abs(diff);
                    for (local i = 0; i < absDiff; ++i)
                        bonus += ::Math.max(1, perReach - i);
                    local advBonus = 0;
                    if (diff > 0)
                    {
                        try { advBonus = propsUse.BonusPerReachAdvantage; } catch (eR8) { advBonus = 0; }
                        propsUse.MeleeSkill += bonus + diff * advBonus;
                    }
                    else
                    {
                        try { advBonus = propsDef.BonusPerReachAdvantage; } catch (eR9) { advBonus = 0; }
                        propsUse.MeleeSkill += -bonus + diff * advBonus;
                    }
                }
            }
        }

        // 2. Rear-charge / Pincer hit bonus (+5/+10) + shield/shieldwall MDef bypass (25%/50%) during preview.
        local pTier = ("PincerTier" in _plan) ? _plan.PincerTier : ((("Pincer" in _plan) && _plan.Pincer) ? 1 : 0);
        if (pTier > 0 && (this.Battle == null || this.Battle.Charge == null))
        {
            local pInfo = this.getPincerBonus(pTier, _targetEntity, attack);
            this.addHitChance(propsUse, pInfo.Hit + pInfo.ShieldBypass);
        }

        // 3. Elevation difference compensation: Landing.Level vs Origin.Level relative to Target.Level.
        local rawHitDelta = 0.0;
        if (originTile != null)
        {
            local origDiff = targetTile.Level - originTile.Level;
            local landDiff = targetTile.Level - landing.Level;
            local origLvlBonus = origDiff < 0 ? ::Const.Combat.LevelDifferenceToHitBonus : (::Const.Combat.LevelDifferenceToHitMalus * origDiff);
            local landLvlBonus = landDiff < 0 ? ::Const.Combat.LevelDifferenceToHitBonus : (::Const.Combat.LevelDifferenceToHitMalus * landDiff);
            rawHitDelta += (landLvlBonus - origLvlBonus);
        }

        // 4. Surround compensation: landing at distance 1 adds rider as an adjacent ZoC attacker if not already counted.
        if (!attack.isRanged() && originTile != null && originTile.getDistanceTo(targetTile) > 1 && _actor.hasZoneOfControl() && !_actor.isNonCombatant())
        {
            local alreadyCounted = (originTile.getDistanceTo(targetTile) == 2 && _actor.getSkills().hasSkill("perk.rf_long_reach"));
            local immuneSurr = false;
            try { immuneSurr = propsDef.IsImmuneToSurrounding; } catch (eS0) { immuneSurr = false; }
            if (!alreadyCounted && !immuneSurr)
            {
                local curSurr = 0;
                try { curSurr = _targetEntity.getSurroundedCount(); } catch (eS1) { curSurr = 0; }
                local deltaSurr = 0;
                if (curSurr > 0)
                {
                    deltaSurr = 1;
                }
                else
                {
                    local startAt = 0;
                    try { startAt = _targetEntity.getCurrentProperties().StartSurroundCountAt; } catch (eS2) { startAt = 0; }
                    local adjOther = 0;
                    local countedIDs = {};
                    for (local d = 0; d < 6; ++d)
                    {
                        if (!targetTile.hasNextTile(d))
                            continue;
                        local nt = targetTile.getNextTile(d);
                        if (!nt.IsOccupiedByActor || ::Math.abs(nt.Level - targetTile.Level) > 1)
                            continue;
                        local occ = nt.getEntity();
                        if (occ.getID() != _actor.getID() && occ.isAlive() && !occ.isDying() && !occ.isAlliedWith(_targetEntity) && occ.hasZoneOfControl() && !occ.isNonCombatant())
                        {
                            countedIDs[occ.getID()] <- true;
                            ++adjOther;
                        }
                    }
                    // Include Reforged dist-2 rf_long_reach surrounders (read-only, matching Reforged actor.getSurroundedCount).
                    try
                    {
                        foreach (lrEnemy in ::Tactical.Entities.getHostileActors(_targetEntity.getFaction(), targetTile, 2, true))
                        {
                            if (lrEnemy.getID() == _actor.getID() || (lrEnemy.getID() in countedIDs))
                                continue;
                            if (!lrEnemy.hasZoneOfControl() || lrEnemy.isNonCombatant() || !lrEnemy.getTile().hasLineOfSightTo(targetTile, lrEnemy.getCurrentProperties().getVision()))
                                continue;
                            local lrPerk = lrEnemy.getSkills().getSkillByID("perk.rf_long_reach");
                            if (lrPerk == null || !lrPerk.isEnabled())
                                continue;
                            foreach (lrSkill in lrEnemy.getSkills().getAllSkillsOfType(::Const.SkillType.Active))
                            {
                                if (lrPerk.isSkillValid(lrSkill) && lrSkill.verifyTargetAndRange(targetTile, lrEnemy.getTile()))
                                {
                                    ++adjOther;
                                    break;
                                }
                            }
                        }
                    }
                    catch (eLR) {}
                    local newSurr = ::Math.max(0, (adjOther + 1) - 1 - startAt);
                    deltaSurr = ::Math.max(0, newSurr - curSurr);
                }
                if (deltaSurr > 0)
                {
                    local sBonus = 5.0;
                    local sMult = 1.0;
                    local sDef = 0.0;
                    try { sBonus = propsUse.SurroundedBonus * 1.0; } catch (eS3) {}
                    try { sMult = propsUse.SurroundedBonusMult * 1.0; } catch (eS4) {}
                    try { sDef = propsDef.SurroundedDefense * 1.0; } catch (eS5) {}
                    local perStack = sBonus * sMult - sDef;
                    if (perStack > 0.0)
                        rawHitDelta += deltaSurr * perStack;
                }
            }
        }

        // Apply elevation + surround additive delta directly before MV_getHitchance multipliers & [5, 95] clamping.
        if (rawHitDelta != 0.0)
        {
            local skillMult = attack.isRanged() ? propsUse.RangedSkillMult : propsUse.MeleeSkillMult;
            if (skillMult > 0.0)
            {
                if (attack.isRanged())
                    propsUse.RangedSkill += rawHitDelta / skillMult;
                else
                    propsUse.MeleeSkill += rawHitDelta / skillMult;
            }
        }
    }

    local usesHit = true;
    try { usesHit = attack.isUsingHitchance(); } catch (eUH) { usesHit = true; }
    if (!usesHit)
        return 100;

    local hit = 0;
    try
    {
        hit = attack.MV_getHitchance(_targetEntity, true, propsUse, propsDef);
    }
    catch (eH)
    {
        try { hit = attack.getHitchance(_targetEntity); } catch (eH2) { hit = 0; }
    }
    local minHit = 5, maxHit = 95;
    try { minHit = ::Const.Combat.MV_HitChanceMin; } catch (eMin) { minHit = 5; }
    try { maxHit = ::Const.Combat.MV_HitChanceMax; } catch (eMax) { maxHit = 95; }
    return ::Math.max(minHit, ::Math.min(maxHit, ::Math.floor(hit).tointeger()));
};
