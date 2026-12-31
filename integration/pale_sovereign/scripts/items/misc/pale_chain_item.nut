this.pale_chain_item <- ::inherit("scripts/items/item", {
    m = {},
    function create()
    {
        this.item.create();
        this.m.ID = "misc.pale_chain";
        this.m.Name = "缚魂锁链";
        this.m.Description = "以黄铜与墓土铸造而成的沉重锁链，链环间隐约回荡着不甘安息的低鸣。\n\n· 亡灵勇士：战中标记强敌（不限血量）、胜后注魂，营地锚定双生魂链。\n· 亡灵天灾：用「缚魂锁链」标记尚未阵亡的亡灵精锐，击杀并获胜后可收编为锁魂者，每类限 1 名，导师飞升后不限。标记不扣链，确认注魂或收编才扣 1 根。\n· 通用用途：锻造缚魂镣铐、胜后召返阵亡常驻亡灵或回收转化阵亡老兵。\n· 主要来源：清剿野外营地与随从标记墓地、古堡缚魂锻台铸造、野心与营地事件。";
        this.m.Icon = "pale/chain_item.png";
        this.m.ItemType = ::Const.Items.ItemType.Misc;
        this.m.Value = 400;
    }

    // 1.6.21 出售价固定 400
    function getSellPrice()
    {
        return 400;
    }
});
