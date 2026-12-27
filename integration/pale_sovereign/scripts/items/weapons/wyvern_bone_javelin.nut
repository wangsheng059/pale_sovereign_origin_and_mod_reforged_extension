// Wyvern Bone Javelin: human-usable heavy throwing javelin (40-52 dmg, 45% direct, 90% armor, 5 ammo, -5 fat, -12%/tile decay, 2T 6-dmg/-5-Init bone poison on HP hit)
this.wyvern_bone_javelin <- ::inherit("scripts/items/weapons/weapon", {
    m = {
        ProjectileType = ::Const.ProjectileType.Javelin
    },

    function create()
    {
        this.weapon.create();
        this.m.ID = "weapon.wyvern_bone_javelin";
        this.m.Name = "飞龙毒骨标枪";
        this.m.Description = "以惨白坚硬的成年双足飞龙尾椎骨打磨枪尖、在骨刃两侧刻出蓄毒深槽并以粗革缠柄的重型投枪。破甲入肉时槽中浓缩毒液会顺伤口渗入经脉，且平衡配重远胜寻常绿皮粗制标枪。";
        this.m.SlotType = ::Const.ItemSlot.Mainhand;
        this.m.WeaponType = ::Const.Items.WeaponType.Throwing;
        this.m.ItemType = ::Const.Items.ItemType.Weapon | ::Const.Items.ItemType.RangedWeapon | ::Const.Items.ItemType.Ammo | ::Const.Items.ItemType.OneHanded;
        this.m.IsDoubleGrippable = false;
        this.m.AddGenericSkill = true;
        this.m.ShowArmamentIcon = true;
        this.m.IsDroppedAsLoot = true;
        this.m.ArmamentIcon = "icon_wyvern_bone_javelin";
        this.m.Value = 750;
        this.m.Ammo = 5;
        this.m.AmmoMax = 5;
        this.m.AmmoCost = 3;
        this.m.RangeMin = 1;
        this.m.RangeMax = 4;
        this.m.RangeIdeal = 4;
        this.m.Reach = 0;
        this.m.StaminaModifier = -5;
        this.m.RegularDamage = 40;
        this.m.RegularDamageMax = 52;
        this.m.ArmorDamageMult = 0.9;
        this.m.DirectDamageMult = 0.45;
        this.m.ShieldDamage = 0;
        this.m.ChanceToHitHead = 0;
        this.m.ProjectileType = ::Const.ProjectileType.Javelin;
        this.updateVariant();
    }

    function syncAmmoIcons()
    {
        if (this.m.Ammo > 0)
        {
            this.m.IconLarge = "weapons/ranged/wyvern_bone_javelin_140.png";
            this.m.Icon = "weapons/ranged/wyvern_bone_javelin_70.png";
            this.m.ArmamentIcon = "icon_wyvern_bone_javelin";
            this.m.ShowArmamentIcon = true;
        }
        else
        {
            this.m.IconLarge = "weapons/ranged/wyvern_bone_javelin_empty_140.png";
            this.m.Icon = "weapons/ranged/wyvern_bone_javelin_empty_70.png";
            this.m.ArmamentIcon = "icon_wyvern_bone_javelin";
            this.m.ShowArmamentIcon = false;
        }
    }

    function updateVariant()
    {
        this.syncAmmoIcons();
    }

    function setAmmo( _a )
    {
        this.weapon.setAmmo(_a);
        this.syncAmmoIcons();
        this.updateAppearance();
    }

    function updateAppearance()
    {
        this.syncAmmoIcons();
        this.weapon.updateAppearance();
    }

    function applyBonePoison( _targetEntity, _damageInflictedHitpoints )
    {
        if (_damageInflictedHitpoints <= 0)
            return;
        if (_targetEntity == null || ::MSU.isNull(_targetEntity) || !_targetEntity.isAlive() || _targetEntity.isDying())
            return;
        if (_targetEntity.getCurrentProperties().IsImmuneToPoison || _targetEntity.getFlags().has("undead"))
            return;

        local existing = _targetEntity.getSkills().getSkillByID("effects.pale_wyvern_bone_poison");
        if (existing != null)
        {
            existing.resetTime();
        }
        else
        {
            _targetEntity.getSkills().add(::new("scripts/skills/effects/pale_wyvern_bone_poison_effect"));
        }
    }

    function onDamageDealt( _target, _skill, _hitInfo )
    {
        this.weapon.onDamageDealt(_target, _skill, _hitInfo);
        if (_skill != null && _hitInfo != null)
        {
            local item = _skill.getItem();
            if (item != null && !::MSU.isNull(item))
            {
                if (typeof item == "instance")
                    item = item.get();
                if (item == this)
                {
                    this.applyBonePoison(_target, _hitInfo.DamageInflictedHitpoints);
                }
            }
        }
    }

    function getTooltip()
    {
        local ret = this.weapon.getTooltip();
        ret.push({
            id = 64,
            type = "text",
            icon = "ui/icons/hitchance.png",
            text = "每距离目标 1 格，命中率衰减优化为 " + ::MSU.Text.colorNegative("−12%")
        });
        ret.push({
            id = 65,
            type = "text",
            icon = "ui/icons/special.png",
            text = "毒骨槽：造成生命值伤害时施加 2 回合【飞龙骨毒】（每回合 " + ::MSU.Text.colorDamage("6") + " 点毒素伤害，主动值 " + ::MSU.Text.colorNegative("−5") + "）"
        });
        return ret;
    }

    function onEquip()
    {
        this.weapon.onEquip();

        local weaponRef = ::MSU.asWeakTableRef(this);
        local throwSkill = ::Reforged.new("scripts/skills/actives/throw_javelin", function(o) {
            o.m.AdditionalHitChance = -12;

            local origGetTooltip = o.getTooltip;
            o.getTooltip = function()
            {
                local ret = origGetTooltip.call(this);
                ret.push({
                    id = 65,
                    type = "text",
                    icon = "ui/icons/special.png",
                    text = "毒骨槽：造成生命值伤害时施加 2 回合【飞龙骨毒】（每回合 " + ::MSU.Text.colorDamage("6") + " 点毒素伤害，主动值 " + ::MSU.Text.colorNegative("−5") + "）"
                });
                return ret;
            };

            local origOnTargetHit = o.onTargetHit;
            o.onTargetHit = function( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
            {
                origOnTargetHit.call(this, _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor);
                if (_skill == this && !::MSU.isNull(weaponRef))
                {
                    weaponRef.applyBonePoison(_targetEntity, _damageInflictedHitpoints);
                }
            };
        });

        this.addSkill(throwSkill);
        if ("setBaseValue" in throwSkill)
        {
            throwSkill.setBaseValue("AdditionalHitChance", -12);
        }
    }
});
