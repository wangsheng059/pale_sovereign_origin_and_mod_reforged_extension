this.fh_goblin_veteran <- ::inherit("scripts/skills/backgrounds/character_background", {
    m={ FH_Type="" },
    function create()
    {
        this.character_background.create();
        local spec=::PaleSovereign.FH.Hires[this.m.FH_Type];
        this.m.Name=spec.Label;
        this.m.ID="background."+this.m.FH_Type;
        this.m.Icon="ui/backgrounds/"+this.m.FH_Type+".png";
        this.m.Description=spec.Text;
        this.m.BackgroundDescription=spec.Text;
        this.m.RawDescription=spec.Text;
        this.m.HiringCost=spec.Cost;
        this.m.DailyCost=spec.Pay;
        this.m.Names=["格里兹","皮克","斯格瓦","鲁巴","卡兹","齐克","奥兹克","布里克","瘦牙","吱格","兹拉","赫兹克"];
        this.m.IsCombatBackground=true;
        this.m.IsLowborn=true;
        this.m.BeardChance=0;
        this.m.GoodEnding="%name%把最后一份军饷缝进了鞍垫。有人说他回到了暗洞，有人说他在商路边开了一家招牌画着黑蝠的客店。";
        this.m.BadEnding="最后一次有人见到%name%，他正带着旧网和一把短刃，沿着商道的边缘往北走。";
    }
    function buildDescription( _isFinal=false )
    {
        this.m.Description=this.m.BackgroundDescription;
    }
    function onAdded()
    {
        this.character_background.onAdded();
        local a=this.getContainer().getActor();
        a.getFlags().set("goblin",true);
        a.getFlags().set("FH_GoblinBrother",this.m.FH_Type);
    }
    function onChangeAttributes()
    {
        local x=::PaleSovereign.FH.Hires[this.m.FH_Type].Spread;
        local groups=["Hitpoints","Bravery","Stamina","MeleeSkill","RangedSkill","MeleeDefense","RangedDefense","Initiative"];
        local result={};
        foreach (i,name in groups) result[name] <- [x[i*2],x[i*2+1]];
        return result;
    }
    function onSetAppearance(){ ::PaleSovereign.FH.skinGoblin(this.getContainer().getActor()); }
    function createPerkTreeBlueprint()
    {
        local s=::PaleSovereign, spec=s.FH.Hires[this.m.FH_Type], map={};
        foreach (i,key in s.TierPerkCollections) map[key] <- spec.Perks[i].map(@(name) "pg.rf_"+name);
        return ::new(::DynamicPerks.Class.PerkTree).init({ DynamicMap=map });
    }
    function getPerkGroupMultiplier( _id, _tree )
    {
        if (_id=="pg.rf_heavy_armor" || _id=="pg.rf_medium_armor") return 0.0;
        return 1.0;
    }
    function getTooltip()
    {
        local ret=this.character_background.getTooltip();
        ret.push({ id=94,type="text",icon="ui/icons/asset_food.png",text="活体地精，每日消耗 2 份食物。骑手自重为 3。" });
        ret.push({ id=95,type="text",icon="ui/icons/warning.png",text="[color="+::Const.UI.Color.NegativeValue+"]只能穿戴地精轻甲和轻盔，无法穿戴人类甲胄。[/color]" });
        return ret;
    }
});
