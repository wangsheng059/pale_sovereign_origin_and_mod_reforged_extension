// 火焰攻击的 AI 估值，步行射手、骑射手和火器共用。
// 重铸把燃烧箭放进了弓手 AI 的可选招式，但原版估值只算箭本身的伤害：命中时当场烧一次、站在火里回合结束再烧一次、
// 畏火或抗火的种族倍率、亡灵坐骑吃 150% 火伤、蛛魔每吃一次火多掉 5 点耐久，全都看不见。这里把它们折成同一种伤害，按比例抬高或压低原评分。
local S = ::PaleSovereign, M = S.Mounts, AI = M.AI;

S.FireAI <- {
    ArrowID = "actives.rf_flaming_arrows",
    Burn = 22.5,            // 地格火焰每次 15–30
    ArmorWorth = 0.35,      // 与 AI.getSkillHurt 相同：1 点护甲折 0.35 点生命
    StayEngaged = 0.75,     // 目标被缠住时，回合结束仍站在火里的机会
    StayFree = 0.35,
    SpiderLoss = 5,         // mounts_content.nut：蛛魔每吃一次火额外掉的耐久
    DurabilityWorth = 1.2,
    DismountWorth = 30.0,
    MinRatio = 0.35,
    MaxRatio = 2.4
};
local F = S.FireAI;

// 种族对燃烧伤害的倍率。直接问种族技能，重铸改数值时不用跟着改；种族技能的受击回调只改倍率，没有副作用
F.getRacialMult <- function( _target )
{
    local props = _target.getCurrentProperties().getClone(), hit = clone ::Const.Tactical.HitInfo;
    props.DamageReceivedRegularMult = 1.0;
    props.DamageReceivedTotalMult = 1.0;
    hit.DamageType = ::Const.Damage.DamageType.Burning;
    hit.BodyPart = ::Const.BodyPart.Body;
    foreach (skill in _target.getSkills().m.Skills)
        if (!skill.isGarbage() && skill.isType(::Const.SkillType.Racial))
            skill.onBeforeDamageReceived(null, null, hit, props);
    return props.DamageReceivedRegularMult * props.DamageReceivedTotalMult;
};

F.getBurningShare <- function( _skill )
{
    local type = _skill.getDamageType();
    return type.contains(::Const.Damage.DamageType.Burning) ? type.getProbability(::Const.Damage.DamageType.Burning) : 0.0;
};

F.isFireSkill <- function( _skill )
{
    return _skill.isAttack() && (_skill.getID() == this.ArrowID || this.getBurningShare(_skill) > 0.0);
};

F.canIgnite <- function( _tile )
{
    if (_tile.Type == ::Const.Tactical.TerrainType.ShallowWater || _tile.Type == ::Const.Tactical.TerrainType.DeepWater
        || ::Tactical.Entities.getNonFlammableTileSubtypes().find(_tile.Subtype) != null)
        return false;
    return _tile.Properties.Effect == null || _tile.Properties.Effect.Type != "fire";
};

// 命中之后，火焰比同样一击的普通箭多出（或少掉）多少伤害。Base 是这一击本身的伤害
F.estimate <- function( _skill, _target )
{
    local expected = _skill.getExpectedDamage(_target), normal = expected.HitpointDamage + expected.DirectDamage;
    local out = { Base = ::Math.maxf(8.0, normal + expected.ArmorDamage * this.ArmorWorth), Extra = 0.0 };
    local props = _target.getCurrentProperties(), share = this.getBurningShare(_skill), racial = this.getRacialMult(_target);
    out.Extra += normal * share * (racial - 1.0);

    local burns = 0.0;
    if (_skill.getID() == this.ArrowID && !props.IsImmuneToFire)
    {
        local tile = _target.getTile();
        burns = 1.0;
        if (this.canIgnite(tile))
            burns += props.IsRooted || tile.getZoneOfControlCountOtherThan(_target.getAlliedFactions()) > 0 ? this.StayEngaged : this.StayFree;
        local raw = this.Burn * racial * props.DamageReceivedFireMult, worn = ::Math.minf(_target.getArmor(::Const.BodyPart.Body), this.Burn);
        out.Extra += burns * (raw * 0.1 + ::Math.maxf(0.0, raw * 0.9 - worn) + worn * this.ArmorWorth);
    }

    local state = M.getState(_target);
    if (state != null && state.Riding && state.Record.Dur > 0 && !props.IsImmuneToFire)
    {
        local loss = 0.0, mult = state.Mount.FireLossMult;
        if (mult > 1.0)
        {
            // 纯火焰整份 ×1.5 烧坐骑，鞍甲挡九成；带火的武器打击只多出那半份
            local part = M.shareOf(state.Family.ID, state.Rider) * 0.01, scorch = this.Burn * burns * part * mult;
            local blocked = ::Math.minf(state.Record.ArmorVal, scorch * 0.9);
            loss += scorch - blocked + normal * share * part * (mult - 1.0);
            out.Extra += blocked * this.ArmorWorth;
        }
        if (state.Family.ID == "spider")
            loss += this.SpiderLoss * (burns + (share > 0.0 ? 1.0 : 0.0));
        out.Extra += ::Math.minf(loss, state.Record.Dur) * this.DurabilityWorth;
        if (loss >= state.Record.Dur)
            out.Extra += this.DismountWorth;
    }
    return out;
};

F.getRatio <- function( _skill, _target )
{
    local fire = this.estimate(_skill, _target);
    return ::Math.maxf(this.MinRatio, ::Math.minf(this.MaxRatio, (fire.Base + fire.Extra) / fire.Base));
};

S.Mod.hook("scripts/ai/tactical/behavior", function(q)
{
    q.queryTargetValue = @(__original) function( _entity, _target, _skill = null )
    {
        local score = __original(_entity, _target, _skill);
        if (score <= 0.0 || _skill == null || _target == null)
            return score;
        try
        {
            local target = AI.unwrap(_target);
            if (target != null && F.isFireSkill(_skill))
                score *= F.getRatio(_skill, target);
        }
        catch (e) { ::logError("[亡灵主宰·火焰AI] 估值失败：" + e); }
        return score;
    };
});

// 骑射手按整回合收益挑射法，用的是这份伤害预估
local getSkillHurt = AI.getSkillHurt;
AI.getSkillHurt = function( _skill, _foe )
{
    local blow = getSkillHurt.call(this, _skill, _foe);
    try
    {
        if (F.isFireSkill(_skill))
            blow.Damage = ::Math.maxf(1.0, blow.Damage + F.estimate(_skill, _foe).Extra);
    }
    catch (e) { ::logError("[亡灵主宰·火焰AI] 骑射估值失败：" + e); }
    return blow;
};
