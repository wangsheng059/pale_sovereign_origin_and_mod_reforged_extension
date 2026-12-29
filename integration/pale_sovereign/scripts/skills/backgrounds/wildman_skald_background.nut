this.wildman_skald_background <- this.inherit("scripts/skills/backgrounds/wildman_background", {

	function create()
	{
		this.wildman_background.create();
        this.m.DailyCost=14;
	}

	function isExcluded( _traitID )
	{
            return true;
	}

	function onChangeAttributes()
	{
		local c = {
			Hitpoints = [
				12,
				10
			],
			Bravery = [
				12,
				10
			],
			Stamina = [
				18,
				23
			],
			MeleeSkill = [
				25,
				20
			],
			RangedSkill = [
				-5,
				0
			],
			MeleeDefense = [
				10,
				15
			],
			RangedDefense = [
				-5,
				-5
			],
			Initiative = [
				5,
				10
			]
		};
		return c;
	}

	function onAddEquipment()
	{
		local items = this.getContainer().getActor().getItems();
		items.equip(this.new("scripts/items/weapons/barbarians/blunt_cleaver"));
		items.equip(this.new("scripts/items/armor/barbarians/rugged_scale_armor"));
		items.equip(this.new("scripts/items/helmets/barbarians/leather_headband"));
	}

});
