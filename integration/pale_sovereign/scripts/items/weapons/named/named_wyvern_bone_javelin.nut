// Named Wyvern Bone Javelin: famed counterpart of wyvern_bone_javelin preserving all rolled affixes + -12%/tile decay + 2T bone poison
this.named_wyvern_bone_javelin <- ::inherit("scripts/items/weapons/named/named_weapon", {
    m = {
        ProjectileType = ::Const.ProjectileType.Javelin
    },

    function create()
    {
        this.named_weapon.create();
        this.m.Variant = 1;
        this.m.ID = "weapon.named_wyvern_bone_javelin";
        this.m.NameList = ["剧毒龙脊标枪", "翠翼穿骨标枪", "毒尾猎穹标枪", "古龙噬骨标枪", "苍鳞破甲标枪"];
        this.m.Description = "遴选凶悍双足飞龙王脊骨与尾刺精雕而成的传世毒骨标枪，深邃血槽内封存着经年浓缩的烈性飞龙骨毒。其重心调校妙至毫巅，投出时破空如电，纵是重甲亦难挡毒锋贯体。";
        this.m.Value = 3200;
        this.m.ShowArmamentIcon = true;
        this.m.ArmamentIcon = "icon_named_wyvern_bone_javelin";
        this.m.ProjectileType = ::Const.ProjectileType.Javelin;
        this.m.BaseItemScript = "scripts/items/weapons/wyvern_bone_javelin";
        this.updateVariant();
        this.randomizeValues();
        this.m.Ammo = this.m.AmmoMax;
        this.syncAmmoIcons();
    }

    function randomizeValues()
    {
        this.named_weapon.randomizeValues();
        this.m.Ammo = this.m.AmmoMax;
        this.syncAmmoIcons();
    }

    function syncAmmoIcons()
    {
        if (this.m.Ammo > 0)
        {
            this.m.IconLarge = "weapons/ranged/named_wyvern_bone_javelin_140.png";
            this.m.Icon = "weapons/ranged/named_wyvern_bone_javelin_70.png";
            this.m.ArmamentIcon = "icon_named_wyvern_bone_javelin";
            this.m.ShowArmamentIcon = true;
        }
        else
        {
            this.m.IconLarge = "weapons/ranged/named_wyvern_bone_javelin_empty_140.png";
            this.m.Icon = "weapons/ranged/named_wyvern_bone_javelin_empty_70.png";
            this.m.ArmamentIcon = "icon_named_wyvern_bone_javelin";
            this.m.ShowArmamentIcon = false;
        }
    }

    function updateVariant()
    {
        this.syncAmmoIcons();
    }

    function setAmmo( _a )
    {
        this.named_weapon.setAmmo(_a);
        this.syncAmmoIcons();
        this.updateAppearance();
    }

    function updateAppearance()
    {
        this.syncAmmoIcons();
        this.named_weapon.updateAppearance();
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
        this.named_weapon.onDamageDealt(_target, _skill, _hitInfo);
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
        local ret = this.named_weapon.getTooltip();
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
        this.named_weapon.onEquip();
        if (this.m.SkillPtrs.len() == 0)
        {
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
    }
});
