local S = ::PaleSovereign, M = S.Mounts, MC = S.Mounts.Content;
foreach (id in ["spider", "rotten_spider", "venomfang_spider", "undead_spider"])
{
    M.Mounts[id].WebMaxUses <- M.Mounts[id].Tier >= 2 ? 2 : 1;
    M.Mounts[id].WebPoison <- id == "venomfang_spider";
}
foreach (dead in [false,true])
{
    local id = dead ? "undead_giant_spider" : "giant_spider";
    M.registerMount(id, {
        Family = "spider", Tier = 3, Undead = dead, Durability = dead ? 72 : 86, Value = dead ? 2250 : 1750,
        Name = dead ? "骸骨巨蛛" : "暗洞巨蛛", SizeClass = 7, Icon = "mounts/pale_mount_" + id + "_70x70.png",
        Description = dead ? "防腐师用浸过骨油的蛛丝穿起八条节肢，把鞍座缝在苍白的背壳上。它驮着披甲的骑手踏进泥塘，岸边的猎犬却只听得见枯骨偶尔相撞的轻响。" : "王庭的驯兽手要在毒沼里守上好几个夜晚，才敢趁巨蛛蜕壳时把缰绳套上去。等背壳重新硬透，它能驮着全副武装的骑手越过连猎犬都不敢落脚的浮泥。",
        TraitText = ["宽背：骑手甲重不限", "带毒吐网：每场 3 次，定住目标并使其感染蛛毒（冷却 2 回合）", "林沼无阻：高坡、密林与沼泽按平地计移动消耗", "训练有素：坠马时免疫「茫然」", "畏火：受到火焰伤害时额外损失 5 点耐久"],
        SkeletalPiercingResist = dead, Share = 30, LimitWeightOverride = false, LightOverride = "armor", NoDaze = true,
        WebMaxUses = 3, WebPoison = true, BaseMountFatigue = 93, BaseMountRecovery = dead ? 16 : 15,
        FireLossMult = dead ? M.Mounts.undead_spider.FireLossMult : 1.0
    });
    if (dead) M.Mounts[id].TraitText.insert(0, "枯骨：近战穿刺伤害 −50%，远程穿刺伤害 −66%");
}
M.MountVariantNames.giant_spider <- ["玄甲蛛后","毒碧斑蛛","岩灰巨蛛","血纹暗蛛"];
M.MountVariantNames.undead_giant_spider <- ["苍骨幽蛛","磷绿冥蛛","霜骸巨蛛","焦骨暗蛛"];
M.registerArmor("giant_spider_chitin_armor", {
    Name = "巨蛛黑曜壳甲", Families = ["spider"], Class = "heavy", Armor = 95, MinTier = 3,
    BoneRepairIfUndead = true, Value = 1400, Icon = "mounts/armor/pale_marmor_giant_spider_chitin_armor.png",
    Description = "地精甲匠将黑曜石磨成薄片，用细密的铜丝编在浸透明矾的皮衬上。甲片顺着巨蛛的背壳层层叠合，能挡开飞溅的火星，碎尽后便只剩焦黑的衬里。",
    TraitText = ["隔火：鞍甲有效时免除「畏火」，火焰造成的耐久损失 −25%", "专用：只能装在暗洞巨蛛或骸骨巨蛛上"]
});
MC.BoneBindMap.giant_spider <- "undead_giant_spider";
MC.ForgeRecipes.push({ Key = "undead_giant_spider", Kind = "mount", Output = "undead_giant_spider", MinCastle = 3,
    ReqMount = null, ReqWreck = false, Reserve = 14, Money = 2800, Items = [["pale_jade",1],["spider_silk",4]] });
M.giantShellIntact <- function( state )
{
    return state != null && state.Record != null && state.Record.Armor == "giant_spider_chitin_armor" && state.Record.ArmorVal > 0;
};
M.webLimit <- function( state, actor = null )
{
    if (state == null || state.Mount == null) return 0;
    local n = "WebMaxUses" in state.Mount ? state.Mount.WebMaxUses : (state.Mount.Tier >= 2 ? 2 : 1);
    return actor != null && actor.getFlags().get("FH_ShortWeb") == true ? ::Math.min(n,2) : n;
};
M.poisonWeb <- @(state) state != null && state.Mount != null && "WebPoison" in state.Mount && state.Mount.WebPoison;

local FC = S.FlightContent;
FC.registerEntity("WildGiantSpider","暗洞巨蛛","暗洞巨蛛","wild_giant_spider_orientation",::Const.FactionType.Beasts,{
    Unit = { ID = "Unit.Pale.WildGiantSpider", Troop = "WildGiantSpider", Figure = "figure_spider_01" },
    Strength = 58, Cost = 58, Row = 0, Script = "scripts/entity/tactical/enemies/wild_giant_spider", Variant = 1,
    NameList = ["暗沼之牙","黑水猎手","浊池织母","吞灯者"], TitleList = null
},{
    XP = 420, Hitpoints = 310, Stamina = 140, Bravery = 85, Initiative = 128, MeleeSkill = 76, RangedSkill = 0, MeleeDefense = 16,
    RangedDefense = 14, ActionPoints = 9, FatigueEffectMult = 1.0, MoraleEffectMult = 1.0, Armor = [135,110], FatigueRecoveryRate = 20, Reach = 7
},true);
FC.queueDynamicUnit({ ID = "Unit.Pale.WildGiantSpider", Troop = "WildGiantSpider", Figure = "figure_spider_01" });
M.Pets.SaddleRules.WildGiantSpider <- { Base = "giant_spider", Upgraded = "giant_spider", Undead = false, Label = "暗洞巨蛛" };
M.Pets.SaddleRules.BGP_wild_giant_spider <- { Base = "undead_giant_spider", Upgraded = "undead_giant_spider", Undead = true, Label = "骸骨巨蛛" };
M.Coffins.PrototypeRules.wild_giant_spider <- { Role = "mount", Group = "", Category = "beast", Reason = "骸骨巨蛛可上鞍当坐骑，自身不再配骑。" };
