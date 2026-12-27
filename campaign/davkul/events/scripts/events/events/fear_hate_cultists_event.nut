this.fear_hate_cultists_event <- this.inherit("scripts/events/event", {
	m = {
		Casualty = null,
		SkillToAdd= ""
	},
	function create()
	{
		this.m.ID = "event.fear_hate_cultists";
		this.m.Title = "战斗之后……";
		this.m.Cooldown = 25.0 * this.World.getTime().SecondsPerDay;
		this.m.Screens.push({
			ID = "fear",
			Text = "[img]gfx/ui/events/event_26.png[/img]{%brother%盯着营火，双手架在膝间。%SPEECH_ON%该死，伙计。我不知道自己还能不能再跟这些邪教徒打。他们是疯狂的狂信徒，根本不在乎别人，连自己的命都不在乎！你见过他们吗？他们把人的肢体当兽皮一样穿在身上！我可不想最后变成一顶兜帽！求你了，队长，躲着他们走吧！%SPEECH_OFF%你吩咐佣兵团盯着他点。害怕情有可原，但到处散播恐惧可绝对不行。}",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "这就是恐惧的后果。",
					function getResult( _event )
					{
						return 0;
					}

				}
			],
			function start( _event )
			{
				this.Characters.push(_event.m.Casualty.getImagePath());
				local trait = this.new("scripts/skills/traits/fear_cultists_trait");
				_event.m.Casualty.getSkills().add(trait);
				this.List.push({
					id = 10,
					icon = trait.getIcon(),
					text = _event.m.Casualty.getName() + "现在恐惧邪教徒"
				});
			}

		});
		this.m.Screens.push({
			ID = "hate",
			Text = "[img]gfx/ui/events/event_26.png[/img]{%brother%低吼着张开双臂，像个被原始的嗜血狂怒所支配的人。%SPEECH_ON%让那些邪恶的混蛋见鬼去吧！让邪教徒见鬼去吧！他们是邪恶的化身，必须从这片土地上根除！我要追猎他们，推倒他们的祭坛和神殿！必须让人们遗忘达库尔！%SPEECH_OFF%}",
			Image = "",
			List = [],
			Characters = [],
			Options = [
				{
					Text = "真是满腔热血啊。",
					function getResult( _event )
					{
						return 0;
					}

				}
			],
			function start( _event )
			{
				this.Characters.push(_event.m.Casualty.getImagePath());
				local trait = this.new("scripts/skills/traits/hate_cultists_trait");
				_event.m.Casualty.getSkills().add(trait);
				this.List.push({
					id = 10,
					icon = trait.getIcon(),
					text = _event.m.Casualty.getName() + "现在仇恨邪教徒"
				});
			}

		});
	}

	function onUpdateScore()
	{
		if (!this.Const.DLC.Unhold)
		{
			return;
		}
		if (this.World.Assets.getOrigin().getID() == "scenario.cultists") return

		if (this.Time.getVirtualTimeF() - this.World.Events.getLastBattleTime() > 5.0)
		{
			return;
		}

		local fallen = this.World.Statistics.getFallen();

		if (fallen.len() < 2)
		{
			return;
		}

		if (fallen[0].Time < this.World.getTime().Days || fallen[1].Time < this.World.getTime().Days)
		{
			return;
		}

		if (this.World.Statistics.getFlags().getAsInt("LastCombatFaction") != this.World.FactionManager.getFactionOfType(this.Const.FactionType.Cultists).getID())
		{
			return;
		}

		local brothers = this.World.getPlayerRoster().getAll();
		//70% to be hate, 30% to be hate
		local newTrait = this.Math.rand(0, 10) > 2 ? "hate" : "fear"
		local skillToAdd = this.new("scripts/skills/traits/" + newTrait + "_cultists_trait")
		foreach( bro in brothers )
		{
			if (bro.getLevel() > 7) continue
			local isExcluded = false;
			//also checks for cultist background
			foreach(skill in skillToAdd.m.Excluded){
				if (bro.getSkills().hasSkill(skill)){
					isExcluded = true
				}
			}
			if (!isExcluded) candidates.push(bro);	
		}

		if (candidates.len() == 0)
		{
			return;
		}

		this.m.Casualty = candidates[this.Math.rand(0, candidates.len() - 1)];
		this.m.SkillToAdd = newTrait
		this.m.Score = 50;
	}
	function onDetermineStartScreen()
	{
		return this.m.SkillToAdd;
	}

	function onPrepare()
	{
	}

	function onPrepareVariables( _vars )
	{
		_vars.push([
			"brother",
			this.m.Casualty.getName()
		]);
	}

	function onClear()
	{
		this.m.Casualty = null;
		this.m.SkillToAdd = ""
	}

});

