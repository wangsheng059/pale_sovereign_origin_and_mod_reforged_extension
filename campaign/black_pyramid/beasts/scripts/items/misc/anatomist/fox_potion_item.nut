this.fox_potion_item <- this.inherit("scripts/items/misc/anatomist/anatomist_potion_item", {
	m = {},
	function create()
	{
		this.anatomist_potion_item.create();
		this.m.ID = "misc.fox_potion";
		this.m.Name = "狐狸药剂";
		this.m.Description = "这种奇妙的药剂是人体解剖学研究的巅峰成果。增加+10点疲劳值上限。这种药剂只能生效一次，再次服用不会有任何效果。";
		this.m.IconLarge = "";
		this.m.Icon = "consumables/vial_green_01.png";
		this.m.Value = 0;
	}

	function getTooltip()
	{
		local result = [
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
		result.push({
			id = 66,
			type = "text",
			text = this.getValueString()
		});

		if (this.getIconLarge() != null)
		{
			result.push({
				id = 3,
				type = "image",
				image = this.getIconLarge(),
				isLarge = true
			});
		}
		else
		{
			result.push({
				id = 3,
				type = "image",
				image = this.getIcon()
			});
		}
		result.push({
			id = 11,
			type = "text",
			icon = "ui/icons/fatigue.png",
			text = "[color=" + this.Const.UI.Color.PositiveValue + "]+10[/color] 疲劳值"
		});
		result.push({
			id = 65,
			type = "text",
			text = "右键点击或拖动到当前选中的角色身上即可饮用。该物品将在使用过程中消耗。这种药剂只能生效一次，再次服用不会有任何效果。"
		});
		result.push({
			id = 65,
			type = "hint",
			icon = "ui/tooltips/warning.png",
			text = "使身体发生突变，引起不适"
		});
		return result;
	}

	function playInventorySound( _eventType )
	{
		this.Sound.play("sounds/bottle_01.wav", this.Const.Sound.Volume.Inventory);
	}

	function onUse( _actor, _item = null )
	{
		_actor.getSkills().add(this.new("scripts/skills/effects/fox_potion_effect"));
		return this.anatomist_potion_item.onUse(_actor, _item);
	}

});

