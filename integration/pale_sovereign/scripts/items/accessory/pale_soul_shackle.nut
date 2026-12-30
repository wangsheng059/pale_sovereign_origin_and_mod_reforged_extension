// 缚魂镣铐：两条路线在营地用 1 根缚魂锁链加一种贵重品打造
this.pale_soul_shackle <- ::inherit("scripts/items/accessory/accessory", {
    m = {},

    function create()
    {
        this.accessory.create();
        this.m.ID = "accessory.pale_soul_shackle";
        this.m.Name = "缚魂镣铐";
        this.m.Description = "以缚魂锁链锻成的符文镣铐。常驻亡灵佩戴后，魔法抗性 +20%，免疫强行击退、拖拽与换位。";
        this.m.Icon = "pale/shackle.png";
        this.m.IconLarge = this.m.Icon;
        this.m.Value = 600;
    }

    function onEquip()
    {
        this.accessory.onEquip();
        this.addSkill(::new("scripts/skills/effects/pale_shackle_effect"));
    }
});
