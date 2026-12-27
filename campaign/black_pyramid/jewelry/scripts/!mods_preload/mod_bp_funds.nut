// ============================================================
// Black Pyramid: Abundant starting funds — a 4th "Starting Funds" option on the
// new campaign screen: 5600 crowns (High: 3000 in Hardened, 2500 in vanilla).
// Ammo, tools and medicine are the same as High.
//
// Budget index 3. Works with Hardened (adds a 4th entry to its
// ::Const.Difficulty.StartingResources, so its own code applies it) and without
// it (asset_manager.setCampaignSettings runs as High, then the money is set).
// ============================================================
::BPFunds <- {
	ID = "mod_bp_funds",
	Name = "BP丰厚资金",
	Version = "1.0.0",
	Index = 3,
	Money = 5600,
	TooltipID = "menu-screen.new-campaign.BPAbundantBudget"
};

::BPFunds.MH <- ::Hooks.register(::BPFunds.ID, ::BPFunds.Version, ::BPFunds.Name);
::Hooks.registerJS("ui/mods/bp_funds/bp_funds.js");

::BPFunds.isRu <- function()
{
	try { return ::Elemental.Lang == "ru"; } catch (e) {}
	return false;
};

::BPFunds.MH.queue([">mod_msu", ">mod_hardened", ">mod_reforged"], function()
{
	// Hardened: one more row in its resource table, copied from High.
	::BPFunds.hasHardenedTable <- false;
	if ("StartingResources" in ::Const.Difficulty)
	{
		local t = ::Const.Difficulty.StartingResources;
		while (t.len() < ::BPFunds.Index) t.push(clone t[0]);
		local row = clone t[0];
		row.Money = ::BPFunds.Money;
		if (t.len() == ::BPFunds.Index) t.push(row); else t[::BPFunds.Index] = row;
		::BPFunds.hasHardenedTable = true;
	}

	::BPFunds.MH.hook("scripts/states/world/asset_manager", function(q) {
		q.setCampaignSettings = @(__original) function( _settings )
		{
			if (_settings.BudgetDifficulty != ::BPFunds.Index || ::BPFunds.hasHardenedTable) return __original(_settings);
			// vanilla knows 0..2 only: start as High, then fill the purse
			_settings.BudgetDifficulty = 0;
			__original(_settings);
			_settings.BudgetDifficulty = ::BPFunds.Index;
			this.m.Money = ::BPFunds.Money;
		};
	});

	::BPFunds.MH.hook("scripts/ui/screens/tooltip/tooltip_events", function(q) {
		q.general_queryUIElementTooltipData = @(__original) function( _entityId, _elementId, _elementOwner )
		{
			if (_elementId != ::BPFunds.TooltipID) return __original(_entityId, _elementId, _elementOwner);
			local ru = ::BPFunds.isRu();
			local ret = [
				{ id = 1, type = "title", text = ru ? "Изобилие" : "丰厚资金" },
				{ id = 2, type = "description", text = ru
					? "Отряд начинает с полным кошелём: " + ::BPFunds.Money + " крон. Боеприпасы, инструменты и медикаменты — как при высоком бюджете."
					: "你的佣兵团将以 " + ::BPFunds.Money + " 克朗的资金开始游戏。弹药、工具和药品数量与“高额资金”难度相同。" }
			];
			if (::BPFunds.hasHardenedTable && "generateStartingDifficultyTooltip" in ::Const.Difficulty)
				::Const.Difficulty.generateStartingDifficultyTooltip(ret, ::BPFunds.Index);
			return ret;
		};
	});
});
