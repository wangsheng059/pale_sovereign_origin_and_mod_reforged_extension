// Taxidermist Quiver #9: (16 arrows, -1%/tile Bow distance falloff vs Airborne targets)
this.eagle_quiver_of_arrows <- ::inherit("scripts/items/ammo/quiver_of_arrows", {
    m = {},

    function create()
    {
        this.quiver_of_arrows.create();
        this.m.ID = "ammo.eagle_quiver_of_arrows";
        this.m.Name = "巨鹰箭袋";
        this.m.Description = "装满以巨鹰羽毛与血蝠翼膜稳固箭尾的重箭箭袋。修长笔直的巨鹰箭羽在高空乱流中轨迹极稳，专精远距仰射盘旋飞兽。";
        this.m.Value = 1600;
        this.m.Ammo = 16;
        this.m.AmmoMax = 16;
        this.m.IsDroppedAsLoot = true;
        this.m.Variant = ::Math.rand(1, 4);
        this.updateVariant();
    }

    function updateVariant()
    {
        local v = this.m.Variant < 10 ? "0" + this.m.Variant : "" + this.m.Variant;
        this.m.IconEmpty = "ammo/eagle_quiver_of_arrows_" + v + "_empty.png";
        this.m.Icon = this.m.Ammo != 0 ? ("ammo/eagle_quiver_of_arrows_" + v + ".png") : this.m.IconEmpty;
    }

    function updateAppearance()
    {
        this.quiver_of_arrows.updateAppearance();
        local v = this.m.Variant < 10 ? "0" + this.m.Variant : "" + this.m.Variant;
        this.m.IconEmpty = "ammo/eagle_quiver_of_arrows_" + v + "_empty.png";
        this.m.Icon = this.m.Ammo != 0 ? ("ammo/eagle_quiver_of_arrows_" + v + ".png") : this.m.IconEmpty;

        local container = this.getContainer();
        if (container != null && this.m.ShowOnCharacter)
        {
            local app = container.getAppearance();
            if (app != null)
            {
                app.Quiver = "bust_eagle_quiver_" + v;
                container.updateAppearance();
            }
        }
    }

    function getTooltip()
    {
        local result = this.quiver_of_arrows.getTooltip();
        result.push({
            id = 8,
            type = "text",
            icon = "ui/icons/hitchance.png",
            text = "弓类武器射击【升空】目标时，每格距离衰减减少 " + ::MSU.Text.colorPositive("1%")
        });
        return result;
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill == null || !_skill.isRanged() || !_skill.isAttack())
            return;
        if (_targetEntity == null || ::MSU.isNull(_targetEntity))
            return;
        local weapon = _skill.getItem();
        if (weapon == null || ::MSU.isNull(weapon))
            return;
        if (typeof weapon == "instance")
            weapon = weapon.get();
        if (weapon == null || !weapon.isItemType(::Const.Items.ItemType.Weapon) || !weapon.isWeaponType(::Const.Items.WeaponType.Bow))
            return;
        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && ::PaleSovereign.Flight.isAirborne(_targetEntity))
        {
            _properties.HitChanceAdditionalWithEachTile += 1;
        }
    }
});
