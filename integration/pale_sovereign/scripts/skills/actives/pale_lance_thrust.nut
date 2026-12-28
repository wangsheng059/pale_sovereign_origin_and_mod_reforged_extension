// Primary Lance active skill: 骑枪突刺 (Couched Lance Thrust).
// 4 AP / 14 Fatigue / 1-2 range mounted (1 range +1 AP on foot, heavy penalty).
// Serves as AOO and Charge weapon-stage attack: gains distance-scaled couching damage/direct/armor mult,
// slams shields for 40-60 / 50-70 / 55-75 damage on shield block, and applies Route A durability wear.
this.pale_lance_thrust <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = "actives.pale_lance_thrust";
        this.m.Name = "骑枪突刺";
        this.m.Description = "挟持骑枪向前突刺。骑乘冲锋时将奔跑动能尽数贯注枪尖；非冲锋贴身或步战时因枪身过长而显得笨重。";
        this.m.KilledString = "刺穿了";
        this.m.Icon = "skills/pale_lance_thrust.png";
        this.m.IconDisabled = "skills/pale_lance_thrust_sw.png";
        this.m.Overlay = "pale_lance_thrust";
        this.m.SoundOnUse = [
            "sounds/combat/thrust_01.wav",
            "sounds/combat/thrust_02.wav",
            "sounds/combat/thrust_03.wav"
        ];
        this.m.SoundOnHit = [
            "sounds/combat/thrust_hit_01.wav",
            "sounds/combat/thrust_hit_02.wav",
            "sounds/combat/thrust_hit_03.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.OffensiveTargeted;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = true;
        this.m.IsIgnoredAsAOO = false;
        this.m.IsWeaponSkill = true;
        this.m.InjuriesOnBody = ::Const.Injury.PiercingBody;
        this.m.InjuriesOnHead = ::Const.Injury.PiercingHead;
        this.m.DirectDamageMult = 0.25;
        this.m.ActionPointCost = 4;
        this.m.FatigueCost = 14;
        this.m.MinRange = 1;
        this.m.MaxRange = 2;
        this.m.DamageType.clear();
        this.m.DamageType.add(::Const.Damage.DamageType.Piercing);
    }

    function getRawItem()
    {
        local it = this.getItem();
        if (it == null || ::MSU.isNull(it))
            return null;
        return it instanceof ::WeakTableRef ? it.get() : it;
    }

    function isMountedRider()
    {
        local c = this.getContainer();
        if (c == null || ::MSU.isNull(c))
            return false;
        return ::PaleSovereign.Mounts.isMounted(c.getActor());
    }

    function isChargeWeaponPhase( _actor = null )
    {
        local M = ::PaleSovereign.Mounts;
        if (M.Battle == null || M.Battle.Charge == null || M.Battle.Charge.Phase != "weapon")
            return false;
        local actor = _actor;
        if (actor == null)
        {
            local c = this.getContainer();
            if (c == null || ::MSU.isNull(c))
                return false;
            actor = c.getActor();
        }
        return actor != null && ::MSU.isEqual(M.Battle.Charge.Rider, actor);
    }

    function getMaxRange()
    {
        return this.isMountedRider() ? 2 : 1;
    }

    function getActionPointCost()
    {
        local baseAP = this.skill.getActionPointCost();
        return this.isMountedRider() ? baseAP : baseAP + ::PaleSovereign.Mounts.LanceFootAPAdd;
    }

    function isUsable()
    {
        local raw = this.getRawItem();
        if (raw == null || raw.getCondition() <= 0)
            return false;
        return this.skill.isUsable();
    }

    function onAfterUpdate( _properties )
    {
        this.m.MaxRange = this.isMountedRider() ? 2 : 1;
        if (_properties.IsSpecializedInSpears)
            this.m.FatigueCostMult *= ::Const.Combat.WeaponSpecFatigueMult;
    }

    function getTooltip()
    {
        local M = ::PaleSovereign.Mounts;
        local ret = this.getDefaultTooltip();
        local raw = this.getRawItem();
        local sRange = M.getLanceShieldDamageRange(raw);
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        local wear = M.getLanceChargeWear(actor);
        local mounted = this.isMountedRider();

        if (raw != null && raw.getCondition() <= 0)
        {
            ret.push({
                id = 5,
                type = "text",
                icon = "ui/tooltips/warning.png",
                text = ::MSU.Text.colorNegative("骑枪已折断，本场战斗无法使用（请切换备用武器，战后修复）")
            });
        }
        ret.push({
            id = 6,
            type = "text",
            icon = "ui/icons/vision.png",
            text = mounted
                ? ("骑乘攻击范围 " + ::MSU.Text.colorPositive("1–2") + " 格；非冲锋贴身 1 格平刺时命中 " + ::MSU.Text.colorNegative(M.LanceCloseHitPenalty + "%") + "、伤害 " + ::MSU.Text.colorNegative("-15%"))
                : ("步战笨重：仅限 1 格、行动点 " + ::MSU.Text.colorNegative("+" + M.LanceFootAPAdd) + "、命中 " + ::MSU.Text.colorNegative(M.LanceFootHitPenalty + "%") + "、伤害 " + ::MSU.Text.colorNegative("-35%"))
        });
        ret.push({
            id = 7,
            type = "text",
            icon = "ui/icons/special.png",
            text = "冲锋武器段（夹枪冲刺）：每跑 1 格额外伤害 " + ::MSU.Text.colorPositive("+" + M.LanceChargeDmgPerTile + "%")
                + "、穿甲伤害比例 " + ::MSU.Text.colorPositive("+" + M.LanceChargeDirectPerTile + "%")
                + "、护甲伤害 " + ::MSU.Text.colorPositive("+" + M.LanceChargeArmorPerTile + "%")
        });
        ret.push({
            id = 8,
            type = "text",
            icon = "ui/icons/shield_damage.png",
            text = "冲锋被盾牌格挡时，对目标盾牌造成 " + ::MSU.Text.colorDamage(sRange[0] + "–" + sRange[1]) + " 点破坏（不无视盾防）"
        });
        ret.push({
            id = 9,
            type = "text",
            icon = "ui/icons/warning.png",
            text = "冲锋命中或撞击盾牌时，骑枪额外损耗 " + ::MSU.Text.colorNegative("" + wear) + " 点耐久"
                + (wear < M.LanceChargeWear ? "（矛精通已减半）" : "（矛精通可减半至 " + M.LanceChargeWearMastery + "）")
        });
        return ret;
    }

    function getHitFactors( _targetTile )
    {
        local ret = this.skill.getHitFactors(_targetTile);
        local M = ::PaleSovereign.Mounts;
        if (this.isChargeWeaponPhase() || M.IsPreviewingCharge)
            return ret;
        local actor = this.getContainer().getActor();
        if (!M.isMounted(actor))
        {
            ret.push({
                icon = "ui/tooltips/negative.png",
                text = ::MSU.Text.colorNegative(M.LanceFootHitPenalty + "%") + " 步战使用骑枪"
            });
        }
        else if (_targetTile != null && actor.isPlacedOnMap() && actor.getTile().getDistanceTo(_targetTile) == 1)
        {
            ret.push({
                icon = "ui/tooltips/negative.png",
                text = ::MSU.Text.colorNegative(M.LanceCloseHitPenalty + "%") + " 贴身平刺骑枪过长"
            });
        }
        return ret;
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill != this)
            return;
        local M = ::PaleSovereign.Mounts;
        local S = ::PaleSovereign;
        local actor = this.getContainer().getActor();
        local raw = this.getRawItem();

        if (this.isChargeWeaponPhase(actor))
        {
            local dist = ::Math.max(2, M.Battle.Charge.Plan.Distance);
            _properties.DamageTotalMult *= 1.0 + dist * M.LanceChargeDmgPerTile * 0.01;
            _properties.DamageDirectAdd += dist * M.LanceChargeDirectPerTile * 0.01;
            _properties.DamageArmorMult *= 1.0 + dist * M.LanceChargeArmorPerTile * 0.01;
            if (raw != null && _targetEntity != null && ("isConsecratedItem" in S) && S.isConsecratedItem(raw) && ("isUndeadTarget" in S) && S.isUndeadTarget(_targetEntity))
                _properties.DamageTotalMult *= 1.15;
            return;
        }
        if (M.IsPreviewingCharge)
            return;
        if (!M.isMounted(actor))
        {
            _properties.MeleeSkill += M.LanceFootHitPenalty;
            _properties.DamageTotalMult *= M.LanceFootDmgMult;
        }
        else if (_targetEntity != null && !::MSU.isNull(_targetEntity) && _targetEntity.isPlacedOnMap() && actor.isPlacedOnMap()
            && actor.getTile().getDistanceTo(_targetEntity.getTile()) == 1)
        {
            _properties.MeleeSkill += M.LanceCloseHitPenalty;
            _properties.DamageTotalMult *= M.LanceCloseDmgMult;
        }
    }

    function onShieldHit( _tag )
    {
        local M = ::PaleSovereign.Mounts;
        local user = _tag != null && "User" in _tag ? _tag.User : null;
        local target = _tag != null && "TargetEntity" in _tag ? _tag.TargetEntity : null;
        local shield = _tag != null && "Shield" in _tag ? _tag.Shield : null;

        if (!this.isChargeWeaponPhase(user) || shield == null || target == null || ::MSU.isNull(target))
        {
            this.skill.onShieldHit(_tag);
            return;
        }

        local raw = this.getRawItem();
        local sRange = M.getLanceShieldDamageRange(raw);
        local dmg = ::Math.rand(sRange[0], sRange[1]);
        local condBefore = shield.getCondition();
        shield.applyShieldDamage(dmg);
        local dealt = ::Math.max(0, ::Math.round(condBefore - shield.getCondition()).tointeger());

        if (user != null && !::MSU.isNull(user) && target.isPlacedOnMap())
        {
            if (shield.getCondition() <= 0)
            {
                if (!user.isHiddenToPlayer() || target.getTile().IsVisibleForPlayer)
                    ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(user) + "的骑枪冲锋被盾牌格挡，但猛烈冲击一举击碎了" + ::Const.UI.getColorizedEntityName(target) + "的盾牌（造成 [b]" + dealt + "[/b] 点盾牌伤害）");
            }
            else
            {
                try
                {
                    local sfx = ["sounds/combat/split_shield_01.wav", "sounds/combat/split_shield_02.wav", "sounds/combat/split_shield_03.wav"];
                    ::Sound.play(sfx[::Math.rand(0, sfx.len() - 1)], ::Const.Sound.Volume.Skill, target.getPos());
                }
                catch (eS) {}
                if (!user.isHiddenToPlayer() || target.getTile().IsVisibleForPlayer)
                    ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(user) + "的骑枪冲锋被盾牌格挡，对" + ::Const.UI.getColorizedEntityName(target) + "的盾牌造成了 [b]" + dealt + "[/b] 点伤害");
            }
            if (!::Tactical.getNavigator().isTravelling(target))
            {
                ::Tactical.getShaker().shake(target, user.getTile(), 2,
                    ::Const.Combat.ShakeEffectSplitShieldColor,
                    ::Const.Combat.ShakeEffectSplitShieldHighlight,
                    ::Const.Combat.ShakeEffectSplitShieldFactor,
                    1.0, ["shield_icon"], 1.0);
            }
        }

        if (raw != null)
            M.applyLanceChargeWear(user, raw);
    }

    function onUse( _user, _targetTile )
    {
        this.spawnAttackEffect(_targetTile, ::Const.Tactical.AttackEffectThrust);
        return this.attackEntity(_user, _targetTile.getEntity());
    }
});
