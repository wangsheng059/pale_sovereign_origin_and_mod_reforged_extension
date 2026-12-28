// Accessory Companions -- modern Hooks + MSU entry point.
// Phase 2 complete: modern hooks, D4-D17 addressed (see docs/DEFECTS.md).
// Frozen mod ID: mod_AC

::AC <- {
	ID = "mod_AC",
	Version = "3.0.0",
	Name = "亡灵主宰·驯兽与伙伴",
	Mod = null
};

// 驯兽成功率倍数：优先读模组设置，读不到时用 companions_library.nut 里的默认值。
::include("mod_AC/capture_registry");
::include("mod_AC/acquisition");

::AC.getTameChanceMult <- function()
{
	try
	{
		if (::AC.Mod != null)
			return ::AC.Mod.ModSettings.getSetting("TameChanceMult").getValue().tofloat();
	}
	catch (e) {}

	try
	{
		if ("TameChanceMult" in ::Const.Companions)
			return ::Const.Companions.TameChanceMult;
	}
	catch (e) {}

	return 15.0;
};

::AC.HooksMod <- ::Hooks.register(::AC.ID, ::AC.Version, ::AC.Name);
::AC.HooksMod.require([
	"mod_msu >= 1.7.0",
	"mod_modern_hooks >= 0.4.0"
]);

// After MSU so ::MSU.Class.Mod is available. Hook files register via ::AC.HooksMod.
::AC.HooksMod.queue(">mod_msu", function()
{
	::AC.Mod = ::MSU.Class.Mod(::AC.ID, ::AC.Version, ::AC.Name);

	local page = ::AC.Mod.ModSettings.addPage("General", "驯兽");
	page.addRangeSetting("TameChanceMult", 15, 1, 50, 1,
		"驯服成功率倍数",
		"仅活人兄弟可驯兽，倍率默认为 15。成功率为目标已损失的生命比例 × 50% ×（倍率 ÷ 15）× 决心系数。决心系数按决心除以 100 计算，最低为 0.2，最高为 1。驯兽师再乘 1.35，目标被定身时再乘 1.2。最终上限为 100%。不影响死灵法师掉书或蛛卵掉落。");

	// CSS only for tall companion tooltips. Do NOT register LateJS that patches
	// TooltipModule.setupUITooltip -- that fights MSU Nested Tooltips / Reforged
	// and can blank tooltips on non-companion items.
	::Hooks.registerCSS("ui/mods/companions_tooltip.css");

	// Shared full companion tooltip builder (used by foundation + outer guard).
	::include("mod_AC/companion_tooltip");

	foreach (file in ::IO.enumerateFiles("mod_AC/hooks"))
	{
		// Tooltip guard is registered in a later queue so it wraps Reforged.
		if (file.find("zz_item_tooltip_guard") != null)
			continue;

		::include(file);
	}
});

// After Reforged (when present) so our getTooltip try/catch is outside RF's
// crafting-blueprint walk that throws on broken PreviewCraftable.getName().
// Pairs with early item_tooltip_cache (included above) which stores the full
// pre-RF tooltip so we can restore stats instead of a bare name/worth panel.
::AC.HooksMod.queue([
	">mod_msu",
	">mod_reforged"
], function()
{
	::include("mod_AC/hooks/zz_item_tooltip_guard");
});
