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
F.groundValue <- function(t)
{
    if (!t.isPlacedOnMap() || S.Flight.isAirborne(t) || t.getCurrentProperties().IsImmuneToFire || !this.canIgnite(t.getTile())) return 0.0;
    local sheet=::Elemental.sheet(t);
    if (sheet.Immune[2]) return 0.0;
    local raw=this.Burn*(100-::Elemental.percent(sheet,2,0,true))*0.01;
    local wear=::Math.minf(t.getArmor(::Const.BodyPart.Body),this.Burn);
    return (raw*0.1+::Math.maxf(0.0,raw*0.9-wear)+wear*this.ArmorWorth)*(t.getCurrentProperties().IsRooted?1.35:1.0);
};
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
            local part = M.shareOf(state.Family.ID, state.Rider, state.Record.Mount,state.Record) * 0.01, scorch = this.Burn * burns * part * mult;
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
            if (::Elemental.enabled() && target!=null && _skill.isAttack() && _skill.getContainer()!=null)
            {
                local source=_skill.getContainer().getActor(), exp=_skill.getExpectedDamage(target);
                local hp=exp.HitpointDamage+exp.DirectDamage, armor=exp.ArmorDamage;
                local v=::Elemental.scoreBlow(source,target,_skill,hp,armor), prior=::Math.maxf(8.0,::Math.minf(hp,target.getHitpoints())+armor*0.35);
                local actual=::Elemental.previewValue(v,target);
                if (_skill.getID()==F.ArrowID) actual+=F.groundValue(target);
                if (actual==0 && _skill.getID() in ::Elemental.Conversion) return 0.0;
                score*=::Math.maxf(0.25,::Math.minf(2.5,actual/prior));
            }
            else if (target != null && F.isFireSkill(_skill)) score *= F.getRatio(_skill, target);
        }
        catch (e) { ::logError("[亡灵主宰·火焰AI] 估值失败：" + e); }
        return score;
    };
});

// 原版弓手挑人时没把目标自己的估值算进去：只看有没有旁人挨着，打平就固定射最先发现的那个，
// 所以上面抬高的评分只影响用哪种箭，不影响射谁。带燃烧箭的弓手另比一次，换个人点火明显更值才换。
F.SwitchGain <- 1.25;
S.Mod.hook("scripts/ai/tactical/behaviors/ai_attack_bow", function(q)
{
    q.selectBestTargetAndSkill = @(__original) function( _entity, _targets, _skills )
    {
        local score = __original(_entity, _targets, _skills), fire = null;
        foreach (skill in _skills)
            if (skill.getID() == F.ArrowID)
                fire = skill;
        if (fire == null || score <= 0.0 || _targets.len() < 2 || this.m.TargetTile == null || this.m.SelectedSkill == null)
            return score;

        local tile = this.m.TargetTile, shot = this.m.SelectedSkill, best = null, bestScore = 0.0;
        try
        {
            // 逐个目标单独交给原版算，命中率、射程、视线、旁边有自己人都已算在它的估值里
            local top = score * F.SwitchGain;
            foreach (target in _targets)
            {
                this.m.TargetTile = null;
                local value = __original(_entity, [target], [fire]);
                if (value <= 0.0 || this.m.TargetTile == null)
                    continue;
                local gain = this.m.TargetTile.ID == tile.ID ? value * F.SwitchGain : value;   // 原来的目标自己不必过门槛
                if (gain > top)
                {
                    top = gain;
                    best = this.m.TargetTile;
                    bestScore = value;
                }
            }
        }
        catch (e)
        {
            ::logError("[亡灵主宰·火焰AI] 弓手选目标失败：" + e);
            best = null;
        }
        if (best == null || best.ID == tile.ID)
        {
            this.m.TargetTile = tile;
            this.m.SelectedSkill = shot;
            return score;
        }
        this.m.TargetTile = best;
        this.m.SelectedSkill = fire;
        return ::Math.maxf(score, bestScore);
    };
});

// 骑射手按整回合收益挑射法，用的是这份伤害预估
local getSkillHurt = AI.getSkillHurt;
AI.getSkillHurt = function( _skill, _foe )
{
    local blow = getSkillHurt.call(this, _skill, _foe);
    try
    {
        if (::Elemental.enabled())
        {
            if (_skill.getID()==F.ArrowID) blow.Damage+=F.groundValue(_foe);
        }
        else if (F.isFireSkill(_skill))
            blow.Damage = ::Math.maxf(1.0, blow.Damage + F.estimate(_skill, _foe).Extra);
    }
    catch (e) { ::logError("[亡灵主宰·火焰AI] 骑射估值失败：" + e); }
    return blow;
};

// ───────────────────────── Day 100+ Enemy Mid/High-Tier Archer Flaming Arrows ─────────────────────────
// Grants perk.rf_flaming_arrows to eligible mid/high-tier bow-wielding enemy archers starting at Day 100.
// High-tier archers that already receive flaming arrows natively (master_archer, mercenary_ranged,
// bounty_hunter_ranged, rr_nomad_desert_hawk, rr_skeleton_archer, rr_skeleton_ash) are left untouched;
// low-tier subclasses (bandit_marksman_low, goblin_ambusher_low) and crossbow rolls are strictly excluded.
F.LateFireArrowDay <- 100;
F.LateFireArrowDayOverride <- null;
F.LateFireArrowRollOverride <- null;
F.LateFireArrowUnits <- {};
F.LateFireArrowUnits["scripts/entity/tactical/enemies/rf_bandit_sharpshooter"] <- { Chance = 100, ChampChance = 100, MinDay = 100 };
F.LateFireArrowUnits["scripts/entity/tactical/enemies/bandit_marksman"]        <- { Chance = 60,  ChampChance = 100, MinDay = 100 };
F.LateFireArrowUnits["scripts/entity/tactical/humans/nomad_archer"]            <- { Chance = 60,  ChampChance = 100, MinDay = 100 };
F.LateFireArrowUnits["scripts/entity/tactical/enemies/goblin_ambusher"]        <- { Chance = 40,  ChampChance = 100, MinDay = 100 };

F.getWorldDays <- function()
{
    if (this.LateFireArrowDayOverride != null)
        return this.LateFireArrowDayOverride;
    try
    {
        if ("World" in ::getroottable() && ::World != null && ::World.getTime() != null)
            return ::World.getTime().Days;
    }
    catch (e) {}
    return 0;
};

F.maybeGrantLateFlamingArrows <- function( _actor, _forceChamp = false )
{
    if (_actor == null || ::MSU.isNull(_actor))
        return false;

    // Exact class check prevents low-tier subclasses (bandit_marksman_low, goblin_ambusher_low) from inheriting the grant.
    local clsPath = "";
    try { clsPath = ::IO.scriptFilenameByHash(_actor.ClassNameHash); } catch (e) { clsPath = ""; }
    if (!(clsPath in this.LateFireArrowUnits))
        return false;

    local cfg = this.LateFireArrowUnits[clsPath];
    if (this.getWorldDays() < cfg.MinDay)
        return false;

    local skills = _actor.getSkills();
    if (skills == null || skills.hasSkill("perk.rf_flaming_arrows"))
        return false;

    local main = null;
    try { main = _actor.getMainhandItem(); } catch (e2) { main = null; }
    if (main == null || main == -1 || !main.isItemType(::Const.Items.ItemType.Weapon) || !main.isWeaponType(::Const.Items.WeaponType.Bow))
        return false;

    local isChamp = _forceChamp;
    if (!isChamp)
    {
        try
        {
            if (skills.hasSkill("racial.champion") || _actor.m.IsMiniboss == true)
                isChamp = true;
        }
        catch (e3) {}
    }

    local chance = isChamp ? cfg.ChampChance : cfg.Chance;
    local roll = this.LateFireArrowRollOverride != null ? this.LateFireArrowRollOverride : ::Math.rand(1, 100);
    if (roll > chance)
        return false;

    try
    {
        skills.add(::new("scripts/skills/perks/perk_rf_flaming_arrows"));
        return true;
    }
    catch (e4) { ::logWarning("[亡灵主宰·火焰AI] 赋予燃烧箭失败 (" + clsPath + "): " + e4); }
    return false;
};

foreach (scriptPath, _ in F.LateFireArrowUnits)
{
    S.Mod.hook(scriptPath, function(q)
    {
        q.assignRandomEquipment = @(__original) function()
        {
            local ret = __original();
            F.maybeGrantLateFlamingArrows(this, false);
            return ret;
        };
        q.makeMiniboss = @(__original) function()
        {
            local ret = __original();
            if (ret)
                F.maybeGrantLateFlamingArrows(this, true);
            return ret;
        };
    });
}
