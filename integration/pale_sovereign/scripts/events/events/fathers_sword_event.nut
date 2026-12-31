this.fathers_sword_event <- this.inherit("scripts/events/event", {
	m = {
		playerCharacter = null,
		fathersSword = null,
		selectedOption = null,
		multiplier = 50

	},
	function create()
	{
		this.m.ID = "event.fathers.sword";
		this.m.Title = "扎营期间……";
		this.m.Cooldown = 20 * this.World.getTime().SecondsPerDay;

		local options = [];




		this.m.Screens.push({
			ID = "A",
			Text = "%terrainImage%{你坐在营火旁把玩着父亲留下的兵器。你一向自信技巧远胜于武器本身，但现在你开始思考，这件兵器或许还有改进的空间。\n\n你可以磨利锋刃，使其造成更高伤害。\n\n或者加重器身，好更有效地破坏护甲。\n\n也许该调整配重，使出招更容易击中要害。 \n\n最后，你也想到可以修整柄与箍，让它更合手、易于挥舞。}",
			Image = "",
			List = [],
			Characters = [],
			Options = [],
			function start( _event )
			{
				if (_event.m.playerCharacter.getFlags().getAsInt("ImprovedFathersSwordDamage")<5) {
					this.Options.push({
						Text = "我要磨利它的锋刃。",
						function getResult( _event )
						{
							_event.m.selectedOption="damage";
							return "B";
						}

					});
				}

				if (_event.m.playerCharacter.getFlags().getAsInt("ImprovedFathersSwordArmorPierce")<3) {
					this.Options.push({
						Text = "最好的武器，必须能破甲。",
						function getResult( _event )
						{
							_event.m.selectedOption="armorPierce";
							return "B";
						}

					});
				}

				if (_event.m.playerCharacter.getFlags().getAsInt("ImprovedFathersSwordHeadHit")<2) {
					this.Options.push({
						Text = "完美的平衡才能挥出完美一击。",
						function getResult( _event )
						{
							_event.m.selectedOption="headHit";
							return "B";
						}

					});
				}

				if (_event.m.playerCharacter.getFlags().getAsInt("ImprovedFathersSwordFatigueMinus")<3) {
					this.Options.push({
						Text = "它会像手套一样贴合我的手 ── 一副超大的手套。",
						function getResult( _event )
						{
							_event.m.selectedOption="fatigueMinus";
							return "B";
						}
					});
				}

				if (_event.m.playerCharacter.getFlags().getAsInt("ImprovedFathersSwordSkill") < 3) {
					this.Options.push({
						Text = "还是应该打磨自己的技巧。",
						function getResult( _event )
						{
							return "C";
						}

					})
				}
			}

		});
		this.m.Screens.push({
			ID = "B",
			Text = "%terrainImage%{你花了几个小时打磨这件兵器，对成果感到非常满意。}",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "太完美了！",
					function getResult( _event )
					{
						return 0;
					}

				}
			],
			function start( _event )
			{
				local _text = "";

				if (_event.m.playerCharacter == null || _event.m.fathersSword == null)
				{
					this.List = [];
					return;
				}

				_event.m.playerCharacter.getFlags().increment("ImprovedFathersSword", 1);
				if (_event.m.selectedOption == "damage") {
					_event.m.playerCharacter.getFlags().increment("ImprovedFathersSwordDamage", 1);
					_text = _event.m.fathersSword.getName() + " 获得[color=" + this.Const.UI.Color.PositiveEventValue + "]+8[/color] 伤害"
				}

				if (_event.m.selectedOption == "armorPierce") {
					_event.m.playerCharacter.getFlags().increment("ImprovedFathersSwordArmorPierce", 1);
					_text = _event.m.fathersSword.getName() + " 获得[color=" + this.Const.UI.Color.PositiveEventValue + "]+5%[/color] 护甲伤害与穿甲伤害比例"
				}

				if (_event.m.selectedOption == "headHit") {
					_event.m.playerCharacter.getFlags().increment("ImprovedFathersSwordHeadHit", 1);
					_text = _event.m.fathersSword.getName() + " 获得[color=" + this.Const.UI.Color.PositiveEventValue + "]+10%[/color] 的爆头概率"
				}

				if (_event.m.selectedOption == "fatigueMinus") {
					_event.m.playerCharacter.getFlags().increment("ImprovedFathersSwordFatigueMinus", 1);
					_text = _event.m.fathersSword.getName() + " 减少 [color=" + this.Const.UI.Color.PositiveEventValue + "]2[/color] 点疲劳值上限惩罚\n\n" +
						_event.m.fathersSword.getName() + " 减少 [color=" + this.Const.UI.Color.PositiveEventValue + "]1[/color] 点技能消耗疲劳。";
				}

				::NorthMod.FathersWeapons.syncFlags(_event.m.fathersSword, _event.m.playerCharacter);
				::NorthMod.FathersWeapons.apply(_event.m.fathersSword);

				local items = _event.m.playerCharacter.getItems();
				if (items.getItemAtSlot(this.Const.ItemSlot.Mainhand) == _event.m.fathersSword)
				{
					items.unequip(_event.m.fathersSword);
					items.equip(_event.m.fathersSword);
				}

				this.List = [
					{
						id = 10,
						icon = "ui/items/" + _event.m.fathersSword.getIcon(),
						text = _text
					}
				];

			}

		});
		this.m.Screens.push({
			ID = "C",
			Text = "%terrainImage%{你花了几个小时锻炼自己，对成果感到非常满意。}",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "我已完美无瑕！",
					function getResult( _event )
					{
						return 0;
					}

				}
			],
			function start( _event )
			{
				if (_event.m.playerCharacter == null)
				{
					return;
				}

				_event.m.playerCharacter.getFlags().increment("ImprovedFathersSwordSkill", 1);

				_event.m.playerCharacter.getBaseProperties().MeleeSkill += 1;
				_event.m.playerCharacter.getSkills().update();
				this.List.push({
					id = 16,
					icon = "ui/icons/melee_skill.png",
					text = _event.m.playerCharacter.getName() + " 获得[color=" + this.Const.UI.Color.PositiveEventValue + "]+1[/color] 近战技能"
				});
			}

		});

	}

	function onUpdateScore()
	{
		this.m.Score = 0;

		if (!this.Const.DLC.Wildmen)
		{
			return;
		}

		if (!this.World.Flags.get("NorthExpansionActive"))
		{
			return;
		}


		local brothers = this.World.getPlayerRoster().getAll();

		foreach( bro in brothers )
		{
			if (bro.getFlags().get("IsPlayerCharacter"))
			{
				this.m.playerCharacter = bro;
				break;
			}
		}

		if (this.m.playerCharacter == null)
		{
			return;
		}

		local items = this.m.playerCharacter.getItems();
		local weapon = items.getItemAtSlot(this.Const.ItemSlot.Mainhand);
		if (weapon == null)
		{
			return;
		}

		if (weapon.m.ID == "weapon.fathers_sword" || weapon.m.ID == "weapon.fathers_axe" || weapon.m.ID == "weapon.fathers_mace" || weapon.m.ID == "weapon.fathers_blade" || weapon.m.ID == "weapon.fathers_hammer") {
			this.m.fathersSword = weapon;
		} else {
			return;
		}

		local stats = this.m.playerCharacter.m.LifetimeStats;
		local counter = this.m.playerCharacter.getFlags().getAsInt("ImprovedFathersSword");


		if (counter >= 8) {
			return;
		}

		if (stats.Kills < (counter+1)*this.m.multiplier) {
			return;
		}

		this.m.Score = 10000;
	}

	function onPrepare()
	{
	}

	function onPrepareVariables( _vars )
	{

	}

	function onClear()
	{
		this.m.playerCharacter = null;
		this.m.fathersSword = null;
		this.m.selectedOption = null;
	}

});
