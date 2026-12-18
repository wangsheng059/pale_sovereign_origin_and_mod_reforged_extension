// Mind Meld: raised/pet/guard undead copy selected passive perks; the caster gains 10% of all 8 attributes of their equipped accessory undead pet.
this.perk_bgp_necro_mind_meld <- ::inherit("scripts/skills/skill", {
	m = {
		PetBonus = null
	},
	function create()
	{
		this.m.ID = "perk.bgp_necro_mind_meld";
		this.m.Name = ::BGP.PerkNames.NecroMindMeld;
		this.m.Description = ::BGP.PerkDescriptions.NecroMindMeld;
		this.m.Icon = "ui/perks/perk_bgp_necro_mind_meld.png";
		this.m.Type = ::Const.SkillType.Perk | ::Const.SkillType.StatusEffect;
		this.m.Order = ::Const.SkillOrder.Perk;
	}

	function isHidden()
	{
		return this.getEquippedUndeadPet() == null;
	}

	function getTooltip()
	{
		local ret = this.skill.getTooltip();
		local pet = this.getEquippedUndeadPet();
		if (pet != null)
		{
			local a = pet.m.Attributes;
			local labels = [
				["Hitpoints", "生命值上限", "ui/icons/health.png"],
				["Stamina", "疲劳值上限", "ui/icons/fatigue.png"],
				["Bravery", "决心", "ui/icons/bravery.png"],
				["Initiative", "主动值", "ui/icons/initiative.png"],
				["MeleeSkill", "近战技能", "ui/icons/melee_skill.png"],
				["RangedSkill", "远程技能", "ui/icons/ranged_skill.png"],
				["MeleeDefense", "近战防御", "ui/icons/melee_defense.png"],
				["RangedDefense", "远程防御", "ui/icons/ranged_defense.png"]
			];
			local nextId = 10;
			foreach (entry in labels)
			{
				local gain = ::Math.max(0, ::Math.floor(a[entry[0]] * 0.1));
				if (gain > 0)
					ret.push({ id = nextId++, type = "text", icon = entry[2], text = entry[1] + " " + ::MSU.Text.colorPositive("+" + gain) + "（来自 " + pet.m.Name + "）" });
			}
		}
		return ret;
	}

	function getEquippedUndeadPet()
	{
		try
		{
			local container = this.getContainer();
			if (container == null)
				return null;
			local actor = container.getActor();
			if (actor == null || ::MSU.isNull(actor))
				return null;
			local items = actor.getItems();
			if (items == null)
				return null;
			local acc = items.getItemAtSlot(::Const.ItemSlot.Accessory);
			if (acc == null || !("NecroPet" in ::BGP) || !::BGP.NecroPet.isOwnItem(acc))
				return null;
			if (!("Attributes" in acc.m) || acc.m.Attributes == null)
				return null;
			return acc;
		}
		catch (e)
		{
			return null;
		}
	}

	function onUpdate( _properties )
	{
		this.m.PetBonus = null;
		local pet = this.getEquippedUndeadPet();
		if (pet == null)
			return;
		try
		{
			local a = pet.m.Attributes;
			local bonus = {};
			foreach (key in ["Hitpoints", "Stamina", "Bravery", "Initiative", "MeleeSkill", "RangedSkill", "MeleeDefense", "RangedDefense"])
			{
				local gain = ::Math.max(0, ::Math.floor(a[key] * 0.1));
				bonus[key] <- gain;
				_properties[key] += gain;
			}
			this.m.PetBonus = bonus;
		}
		catch (e)
		{
			this.m.PetBonus = null;
		}
	}
});
