local tacticalTooltipPage = ::ModMaxiTooltips.Mod.ModSettings.addPage("Settings");

// Settings inherited from Reforged
// tacticalTooltipPage.addDivider( "actor_information_divider" );
tacticalTooltipPage.addTitle( "actor_information_title", "角色信息" );
tacticalTooltipPage.addEnumSetting("TacticalTooltip_Attributes", "All", ["All", "AI Only", "Player Only", "None"], "显示属性", "在战术提示中为单位显示近战技能、近战防御等属性。");
tacticalTooltipPage.addEnumSetting("TacticalTooltip_Effects", "All", ["All", "AI Only", "Player Only", "None"], "显示效果", "在战术提示中为单位显示状态效果。");
tacticalTooltipPage.addEnumSetting("TacticalTooltip_Perks", "All", ["All", "AI Only", "Player Only", "None"],  "显示特技", "在战术提示中为单位显示特技。");
tacticalTooltipPage.addEnumSetting("TacticalTooltip_EquippedItems", "All", ["All", "AI Only", "Player Only", "None"], "显示已装备物品", "在战术提示中为单位显示已装备的物品。");
tacticalTooltipPage.addEnumSetting("TacticalTooltip_BagItems", "All", ["All", "AI Only", "Player Only", "None"],  "显示背包物品", "在战术提示中为单位显示背包中的物品。");
tacticalTooltipPage.addEnumSetting("TacticalTooltip_ActiveSkills", "All", ["All", "AI Only", "Player Only", "None"], "显示主动技能", "在战术提示中为单位显示所有可用的主动技能。");

tacticalTooltipPage.addRangeSetting("CollapseEffectsWhenX", 5, 0, 20, 1, "效果折叠阈值", "当状态效果数量低于此值时，所有效果均显示图标并独占一行，否则将合并为一段文字以节省空间。");
tacticalTooltipPage.addRangeSetting("CollapsePerksWhenX", 0, 0, 20, 1, "特技折叠阈值", "当特技数量低于此值时逐行显示文字；达到或超过此值时合并显示（关闭“以文本形式折叠”即为图标阵列，0 表示始终显示图标阵列）。");
tacticalTooltipPage.addRangeSetting("CollapseActivesWhenX", 0, 0, 20, 1, "主动技能折叠阈值", "当主动技能数量低于此值时逐行显示文字；达到或超过此值时合并显示（关闭“以文本形式折叠”即为图标阵列，0 表示始终显示图标阵列）。");
tacticalTooltipPage.addBooleanSetting("TacticalTooltip_CollapseAsText", false, "以文本形式折叠", "启用后，技能折叠时显示其名称文本；否则折叠时显示其图标。");
tacticalTooltipPage.addBooleanSetting("ShowStatusPerkAndEffect", true, "同时显示状态型特技及其效果", "某些特长同时也是状态效果。通常，它们的效果在满足特定条件前是隐藏的。启用此设置后，即使这些特长已作为状态效果显示，（例如其效果处于激活状态）。 仍会在特技分类中一并列出。若禁用，则当它们出现在效果分类下时，将从特技分类中隐藏。此举有助于节省提示框的空间。");
tacticalTooltipPage.addBooleanSetting("HeaderForEmptyCategories", false, "为空分类显示标题");
