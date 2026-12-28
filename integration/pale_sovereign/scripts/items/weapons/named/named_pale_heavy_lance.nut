// Named Heavy Knight's Lance: 名品重骑士枪 (50-70 shield block smash).
this.named_pale_heavy_lance <- ::inherit("scripts/items/weapons/named/named_weapon", {
    m = {
        IsPaleLance = true,
        PaleLanceTier = 3,
        PaleLanceShieldDmgMin = 50,
        PaleLanceShieldDmgMax = 70
    },

    function create()
    {
        this.named_weapon.create();
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ID = "weapon.named_pale_heavy_lance";
        this.m.NameList = ["龙纹破阵枪", "鎏金骑士长枪", "王徽重骑枪", "铁翼冲阵枪", "银鬃比武枪"];
        this.m.Description = "经王室兵器大师精工打造的传世重骑士枪，蓝钢槽锋与鎏金护手盘在全速冲锋下势不可挡。";
        this.m.Value = 5800;
        this.m.BaseItemScript = "scripts/items/weapons/pale_heavy_lance";
        this.randomizeValues();
    }

    function updateVariant()
    {
        this.m.IconLarge = "pale/named_pale_heavy_lance_140.png";
        this.m.Icon = "pale/named_pale_heavy_lance_70.png";
        this.m.ArmamentIcon = "icon_named_pale_heavy_lance";
    }

    function onEquip()
    {
        this.named_weapon.onEquip();
        if (this.m.SkillPtrs.len() == 0)
        {
            local thrust = ::new("scripts/skills/actives/pale_lance_thrust");
            thrust.m.DirectDamageMult = this.m.DirectDamageMult;
            this.addSkill(thrust);

            local poke = ::new("scripts/skills/actives/pale_lance_poke");
            poke.m.DirectDamageMult = this.m.DirectDamageMult;
            this.addSkill(poke);
        }
    }

    function getTooltip()
    {
        local M = ::PaleSovereign.Mounts;
        local ret = this.named_weapon.getTooltip();
        ret.push({
            id = 55,
            type = "text",
            icon = "ui/icons/special.png",
            text = "骑枪冲锋：每跑 1 格使武器段伤害 +" + M.LanceChargeDmgPerTile + "%、穿甲伤害比例 +" + M.LanceChargeDirectPerTile + "%、护甲伤害 +" + M.LanceChargeArmorPerTile + "%"
        });
        ret.push({
            id = 56,
            type = "text",
            icon = "ui/icons/shield_damage.png",
            text = "冲锋被盾牌格挡时造成 " + this.m.PaleLanceShieldDmgMin + "–" + this.m.PaleLanceShieldDmgMax + " 点盾牌破坏；每次冲锋命中或撞盾额外消耗 " + M.LanceChargeWear + " 点耐久（矛精通减半）"
        });
        return ret;
    }
});
