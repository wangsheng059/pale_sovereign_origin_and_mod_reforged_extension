/*
 *  Black Pyramid: Smith — Apprentice's Pouch (сумка Подмастерья), frontend.
 *
 *  Shared helpers (slot grid) + the character screen part:
 *    a button in the stash's filter row (same picture as the Anvil button)
 *    opens a panel under the bag with the pouch slots (4 per row).
 *    Moving items: drag & drop between the stash and the pouch (and inside
 *    the pouch), or right click — stash -> pouch, pouch -> stash.
 *  The pouch data comes with the brother data (brother.bpsPouch); it is not
 *  there in battle, so nothing is shown then.
 *
 *  ES5 only (the game's browser is old).
 */
"use strict";

var BPSPouch =
{
	Open: false,          // panel open on the character screen (kept between brothers)
	Max: 12,
	ItemOwner: 'bps-pouch',
	TooltipOwner:
	{
		Character: 'bps-pouch',
		Anvil: 'bps-anvil-pouch'
	},
	ButtonImage: Path.GFX + 'ui/buttons/bps_anvil.png',
	// NOTE: the world map and battle each have their own character screen, so the
	// button and the panel are kept per screen (on its modules / datasource),
	// never in globals — a battle's screen would otherwise take them over.
	Hooks: {}
};

// Creates _count list-item slots inside _parentDiv (owner/index in the item data).
// _onRightClick(index) on right click; _setupDrag(slot, index) assigns drag & drop (optional).
BPSPouch.createSlots = function (_parentDiv, _count, _slotClass, _owner, _onRightClick, _setupDrag)
{
	var slots = [];
	for (var i = 0; i < _count; ++i)
	{
		var holder = $('<div class="bps-pouch-slot ' + _slotClass + '"/>');
		_parentDiv.append(holder);
		var slot = holder.createListItem(false);
		var data = slot.data('item') || {};
		data.index = i;
		data.owner = _owner;
		data.isEmpty = true;
		slot.data('item', data);
		(function (_index, _slot)
		{
			_slot.assignListItemRightClick(function (_item, _event)
			{
				var d = _item.data('item');
				if (!d || d.isEmpty === true) return;
				_onRightClick(_index);
			});
			if (_setupDrag) _setupDrag(_slot, _index);
		})(i, slot);
		slots.push({ Holder: holder, Slot: slot });
	}
	return slots;
};

// Fills the slots from pouch UI data ({ Capacity, Items }); slots past the capacity are hidden.
BPSPouch.fillSlots = function (_slots, _pouch, _tooltipOwner)
{
	var cap = (_pouch && 'Capacity' in _pouch) ? _pouch.Capacity : 0;
	var items = (_pouch && 'Items' in _pouch && jQuery.isArray(_pouch.Items)) ? _pouch.Items : [];
	for (var i = 0; i < _slots.length; ++i)
	{
		var s = _slots[i];
		if (i >= cap)
		{
			s.Holder.addClass('display-none');
			BPSPouch.fillSlot(s.Slot, null, _tooltipOwner);
			continue;
		}
		s.Holder.removeClass('display-none');
		BPSPouch.fillSlot(s.Slot, i < items.length ? items[i] : null, _tooltipOwner);
	}
};

BPSPouch.fillSlot = function (_slot, _item, _tooltipOwner)
{
	var data = _slot.data('item') || {};
	if (_item === undefined || _item === null || !('id' in _item) || !('imagePath' in _item))
	{
		_slot.assignListItemImage();
		_slot.assignListItemOverlayImage();
		_slot.assignListItemAmount();
		_slot.assignListItemTooltip();
		data.isEmpty = true;
		data.itemId = null;
		_slot.data('item', data);
		return;
	}
	_slot.assignListItemImage(Path.ITEMS + _item.imagePath);
	if (_item['imageOverlayPath']) _slot.assignListItemOverlayImage(Path.ITEMS + _item['imageOverlayPath']);
	else _slot.assignListItemOverlayImage();
	_slot.assignListItemAmount();
	_slot.assignListItemTooltip(_item.id, _tooltipOwner);
	data.isEmpty = false;
	data.itemId = _item.id;
	_slot.data('item', data);
};

// ============================================================
//  Character screen: the button in the stash's filter row
// ============================================================

BPSPouch.Hooks.invCreateDIV = CharacterScreenInventoryListModule.prototype.createDIV;
CharacterScreenInventoryListModule.prototype.createDIV = function (_parentDiv)
{
	BPSPouch.Hooks.invCreateDIV.call(this, _parentDiv);
	if (!this.mFilterPanel) return;

	var self = this;
	var layout = $('<div class="l-button bps-pouch-button display-none"/>');
	this.mFilterPanel.append(layout);
	this.mBPSPouchButtonLayout = layout;
	this.mBPSPouchButton = layout.createImageButton(BPSPouch.ButtonImage, function ()
	{
		BPSPouch.Open = !BPSPouch.Open;
		var pd = BPSPouch.paperdollOf(self.mDataSource);
		if (pd) pd.bps_updatePouchVisibility();
	}, '', 3);
	this.mBPSPouchButton.bindTooltip({ contentType: 'ui-element', elementId: 'bps.pouch-toggle' });
	var pd = BPSPouch.paperdollOf(this.mDataSource);
	if (pd) pd.bps_updatePouchVisibility();
};

// The paperdoll module of the same character screen (world map or battle).
BPSPouch.paperdollOf = function (_ds)
{
	return (_ds && _ds.mBPSPaperdoll) ? _ds.mBPSPaperdoll : null;
};

BPSPouch.Hooks.invDestroyDIV = CharacterScreenInventoryListModule.prototype.destroyDIV;
CharacterScreenInventoryListModule.prototype.destroyDIV = function ()
{
	if (this.mBPSPouchButton)
	{
		this.mBPSPouchButton.unbindTooltip();
		this.mBPSPouchButton.remove();
		this.mBPSPouchButton = null;
	}
	if (this.mBPSPouchButtonLayout)
	{
		this.mBPSPouchButtonLayout.remove();
		this.mBPSPouchButtonLayout = null;
	}
	BPSPouch.Hooks.invDestroyDIV.call(this);
};

// ============================================================
//  Character screen: the panel under the bag
// ============================================================

BPSPouch.Hooks.createDIV = CharacterScreenPaperdollModule.prototype.createDIV;
CharacterScreenPaperdollModule.prototype.createDIV = function (_parentDiv)
{
	BPSPouch.Hooks.createDIV.call(this, _parentDiv);
	var self = this;
	if (this.mDataSource) this.mDataSource.mBPSPaperdoll = this;

	this.mBPSPouchPanel = $('<div class="bps-pouch-panel display-none"/>');
	this.mContainer.append(this.mBPSPouchPanel);
	this.mBPSPouchTitle = $('<div class="bps-pouch-title title-font-normal font-bold font-color-title"/>');
	this.mBPSPouchPanel.append(this.mBPSPouchTitle);
	var grid = $('<div class="bps-pouch-grid"/>');
	this.mBPSPouchPanel.append(grid);

	var screen = this.mContainer.closest('.character-screen');
	if (screen.length === 0) screen = $('.character-screen');
	this.mBPSPouchSlots = BPSPouch.createSlots(grid, BPSPouch.Max, 'is-character', BPSPouch.ItemOwner,
		function (_index) { self.bps_pouchToStash(_index); },
		function (_slot, _index) { self.bps_setupPouchDrag(_slot, _index, screen); });

	this.mBPSPouchData = null;
	this.mBPSPouchBrotherId = null;
};

// Drag & drop of a pouch slot:
//   pouch item dropped on the stash   -> into the stash (dragEnd below);
//   stash item dropped on a pouch slot -> into the pouch, at that slot if free;
//   pouch item dropped on a pouch slot -> the two slots swap.
CharacterScreenPaperdollModule.prototype.bps_setupPouchDrag = function (_slot, _index, _screen)
{
	var self = this;

	// Returning false makes the dragged item fly back to its slot (as in vanilla).
	var dragEnd = function (_source, _target, _proxy)
	{
		if (_target === undefined || _target === null || _target.length === 0) return false;
		var t = _target.data('item');
		if (!t || !('owner' in t)) return false;
		if (t.owner === BPSPouch.ItemOwner)
		{
			var s = _proxy.data('item');
			return !!(s && s.isAllowedToDrop === true);   // set by the slot's drop
		}
		if (t.owner === CharacterScreenIdentifier.ItemOwner.Stash)
		{
			var ds = self.mDataSource;
			if (ds && ds.mStashSpaceUsed >= ds.mStashSpaceMax) return false;   // no room in the stash
			self.bps_pouchToStash(_index);
			return true;
		}
		return false;
	};

	var drop = function (_source, _target, _proxy)
	{
		var s = _proxy.data('item');
		var t = _target.data('item');
		if (!s || !t || !('owner' in s)) return;
		var targetIndex = ('index' in t) ? t.index : null;

		s.isAllowedToDrop = false;   // anything not accepted below flies back
		_proxy.data('item', s);

		if (s.owner === CharacterScreenIdentifier.ItemOwner.Stash && 'itemId' in s && s.itemId !== null)
		{
			if (!self.bps_canTakeFromStash(s)) return;
			s.isAllowedToDrop = true;
			_proxy.data('item', s);
			self.bps_callPouch('bps_onStashItemToPouch', [self.mBPSPouchBrotherId, s.itemId, targetIndex]);
			return;
		}
		if (s.owner === BPSPouch.ItemOwner && 'index' in s && targetIndex !== null && s.index !== targetIndex)
		{
			s.isAllowedToDrop = true;
			_proxy.data('item', s);
			self.bps_callPouch('bps_onPouchSwap', [self.mBPSPouchBrotherId, s.index, targetIndex]);
		}
	};

	_slot.assignListItemDragAndDrop(_screen, null, dragEnd, drop);
};

// A stash item may go into the pouch: allowed kind (flag from the backend) and a free slot.
CharacterScreenPaperdollModule.prototype.bps_canTakeFromStash = function (_sourceData)
{
	var pouch = this.mBPSPouchData;
	if (!pouch || pouch.Count >= pouch.Capacity) return false;
	var ds = this.mDataSource;
	var list = ds ? ds.mStashList : null;
	if (!list || !jQuery.isArray(list)) return false;
	for (var i = 0; i < list.length; ++i)
	{
		var it = list[i];
		if (it && it[CharacterScreenIdentifier.Item.Id] === _sourceData.itemId) return it.bpsPouchOk === true;
	}
	return false;
};

BPSPouch.Hooks.destroyDIV = CharacterScreenPaperdollModule.prototype.destroyDIV;
CharacterScreenPaperdollModule.prototype.destroyDIV = function ()
{
	if (this.mBPSPouchSlots)
	{
		for (var i = 0; i < this.mBPSPouchSlots.length; ++i) this.mBPSPouchSlots[i].Slot.assignListItemTooltip();
		this.mBPSPouchSlots = null;
	}
	if (this.mBPSPouchPanel)
	{
		this.mBPSPouchPanel.empty();
		this.mBPSPouchPanel.remove();
		this.mBPSPouchPanel = null;
	}
	if (this.mDataSource && this.mDataSource.mBPSPaperdoll === this) this.mDataSource.mBPSPaperdoll = null;
	BPSPouch.Hooks.destroyDIV.call(this);
};

BPSPouch.Hooks.onBrotherSelected = CharacterScreenPaperdollModule.prototype.onBrotherSelected;
CharacterScreenPaperdollModule.prototype.onBrotherSelected = function (_dataSource, _brother)
{
	BPSPouch.Hooks.onBrotherSelected.call(this, _dataSource, _brother);
	if (!this.mBPSPouchPanel) return;

	var pouch = (_brother !== null && typeof (_brother) === 'object' && 'bpsPouch' in _brother) ? _brother.bpsPouch : null;
	this.mBPSPouchData = pouch;
	this.mBPSPouchBrotherId = (_brother !== null && CharacterScreenIdentifier.Entity.Id in _brother) ? _brother[CharacterScreenIdentifier.Entity.Id] : null;

	if (pouch !== null && pouch !== undefined)
	{
		this.mBPSPouchTitle.html(pouch.Title + ' (' + pouch.Count + '/' + pouch.Capacity + ')');
		BPSPouch.fillSlots(this.mBPSPouchSlots, pouch, BPSPouch.TooltipOwner.Character);
	}
	this.bps_updatePouchVisibility();
};

CharacterScreenPaperdollModule.prototype.bps_updatePouchVisibility = function ()
{
	if (!this.mBPSPouchPanel) return;
	var has = this.mBPSPouchData !== null && this.mBPSPouchData !== undefined;
	var inv = this.mDataSource ? this.mDataSource.mInventoryModule : null;
	var layout = inv ? inv.mBPSPouchButtonLayout : null;
	var button = inv ? inv.mBPSPouchButton : null;

	if (layout)
	{
		if (has) layout.removeClass('display-none').addClass('display-block');
		else layout.removeClass('display-block').addClass('display-none');
	}

	if (has && BPSPouch.Open)
	{
		this.mBPSPouchPanel.removeClass('display-none');
		this.mContainer.addClass('bps-pouch-open');
		this.bps_alignPouchBackground();
		if (button) button.addClass('is-active');
	}
	else
	{
		this.mBPSPouchPanel.addClass('display-none');
		this.mContainer.removeClass('bps-pouch-open');
		if (button) button.removeClass('is-active');
	}
};

// The panel uses the character screen's own background picture
// (gfx/ui/skin/background_inventory.png, drawn on .character-screen-statuetes —
// a centred 142.1 x 90.6 rem block — from its top-left corner). The picture has
// the equipment slots, skill rows and planks painted on it, so the panel shows
// the plain part under the company's stash list (right panel) instead.
CharacterScreenPaperdollModule.prototype.bps_alignPouchBackground = function ()
{
	try
	{
		var root = this.mContainer.closest('.character-screen');
		if (root.length === 0) root = $('body');
		var screen = root.find('.character-screen-statuetes:first');
		var list = root.find('.inventory-list-module .l-list-container:first');
		if (screen.length === 0 || list.length === 0) return;
		var s = screen.offset();
		var l = list.offset();
		var rem = parseFloat($('html').css('font-size')) || 10;
		var bx = -(l.left - s.left) - rem;
		var by = -(l.top - s.top) - rem;
		this.mBPSPouchPanel.css('background-position', bx + 'px ' + by + 'px');
	}
	catch (e) {}
};

CharacterScreenPaperdollModule.prototype.bps_pouchToStash = function (_index)
{
	this.bps_callPouch('bps_onPouchItemToStash', [this.mBPSPouchBrotherId, _index]);
};

CharacterScreenPaperdollModule.prototype.bps_callPouch = function (_method, _args)
{
	var ds = this.mDataSource;
	if (!ds || ds.mSQHandle === null || this.mBPSPouchBrotherId === null) return;
	var self = this;
	SQ.call(ds.mSQHandle, _method, _args, function (_data)
	{
		BPSPouch.applyCharacterResult(ds, _data, self);
	});
};

// Same handling as the vanilla equip callback: stash + brother.
BPSPouch.applyCharacterResult = function (_ds, _data, _module)
{
	if (_data === undefined || _data === null || typeof (_data) !== 'object') return;
	if ('bpsError' in _data)
	{
		// refused (should not happen after the client-side checks): nothing to show,
		// the item simply stays where it was
		return;
	}
	if ('stashSpaceUsed' in _data) _ds.mStashSpaceUsed = _data.stashSpaceUsed;
	if ('stashSpaceMax' in _data) _ds.mStashSpaceMax = _data.stashSpaceMax;
	try { _ds.mInventoryModule.updateSlotsLabel(); } catch (e) {}

	if (CharacterScreenIdentifier.QueryResult.Stash in _data)
	{
		var stashData = _data[CharacterScreenIdentifier.QueryResult.Stash];
		if (stashData !== null && jQuery.isArray(stashData)) _ds.updateStash(stashData);
	}
	if (CharacterScreenIdentifier.QueryResult.Brother in _data)
	{
		var brotherData = _data[CharacterScreenIdentifier.QueryResult.Brother];
		if (brotherData !== null && CharacterScreenIdentifier.Entity.Id in brotherData) _ds.updateBrother(brotherData);
	}
};
