this.wolfmaster_bonus_effect <- this.inherit("scripts/skills/skill", {
	m = {
		Difference = 0
	},
	function create()
	{
		this.m.ID = "effects.wolfmaster_bonus";
		this.m.Name = "生死与共";
		this.m.Description = "狼与主人在无数生死患难中磨合出心照不宣的默契，能够以无声而精准的配合将彼此的战场优势发挥到极致。";
		this.m.Icon = "ui/traits/trait_icon_wolfmaster.png";
		this.m.IconMini = "wolfmaster_trait_mini";
		this.m.Type = this.Const.SkillType.StatusEffect;
		this.m.Order = this.Const.SkillOrder.VeryLast;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsHidden = true;
	}

	function getTooltip()
	{
		local bonus = this.m.Difference;
		local t = [
			{
				id = 1,
				type = "title",
				text = this.getName()
			},
			{
				id = 2,
				type = "description",
				text = this.getDescription()
			}
		];

		if (this.checkConditions())
		{
			t.push(::NorthMod.Utils.createBonusSkillTooltip("MeleeSkill", 5, 11));
			t.push(::NorthMod.Utils.createBonusSkillTooltip("MeleeDefense", 5, 12));
			t.push(::NorthMod.Utils.createBonusSkillTooltip("Bravery", 5, 13));
		}
		return t;
	}

	function checkConditions()
	{
		logInfo("check conditions");
		local actor = this.getContainer().getActor();
		if (!actor.isPlacedOnMap())
		{
			logInfo("not on map");
			return false;
		}

		local collar = actor.m.Item;
		if (collar == null)
		{
			logInfo("no collar");
			return false;
		}

		local ally = collar.getContainer().getActor();
		if (ally == null || ally.isNull() || !ally.isAlive())
		{
			logInfo("no ally");
			return false;
		}

		local myTile = actor.getTile();
		local allyTile = ally.getTile();
		if (allyTile != null)
		{
			local s = ally.getSkills();
			s.update();

			// calc distance && debug log
			local allyDistance = allyTile.getDistanceTo(myTile);
			logInfo("ally: " + ally.getName() + " dist:"  + allyDistance);

			if (s.hasSkill("trait.wolfmaster") && allyDistance == 1)
			{
				return true;
			}
		}
		return false;
	}

	function processBonus( _properties )
	{
		this.m.IsHidden = true;
		if(this.checkConditions())
		{
			this.m.IsHidden = false;
			_properties.MeleeSkill += 5;
			_properties.MeleeDefense += 5;
			_properties.Bravery += 5;
			//add bonuse to wolf
		}
	}

	function onUpdate( _properties )
	{
		logInfo("update direwolf");
		this.processBonus(_properties);
	}

	function onCombatFinished()
	{

	}

});
