this.barbarian_dueling_circle_event <- this.inherit("scripts/events/event", {
	m = {
		Home = null,
		DuelingCircle = null,
		ChampionName = null,
		ChampionBro = null,
		BroHasChampion = false,
		SortedRoster = [],
		PageSize = 3,
		CurrentPage = 0
	},

	function setHome( _home)
	{
		if (typeof _home == "instance")
		{
			this.m.Home = _home;
		}
		else
		{
			this.m.Home = this.WeakTableRef(_home);
		}
	}

	function create()
	{
		this.m.ID = "event.barbarian_dueling_circle";
		this.m.Title = "决斗圈";
		this.m.Cooldown = 999999.0 * this.World.getTime().SecondsPerDay;
		this.m.IsSpecial = true;
		this.m.Screens.push({
			ID = "A",
			Title = "决斗圈",
			Text = ""
			Image = "",
			List = [],
			Options = [
				{
					Text = "今日无战事！",
					function getResult(_event)
					{
						return 0;
					}

				}
			],
			function start(_event)
			{
				if (_event.m.DuelingCircle.isClosed())
				{
					local cooldownDays = _event.m.DuelingCircle.getCooldownDays();
					this.Text = "[img]gfx/ui/events/event_138.png[/img]你走近决斗圈，却无人前来应战。请于 " + _event.m.DuelingCircle.getCooldownDays() + " 天后再来";
					if (cooldownDays > 1)
					{
						this.Text += "s";
					}
					return;
				}
				this.Text = "[img]gfx/ui/events/event_139.png[/img]你走近决斗圈，询问此地是否有冠军勇士愿意与你或你的族人交手？\n\n"

				local champion = _event.m.DuelingCircle.getChampion();

				if (champion == null)
				{
					this.Text += "此地没有值得一战的斗士愿意站出来，与你麾下的一名战士交手。明天再来吧。"
					return;
				}

				if (champion.Level == 1)
				{
					this.Text += "此地没有伟大的冠军勇士，但有一名奴仆走上前来与你一战，以争取自由人的身份。"
				}

				if (champion.Level == 2)
				{
					this.Text += "此地没有伟大的冠军勇士，但一名身经多次劫掠的劫掠者走上前来，与你一战。"
				}

				if (champion.Level == 3)
				{
					this.Text += "此地没有伟大的冠军勇士，但有一位身经百战、屡获胜利的老练战士走上前来，与你一战。"
				}

				if (champion.Level == 4)
				{
					this.Text += "%enemy%大步走出，你能看出他是个令人敬畏的战士，浑身是纯粹的肌肉、筋腱与伤疤。一位当之无愧的冠军勇士。"
				}




				local startIdx = _event.m.PageSize * _event.m.CurrentPage;
				local endIdx = this.Math.min(startIdx + _event.m.PageSize -1, _event.m.SortedRoster.len()-1);
				if(startIdx == 0 && endIdx +1 == _event.m.SortedRoster.len() -1 )
				{
					endIdx++;
				}

				for( local i = startIdx; i <= endIdx; i++ )
				{
					local bro = _event.m.SortedRoster[i];
					local text = bro.getName() + " 将与你一战！"
					local isChamp = false;
					if (bro.getSkills().hasSkill("trait.champion"))
					{
						text = bro.getName() + " 是我的冠军勇士！";
						isChamp = true;
						_event.m.BroHasChampion = true;
					}
					if (bro.getFlags().get("IsPlayerCharacter") || bro.getFlags().get("IsPlayerCharacterAvatar"))
					{
						text = "我，" + bro.getName() + "，将与你一战！";
					}


					this.Options.push({
						Text = text,
						function getResult(_event)
						{
							_event.m.ChampionBro = bro;
							_event.prepareCombat();
							return 0;

						}

					});

				}
				if(startIdx != 0 || endIdx < _event.m.SortedRoster.len() -1 )
				{
					this.Options.push({
						Text = "换一个人来与你一战……",
						function getResult(_event)
						{
							_event.m.CurrentPage++;

							if (_event.m.CurrentPage* _event.m.PageSize >= _event.m.SortedRoster.len() )
							{
								_event.m.CurrentPage = 0;
							}
							return "A";
						}
					});
				}




			}

		});
		this.m.Screens.push({
			ID = "TheDuel2",
			Title = "战斗之后……",
			Text = "[img]gfx/ui/events/event_145.png[/img]{你的对手已倒下，血染地面。胜利与荣耀属于你。}",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "搞定。",
					function getResult(_event)
					{
						return 0;
					}

				},


			],
			function start( _event )
			{
				local defeatedLevel = _event.getChampion().Level;
				_event.m.DuelingCircle.setCooldown(5);
				_event.m.DuelingCircle.championDefeated();
                ::PaleSovereign.FH.northChange("duel."+_event.m.Home.getID()+"."+::World.getTime().Days,10,"荣耀决斗");


				local roster = this.World.getPlayerRoster().getAll();
				local noChampion = true;
				foreach( bro in roster)
				{
					if (bro.getSkills().hasSkill("trait.champion"))
					{
						noChampion = false;
					}
				}


				if(defeatedLevel >= 4 && noChampion)
				{

					local trait = this.new("scripts/skills/traits/champion_trait");
					_event.m.ChampionBro.getSkills().add(trait);

					if(_event.m.ChampionBro.getSkills().hasSkill("trait.player"))
					{
						this.Text += "\n\n 你击败了多位著名冠军，这段经历让你在单挑中更为强大。"
					}
					else
					{
						this.Text += "\n\n %champbrother% 击败了多位著名冠军，从中获得宝贵经验，提升了在单挑中的实力。"
					}

					this.List.push({
						id = 10,
						icon = trait.getIcon(),
						text = _event.m.ChampionBro.getName() + " 成为 " + trait.getName()
					});
				}

				if(_event.m.ChampionBro.getLevel() < 11)
				{
					local duelExperience = _event.m.ChampionBro.getSkills().getSkillByID("effects.duel_experience");
					if(duelExperience == null)
					{
						duelExperience = this.new("scripts/skills/effects/duel_experience_effect");
						duelExperience.updateExperienceLevel(defeatedLevel);
						_event.m.ChampionBro.getSkills().add(duelExperience);

						this.List.push({
							id = 11,
							icon = duelExperience.getIcon(),
							text = _event.m.ChampionBro.getName() + " 现在获得了 " + duelExperience.getName()
						});
					}
					else
					{
						duelExperience.updateExperienceLevel(defeatedLevel);
					}


				}

				local duelFighter = _event.m.ChampionBro.getSkills().getSkillByID("trait.duel_fighter");
				if(duelFighter == null)
				{
					duelFighter = this.new("scripts/skills/traits/duel_fighter_trait");
					_event.m.ChampionBro.getSkills().add(duelFighter);
					this.List.push({
						id = 12,
						icon = duelFighter.getIcon(),
						text = _event.m.ChampionBro.getName() + " 现在是 " + duelFighter.getName()
					});
				}
				duelFighter.updateStatistics(defeatedLevel);

				return 0;
			}


		});
		this.m.Screens.push({
			ID = "TheDuel3",
			Title = "战斗之后……",
			Text = "[img]gfx/ui/events/event_145.png[/img]{这是一场激烈的战斗，但 %champbrother% 却败下阵来，长眠于决斗场上。胜利与荣耀归于你的对手。}",
			Image = "",
			List = [],
			Options = [
				{
					Text = "一切已成定局。",
					function getResult(_event)
					{

						return 0;
					}

				}
			],
			function start( _event )
			{
				_event.m.DuelingCircle.setCooldown(1);
				return 0;
			}
		});




	}

	function onUpdateScore()
	{
		return 0;
	}

	function isValid()
	{
		return true;
	}


	function onPrepare()
	{
		if(this.m.Home == null)
		{
			local player = this.World.getPlayerEntity();
			local entities = this.World.getAllEntitiesAndOneLocationAtPos(player.getPos(), 1.0);
			foreach( e in entities )
			{
				if (e.isLocation())
				{
					this.m.Home = e;
					break;
				}
			}
		}

		if (this.m.DuelingCircle==null) this.m.DuelingCircle=::NorthMod.duelCircle(this.m.Home);
        if (this.m.DuelingCircle==null) return;
        this.m.ChampionName = null;
		local champion = this.getChampion();
		if (champion == null)
		{
			return;
		}
		if (champion.Variant == 1)
		{
			this.m.ChampionName = this.m.DuelingCircle.m.ChampionName;
		}

		local raw_roster = this.World.getPlayerRoster().getAll();
		this.m.SortedRoster = [];
		foreach( bro in raw_roster )
		{
			if (bro.getPlaceInFormation() <= 17 && bro.getLevel() <= champion.MaxBroLevel)
			{
				this.m.SortedRoster.push(bro);
			}
		}
		::NorthMod.Utils.duelRosterSort(this.m.SortedRoster);


	}

	function getChampion()
	{
		return this.m.DuelingCircle.getChampion();
	}

	function onPrepareVariables( _vars )
	{
		_vars.push([
			"enemy",
			this.m.ChampionName
		]);



		if (this.m.ChampionBro != null)
		{
			_vars.push([
				"champbrother",
				this.m.ChampionBro.getName()
			]);
		}

	}

	function prepareCombat()
	{
		local duelSkill = this.new("scripts/skills/special/duel_effect")
		this.m.ChampionBro.getSkills().add(duelSkill);
		local properties = this.World.State.getLocalCombatProperties(this.World.State.getPlayer().getPos());
		properties.CombatID = "Duel";
		properties.Music = this.Const.Music.BarbarianTracks;
		properties.Entities = [];
		local champion = this.getChampion();
		local name = this.m.ChampionName;
		properties.Entities.push({
			ID = champion.ID,
			Name = name,
			Variant = champion.Variant,
			Row = 0,
			Script = champion.Script,
			Faction = this.World.FactionManager.getFactionOfType(this.Const.FactionType.Barbarians).getID()
			function Callback( _entity, _tag )
			{
				if(name != "")
				{
					_entity.setName(name);
				}

			}

		});
		if (!::NorthMod.beginFoot(this.m.ChampionBro,"circle")) return;
		properties.Players.push(this.m.ChampionBro);
		properties.IsUsingSetPlayers = true;
		properties.IsFleeingProhibited = true;
		properties.PlayerDeploymentType = this.Const.Tactical.DeploymentType.Custom;
		properties.EnemyDeploymentType = this.Const.Tactical.DeploymentType.Line;
		properties.TemporaryEnemies = [
			this.World.FactionManager.getFactionOfType(this.Const.FactionType.Barbarians).getID()
		];
		properties.PlayerDeploymentCallback = function ()
		{
			::NorthMod.Utils.duelDeployment(properties);
		}
		properties.BeforeDeploymentCallback = ::NorthMod.Utils.duelCleanMap.bindenv(this);
		properties.AfterDeploymentCallback = ::NorthMod.Utils.duelPlaceActors.bindenv(this);
		this.registerToShowAfterCombat("TheDuel2","TheDuel3");
		this.World.State.startScriptedCombat(properties, false, false, false);

	}

	function onClear()
	{
		this.m.Home = null;
		this.m.DuelingCircle = null;
		this.m.ChampionBro = null;
		this.m.ChampionName = null;
		this.m.BroHasChampion = false;
		this.m.CurrentPage = 0;
	}

});
