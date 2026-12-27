// ============================================================
// Black Pyramid: shop list fix
//
// Somewhere in the mod list a town's marketplace gets its shop list refreshed
// with no list at all (settlement.onUpdateShopList("building.marketplace", null),
// called from settlement.updateShop; seen with Crock Pot, Hardened and the
// "sae" helmet mods in the stack). Every hook that adds items — Crock Pot,
// Hardened, Reforged and even vanilla attached locations (silk farm ...) —
// then crashes on _list.push and the game stops entering the town.
//
// This hook runs outermost (Late bucket) and hands the chain an empty list
// instead of null: nothing crashes; the items those hooks add go nowhere, which
// is what a null list meant anyway.
// ============================================================

::BPShopListFix <- {
	ID = "mod_bp_shoplist_fix",
	Version = "1.0.0",
	Name = "黑色金字塔：商店列表修复"
};
::BPShopListFix.MH <- ::Hooks.register(::BPShopListFix.ID, ::BPShopListFix.Version, ::BPShopListFix.Name);

::BPShopListFix.MH.queue(function()
{
	::BPShopListFix.MH.hook("scripts/entity/world/settlement", function(q) {
		q.onUpdateShopList = @(__original) function( _id, _list )
		{
			if (_list == null)
			{
				::logWarning("BP shop list fix: " + _id + " in " + this.getName() + " was refreshed without a shop list, using an empty one.");
				_list = [];
			}
			return __original(_id, _list);
		};
	});
}, ::Hooks.QueueBucket.Late);
