this.fh_barbarian_occupied_situation <- this.inherit("scripts/entity/world/settlements/situations/situation",{
    m={},
    function create()
    {
        this.situation.create();
        this.m.ID="situation.fh_barbarian_occupied";
        this.m.Name="极北前哨雪寨";
        this.m.Description="霜鬃哨兵占住了村口。商队绕行，粮价上涨。北境收复这里后恢复贸易。";
        this.m.Icon="ui/settlement_status/fh_occupied.png";
        this.m.Rumors=["昨天还在%settlement%买得到面包，今天连磨坊上都插了霜鬃旗。"];
        this.m.IsStacking=false;
    }
    function onUpdate(_modifiers)
    {
        _modifiers.BuyPriceMult*=1.20;
        _modifiers.FoodRarityMult*=0.65;
    }
});
