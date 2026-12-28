this.enchant_potion_item <- this.inherit("scripts/items/item", {
	m = {},
	function create()
	{
		this.m.ID = "misc.enchant_potion";
		this.m.Name = "武器附魔药水";
		this.m.Description = "这瓶药水能让你的武器更加锋利，并适度提升其中一项属性。";
		this.m.Icon = "consumables/mod_potion_01.png";
		this.m.SlotType = this.Const.ItemSlot.None;
		this.m.ItemType = this.Const.Items.ItemType.Usable;
		this.m.IsDroppedAsLoot = true;
		this.m.IsAllowedInBag = false;
		this.m.IsUsable = true;
		this.m.Value = 10000;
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
			id = 65,
			type = "text",
			text = "右键点击或拖动到当前选中的角色身上即可使用。该物品将在使用过程中消耗。"
		});

		return result;
	}

	function playInventorySound( _eventType )
	{
		this.Sound.play("sounds/combat/armor_leather_impact_03.wav", this.Const.Sound.Volume.Inventory);
	}

	function onUse( _actor, _item = null )
	{
		local item = _actor.getItems().getItemAtSlot(this.Const.ItemSlot.Mainhand);
	    local potential = [];
	   if(!item.isItemType(this.Const.Items.ItemType.Named))
	    {
	    return;
	    }
        if(item.m.RegularDamage > 0)
        {
        potential.push("dmg");
        }
        if(item.m.StaminaModifier< -2)
        {
        potential.push("stam");
        } 
        if(item.m.ArmorDamageMult>0)
        {
        potential.push("armor");
	    }
	    if(item.m.ShieldDamage>0)
	    {
	    potential.push("shield");
	    }
	    if(item.m.ChanceToHitHead >0)
	    {
	    potential.push("head");
	    }
	    if(item.isItemType(this.Const.Items.ItemType.RangedWeapon))
	    {
	    potential.push("accuracy");
	    }
	    local result = potential[this.Math.rand(0, potential.len() - 1)];
	    if(result == "dmg")
	    {
        local dmg = this.Math.rand(3,15);
        local Dmg = this.Math.floor(item.m.RegularDamage*(0.01*dmg));
        local DmgMax = this.Math.floor(item.m.RegularDamageMax*(0.01*dmg));
        item.m.Description += "\n伤害 +"+(Dmg)+"-"+(DmgMax);
        item.m.RegularDamage =this.Math.floor(item.m.RegularDamage*(1+0.01*dmg));
        item.m.RegularDamageMax = this.Math.floor(item.m.RegularDamageMax*(1+0.01*dmg));
        
        }
       
        if(result == "armor")
        {
        local armor = 0.01*this.Math.rand(1,15);
        item.m.Description +="\n护甲伤害 +" + (armor*100)+ "%";
        item.m.ArmorDamageMult += armor;
        }
        if(result == "shield")
        {
        local shield = 0.1*this.Math.rand(1,4);
        local Sdmg = this.Math.floor(item.m.ShieldDamage*(shield));
        item.m.Description += "\n对盾伤害 +"+(Sdmg);
        item.m.ShieldDamage = this.Math.floor(item.m.ShieldDamage*(1+shield));
        
        }
        if(result == "head")
        {
        local head =this.Math.rand(1,10);
        item.m.Description +="\n命中头部概率 +" + (head)+"%";
        item.m.ChanceToHitHead += head;
        }
        if(result == "accuracy")
        {
        local accuracy = this.Math.rand(1,8);
        item.m.Description +="\n命中率 +" + (accuracy)+"%";
        item.m.AdditionalAccuracy += accuracy;
        }
        if(result == "stam")
        {
        local stam = this.Math.rand(1,2);
        item.m.Description +="\n疲劳值上限 -" + (stam);
        item.m.StaminaModifier += stam;
        }
		return true;
	}

});

