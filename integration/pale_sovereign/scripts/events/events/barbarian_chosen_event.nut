this.barbarian_chosen_event <- this.inherit("scripts/events/event", {
	m = {
		Dude = null,
		IsAvatar = false,
		ChosenTitle = ""
	},
	function create()
	{
		this.m.ID = "event.barbarian_chosen";
		this.m.Title = "扎营期间……";
		this.m.Cooldown = 7 * this.World.getTime().SecondsPerDay;

		local options = [];




		this.m.Screens.push({
			ID = "A",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "",
					function getResult( _event )
					{
						return "B";
					}

				},
				{
					Text = "",
					function getResult( _event )
					{
						_event.m.Dude.getFlags().set("nem_chosen_rejected", true);
						return 0;
					}

				}
			],
			function start( _event )
			{
				if (_event.m.IsAvatar)
				{
					this.Text = "[img]gfx/ui/events/event_39.png[/img]{厚重盔甲的叮当声在营地中回荡，你缓步走到火光前。众人的交谈逐渐止息，所有目光都投向你。你要在此宣布自己的抉择吗？}";
					this.Options[0].Text = "我将成为一名神选！";
					this.Options[1].Text = "再等等，现在还不是时候。";
				}
				else
				{
					this.Text = "[img]gfx/ui/events/event_139.png[/img]{厚重盔甲的叮当声吸引了你的注意，你抬头一看，是 %chosen% 正朝你走来。%SPEECH_ON%头人，我想和你谈谈。%SPEECH_OFF%你点点头，示意他继续。%SPEECH_ON%我们已经历了不少战斗，到目前为止你从未让我们迷失方向。能为你而战，是我的荣耀，头人。我只是想这么说而已。%SPEECH_OFF%你看得出他的话语发自内心，而他挥舞 %weapon% 的致命精准也证明了他确实是个强悍的战士。他穿着重甲，仿佛那就是他身体的一部分。或许，你该赋予他 \'神选\' 的名号，让他成为部族中的菁英战士之一。}";
					this.Options[0].Text = "你将成为一名神选！";
					this.Options[1].Text = "维持现状就好。";
				}

				this.Characters.push(_event.m.Dude.getImagePath())
			}

		});

		this.m.Screens.push({
			ID = "B",
			Text = "",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "很好。",
					function getResult( _event )
					{
						return 0;
					}

				}
			],
			function start( _event )
			{
				if (_event.m.IsAvatar)
				{
					this.Text = "[img]gfx/ui/events/event_39.png[/img]{%SPEECH_ON%这一路走来，我们踏碎敌人的骨头，夺下他们的旌旗，也将兄弟的灵魂送回祖灵的殿堂。从此以后，我 ── %avatarname%，%fathersname%之子 ── 将以 \'神选\' 之名带领你们踏入更多的战场，在敌人的鲜血与燃烧的营地上畅饮胜利的蜜酒！欢呼吧，族人们！%SPEECH_OFF%你高举手中 %weapon%，火光映照在刃身上，昭示着更多的胜利与征服。战士们的呼喊声像雷霆般炸响，击鼓与呐喊交织成一首血与荣耀的赞歌。此刻，你不再只是他们的领袖，更是部族意志与骄傲的化身。}";

					this.List.push({
						id = 10,
						icon = "ui/icons/special.png",
						text = _event.m.Dude.getNameOnly() + " 获得称号“死亡行者”！"
					});
					_event.m.Dude.setTitle("死亡行者");
				}
				else
				{
					this.Text = "[img]gfx/ui/events/event_139.png[/img]{你举起双手，召集众人。交谈声渐渐止息，所有人的目光都投向你。%SPEECH_ON%今天，我们将荣耀一位在无数战斗中证明自身的勇士。他技艺无双、忠诚不二，举手投足皆是威严。我宣布：%chosen%，从今天起，你将以 \'%chosentitle%\' 之名立于部族之中。%SPEECH_OFF%欢呼声响起，是众人一致的赞许与兴奋。%chosen% 微微低下头，接受了这份荣耀。%SPEECH_ON%我绝不会让你失望，头人。%SPEECH_OFF%}";

					this.List.push({
						id = 10,
						icon = "ui/icons/special.png",
						text = _event.m.Dude.getNameOnly() + " 获得称号“" + _event.m.ChosenTitle + "”！"
					});
					_event.m.Dude.setTitle(_event.m.ChosenTitle);
				}

				this.Characters.push(_event.m.Dude.getImagePath())
				local chosenTrait = this.new("scripts/skills/traits/chosen_trait");
				chosenTrait.m.IsNew = false;
				_event.m.Dude.getSkills().add(chosenTrait);

				this.List.push({
					id = 10,
					icon = "ui/traits/trait_icon_chosen.png",
					text = _event.m.Dude.getName() + " 现已晋升为神选者"
				});
			}

		});

	}

	function onUpdateScore()
	{
		if (!this.Const.DLC.Wildmen)
		{
			return;
		}

		if (!this.World.Flags.get("NorthExpansionActive"))
		{
			return;
		}

		local brothers = this.World.getPlayerRoster().getAll();
		local candidates = [];
		foreach( bro in brothers )
		{
			if (bro.getFlags().get("nem_chosen_rejected"))
			{
				continue;
			}

			if (!bro.getSkills().hasSkill("background.barbarian"))
			{
				continue;
			}

			if (bro.getSkills().hasSkill("trait.thrall") || bro.getSkills().hasSkill("trait.chosen"))
			{
				continue;
			}

			local stats = bro.getLifetimeStats();
			if(stats.Kills < 50)
			{
				continue;
			}

			local props = bro.getBaseProperties();
			if(props.MeleeSkill < 70)
			{
				continue;
			}

			local armor = 0;
			local body = bro.getItems().getItemAtSlot(this.Const.ItemSlot.Body);
			local head = bro.getItems().getItemAtSlot(this.Const.ItemSlot.Head);
			armor += (body != null) ? body.getArmorMax() : 0;
			armor += (head != null) ? head.getArmorMax() : 0;

			if (armor < 300)
			{
				continue;
			}
			candidates.push(bro);
		}

		if (candidates.len() == 0)
		{
			return false;
		}

		this.m.Dude = candidates[this.Math.rand(0, candidates.len() - 1)];



		this.m.Score = 40 * candidates.len();
	}

	function onPrepare()
	{
		this.m.IsAvatar = false;
		if (this.m.Dude != null)
		{
			local f = this.m.Dude.getFlags();
			this.m.IsAvatar = f.get("IsPlayerCharacter") || f.get("IsPlayerCharacterAvatar");
		}

		this.m.ChosenTitle = "选民";
		try
		{
			this.m.ChosenTitle = ::NorthMod.Utils.chosenTitle();
		}
		catch (e)
		{
			this.m.ChosenTitle = "选民";
		}
	}

	function onPrepareVariables( _vars )
	{
		if (this.m.Dude != null)
		{
			_vars.push([
				this.m.IsAvatar ? "avatarname" : "chosen",
				this.m.IsAvatar ? this.m.Dude.getNameOnly() : this.m.Dude.getName()
			]);

			_vars.push([
				"fathersname",
				World.Statistics.getFlags().get("BarbarianRaiderFathersName")
			]);

			local weapon = this.m.Dude.getItems().getItemAtSlot(this.Const.ItemSlot.Mainhand);
			_vars.push([
				"weapon",
				weapon != null ? weapon.getName() : "拳头"
			]);

			_vars.push([
				"chosentitle",
				this.m.ChosenTitle
			]);
		}


	}

	function onClear()
	{
		this.m.Dude = null;
	}

});
