this.perk_bgp_ascetic_discipline <- ::inherit("scripts/skills/skill", {
	m = {
		MeleeDefense = 5,
		Initiative = 10,
		BraveryToInitiative = 0.25
	},
	function create()
	{
		this.m.ID = "perk.bgp_ascetic_discipline";
		this.m.Name = ::BGP.PerkNames.AsceticDiscipline;
		this.m.Description = ::BGP.PerkDescriptions.AsceticDiscipline;
		this.m.Icon = "ui/perks/perk_bgp_ascetic_discipline.png";
		this.m.Type = ::Const.SkillType.Perk | ::Const.SkillType.StatusEffect;
		this.m.Order = ::Const.SkillOrder.Perk;
	}

	function isHidden()
	{
		return false;
	}

	function getTooltip()
	{
		local ret = this.skill.getTooltip();
		local actor = null;
		try { actor = this.getContainer().getActor(); } catch (e) { actor = null; }
		if (actor != null && !::MSU.isNull(actor) && !::MSU.isEqual(actor, ::MSU.getDummyPlayer()))
		{
			local brav = 0;
			try { brav = actor.getCurrentProperties().getBravery(); } catch (eB) { brav = 0; }
			local initBonus = ::Math.floor(brav * this.m.BraveryToInitiative);
			ret.push({ id = 10, type = "text", icon = "ui/icons/initiative.png", text = "决心转化：主动值 " + ::MSU.Text.colorPositive("+" + initBonus) + "（当前决心 " + brav + " × 25%）" });
			if (this.isWearingPlainArmor())
			{
				ret.push({ id = 11, type = "text", icon = "ui/icons/melee_defense.png", text = "朴素甲胄生效：近战防御 " + ::MSU.Text.colorPositive("+" + this.m.MeleeDefense) + "、主动值 " + ::MSU.Text.colorPositive("+" + this.m.Initiative) });
			}
			else
			{
				ret.push({ id = 11, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("未穿戴普通护甲或穿戴了著名/传奇护甲，朴素甲胄加成未生效") });
			}
		}
		return ret;
	}

	// 穿着护甲，且头盔和身甲都不是著名 / 传奇
	function isWearingPlainArmor()
	{
		local items = this.getContainer().getActor().getItems();
		local wearing = false;
		foreach (slot in [::Const.ItemSlot.Head, ::Const.ItemSlot.Body])
		{
			local item = items.getItemAtSlot(slot);
			if (item == null)
				continue;
			wearing = true;
			if (item.isItemType(::Const.Items.ItemType.Named) || item.isItemType(::Const.Items.ItemType.Legendary))
				return false;
		}
		return wearing;
	}

	function onUpdate( _properties )
	{
		if (this.isWearingPlainArmor())
		{
			_properties.MeleeDefense += this.m.MeleeDefense;
			_properties.Initiative += this.m.Initiative;
		}
	}

	function onAfterUpdate( _properties )
	{
		_properties.Initiative += ::Math.floor(_properties.getBravery() * this.m.BraveryToInitiative);
	}
});
