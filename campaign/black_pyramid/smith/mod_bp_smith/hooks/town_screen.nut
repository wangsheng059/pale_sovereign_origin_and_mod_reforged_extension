// ============================================================
// Black Pyramid: Smith — town screen wiring
//
//   * world_town_screen: owns the anvil module (created next to the vanilla
//     modules), can show it, and returns anvil items when the town closes;
//   * town_shop_dialog_module: tells the shop window whether to show the
//     Anvil button, and opens the anvil when it is pressed;
//   * tooltip_events: tooltips of the Anvil button / window and of the items
//     lying on the anvil (owner "bps-anvil");
//   * world_state: anvil items go back to the stash before every save.
// ============================================================

::BPSmith.AnvilModule <- null;

::BPSmith.isAnvilShop <- function( _shop )
{
	if (_shop == null) return false;
	local id = null;
	try { id = _shop.getID(); } catch (e) { return false; }
	foreach (b in ::BPSmith.Config.AnvilBuildings)
		if (b == id) return true;
	return false;
};

::BPSmith.returnAnvilItems <- function()
{
	if (::BPSmith.AnvilModule == null) return;
	try { ::BPSmith.AnvilModule.returnAll(); }
	catch (e) { ::logError("BP Smith: returning anvil items failed: " + e); }
};

// ── Town screen ──
::BPSmith.MH.hook("scripts/ui/screens/world/world_town_screen", function(q) {
	q.m.BPS_AnvilDialogModule <- null;

	q.create = @(__original) function()
	{
		__original();
		local mod = this.new("scripts/ui/screens/world/modules/world_town_screen/bps_anvil_dialog_module");
		mod.setParent(this);
		mod.connectUI(this.m.JSHandle);
		this.m.BPS_AnvilDialogModule = mod;
		::BPSmith.AnvilModule = mod;
	};

	q.destroy = @(__original) function()
	{
		if (this.m.BPS_AnvilDialogModule != null)
		{
			this.m.BPS_AnvilDialogModule.destroy();
			this.m.BPS_AnvilDialogModule = null;
			::BPSmith.AnvilModule = null;
		}
		__original();
	};

	q.clear = @(__original) function()
	{
		__original();
		if (this.m.BPS_AnvilDialogModule != null) this.m.BPS_AnvilDialogModule.clear();
	};

	q.hide = @(__original) function()
	{
		if (this.m.BPS_AnvilDialogModule != null) this.m.BPS_AnvilDialogModule.returnAll();
		__original();
	};

	q.bps_getAnvilDialogModule <- function()
	{
		return this.m.BPS_AnvilDialogModule;
	};

	q.bps_showAnvilDialog <- function()
	{
		if (this.m.JSHandle != null && this.isVisible() && this.m.BPS_AnvilDialogModule != null)
		{
			this.m.LastActiveModule = this.m.BPS_AnvilDialogModule;
			this.Tooltip.hide();
			this.m.JSHandle.asyncCall("bps_showAnvilDialog", this.m.BPS_AnvilDialogModule.queryData());
		}
	};

	q.showLastActiveDialog = @(__original) function()
	{
		if (this.m.LastActiveModule != null && this.m.LastActiveModule == this.m.BPS_AnvilDialogModule)
		{
			this.bps_showAnvilDialog();
			return;
		}
		__original();
	};
});

// ── Shop window: Anvil button ──
::BPSmith.MH.hook("scripts/ui/screens/world/modules/world_town_screen/town_shop_dialog_module", function(q) {
	q.queryShopInformation = @(__original) function()
	{
		local ret = __original();
		try {
			ret.BPS_Anvil <- {
				Visible = ::BPSmith.isAnvilShop(this.m.Shop),
				Enabled = ::BPSmith.hasSmith()
			};
		} catch (e) {}
		return ret;
	};

	q.bps_onAnvilButtonClicked <- function()
	{
		if (!::BPSmith.isAnvilShop(this.m.Shop) || !::BPSmith.hasSmith()) return;
		this.m.Parent.bps_showAnvilDialog();
	};
});

// ── Tooltips ──
::BPSmith.MH.hook("scripts/ui/screens/tooltip/tooltip_events", function(q) {
	q.general_queryUIElementTooltipData = @(__original) function( _entityId, _elementId, _elementOwner )
	{
		switch (_elementId)
		{
			case "bps.anvil-button":
				local ret = [
					{ id = 1, type = "title", text = ::BPSmith.T("AnvilButtonTitle") },
					{ id = 2, type = "description", text = ::BPSmith.T("AnvilButtonText") }
				];
				if (!::BPSmith.hasSmith())
					ret.push({ id = 3, type = "text", icon = "ui/tooltips/warning.png",
						text = "[color=" + ::Const.UI.Color.NegativeValue + "]" + ::BPSmith.Tf("AnvilButtonNoSmith", "" + ::BPSmith.Config.SmithMinLevel) + "[/color]" });
				return ret;

			case "bps.anvil-smelt":
				return [
					{ id = 1, type = "title", text = ::BPSmith.T("ButtonSmelt") },
					{ id = 2, type = "description", text = ::BPSmith.T("SmeltTooltip") }
				];

			case "bps.anvil-forge":
				local action = "forge";
				try { if (::BPSmith.AnvilModule != null) action = ::BPSmith.AnvilModule.getAction(); } catch (e) {}
				if (action == "temper") return [
					{ id = 1, type = "title", text = ::BPSmith.T("ButtonTemper") },
					{ id = 2, type = "description", text = ::BPSmith.T("TemperTooltip") }
				];
				if (action == "cast") return [
					{ id = 1, type = "title", text = ::BPSmith.T("ButtonCast") },
					{ id = 2, type = "description", text = ::BPSmith.Tf("CastTooltip", "" + ::BPSmith.Config.CastWeightNeeded) }
				];
				return [
					{ id = 1, type = "title", text = ::BPSmith.T("ButtonForge") },
					{ id = 2, type = "description", text = ::BPSmith.T("ForgeTooltip") }
				];

			case "bps.anvil-name":
				return [
					{ id = 1, type = "title", text = ::BPSmith.T("NameLabel") },
					{ id = 2, type = "description", text = ::BPSmith.T("NameTooltip") }
				];
		}
		return __original(_entityId, _elementId, _elementOwner);
	};

	// Items on the anvil and stash items shown in the anvil window.
	// (In the world map the game asks strategic_queryUIItemTooltipData.)
	q.strategic_queryUIItemTooltipData = @(__original) function( _entityId, _itemId, _itemOwner )
	{
		if (_itemOwner == "bps-anvil")
		{
			local item = ::BPSmith.AnvilModule != null ? ::BPSmith.AnvilModule.getItemByInstanceID(_itemId) : null;
			if (item == null) return null;
			local ret = item.getTooltip();
			ret.push({ id = 1, type = "hint", icon = "ui/icons/mouse_right_button.png", text = ::BPSmith.T("HintToStash") });
			return ret;
		}
		if (_itemOwner == "bps-anvil-stash")
		{
			local result = this.Stash.getItemByInstanceID(_itemId);
			if (result == null) return null;
			local ret = result.item.getTooltip();
			if (::BPSmith.AnvilModule != null && !("Error" in ::BPSmith.AnvilModule.findSlotFor(result.item)))
				ret.push({ id = 1, type = "hint", icon = "ui/icons/mouse_right_button.png", text = ::BPSmith.T("HintToAnvil") });
			return ret;
		}
		return __original(_entityId, _itemId, _itemOwner);
	};
});

// ── Saving: nothing may stay on the anvil. Loading: apprentices get the Smith group ──
::BPSmith.MH.hook("scripts/states/world_state", function(q) {
	q.onSerialize = @(__original) function( _out )
	{
		::BPSmith.returnAnvilItems();
		__original(_out);
	};

	// Apprentices already in the company get the Smith group (once).
	q.onDeserialize = @(__original) function( _in )
	{
		__original(_in);
		::BPSmith.giveGroupToApprentices();
	};
});
