// The smith depends on the registry and store even in campaigns without combat channels.
::Elemental <- {
    ID = "mod_elemental_reforged", Version = "1.0.0", Name = "元素与物理抗性", Lang = "zh",
    Schools = ["Fire", "Ice", "Thunder", "Acid", "Holy", "Necro"],
    Keys = ["Physical", "Magic", "Fire", "Ice", "Thunder", "Acid", "Holy", "Necro"],
    Names = ["物理", "魔法", "火焰", "冰霜", "雷电", "强酸", "圣光", "死灵"],
    function L(en, ru, zh = null)
    {
        if (zh != null) return zh;
        for (local i = 0; i < ru.len(); ++i)
            if ((ru[i] & 255) >= 227 && (ru[i] & 255) <= 233) return ru;
        return en;
    },
    function enabled()
    {
        if ("PaleSovereign" in ::getroottable() && "FH" in ::PaleSovereign)
        {
            local f = ::PaleSovereign.FH;
            if ("D" in f && f.D != null && "ElementalPhys" in f.D.Locked) return f.D.Locked.ElementalPhys;
        }
        return "Mod" in this && this.Mod.ModSettings.getSetting("ElementalPhys_Enabled").getValue();
    },
    function breakdown() { return this.Mod.ModSettings.getSetting("ElementalPhys_ShowBreakdown").getValue(); },
    function sparseTooltip()
    {
        if (!("Mod" in this) || this.Mod == null) return true;
        local s = this.Mod.ModSettings.getSetting("ElementalPhys_SparseTooltip");
        return s != null ? s.getValue() : true;
    }
};
local E = ::Elemental;
E.HooksMod <- ::Hooks.register(E.ID, E.Version, E.Name);
E.HooksMod.require("mod_msu", "mod_reforged", "mod_dynamic_perks");
::include("pale_sovereign/elemental/store");
E.HooksMod.queue([">mod_msu", ">mod_reforged", ">mod_dynamic_perks"], function()
{
    E.Mod <- ::MSU.Class.Mod(E.ID, E.Version, E.Name);
    local page = E.Mod.ModSettings.addPage("ElementalPhys", "元素与物理抗性");
    page.addBooleanSetting("ElementalPhys_Enabled", true, "启用元素与物理抗性", "新战役开始时锁定。开启甲后物理抗性、魔法抗性、六系元素、油膏与特技。");
    page.addBooleanSetting("ElementalPhys_MinimumDamage", true, "最低 1 点伤害", "护甲、防护与抗性结算后仍有正生命伤害时，取整至少为 1。混合伤害合并计算。未命中、免疫、完全格挡、纯破甲与非致死下限不变。坐骑按自身实际承伤计算。");
    page.addBooleanSetting("ElementalPhys_ShowBreakdown", false, "展开抗性来源", "悬停抗性图标时列出先天、装备和临时效果。");
    page.addBooleanSetting("ElementalPhys_SparseTooltip", true, "精简抗性栏（隐藏 0% 项）", "开启后战中悬停框仅显示非 0%、免疫或当前攻击命中的抗性栏；全 0% 且无异常时隐藏整栏。");
    ::include("pale_sovereign/elemental/item_stream");
    foreach (part in ["resistance_data", "resistance", "weapon", "channels", "effects", "damage", "perks", "sources", "estimate"])
        ::include("pale_sovereign/elemental/" + part);
});
E.HooksMod.queue([">mod_dynamic_perks",">mod_reforged"],function()
{
    E.installSurfaces();
    if (::DynamicPerks.PerkGroups.findById("pg.elem")==null)
        ::DynamicPerks.PerkGroups.add(::new("pale_sovereign/elemental/pg_elem"));
},::Hooks.QueueBucket.AfterHooks);
