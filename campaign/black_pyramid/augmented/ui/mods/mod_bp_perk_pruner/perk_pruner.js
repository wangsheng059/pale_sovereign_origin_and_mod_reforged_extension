// Black Pyramid: Perk Pruner — две кнопки над кнопкой «DP» в дереве перков.
var BPPerkPruner = { ID: "mod_bp_perk_pruner", Hooks: {}, ConfirmMs: 3000 };

// ── Datasource: вызов бэкенда, как при изучении перка ─────────────────────────
CharacterScreenDatasource.prototype.bpPrunerRemoveGroups = function (_kind)
{
	var brother = this.getSelectedBrother();
	if (brother === null || !(CharacterScreenIdentifier.Entity.Id in brother)) return;

	var self = this;
	SQ.call(this.mSQHandle, 'bpPruner_onRemoveGroups', [brother[CharacterScreenIdentifier.Entity.Id], _kind], function (data)
	{
		if (data !== undefined && data !== null && typeof (data) === 'object' && CharacterScreenIdentifier.Entity.Id in data)
			self.updateBrother(data);   // -> Brother.Updated -> дерево перерисуется
	});
};

// ── Кнопки ────────────────────────────────────────────────────────────────────
BPPerkPruner.Hooks.createDIV = CharacterScreenPerksModule.prototype.createDIV;
CharacterScreenPerksModule.prototype.createDIV = function (_parentDiv)
{
	BPPerkPruner.Hooks.createDIV.call(this, _parentDiv);
	var self = this;
	this.mBPPruner = { States: { melee: 0, ranged: 0 }, Armed: null, Timer: null, Buttons: {} };

	var make = function (_kind, _text, _cssClass, _tooltipId)
	{
		var container = $('<div class="bp-pruner-button-container ' + _cssClass + '"/>').appendTo(self.mContainer);
		var button = container.createTextButton(_text, function ()
		{
			self.bpPrunerOnClick(_kind);
		}, '', 6);
		button.bindTooltip({ contentType: 'msu-generic', modId: BPPerkPruner.ID, elementId: _tooltipId });
		self.mBPPruner.Buttons[_kind] = button;
	};
	make('melee', '-M', 'is-melee', 'Melee');
	make('ranged', '-R', 'is-ranged', 'Ranged');
};

// Первое нажатие «взводит» кнопку, второе за 3 секунды — подтверждает.
CharacterScreenPerksModule.prototype.bpPrunerOnClick = function (_kind)
{
	var state = this.mBPPruner;
	if (state.States[_kind] !== 1) return;

	if (state.Armed === _kind)
	{
		this.bpPrunerDisarm();
		this.mDataSource.bpPrunerRemoveGroups(_kind);
		return;
	}

	this.bpPrunerDisarm();
	state.Armed = _kind;
	state.Buttons[_kind].addClass('bp-pruner-armed');
	var self = this;
	state.Timer = setTimeout(function () { self.bpPrunerDisarm(); }, BPPerkPruner.ConfirmMs);
};

CharacterScreenPerksModule.prototype.bpPrunerDisarm = function ()
{
	var state = this.mBPPruner;
	if (state.Timer !== null) { clearTimeout(state.Timer); state.Timer = null; }
	if (state.Armed !== null) { state.Buttons[state.Armed].removeClass('bp-pruner-armed'); state.Armed = null; }
};

CharacterScreenPerksModule.prototype.bpPrunerUpdate = function (_brother)
{
	if (this.mBPPruner === undefined) return;
	this.bpPrunerDisarm();
	var states = ('bpPruner' in _brother) ? _brother.bpPruner : { melee: 0, ranged: 0 };
	this.mBPPruner.States = states;
	this.mBPPruner.Buttons.melee.enableButton(states.melee === 1);
	this.mBPPruner.Buttons.ranged.enableButton(states.ranged === 1);
	// Метки зависят от языка в настройках мода (по умолчанию английский).
	if ('meleeLabel' in states) this.mBPPruner.Buttons.melee.changeButtonText(states.meleeLabel);
	if ('rangedLabel' in states) this.mBPPruner.Buttons.ranged.changeButtonText(states.rangedLabel);
};

// Брат выбран или обновлён (onBrotherUpdated вызывает onBrotherSelected).
BPPerkPruner.Hooks.onBrotherSelected = CharacterScreenPerksModule.prototype.onBrotherSelected;
CharacterScreenPerksModule.prototype.onBrotherSelected = function (_dataSource, _brother)
{
	BPPerkPruner.Hooks.onBrotherSelected.call(this, _dataSource, _brother);
	if (_brother !== null) this.bpPrunerUpdate(_brother);
};
