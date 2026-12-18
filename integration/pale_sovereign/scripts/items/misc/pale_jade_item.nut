this.pale_jade_item <- ::inherit("scripts/items/item", {
    m = {},
    function create()
    {
        this.item.create();
        this.m.ID = "misc.pale_jade";
        this.m.Name = "古代魂玉";
        this.m.Description = "一块封存着古老战魂的阴冷碧石，触手如冰。\n\n· 亡灵勇士：荒坟守卫晋升尸妖王、常驻亡灵升阶、勇士魂玉铭刻与灵阶突破。\n· 亡灵天灾：册封魂玉统领并切换光环、锁魂者补魂与破限。\n· 通用用途：古堡魂炉锻造与淬玉、阵亡老兵回收转化。\n· 主要来源：击杀敌方冠军、勘察与攻克遗址或传奇地点、注魂与精锐采骸、炼化、古堡与墓园产出。";
        this.m.Icon = "pale/jade.png";
        this.m.ItemType = ::Const.Items.ItemType.Misc;
        this.m.Value = 400;
    }

    // 1.6.21 出售价固定 400
    function getSellPrice()
    {
        return 400;
    }
});
