// Permanent trait: Tarnished Champion (granted only to captured champions recruited via HSC).
// Leaves vanilla/Reforged racial.champion untouched for enemy champions and Eightfold Trial rewards.
this.hsc_tarnished_champion_trait <- this.inherit("scripts/skills/traits/character_trait", {
	m = {},

	function create()
	{
		this.character_trait.create();
		this.m.ID = "trait.hsc_tarnished_champion";
		this.m.Name = "蒙尘冠军";
		this.m.Description = "曾经是最强的人里最坚强的人。如今枷锁磨平了他的傲骨，昔日的战意早已蒙尘，唯有那副千锤百炼的躯体，仍本能地记得如何杀敌。";
		this.m.Icon = "ui/traits/trait_icon_72.png";
		this.m.Excluded = [];
	},

	function isEN()
	{
		try
		{
			return ::HumanSlaveCapture != null && ::HumanSlaveCapture.isEnglish();
		}
		catch (e)
		{
		}
		return false;
	},

	function isDuelVictor()
	{
		try
		{
			local container = this.getContainer();
			if (container == null)
				return false;
			local actor = container.getActor();
			if (actor == null)
				return false;
			local flags = actor.getFlags();
			if (flags != null && flags.has("HSC_DuelVictor"))
			{
				local v = flags.get("HSC_DuelVictor");
				if (v == true || v == 1 || v == "true" || v == "1")
					return true;
			}
		}
		catch (e)
		{
		}
		return false;
	},

	function getName()
	{
		if (this.isDuelVictor())
			return this.isEN() ? "Tarnished Champion (Duel Victor)" : "蒙尘冠军（死斗胜者）";
		return this.isEN() ? "Tarnished Champion" : "蒙尘冠军";
	},

	function getDescription()
	{
		if (this.isDuelVictor())
		{
			if (this.isEN())
			{
				return "Having slain a rival champion in a duel to the death, he has shaken off the dust of captivity. His pride burns cold and clear once more, and every killing instinct runs twice as sharp.";
			}
			return "在营地双冠死斗中手刃同类的那一夜，他彻底甩掉了囚徒的尘埃。昔日的傲骨与杀意重新燃起，这副千锤百炼的躯体比以往更加可怖。";
		}
		if (this.isEN())
		{
			return "Once the strongest among the strong. Shackles have worn down his pride and clouded the fighting spirit of old, yet that battle-hardened body still remembers by instinct how to kill.";
		}
		return "曾经是最强的人里最坚强的人。如今枷锁磨平了他的傲骨，昔日的战意早已蒙尘，唯有那副千锤百炼的躯体，仍本能地记得如何杀敌。";
	},

	function isUndeadBearer()
	{
		try
		{
			local container = this.getContainer();
			if (container == null)
				return false;
			local actor = container.getActor();
			if (actor == null)
				return false;
			local flags = actor.getFlags();
			if (flags != null && (flags.has("undead") || flags.has("PalePermanentUndead") || flags.has("PaleCaptiveChampion")))
				return true;
			local props = actor.getCurrentProperties();
			if (props != null && "IsUndead" in props && props.IsUndead)
				return true;
		}
		catch (e)
		{
		}
		return false;
	},

	function getTooltip()
	{
		local en = this.isEN();
		local undead = this.isUndeadBearer();
		local victor = this.isDuelVictor();
		local pctStr = victor ? "+7%" : "+5%";
		local fatStr = "+2", directStr = victor ? "+6%" : "+5%";
		local pos = this.Const.UI.Color.PositiveValue;
		local neg = this.Const.UI.Color.NegativeValue;

		local ret = [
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
				type = "text",
				icon = "ui/icons/health.png",
				text = en
					? ("[color=" + pos + "]" + pctStr + "[/color] Hitpoints")
					: ("[color=" + pos + "]" + pctStr + "[/color] 生命值上限")
			},
			{
				id = 11,
				type = "text",
				icon = "ui/icons/fatigue.png",
				text = en
					? ("[color=" + pos + "]" + pctStr + "[/color] Max Fatigue")
					: ("[color=" + pos + "]" + pctStr + "[/color] 疲劳值上限")
			},
			{
				id = 12,
				type = "text",
				icon = "ui/icons/melee_skill.png",
				text = en
					? ("[color=" + pos + "]" + pctStr + "[/color] Melee Skill")
					: ("[color=" + pos + "]" + pctStr + "[/color] 近战技能")
			},
			{
				id = 13,
				type = "text",
				icon = "ui/icons/ranged_skill.png",
				text = en
					? ("[color=" + pos + "]" + pctStr + "[/color] Ranged Skill")
					: ("[color=" + pos + "]" + pctStr + "[/color] 远程技能")
			},
			{
				id = 14,
				type = "text",
				icon = "ui/icons/melee_defense.png",
				text = en
					? ("[color=" + pos + "]" + pctStr + "[/color] Melee Defense")
					: ("[color=" + pos + "]" + pctStr + "[/color] 近战防御")
			},
			{
				id = 15,
				type = "text",
				icon = "ui/icons/ranged_defense.png",
				text = en
					? ("[color=" + pos + "]" + pctStr + "[/color] Ranged Defense")
					: ("[color=" + pos + "]" + pctStr + "[/color] 远程防御")
			},
			{
				id = 16,
				type = "text",
				icon = "ui/icons/fatigue.png",
				text = en
					? ("[color=" + pos + "]" + fatStr + "[/color] Fatigue Recovery per turn")
					: ("[color=" + pos + "]" + fatStr + "[/color] 每回合疲劳恢复")
			},
			{
				id = 17,
				type = "text",
				icon = "ui/icons/direct_damage.png",
				text = en
					? ("[color=" + pos + "]" + directStr + "[/color] Armor Penetration")
					: ("[color=" + pos + "]" + directStr + "[/color] 穿甲伤害比例")
			}
		];
		if (!undead)
		{
			if (!victor)
			{
				ret.push({
					id = 18,
					type = "text",
					icon = "ui/icons/bravery.png",
					text = en
						? ("[color=" + neg + "]-25%[/color] Resolve")
						: ("[color=" + neg + "]-25%[/color] 决心")
				});
			}
			else
			{
				ret.push({
					id = 18,
					type = "text",
					icon = "ui/icons/bravery.png",
					text = en
						? ("[color=" + pos + "]Duel Victor[/color]: champion stat bonuses raised to +7%, Armor Penetration to +6% (+2 Fatigue Recovery unchanged), and Resolve penalty removed")
						: ("[color=" + pos + "]双冠死斗胜者[/color]：冠军六维加成提升至 +7%、穿甲伤害比例提升至 +6%（每回合疲劳恢复仍为 +2），且不再降低决心")
				});
			}
			if (!("HSC_ChampionRules" in ::getroottable()) || ::HSC_ChampionRules.getSetting("ChampionDuelLimit", true))
			{
				ret.push({
					id = 19,
					type = "hint",
					icon = "ui/icons/warning.png",
					text = en
						? "Having two or more Champions in the company will lead to unexpected negative consequences."
						: "队伍冠军人数大于等于两人时，会有意想不到的负面结果。"
				});
			}
		}
		return ret;
	},

	function onUpdate( _properties )
	{
		local victor = this.isDuelVictor();
		local statMult = victor ? 1.07 : 1.05;
		_properties.HitpointsMult *= statMult;
		_properties.StaminaMult *= statMult;
		_properties.MeleeSkillMult *= statMult;
		_properties.RangedSkillMult *= statMult;
		_properties.MeleeDefenseMult *= statMult;
		_properties.RangedDefenseMult *= statMult;
		_properties.FatigueRecoveryRate += 2;
		_properties.DamageDirectAdd += (victor ? 0.06 : 0.05);
		if (!this.isUndeadBearer() && !victor)
			_properties.BraveryMult *= 0.75;
	}
});
