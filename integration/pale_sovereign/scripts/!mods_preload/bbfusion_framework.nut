// Item rolls are immutable, independently of the current generation preferences.
::BBFusionFW <- { ID = "bbfusion_framework", Version = "3.0.0", Name = "装备融合" };
::BBFusion <- {
    Diablo = { MSU = {} }, Armor = {}, ShopDepth = 0, OutdoorDepth = 0, Reading = 0,
    Categories = ["Common", "Magic", "Rare", "Unique", "Legendary"],
    Quality = ["普通", "魔法", "稀有", "独特", "传奇"]
};
local FW = ::BBFusionFW, B = ::BBFusion;
FW.HooksMod <- ::Hooks.register(FW.ID, FW.Version, FW.Name);
FW.HooksMod.require("mod_msu", "mod_elemental_reforged");
::Hooks.registerCSS("ui/mods/bbfusion/hooks/slot_tier.css");
::Hooks.registerJS("ui/mods/bbfusion/hooks/slot_tier.js");
::Hooks.registerJS("ui/mods/bbfusion/hooks/character_screen_datasource_repair.js");
FW.HooksMod.queue([">mod_msu", ">mod_elemental_reforged", ">mod_reforged"], function()
{
    FW.Mod <- ::MSU.Class.Mod(FW.ID, FW.Version, FW.Name);
    local page = FW.Mod.ModSettings.addPage("BBFusion", "装备词条");
    local entries = [
        ["EnableRandomStats", "启用装备随机词条", "只影响新装备，已生成的词条继续生效。"],
        ["EnableBadStats", "允许负面词条", "已有属性可能减弱。抗性和元素附伤始终为正。"],
        ["EnablePriceScaling", "按品质调整买价", "魔法、稀有、独特和传奇买价分别乘以 1.25、1.5、2 和 4。"],
        ["GuaranteeOnePositive", "保底一条正面词条", "所有词条均为负面时将第一条转为正面。"],
        ["BBFusion_EnableElemWeaponAffix", "生成武器元素附魔", "新武器最多附两系元素，已有附魔保留。"],
        ["BBFusion_EnableArmorResistAffix", "生成防具抗性", "头盔、身甲和盾牌可获得抗性。铁壁仅见于传奇重甲和重盾。"]
    ];
    foreach (row in entries) page.addBooleanSetting(row[0], true, row[1], row[2]);
    page.addEnumSetting("BadStatPreset", "A_moderate", ["A_moderate", "B_aggressive"], "负面词条概率", "按原有品质档次决定正负概率。");
    B.Diablo.__ApplyMSUSettings <- function(phase = "early")
    {
        foreach (row in entries) B.Diablo.MSU[row[0]] <- FW.Mod.ModSettings.getSetting(row[0]).getValue();
        B.Diablo.MSU.BadStatPreset <- FW.Mod.ModSettings.getSetting("BadStatPreset").getValue();
    };
    B.Diablo.__ApplyMSUSettings();
    foreach (row in entries) FW.Mod.ModSettings.getSetting(row[0]).addCallback(function(v) { B.Diablo.__ApplyMSUSettings("change"); });
    FW.Mod.ModSettings.getSetting("BadStatPreset").addCallback(function(v) { B.Diablo.__ApplyMSUSettings("change"); });
    FW.HooksMod.hook("scripts/states/root_state",function(q)
    {
        q.onInit = @(__original) function()
        {
            local result=__original();
            B.Diablo.__ApplyMSUSettings("late");
            return result;
        };
    });
    foreach (file in ["roll", "bake", "hooks"]) ::include("pale_sovereign/bbfusion/" + file);
}, ::Hooks.QueueBucket.Late);
