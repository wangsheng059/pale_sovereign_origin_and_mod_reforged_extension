// 斩马：固定为挥砍（Cutting）。武器自身要有近战挥砍招式才由武器挂上，资格见 M.getSlayTemplate。
this.pale_slay_mount <- ::inherit("scripts/skills/skill", {
    m = {
        Mastery = null,         // 对应精通的属性名，跟着主攻击走
        AdjacentPenalty = 0     // 射程 2 双手武器打贴身敌人的命中惩罚
    },

    function create()
    {
        this.m.ID = ::PaleSovereign.Mounts.SlayID;
        this.m.Name = "斩马";
        this.m.Description = "挥刃专斩敌方坐骑，仅限步战对实体骑兵使用。";
        this.m.KilledString = "斩落马下";
        this.m.Icon = "skills/pale_slay_mount.png";
        this.m.IconDisabled = "skills/pale_slay_mount_sw.png";
        this.m.Overlay = "pale_slay_mount";
        this.m.SoundOnUse = ["sounds/combat/swing_01.wav", "sounds/combat/swing_02.wav", "sounds/combat/swing_03.wav"];
        this.m.SoundOnHit = ["sounds/combat/swing_hit_01.wav", "sounds/combat/swing_hit_02.wav", "sounds/combat/swing_hit_03.wav"];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.OffensiveTargeted;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = true;
        this.m.IsWeaponSkill = true;
        this.m.IsIgnoredAsAOO = true;
        this.m.InjuriesOnBody = ::Const.Injury.CuttingBody;
        this.m.InjuriesOnHead = ::Const.Injury.CuttingHead;
        this.m.DirectDamageMult = 0.3;
        this.m.ActionPointCost = 6;
        this.m.FatigueCost = 20;
        this.m.MinRange = 1;
        this.m.MaxRange = 1;
        this.m.DamageType.clear();
        this.m.DamageType.add(::Const.Damage.DamageType.Cutting);
    }

    // 沿用主攻击的射程、常规费用和穿甲；附伤、控制和招式自带的命中修正都不带过来，
    // 只有射程 2 双手武器的贴身惩罚照算
    function copyTemplate( _skill, _weapon )
    {
        this.m.Mastery = this.findMastery(_skill, _weapon);
        this.m.AdjacentPenalty = _skill.getBaseValue("MaxRange") == 2 && _weapon.isItemType(::Const.Items.ItemType.TwoHanded) ? 15 : 0;
        this.m.IsTooCloseShown = this.m.AdjacentPenalty > 0;
        this.m.ActionPointCost = _skill.getBaseValue("ActionPointCost");
        this.m.FatigueCost = _skill.getBaseValue("FatigueCost") + 5;
        this.m.MinRange = _skill.getBaseValue("MinRange");
        this.m.MaxRange = _skill.getBaseValue("MaxRange");
        this.m.MaxLevelDifference = _skill.m.MaxLevelDifference;
        this.m.DirectDamageMult = _skill.getBaseValue("DirectDamageMult");
    }

    // 精通以主攻击自己认的为准：斧枪的挥砍认砍刀精通，长戟的切裂认斧精通。矛精通对斩马无效
    function findMastery( _skill, _weapon )
    {
        try { return _skill.m.ApplyAxeMastery ? "IsSpecializedInAxes" : "IsSpecializedInPolearms"; } catch (e) {}
        local id = _skill.getID(), type = ::Const.Items.WeaponType;
        if (id == "actives.rf_voulge_cleave" || id == "actives.rf_gouge" || id == "actives.cleave" || id == "actives.rf_great_cleave" || id == "actives.rf_heavy_cleave")
            return "IsSpecializedInCleavers";
        foreach (entry in [[type.Polearm, "IsSpecializedInPolearms"], [type.Axe, "IsSpecializedInAxes"], [type.Sword, "IsSpecializedInSwords"], [type.Cleaver, "IsSpecializedInCleavers"]])
            if (_weapon.isWeaponType(entry[0]))
                return entry[1];
        return null;
    }

    function hasAdjacentPenalty( _properties )
    {
        return this.m.AdjacentPenalty > 0 && (this.m.Mastery == null || !_properties[this.m.Mastery]);
    }

    // 场上没有骑兵时不占技能栏
    function isHidden()
    {
        local c = this.getContainer();
        local actor = (c == null || ::MSU.isNull(c)) ? null : c.getActor();
        // Item stash/shop tooltip previews evaluate isHidden() after unequipping a cloned weapon from dummy player.
        if (actor == null || ::MSU.isNull(actor))
            return false;
        local M = ::PaleSovereign.Mounts;
        return ::Tactical.isActive() && !M.Battle.HasRiders || !M.isWalker(actor) || this.skill.isHidden();
    }

    function isUsable()
    {
        local c = this.getContainer();
        local actor = (c == null || ::MSU.isNull(c)) ? null : c.getActor();
        if (actor == null || ::MSU.isNull(actor))
            return false;
        return this.skill.isUsable() && ::PaleSovereign.Mounts.isWalker(actor);
    }

    function getTooltip()
    {
        local ret = this.getDefaultTooltip();
        ret.push({ id = 10, type = "text", icon = "ui/icons/special.png", text = "必中身体；坐骑承伤 " + ::MSU.Text.colorPositive("×2") + "（至少 " + ::MSU.Text.colorPositive("50%") + " 无视鞍甲），骑手承伤减半" });
        ret.push({ id = 11, type = "text", icon = "ui/icons/special.png", text = "打垮坐骑令目标坠马，且战后不可俘获" });
        local c = this.getContainer();
        local actor = (c == null || ::MSU.isNull(c)) ? null : c.getActor();
        if (actor != null && !::MSU.isNull(actor) && this.hasAdjacentPenalty(actor.getCurrentProperties()))
            ret.push({ id = 12, type = "text", icon = "ui/icons/hitchance.png", text = "近身施展不便，接邻目标命中 " + ::MSU.Text.colorNegative("-" + this.m.AdjacentPenalty + "%") });
        return ret;
    }

    // 命中预览里的“太近”一栏由模块化原版按近战技能的变化自动填
    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill != this || _targetEntity == null)
            return;
        local c = this.getContainer();
        local actor = (c == null || ::MSU.isNull(c)) ? null : c.getActor();
        if (actor == null || ::MSU.isNull(actor))
            return;
        if (this.hasAdjacentPenalty(actor.getCurrentProperties()) && actor.getTile().getDistanceTo(_targetEntity.getTile()) == 1)
            _properties.MeleeSkill -= this.m.AdjacentPenalty;
    }

    function onAfterUpdate( _properties )
    {
        if (this.m.Mastery != null && _properties[this.m.Mastery])
            this.m.FatigueCostMult *= ::Const.Combat.WeaponSpecFatigueMult;
    }

    function onVerifyTarget( _originTile, _targetTile )
    {
        return this.skill.onVerifyTarget(_originTile, _targetTile) && ::PaleSovereign.Mounts.hasPhysicalMount(_targetTile.getEntity());
    }

    function onUse( _user, _targetTile )
    {
        this.spawnAttackEffect(_targetTile, ::Const.Tactical.AttackEffectSwing);
        return this.attackEntity(_user, _targetTile.getEntity());
    }
});
