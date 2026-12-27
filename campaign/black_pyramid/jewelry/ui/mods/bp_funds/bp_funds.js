/*
 * Black Pyramid: Abundant starting funds — a 4th radio button "Abundant" in the
 * "Starting Funds" row of the new campaign screen, to the right of "High".
 * Budget index 3 (the game sends it as settings.budgetDifficulty).
 */
var BPFunds = BPFunds || {};
BPFunds.Index = 3;
BPFunds.TooltipID = 'menu-screen.new-campaign.BPAbundantBudget';

(function ()
{
	var P = NewCampaignMenuModule.prototype;

	var createDIV = P.createDIV;
	P.createDIV = function (_parentDiv)
	{
		createDIV.call(this, _parentDiv);
		try
		{
			var self = this;
			var high = this.mBudgetDifficultyEasyCheckbox.closest('.control');
			var menuText = this.mContainer.text();
			var ru = /[А-Яа-яЁё]/.test(menuText);
			var zh = /[\u4e00-\u9fff]/.test(menuText);
			var label = ru ? 'Изобилие' : (zh ? '丰厚资金' : 'Abundant');

			var control = $('<div class="control bp-funds-abundant"></div>');
			control.css({ 'clear': 'none', 'margin-left': '9.0rem' });
			high.after(control);

			this.mBPFundsCheckbox = $('<input type="radio" id="cb-budget-difficulty-bp-abundant" name="budget-difficulty" />');
			control.append(this.mBPFundsCheckbox);
			this.mBPFundsLabel = $('<label class="text-font-normal font-color-subtitle" for="cb-budget-difficulty-bp-abundant">' + label + '</label>');
			control.append(this.mBPFundsLabel);
			this.mBPFundsCheckbox.iCheck({
				checkboxClass: 'icheckbox_flat-orange',
				radioClass: 'iradio_flat-orange',
				increaseArea: '30%'
			});
			this.mBPFundsCheckbox.on('ifChecked', null, this, function (_event)
			{
				_event.data.mBudgetDifficulty = BPFunds.Index;
			});
			this.mBPFundsLabel.bindTooltip({ contentType: 'ui-element', elementId: BPFunds.TooltipID });
			this.mBPFundsCheckbox.bindTooltip({ contentType: 'ui-element', elementId: BPFunds.TooltipID });
		}
		catch (e) { console.error('BP Funds: ' + e); }
	};

	// Hardened restores the last campaign's settings; it knows budgets 0..2 only.
	var wrapHardened = function ()
	{
		var proto = NewCampaignMenuModule.prototype;
		if (typeof proto.HD_applyDefaultValues !== 'function' || proto.HD_applyDefaultValues.bpFunds) return;
		var hd = proto.HD_applyDefaultValues;
		proto.HD_applyDefaultValues = function (_settings)
		{
			hd.call(this, _settings);
			if (_settings !== null && _settings !== undefined && _settings.budgetDifficulty === BPFunds.Index && this.mBPFundsCheckbox)
				this.mBPFundsCheckbox.iCheck('check');
		};
		proto.HD_applyDefaultValues.bpFunds = true;
	};
	var show = P.show;
	P.show = function ()
	{
		wrapHardened();
		show.apply(this, arguments);
	};
})();
