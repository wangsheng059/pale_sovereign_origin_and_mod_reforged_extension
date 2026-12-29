this.beast_trait <- this.inherit("scripts/skills/traits/character_trait", {
	m = {},
	function create()
	{
		this.character_trait.create();
		this.m.ID = "trait.beast";
		this.m.Name = "野兽";
		this.m.Icon = "ui/orientation/direwolf_01_orientation.png";
		this.m.Description = "纯粹的野兽，只凭本能行动。";
	}

	function getTooltip()
	{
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
				id = 3,
				type = "text",
				icon = "ui/icons/special.png",
				text = "无法使用装备"
			},
			{
				id = 10,
				type = "text",
				icon = "ui/icons/special.png",
				text = "所有的击杀都是残暴的"
			}
		];

		return ret;
	}

	function onAnySkillUsed( _skill, _targetEntity, _properties )
	{
		_properties.FatalityChanceMult = 1000.0;
	}

	function onAdded()
	{
		local items = this.getContainer().getActor().getItems();

		local TargetSlots = [
			this.Const.ItemSlot.Mainhand,
			this.Const.ItemSlot.Offhand,
			this.Const.ItemSlot.Body,
			this.Const.ItemSlot.Head,
			this.Const.ItemSlot.Accessory,
			this.Const.ItemSlot.Ammo
		];

		foreach (slot in TargetSlots)
		{
			if (slot == this.Const.ItemSlot.Mainhand)
			{
				local mh = items.getItemAtSlot(slot);
				if (mh != null && mh.getBlockedSlotType != null && mh.getBlockedSlotType() == this.Const.ItemSlot.Offhand)
				{
					mh.unequip();
					mh.drop();
				}
			}

			local it = items.getItemAtSlot(slot);
			if (it != null)
			{
				it.unequip();
				it.drop();
			}

			items.getData()[slot][0] = -1;
		}
	}

});
