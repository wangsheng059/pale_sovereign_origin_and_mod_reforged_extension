/*
 *  Black Pyramid: Smith — Anvil dialog (frontend)
 *
 *  Layout follows the vanilla shop window:
 *    left   — company stash (drag & drop, right click sends an item to the anvil)
 *    middle — sort / filter buttons
 *    right  — the anvil: top slot, Smelt / Forge, name field, 4 ingot slots
 *             and a separate schematic slot; below — the forging smith's
 *             pouch (click a material to put it on the anvil).
 *
 *  All rules live in the backend (bps_anvil_dialog_module.nut). Every action
 *  returns a full update (stash + anvil + state) which is simply re-rendered.
 *
 *  ES5 only (the game's browser is old).
 */
"use strict";

var BPSAnvil =
{
	ItemOwner:
	{
		Stash: 'bps-anvil.stash',
		Anvil: 'bps-anvil.anvil',
		Pouch: 'bps-anvil.pouch'
	},
	// Tooltip owners understood by the backend
	TooltipOwner:
	{
		Stash: 'bps-anvil-stash',
		Anvil: 'bps-anvil'
	},
	SlotCount: 6,
	// Faded hints in empty anvil slots: top (none), 4 ingots, schematic
	SlotHints: [
		null,
		Path.GFX + 'ui/items/misc/bp_smith_ingot_ghost.png',
		Path.GFX + 'ui/items/misc/bp_smith_ingot_ghost.png',
		Path.GFX + 'ui/items/misc/bp_smith_ingot_ghost.png',
		Path.GFX + 'ui/items/misc/bp_smith_ingot_ghost.png',
		Path.GFX + 'ui/items/misc/bp_smith_schematic_ghost.png'
	]
};

var BPSAnvilDialogModule = function (_parent)
{
	this.mSQHandle = null;
	this.mParent = _parent;
	this.mEventListener = null;

	this.mContainer = null;
	this.mDialogContainer = null;

	this.mAssets = new WorldTownScreenAssets(_parent);

	// stash
	this.mStashListContainer = null;
	this.mStashListScrollContainer = null;
	this.mStashSlots = [];
	this.mStashSlotSizeContainer = null;
	this.mStashSlotSizeLabel = null;
	this.mStashHeader = null;

	// middle buttons
	this.mSortButton = null;
	this.mFilterAllButton = null;
	this.mFilterWeaponsButton = null;
	this.mFilterMiscButton = null;

	// anvil
	this.mAnvilPanel = null;
	this.mAnvilHeader = null;
	this.mAnvilSlots = [];
	this.mSmeltButton = null;
	this.mForgeButton = null;
	this.mNameLabel = null;
	this.mNameInput = null;
	this.mHintLabel = null;
	this.mSmithLabel = null;
	this.mPouchContainer = null;
	this.mPouchLabel = null;
	this.mPouchSlots = [];

	// footer
	this.mBackButton = null;

	this.mTexts = null;
	this.mLastHint = '';
	this.mIsVisible = false;
};

// ============================================================
//  Connection
// ============================================================

BPSAnvilDialogModule.prototype.isConnected = function ()
{
	return this.mSQHandle !== null;
};

BPSAnvilDialogModule.prototype.onConnection = function (_handle)
{
	this.mSQHandle = _handle;
	if (this.mEventListener !== null && ('onModuleOnConnectionCalled' in this.mEventListener))
		this.mEventListener.onModuleOnConnectionCalled(this);
};

BPSAnvilDialogModule.prototype.onDisconnection = function ()
{
	this.mSQHandle = null;
	if (this.mEventListener !== null && ('onModuleOnDisconnectionCalled' in this.mEventListener))
		this.mEventListener.onModuleOnDisconnectionCalled(this);
};

BPSAnvilDialogModule.prototype.registerEventListener = function (_listener)
{
	this.mEventListener = _listener;
};

// ============================================================
//  DOM
// ============================================================

BPSAnvilDialogModule.prototype.createDIV = function (_parentDiv)
{
	var self = this;

	this.mContainer = $('<div class="l-bps-anvil-dialog-container display-none opacity-none"/>');
	_parentDiv.append(this.mContainer);
	this.mDialogContainer = this.mContainer.createDialog('', '', '', true, 'dialog-1024-768');

	// assets bar
	var tabButtonsContainer = $('<div class="l-tab-container"/>');
	this.mDialogContainer.findDialogTabContainer().append(tabButtonsContainer);
	this.mAssets.createDIV(tabButtonsContainer);

	var content = this.mDialogContainer.findDialogContentContainer();

	// ── left: stash ──
	var leftColumn = $('<div class="column is-left"/>');
	content.append(leftColumn);
	this.mStashHeader = $('<div class="row is-header title-font-normal font-bold font-color-title">物资箱</div>');
	leftColumn.append(this.mStashHeader);
	var contentRow = $('<div class="row is-content"/>');
	leftColumn.append(contentRow);
	var listLayout = $('<div class="l-list-container"></div>');
	contentRow.append(listLayout);
	this.mStashListContainer = listLayout.createList(1.24);
	this.mStashListScrollContainer = this.mStashListContainer.findListScrollContainer();

	// ── middle: sort / filters ──
	var middleColumn = $('<div class="column is-middle"/>');
	content.append(middleColumn);
	contentRow = $('<div class="row is-content"/>');
	middleColumn.append(contentRow);
	var buttonContainer = $('<div class="button-container"/>');
	contentRow.append(buttonContainer);

	var layout = $('<div class="l-button is-sort"/>');
	buttonContainer.append(layout);
	this.mSortButton = layout.createImageButton(Path.GFX + Asset.BUTTON_SORT, function ()
	{
		self.callBackend('onSortButtonClicked', null);
	}, '', 3);

	layout = $('<div class="l-button is-all-filter"/>');
	buttonContainer.append(layout);
	this.mFilterAllButton = layout.createImageButton(Path.GFX + Asset.BUTTON_ALL_FILTER, function ()
	{
		self.setActiveFilter(self.mFilterAllButton);
		self.callBackend('onFilter', 'all');
	}, '', 3);
	this.mFilterAllButton.addClass('is-active');

	layout = $('<div class="l-button is-weapons-filter"/>');
	buttonContainer.append(layout);
	this.mFilterWeaponsButton = layout.createImageButton(Path.GFX + Asset.BUTTON_WEAPONS_FILTER, function ()
	{
		self.setActiveFilter(self.mFilterWeaponsButton);
		self.callBackend('onFilter', 'weapons');
	}, '', 3);

	layout = $('<div class="l-button is-misc-filter"/>');
	buttonContainer.append(layout);
	this.mFilterMiscButton = layout.createImageButton(Path.GFX + Asset.BUTTON_MISC_FILTER, function ()
	{
		self.setActiveFilter(self.mFilterMiscButton);
		self.callBackend('onFilter', 'misc');
	}, '', 3);

	this.mStashSlotSizeContainer = $('<div class="slot-count-container"/>');
	buttonContainer.append(this.mStashSlotSizeContainer);
	var slotSizeImage = $('<img/>');
	slotSizeImage.attr('src', Path.GFX + Asset.ICON_BAG);
	this.mStashSlotSizeContainer.append(slotSizeImage);
	this.mStashSlotSizeLabel = $('<div class="label text-font-small font-bold font-color-value"/>');
	this.mStashSlotSizeContainer.append(this.mStashSlotSizeLabel);

	// ── right: anvil ──
	var rightColumn = $('<div class="column is-right"/>');
	content.append(rightColumn);
	this.mAnvilHeader = $('<div class="row is-header title-font-normal font-bold font-color-title"></div>');
	rightColumn.append(this.mAnvilHeader);
	contentRow = $('<div class="row is-content"/>');
	rightColumn.append(contentRow);

	this.mAnvilPanel = $('<div class="bps-anvil-panel"/>');
	contentRow.append(this.mAnvilPanel);

	var screen = $('.world-town-screen');
	var slotClasses = ['is-top', 'is-ingot-1', 'is-ingot-2', 'is-ingot-3', 'is-ingot-4', 'is-schematic'];
	this.mAnvilSlots = [];
	for (var i = 0; i < BPSAnvil.SlotCount; ++i)
	{
		var holder = $('<div class="bps-anvil-slot ' + slotClasses[i] + '"/>');
		this.mAnvilPanel.append(holder);
		this.mAnvilSlots.push(this.createItemSlot(BPSAnvil.ItemOwner.Anvil, i, holder, screen, BPSAnvil.SlotHints[i]));
	}

	// Smelt / Forge
	layout = $('<div class="bps-anvil-button is-smelt"/>');
	this.mAnvilPanel.append(layout);
	this.mSmeltButton = layout.createTextButton('熔炼', function ()
	{
		self.smelt(false);
	}, '', 1);

	layout = $('<div class="bps-anvil-button is-forge"/>');
	this.mAnvilPanel.append(layout);
	this.mForgeButton = layout.createTextButton('锻造', function ()
	{
		self.forge();
	}, '', 1);

	// Name
	this.mNameLabel = $('<div class="bps-anvil-name-label text-font-normal font-color-label font-bottom-shadow">名称</div>');
	this.mAnvilPanel.append(this.mNameLabel);
	var inputLayout = $('<div class="bps-anvil-name-input"/>');
	this.mAnvilPanel.append(inputLayout);
	this.mNameInput = inputLayout.createInput('', 0, 32, 1, null, 'title-font-normal font-bold font-color-brother-name', function ()
	{
		if (self.mForgeButton.isEnabled()) self.forge();
	});
	// Keep keystrokes inside the field (no game hotkeys while typing).
	this.mNameInput.on('keydown.bps keyup.bps keypress.bps', function (_event)
	{
		_event.stopPropagation();
	});

	// Hint + smith
	this.mHintLabel = $('<div class="bps-anvil-hint text-font-normal font-color-description font-bottom-shadow"/>');
	this.mAnvilPanel.append(this.mHintLabel);
	this.mSmithLabel = $('<div class="bps-anvil-smith text-font-small font-color-label font-bottom-shadow"/>');
	this.mAnvilPanel.append(this.mSmithLabel);

	// The forging smith's pouch
	this.mPouchContainer = $('<div class="bps-anvil-pouch display-none"/>');
	this.mAnvilPanel.append(this.mPouchContainer);
	this.mPouchSlots = BPSPouch.createSlots(this.mPouchContainer, BPSPouch.Max, 'is-anvil', BPSAnvil.ItemOwner.Pouch,
		function (_index) { self.callBackend('onPouchItemToAnvil', _index); },
		function (_slot, _index)
		{
			// dropped on the anvil panel or the stash list: see handleDrop
			_slot.assignListItemDragAndDrop(screen, null, function (_source, _target)
			{
				if (_source.length === 0 || _target.length === 0) return false;
				var t = _target.data('item');
				return !!(t && 'owner' in t && t.owner !== BPSAnvil.ItemOwner.Pouch);
			}, null);
		});
	this.mPouchLabel = $('<div class="bps-anvil-pouch-label text-font-small font-color-label font-bottom-shadow display-none"/>');
	this.mAnvilPanel.append(this.mPouchLabel);

	// ── footer ──
	var footerButtonBar = $('<div class="l-button-bar"/>');
	this.mDialogContainer.findDialogFooterContainer().append(footerButtonBar);
	layout = $('<div class="l-leave-button"/>');
	footerButtonBar.append(layout);
	this.mBackButton = layout.createTextButton('返回', function ()
	{
		self.callBackend('onBackButtonPressed', null);
	}, '', 1);

	this.setupDropHandlers();
	this.mIsVisible = false;
};

BPSAnvilDialogModule.prototype.destroyDIV = function ()
{
	this.mStashSlots = [];
	this.mAnvilSlots = [];
	for (var p = 0; p < this.mPouchSlots.length; ++p) this.mPouchSlots[p].Slot.assignListItemTooltip();
	this.mPouchSlots = [];

	this.mStashListContainer.destroyList();
	this.mStashListScrollContainer = null;
	this.mStashListContainer = null;

	this.mAssets.destroyDIV();

	this.mDialogContainer.empty();
	this.mDialogContainer.remove();
	this.mDialogContainer = null;

	this.mContainer.empty();
	this.mContainer.remove();
	this.mContainer = null;
};

BPSAnvilDialogModule.prototype.setActiveFilter = function (_button)
{
	this.mFilterAllButton.removeClass('is-active');
	this.mFilterWeaponsButton.removeClass('is-active');
	this.mFilterMiscButton.removeClass('is-active');
	_button.addClass('is-active');
};

// ============================================================
//  Item slots
// ============================================================

// _emptyImage: optional picture shown while the slot is empty (faded ingot / schematic)
BPSAnvilDialogModule.prototype.createItemSlot = function (_owner, _index, _parentDiv, _screenDiv, _emptyImage)
{
	var self = this;
	var result = (_emptyImage !== undefined && _emptyImage !== null)
		? _parentDiv.createListItem(false, _emptyImage)
		: _parentDiv.createListItem(false);

	var itemData = result.data('item') || {};
	itemData.index = _index;
	itemData.owner = _owner;
	result.data('item', itemData);

	var dragEndHandler = function (_source, _target)
	{
		if (_source.length === 0 || _target.length === 0) return false;
		var s = _source.data('item');
		var t = _target.data('item');
		if (!s || !t || !('owner' in s) || !('owner' in t)) return false;
		return s.owner !== t.owner;
	};

	// Drops are handled by the two containers (stash list, anvil panel) —
	// see setupDropHandlers — so a drop is never processed twice.
	result.assignListItemDragAndDrop(_screenDiv, null, dragEndHandler, null);

	result.assignListItemRightClick(function (_item, _event)
	{
		var data = _item.data('item');
		if (!data || data.isEmpty === true || !('index' in data)) return;
		if (data.owner === BPSAnvil.ItemOwner.Stash)
			self.callBackend('onStashItemToAnvil', data.index);
		else
			self.callBackend('onAnvilItemToStash', data.index);
	});

	return result;
};

BPSAnvilDialogModule.prototype.handleDrop = function (_sourceData, _targetOwner)
{
	if (!_sourceData || !('owner' in _sourceData) || !('index' in _sourceData)) return;
	if (_sourceData.owner === _targetOwner) return;

	if (_sourceData.owner === BPSAnvil.ItemOwner.Pouch)
	{
		if (_targetOwner === BPSAnvil.ItemOwner.Anvil) this.callBackend('onPouchItemToAnvil', _sourceData.index);
		else if (_targetOwner === BPSAnvil.ItemOwner.Stash) this.callBackend('onPouchItemToStash', _sourceData.index);
		return;
	}
	if (_sourceData.owner === BPSAnvil.ItemOwner.Stash)
		this.callBackend('onStashItemToAnvil', _sourceData.index);
	else
		this.callBackend('onAnvilItemToStash', _sourceData.index);
};

BPSAnvilDialogModule.prototype.setupDropHandlers = function ()
{
	var self = this;
	var dropHandler = function (ev, dd)
	{
		var drag = $(dd.drag);
		var drop = $(dd.drop);
		var source = drag.data('item') || {};
		var target = drop.data('item') || {};
		if ('owner' in target) self.handleDrop(source, target.owner);

		if (drag.parent().length === 0) $(dd.proxy).remove();
		else drag.removeClass('is-dragged');
	};

	$.drop({ mode: 'middle' });

	this.mStashListContainer.data('item', { owner: BPSAnvil.ItemOwner.Stash });
	this.mStashListContainer.drop(dropHandler);

	this.mAnvilPanel.data('item', { owner: BPSAnvil.ItemOwner.Anvil });
	this.mAnvilPanel.drop(dropHandler);
};

BPSAnvilDialogModule.prototype.fillSlot = function (_slot, _item, _tooltipOwner)
{
	if (_item === undefined || _item === null || !('id' in _item) || !('imagePath' in _item))
	{
		_slot.assignListItemImage();
		_slot.assignListItemOverlayImage();
		_slot.assignListItemTooltip();
		return;
	}

	var itemData = _slot.data('item') || {};
	itemData.id = _item.id;
	_slot.data('item', itemData);

	_slot.assignListItemImage(Path.ITEMS + _item.imagePath);
	if (_item['imageOverlayPath']) _slot.assignListItemOverlayImage(Path.ITEMS + _item['imageOverlayPath']);
	else _slot.assignListItemOverlayImage();

	if (_item.showAmount === true && _item.amount != '')
		_slot.assignListItemAmount('' + _item.amount, _item['amountColor']);
	else
		_slot.assignListItemAmount();

	_slot.assignListItemTooltip(_item.id, _tooltipOwner);
};

BPSAnvilDialogModule.prototype.loadStash = function (_items)
{
	if (_items === undefined || _items === null || !jQuery.isArray(_items)) return;

	// rebuild: the stash may have been sorted or filtered
	for (var i = 0; i < this.mStashSlots.length; ++i)
	{
		this.mStashSlots[i].assignListItemTooltip();
	}
	this.mStashListScrollContainer.empty();
	this.mStashSlots = [];

	var screen = $('.world-town-screen');
	for (var j = 0; j < _items.length; ++j)
	{
		var slot = this.createItemSlot(BPSAnvil.ItemOwner.Stash, j, this.mStashListScrollContainer, screen);
		this.mStashSlots.push(slot);
		this.fillSlot(slot, _items[j], BPSAnvil.TooltipOwner.Stash);
	}
};

BPSAnvilDialogModule.prototype.loadAnvil = function (_items)
{
	if (_items === undefined || _items === null || !jQuery.isArray(_items)) return;
	for (var i = 0; i < this.mAnvilSlots.length; ++i)
	{
		this.fillSlot(this.mAnvilSlots[i], i < _items.length ? _items[i] : null, BPSAnvil.TooltipOwner.Anvil);
	}
};

BPSAnvilDialogModule.prototype.loadPouch = function (_pouch)
{
	if (_pouch === undefined || _pouch === null)
	{
		this.mPouchContainer.addClass('display-none');
		this.mPouchLabel.addClass('display-none');
		return;
	}
	this.mPouchContainer.removeClass('display-none');
	this.mPouchLabel.removeClass('display-none');
	this.mPouchLabel.html(_pouch.Title + '<br>' + _pouch.Count + '/' + _pouch.Capacity);
	BPSPouch.fillSlots(this.mPouchSlots, _pouch, BPSPouch.TooltipOwner.Anvil);
};

// ============================================================
//  Data
// ============================================================

BPSAnvilDialogModule.prototype.loadFromData = function (_data)
{
	if (_data === undefined || _data === null || typeof (_data) !== 'object') return;

	if ('Title' in _data && _data.Title !== null) this.mDialogContainer.findDialogTitle().html(_data.Title);
	if ('SubTitle' in _data && _data.SubTitle !== null) this.mDialogContainer.findDialogSubTitle().html(_data.SubTitle);

	if ('Texts' in _data && _data.Texts !== null)
	{
		var t = _data.Texts;
		this.mTexts = t;
		this.mStashHeader.html(t.StashHeader);
		this.mSmeltButton.changeButtonText(t.Smelt);
		this.mForgeButton.changeButtonText(t.Forge);
		this.mBackButton.changeButtonText(t.Back);
		this.mNameLabel.html(t.Name);
		if ('MaxNameLength' in t) this.mNameInput.attr('maxlength', t.MaxNameLength);
	}

	if ('SmithLine' in _data && _data.SmithLine !== null) this.setRichText(this.mSmithLabel, _data.SmithLine);

	this.mNameInput.setInputText('');
	this.updateFromData(_data);
};

BPSAnvilDialogModule.prototype.updateFromData = function (_data)
{
	if (_data === undefined || _data === null || typeof (_data) !== 'object') return;

	if ('Assets' in _data && _data.Assets !== null) this.mParent.loadAssetData(_data.Assets);
	if ('Stash' in _data) this.loadStash(_data.Stash);
	if ('Anvil' in _data) this.loadAnvil(_data.Anvil);
	if ('Pouch' in _data) this.loadPouch(_data.Pouch);

	if ('StashSpaceUsed' in _data && 'StashSpaceMax' in _data)
		this.mStashSlotSizeLabel.html('' + _data.StashSpaceUsed + '/' + _data.StashSpaceMax);

	if ('CanSmelt' in _data) this.mSmeltButton.enableButton(_data.CanSmelt === true);
	if ('CanForge' in _data) this.mForgeButton.enableButton(_data.CanForge === true);
	// one button: Forge / Temper / Cast, depending on what lies on the anvil
	if ('ActionLabel' in _data && _data.ActionLabel !== null) this.mForgeButton.changeButtonText(_data.ActionLabel);

	if ('Hint' in _data && _data.Hint !== null)
	{
		this.mLastHint = _data.Hint;
		this.mHintLabel.removeClass('is-error');
		this.setRichText(this.mHintLabel, _data.Hint);
	}

	if ('Error' in _data && _data.Error !== null)
	{
		this.mHintLabel.addClass('is-error');
		this.setRichText(this.mHintLabel, _data.Error);
		this.mHintLabel.shakeLeftRight();
	}

	if ('Forged' in _data && _data.Forged === true) this.mNameInput.setInputText('');

	if ('Confirm' in _data && _data.Confirm !== null) this.showSmeltConfirmation(_data.Confirm);
};

BPSAnvilDialogModule.prototype.setRichText = function (_label, _text)
{
	var parsed = XBBCODE.process({ text: '' + _text, removeMisalignedTags: false, addInLineBreaks: true });
	_label.html(parsed.html);
};

BPSAnvilDialogModule.prototype.updateAssets = function (_data)
{
	this.mAssets.loadFromData(_data);
};

// ============================================================
//  Actions
// ============================================================

BPSAnvilDialogModule.prototype.callBackend = function (_method, _args)
{
	if (this.mSQHandle === null) return;
	var self = this;
	SQ.call(this.mSQHandle, _method, _args, function (_data)
	{
		self.updateFromData(_data);
	});
};

BPSAnvilDialogModule.prototype.smelt = function (_force)
{
	this.callBackend('onSmelt', [_force === true]);
};

BPSAnvilDialogModule.prototype.forge = function ()
{
	var name = this.mNameInput.getInputText();
	this.callBackend('onForge', [name]);
};

BPSAnvilDialogModule.prototype.showSmeltConfirmation = function (_confirm)
{
	var self = this;
	var popup = this.mContainer.createPopupDialog(_confirm.Title, null, null, 'bps-anvil-confirm-popup');

	var content = $('<div class="bps-anvil-confirm-content"/>');
	var left = $('<div class="left-column"/>');
	content.append(left);
	var img = $('<img/>');
	img.attr('src', Path.ITEMS + _confirm.Icon);
	left.append(img);
	var right = $('<div class="right-column"/>');
	content.append(right);
	right.append($('<div class="name title-font-big font-bold font-color-title">' + _confirm.Name + '</div>'));
	var text = $('<div class="description description-font-small font-style-italic font-color-description"/>');
	this.setRichText(text, _confirm.Text);
	right.append(text);
	popup.addPopupDialogContent(content);

	popup.addPopupDialogOkButton(function (_dialog)
	{
		_dialog.destroyPopupDialog();
		self.smelt(true);
	});
	popup.addPopupDialogCancelButton(function (_dialog)
	{
		_dialog.destroyPopupDialog();
	});
};

// ============================================================
//  Tooltips
// ============================================================

BPSAnvilDialogModule.prototype.bindTooltips = function ()
{
	this.mAssets.bindTooltips();
	this.mStashSlotSizeContainer.bindTooltip({ contentType: 'ui-element', elementId: TooltipIdentifier.Stash.FreeSlots });
	this.mSortButton.bindTooltip({ contentType: 'ui-element', elementId: TooltipIdentifier.CharacterScreen.RightPanelHeaderModule.SortButton });
	this.mFilterAllButton.bindTooltip({ contentType: 'ui-element', elementId: TooltipIdentifier.CharacterScreen.RightPanelHeaderModule.FilterAllButton });
	this.mFilterWeaponsButton.bindTooltip({ contentType: 'ui-element', elementId: TooltipIdentifier.CharacterScreen.RightPanelHeaderModule.FilterWeaponsButton });
	this.mFilterMiscButton.bindTooltip({ contentType: 'ui-element', elementId: TooltipIdentifier.CharacterScreen.RightPanelHeaderModule.FilterMiscButton });
	this.mSmeltButton.bindTooltip({ contentType: 'ui-element', elementId: 'bps.anvil-smelt' });
	this.mForgeButton.bindTooltip({ contentType: 'ui-element', elementId: 'bps.anvil-forge' });
	this.mNameLabel.bindTooltip({ contentType: 'ui-element', elementId: 'bps.anvil-name' });
};

BPSAnvilDialogModule.prototype.unbindTooltips = function ()
{
	this.mAssets.unbindTooltips();
	this.mStashSlotSizeContainer.unbindTooltip();
	this.mSortButton.unbindTooltip();
	this.mFilterAllButton.unbindTooltip();
	this.mFilterWeaponsButton.unbindTooltip();
	this.mFilterMiscButton.unbindTooltip();
	this.mSmeltButton.unbindTooltip();
	this.mForgeButton.unbindTooltip();
	this.mNameLabel.unbindTooltip();
};

// ============================================================
//  Lifecycle (same contract as the vanilla town modules)
// ============================================================

BPSAnvilDialogModule.prototype.create = function (_parentDiv)
{
	this.createDIV(_parentDiv);
	this.bindTooltips();
};

BPSAnvilDialogModule.prototype.destroy = function ()
{
	this.unbindTooltips();
	this.destroyDIV();
};

BPSAnvilDialogModule.prototype.register = function (_parentDiv)
{
	if (this.mContainer !== null)
	{
		console.error('ERROR: BPSAnvilDialogModule is already registered.');
		return;
	}
	if (_parentDiv !== null && typeof (_parentDiv) == 'object') this.create(_parentDiv);
};

BPSAnvilDialogModule.prototype.unregister = function ()
{
	if (this.mContainer === null) return;
	this.destroy();
};

BPSAnvilDialogModule.prototype.isRegistered = function ()
{
	return this.mContainer !== null && this.mContainer.parent().length !== 0;
};

BPSAnvilDialogModule.prototype.show = function (_withSlideAnimation)
{
	var self = this;
	var withAnimation = (_withSlideAnimation !== undefined && _withSlideAnimation !== null) ? _withSlideAnimation : true;
	if (withAnimation === true)
	{
		var offset = -(this.mContainer.parent().width() + this.mContainer.width());
		this.mContainer.css({ 'left': offset });
		this.mContainer.velocity("finish", true).velocity({ opacity: 1, left: '0', right: '0' },
		{
			duration: Constants.SCREEN_SLIDE_IN_OUT_DELAY,
			easing: 'swing',
			begin: function ()
			{
				$(this).removeClass('display-none').addClass('display-block');
				self.notifyBackendModuleAnimating();
			},
			complete: function ()
			{
				self.mIsVisible = true;
				self.notifyBackendModuleShown();
			}
		});
	}
	else
	{
		this.mContainer.css({ opacity: 0 });
		this.mContainer.velocity("finish", true).velocity({ opacity: 1 },
		{
			duration: Constants.SCREEN_FADE_IN_OUT_DELAY,
			easing: 'swing',
			begin: function ()
			{
				$(this).removeClass('display-none').addClass('display-block');
				self.notifyBackendModuleAnimating();
			},
			complete: function ()
			{
				self.mIsVisible = true;
				self.notifyBackendModuleShown();
			}
		});
	}
};

BPSAnvilDialogModule.prototype.hide = function ()
{
	var self = this;
	var offset = -(this.mContainer.parent().width() + this.mContainer.width());
	this.mContainer.velocity("finish", true).velocity({ opacity: 0, left: offset },
	{
		duration: Constants.SCREEN_SLIDE_IN_OUT_DELAY,
		easing: 'swing',
		begin: function ()
		{
			$(this).removeClass('is-center');
			self.notifyBackendModuleAnimating();
		},
		complete: function ()
		{
			self.mIsVisible = false;
			$(this).removeClass('display-block').addClass('display-none');
			self.notifyBackendModuleHidden();
		}
	});
};

BPSAnvilDialogModule.prototype.isVisible = function ()
{
	return this.mIsVisible;
};

BPSAnvilDialogModule.prototype.notifyBackendModuleShown = function ()
{
	if (this.mSQHandle !== null) SQ.call(this.mSQHandle, 'onModuleShown');
};

BPSAnvilDialogModule.prototype.notifyBackendModuleHidden = function ()
{
	if (this.mSQHandle !== null) SQ.call(this.mSQHandle, 'onModuleHidden');
};

BPSAnvilDialogModule.prototype.notifyBackendModuleAnimating = function ()
{
	if (this.mSQHandle !== null) SQ.call(this.mSQHandle, 'onModuleAnimating');
};
