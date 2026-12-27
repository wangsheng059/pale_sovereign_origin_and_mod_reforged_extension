/*
 *  Black Pyramid: Smith — hooks on the town screen and the shop window.
 *
 *  The town screen object is constructed before mod scripts run, so the anvil
 *  module is created lazily: when the screen registers its modules (on
 *  connection) or when the backend asks for it by name.
 */
"use strict";

var BPSmithUI = { Hooks: {} };

// ── Town screen: own the anvil module ──

WorldTownScreen.prototype.bps_getAnvilModule = function ()
{
	if (this.mBPSAnvilDialogModule === undefined || this.mBPSAnvilDialogModule === null)
	{
		this.mBPSAnvilDialogModule = new BPSAnvilDialogModule(this);
	}
	return this.mBPSAnvilDialogModule;
};

BPSmithUI.Hooks.registerModules = WorldTownScreen.prototype.registerModules;
WorldTownScreen.prototype.registerModules = function ()
{
	BPSmithUI.Hooks.registerModules.call(this);
	this.bps_getAnvilModule().register(this.mContainer);
};

BPSmithUI.Hooks.unregisterModules = WorldTownScreen.prototype.unregisterModules;
WorldTownScreen.prototype.unregisterModules = function ()
{
	BPSmithUI.Hooks.unregisterModules.call(this);
	if (this.mBPSAnvilDialogModule) this.mBPSAnvilDialogModule.unregister();
};

BPSmithUI.Hooks.onDisconnection = WorldTownScreen.prototype.onDisconnection;
WorldTownScreen.prototype.onDisconnection = function ()
{
	if (this.mBPSAnvilDialogModule) this.mBPSAnvilDialogModule.onDisconnection();
	BPSmithUI.Hooks.onDisconnection.call(this);
};

BPSmithUI.Hooks.getModule = WorldTownScreen.prototype.getModule;
WorldTownScreen.prototype.getModule = function (_name)
{
	if (_name === 'BPSAnvilDialogModule') return this.bps_getAnvilModule();
	return BPSmithUI.Hooks.getModule.call(this, _name);
};

BPSmithUI.Hooks.getModules = WorldTownScreen.prototype.getModules;
WorldTownScreen.prototype.getModules = function ()
{
	var ret = BPSmithUI.Hooks.getModules.call(this);
	ret.push({ name: 'BPSAnvilDialogModule', module: this.bps_getAnvilModule() });
	return ret;
};

WorldTownScreen.prototype.bps_showAnvilDialog = function (_data)
{
	var module = this.bps_getAnvilModule();
	var withSlideAnimation = true;

	this.mContainer.addClass('display-block').removeClass('display-none');

	if (this.mActiveModule != null)
		this.mActiveModule.hide(withSlideAnimation);
	else
		this.mMainDialogModule.hide();

	this.mActiveModule = module;

	if (_data !== undefined && _data !== null && typeof (_data) === 'object')
	{
		this.loadAssetData(_data.Assets);
		module.loadFromData(_data);
	}

	module.show(withSlideAnimation);
};

// ── Shop window: Anvil button ──

BPSmithUI.Hooks.shopCreateDIV = WorldTownScreenShopDialogModule.prototype.createDIV;
WorldTownScreenShopDialogModule.prototype.createDIV = function (_parentDiv)
{
	BPSmithUI.Hooks.shopCreateDIV.call(this, _parentDiv);

	var self = this;
	var container = this.mDialogContainer.findDialogContentContainer();
	var buttonContainer = container.children('.column.is-middle').children('.row.is-content').children('.button-container');

	var layout = $('<div class="l-button bps-anvil-shop-button display-none"/>');
	buttonContainer.append(layout);
	this.mBPSAnvilButtonLayout = layout;
	this.mBPSAnvilButton = layout.createImageButton(Path.GFX + 'ui/buttons/bps_anvil.png', function ()
	{
		if (self.mSQHandle !== null) SQ.call(self.mSQHandle, 'bps_onAnvilButtonClicked');
	}, '', 3);
};

BPSmithUI.Hooks.shopDestroyDIV = WorldTownScreenShopDialogModule.prototype.destroyDIV;
WorldTownScreenShopDialogModule.prototype.destroyDIV = function ()
{
	if (this.mBPSAnvilButton)
	{
		this.mBPSAnvilButton.remove();
		this.mBPSAnvilButton = null;
	}
	if (this.mBPSAnvilButtonLayout)
	{
		this.mBPSAnvilButtonLayout.remove();
		this.mBPSAnvilButtonLayout = null;
	}
	BPSmithUI.Hooks.shopDestroyDIV.call(this);
};

BPSmithUI.Hooks.shopBindTooltips = WorldTownScreenShopDialogModule.prototype.bindTooltips;
WorldTownScreenShopDialogModule.prototype.bindTooltips = function ()
{
	BPSmithUI.Hooks.shopBindTooltips.call(this);
	if (this.mBPSAnvilButton) this.mBPSAnvilButton.bindTooltip({ contentType: 'ui-element', elementId: 'bps.anvil-button' });
};

BPSmithUI.Hooks.shopUnbindTooltips = WorldTownScreenShopDialogModule.prototype.unbindTooltips;
WorldTownScreenShopDialogModule.prototype.unbindTooltips = function ()
{
	if (this.mBPSAnvilButton) this.mBPSAnvilButton.unbindTooltip();
	BPSmithUI.Hooks.shopUnbindTooltips.call(this);
};

BPSmithUI.Hooks.shopLoadFromData = WorldTownScreenShopDialogModule.prototype.loadFromData;
WorldTownScreenShopDialogModule.prototype.loadFromData = function (_data)
{
	BPSmithUI.Hooks.shopLoadFromData.call(this, _data);
	if (!this.mBPSAnvilButtonLayout) return;

	var info = (_data !== undefined && _data !== null && 'BPS_Anvil' in _data) ? _data.BPS_Anvil : null;
	if (info !== null && info.Visible === true)
	{
		this.mBPSAnvilButtonLayout.removeClass('display-none').addClass('display-block');
		this.mBPSAnvilButton.enableButton(info.Enabled === true);
	}
	else
	{
		this.mBPSAnvilButtonLayout.removeClass('display-block').addClass('display-none');
	}
};
