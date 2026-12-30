// Offhand bone-flayer cleaver: equipped in ItemSlot.Offhand for dual-wielding Orc Bone Flayers.
// Contributes only its fatigue penalty to passive actor properties; Strike 2 of orc_flayer_rend swaps to its weapon stats.
this.fh_orc_offhand_cleaver <- ::inherit("scripts/items/weapons/weapon", {
    m = {},

    function create()
    {
        this.weapon.create();
        this.m.ID = "weapon.fh_orc_offhand_cleaver";
        this.m.Name = "赤疤副手刮骨刀";
        this.m.Description = "赤疤剥皮手左手反握的锯齿短砍刀，专与主手兽人砍刀配合施展【刮骨连斩】。";
        this.m.Categories = "砍刀，单手持";
        this.m.IconLarge = "weapons/melee/orc_cleaver.png";
        this.m.Icon = "weapons/melee/orc_cleaver_70x70.png";
        this.m.SlotType = ::Const.ItemSlot.Offhand;
        this.m.BlockedSlotType = null;
        this.m.ItemType = ::Const.Items.ItemType.Weapon | ::Const.Items.ItemType.MeleeWeapon | ::Const.Items.ItemType.OneHanded;
        this.m.WeaponType = ::Const.Items.WeaponType.Cleaver;
        if ("setWeaponType" in this)
            this.setWeaponType(::Const.Items.WeaponType.Cleaver);
        this.m.IsDoubleGrippable = false;
        this.m.AddGenericSkill = true;
        this.m.ShowQuiver = false;
        this.m.ShowArmamentIcon = true;
        this.m.ArmamentIcon = ::doesBrushExist("icon_fh_second_cleaver") ? "icon_fh_second_cleaver" : "icon_orc_weapon_04";
        this.m.IsDroppedAsLoot = false;
        this.m.Value = 650;
        this.m.Condition = 52.0;
        this.m.ConditionMax = 52.0;
        this.m.StaminaModifier = -10;
        this.m.RangeMin = 1;
        this.m.RangeMax = 1;
        this.m.RangeIdeal = 1;
        this.m.Reach = 3;
        this.m.RegularDamage = 40;
        this.m.RegularDamageMax = 70;
        this.m.ArmorDamageMult = 1.1;
        this.m.DirectDamageMult = 0.25;
        this.m.FatigueOnSkillUse = 5;
    }

    function getTooltip()
    {
        local ret = this.weapon.getTooltip();
        ret.push({
            id = 15,
            type = "text",
            icon = "ui/icons/special.png",
            text = "副手武器：装备于副手槽位，供【刮骨连斩】第二击使用，不叠加至主手攻击面板。"
        });
        return ret;
    }

    function updateAppearance()
    {
        if (!this.isEquipped()) return;
        local container = this.getContainer();
        if (container == null || ::MSU.isNull(container)) return;
        local app = container.getAppearance();
        if (app == null) return;
        local brush = this.m.ShowArmamentIcon ? this.m.ArmamentIcon : "";
        if (brush != "" && this.m.IsBloodied && ::doesBrushExist(brush + "_bloodied"))
            brush = brush + "_bloodied";
        if (app.Shield != brush)
        {
            app.Shield = brush;
            container.updateAppearance();
        }
    }

    function setBloodied( _isBloodied )
    {
        if (_isBloodied == this.m.IsBloodied) return;
        this.m.IsBloodied = _isBloodied;
        this.updateAppearance();
    }

    function onEquip()
    {
        // Restore canonical Offhand slot after any legacy offhand migration in save/load hooks.
        this.m.SlotType = ::Const.ItemSlot.Offhand;
        this.m.BlockedSlotType = null;
        this.weapon.onEquip();
        this.updateAppearance();
    }

    function onPutIntoBag()
    {
        this.m.SlotType = ::Const.ItemSlot.Offhand;
        this.m.BlockedSlotType = null;
        this.item.onPutIntoBag();
    }

    function onUnequip()
    {
        this.m.SlotType = ::Const.ItemSlot.Offhand;
        this.m.BlockedSlotType = null;
        this.m.IsBloodied = false;
        this.item.onUnequip();
        local container = this.getContainer();
        if (container != null && !::MSU.isNull(container))
        {
            local app = container.getAppearance();
            if (app != null && app.Shield != "")
                app.Shield = "";
            container.updateAppearance();
        }
    }

    function onUpdateProperties( _properties )
    {
        // Never leak offhand weapon damage, reach, or BBFusion accuracy into mainhand properties.
        if (this.getCurrentSlotType() == ::Const.ItemSlot.Offhand)
        {
            _properties.Stamina += this.getStaminaModifier();
            return;
        }
        this.weapon.onUpdateProperties(_properties);
    }

    function onDamageDealt( _target, _skill, _hitInfo )
    {
        // Only degrade offhand cleaver durability when a weapon skill actually strikes with this item.
        if (_skill == null || !_skill.m.IsWeaponSkill) return;
        local used = null;
        try { used = _skill.getItem(); } catch (e) { used = null; }
        if (used == null || ::MSU.isNull(used) || !::MSU.isEqual(used, this)) return;
        this.weapon.onDamageDealt(_target, _skill, _hitInfo);
    }
});
