this.direwolf_item <- this.inherit("scripts/items/accessory/accessory", {
	m = {
		Skill = null,
		Entity = null,
		Script = "scripts/entity/tactical/direwolf_pet",
		UnleashSounds = [
			"sounds/enemies/wolf_idle_00.wav",
			"sounds/enemies/wolf_idle_01.wav",
			"sounds/enemies/wolf_idle_02.wav",
			"sounds/enemies/wolf_idle_03.wav",
			"sounds/enemies/wolf_idle_04.wav",
			"sounds/enemies/wolf_idle_06.wav",
			"sounds/enemies/wolf_idle_07.wav",
			"sounds/enemies/wolf_idle_08.wav",
			"sounds/enemies/wolf_idle_09.wav"
		],
		Friend = null,
		Level = 1
	},
	function isAllowedInBag()
	{
		return false;
	}

	function getScript()
	{
		return this.m.Script;
	}

	function isUnleashed()
	{
		return this.m.Entity != null;
	}

	function getName()
	{
		if (this.m.Entity == null)
		{
			return this.item.getName();
		}
		else
		{
			return "冰原狼的项圈";
		}
	}

	function setName( _n )
	{
		this.m.Name = _n;
	}

	function getDescription()
	{
		if (this.m.Entity == null)
		{
			return this.item.getDescription();
		}
		else
		{
			return "一只已被释放后奔赴战场的冰原狼所遗留的项圈。";
		}
	}

	function create()
	{
		this.accessory.create();
		this.m.Variant = 1;
		this.updateVariant();
		this.m.ID = "accessory.direwolf";
		this.m.Name = "冰原狼 厉鬼";
		this.m.Friend = "琼恩 黑乌鸦";
		//TODO: description
		this.m.Description = "这头魁伟的冰原狼只忠于他的人类伙伴 " + this.m.Friend + "，对旁人一概不予理会。";
		this.m.SlotType = this.Const.ItemSlot.Accessory;
		this.m.IsDroppedAsLoot = false;
		this.m.ShowOnCharacter = false;
		this.m.IsChangeableInBattle = false;
		this.m.IsSellable = false;
	}

	function playInventorySound( _eventType )
	{
		this.Sound.play("sounds/inventory/wardog_inventory_0" + this.Math.rand(1, 3) + ".wav", this.Const.Sound.Volume.Inventory);
	}

	function updateVariant()
	{
		this.setEntity(this.m.Entity);
		if (this.m.Level == 2)
		{
			this.m.Description = "这头魁伟而凶残的冰原狼只忠于他的人类伙伴 " + this.m.Friend + "，对旁人一概不予理会。";
		}
	}

	function setEntity( _e )
	{
		this.m.Entity = _e;

		if (this.m.Entity != null)
		{
			this.m.Icon = "tools/hound_01_leash_70x70.png";
		}
		else
		{
			this.m.Icon = "tools/direwolf_70x70.png";
		}

	}

	function onEquip()
	{
		this.accessory.onEquip();
		local unleash = this.new("scripts/skills/actives/unleash_direwolf");
		local tactics = this.new("scripts/skills/actives/wolfpack_tactics");

		unleash.setItem(this);
		tactics.setItem(this);

		this.m.Skill = this.WeakTableRef(unleash);
		this.addSkill(unleash);
		this.addSkill(tactics);

		local actor = this.getContainer().getActor();
		if (!actor.getFlags().get("NorthExpansionWolfmaster"))
		{
			this.getContainer().unequip(this);
			this.World.Assets.getStash().add(this);
		}
	}

	function onCombatFinished()
	{
		this.setEntity(null);
	}

	function onActorDied( _onTile )
	{
		if (!this.isUnleashed() && _onTile != null)
		{
			local entity = this.Tactical.spawnEntity(this.getScript(), _onTile.Coords.X, _onTile.Coords.Y);
			entity.setItem(this);
			try { entity.ensureSkills(); } catch (e) { this.logInfo("[NEX] 冰原狼技能初始化失败：" + e); }
			entity.setName(this.getName());
			entity.setVariant(this.getVariant());
			this.setEntity(entity);
			entity.setFaction(this.Const.Faction.PlayerAnimals);

			this.Sound.play(this.m.UnleashSounds[this.Math.rand(0, this.m.UnleashSounds.len() - 1)], this.Const.Sound.Volume.Skill, _onTile.Pos);
		}
	}

	function onSerialize( _out )
	{
		this.accessory.onSerialize(_out);
		_out.writeString(this.m.Name);
		_out.writeU16(this.m.Level);
	}

	function onDeserialize( _in )
	{
		this.accessory.onDeserialize(_in);
		this.m.Name = _in.readString();
		this.m.Level = _in.readU16();
		this.updateVariant();
	}

});
