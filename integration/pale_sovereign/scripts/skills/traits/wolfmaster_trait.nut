this.wolfmaster_trait <- this.inherit("scripts/skills/traits/character_trait", {
	m = {},
	function create()
	{
		this.character_trait.create();
		this.m.ID = "trait.wolfmaster";
		this.m.Name = "驯狼使";
		this.m.Icon = "ui/traits/trait_icon_wolfmaster.png";
		this.m.IconMini = "wolfmaster_trait_mini";
		this.m.Description = "这名角色拥有一只值得信赖的冰原狼作为伙伴。";
		this.m.Order = this.Const.SkillOrder.Trait - 1;
	}

	function getTooltip()
	{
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
			},
			{
				id = 10,
				type = "hint",
				icon = "ui/icons/warning.png",
				text = "这名角色可以训练并携带一只冰原狼"
			},
			{
				id = 11,
				type = "hint",
				icon = "ui/icons/warning.png",
				text = "该角色与他的狼相邻时，会获得额外的近战技能、近战防御与决心加成"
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

	function onAdded()
	{
		local actor = this.getContainer().getActor();
		actor.getFlags().set("NorthExpansionWolfmaster", true);
	}

	function onRemoved()
	{
		local actor = this.getContainer().getActor();
		actor.getFlags().set("NorthExpansionWolfmaster", false);
		//TODO:
		//this.getContainer().removeByID("effects.wolfmaster");
	}

	function onCombatStarted()
	{
		//TODO: wolfmaster effect that gives both wolf and character the bonus to hit and defense
		//TODO: wolfrotation effect
		//this.getContainer().add(this.new("scripts/skills/effects/wolfmaster_effect"));

	}

	function checkConditions()
	{
		this.m.Type = this.Const.SkillType.Trait;
		local actor = this.getContainer().getActor();
		if (!actor.isPlacedOnMap())
		{
			return false;
		}

		local accessory = actor.getItems().getItemAtSlot(this.Const.ItemSlot.Accessory);
		if (accessory == null || accessory.getID() != "accessory.direwolf" || !accessory.isUnleashed())
		{
			return false;
		}

		local ally = accessory.m.Entity;
		if (ally == null || !ally.isAlive() || ally.isDying() || !ally.isPlacedOnMap())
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

			if (s.hasSkill("effects.wolfmaster_bonus") && allyDistance == 1)
			{
				this.m.Type = this.Const.SkillType.Trait | this.Const.SkillType.StatusEffect;
				return true;
			}
		}
		return false;
	}

	function processBonus( _properties )
	{
		if(this.checkConditions())
		{
			logInfo("wolfmaster active");
			_properties.MeleeSkill += 5;
			_properties.MeleeDefense += 5;
			_properties.Bravery +=5;
		}

	}

	function onUpdate( _properties )
	{
		this.processBonus(_properties);
	}

	function isHidden()
	{
		return this.World.Flags.get("IsDirewolfGhostDead");
	}

});
