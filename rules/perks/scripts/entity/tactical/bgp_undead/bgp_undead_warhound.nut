// Raised undead Northern Warhound (variants 01..02) with dedicated undead sprites and preserved hound armor support.
this.bgp_undead_warhound <- this.inherit("scripts/entity/tactical/warhound", {
	m = {
		BGP_MinionName = "亡灵猎犬",
		DogVariant = 1
	},
	function getName()
	{
		return this.m.Name != "" ? this.m.Name : this.m.BGP_MinionName;
	}

	function create()
	{
		this.warhound.create();
		this.m.BloodType = ::Const.BloodType.Dark;
		::BGP.Necro.onMinionCreate(this);
	}

	function onInit()
	{
		this.warhound.onInit();

		local initialVariant = ::Math.rand(1, 2);
		try
		{
			if (this.hasSprite("body") && this.getSprite("body").HasBrush)
			{
				local bn = this.getSprite("body").getBrush().Name;
				local raw = bn.find("bgpu_") == 0 ? bn.slice(5) : bn;
				if (raw.find("bust_hound_0") == 0)
					initialVariant = raw.slice(12, 13).tointeger();
			}
		}
		catch (e)
		{
		}
		if (this.getFlags().has("BGP_DogVariant"))
		{
			local saved = this.getFlags().getAsInt("BGP_DogVariant");
			if (saved >= 1 && saved <= 2)
				initialVariant = saved;
		}

		::BGP.Necro.onMinionInit(this);
		this.applyRaisedLook(initialVariant);
	}

	function setVariant( _v )
	{
		this.applyRaisedLook(_v);
	}

	function applyRaisedLook( _variantOrInfo )
	{
		local v = this.m.DogVariant;
		local armorScript = "";
		if (typeof _variantOrInfo == "table")
		{
			if (("DogVariant" in _variantOrInfo) && _variantOrInfo.DogVariant != null)
			{
				try { v = _variantOrInfo.DogVariant.tointeger(); } catch (e) {}
			}
			if (("BodyArmorScript" in _variantOrInfo) && _variantOrInfo.BodyArmorScript != null)
				armorScript = _variantOrInfo.BodyArmorScript;
		}
		else if (typeof _variantOrInfo == "integer")
		{
			v = _variantOrInfo;
		}
		else if (typeof _variantOrInfo == "string")
		{
			try { v = _variantOrInfo.tointeger(); } catch (e) {}
		}

		if (v < 1 || v > 2)
			v = 1;

		this.m.DogVariant = v;
		this.getFlags().set("BGP_DogVariant", v);

		// Keep vanilla appearance Body ID so wardog_armor / wardog_heavy_armor updateAppearance works natively.
		try { this.m.Items.getAppearance().Body = "bust_hound_0" + v + "_body"; } catch (e) {}

		local bodyBrush = "bgpu_bust_hound_0" + v + "_body";
		local headBrush = "bgpu_bust_hound_0" + v + "_head";
		if (!::doesBrushExist(bodyBrush))
			bodyBrush = "bust_hound_0" + v + "_body";
		if (!::doesBrushExist(headBrush))
			headBrush = "bust_hound_0" + v + "_head";

		if (this.hasSprite("body"))
		{
			local bsp = this.getSprite("body");
			if (!bsp.HasBrush || bsp.getBrush().Name != bodyBrush)
				bsp.setBrush(bodyBrush);
		}
		if (this.hasSprite("head"))
		{
			local hsp = this.getSprite("head");
			if (!hsp.HasBrush || hsp.getBrush().Name != headBrush)
				hsp.setBrush(headBrush);
		}
		if (this.hasSprite("closed_eyes"))
			this.getSprite("closed_eyes").Visible = false;

		if (armorScript != "" && this.getItems().getItemAtSlot(::Const.ItemSlot.Body) == null)
		{
			try { this.getItems().equip(::new(armorScript)); } catch (e) {}
		}

		this.setDirty(true);
	}

	function onDeath( _killer, _skill, _tile, _fatalityType )
	{
		if (_tile != null)
		{
			local flip = ::Math.rand(0, 100) < 50;
			local appearance = this.getItems().getAppearance();
			local v = this.m.DogVariant;
			if (v < 1 || v > 2)
				v = 1;

			this.m.IsCorpseFlipped = flip;
			local bodyDead = "bgpu_bust_hound_0" + v + "_body_dead";
			if (!::doesBrushExist(bodyDead))
				bodyDead = "bust_hound_0" + v + "_body_dead";
			local headDead = "bgpu_bust_hound_0" + v + "_head_dead";
			if (!::doesBrushExist(headDead))
				headDead = "bust_hound_0" + v + "_head_dead";

			if (::doesBrushExist(bodyDead))
			{
				local decal = _tile.spawnDetail(bodyDead, ::Const.Tactical.DetailFlag.Corpse, flip);
				if (decal != null)
				{
					decal.setBrightness(0.9);
					decal.Scale = 0.95;
				}
			}

			if (appearance.CorpseArmor != "" && ::doesBrushExist(appearance.CorpseArmor))
			{
				local decal = _tile.spawnDetail(appearance.CorpseArmor, ::Const.Tactical.DetailFlag.Corpse, flip);
				if (decal != null)
				{
					decal.setBrightness(0.9);
					decal.Scale = 0.95;
				}
			}

			if (_fatalityType != ::Const.FatalityType.Decapitated)
			{
				if (::doesBrushExist(headDead))
				{
					local decal = _tile.spawnDetail(headDead, ::Const.Tactical.DetailFlag.Corpse, flip);
					if (decal != null)
					{
						decal.setBrightness(0.9);
						decal.Scale = 0.95;
					}
				}
			}
			else
			{
				try
				{
					local bloodpool = "bust_hound_0" + v + "_head_dead_bloodpool";
					local decap = ::Tactical.spawnHeadEffect(_tile, [headDead], ::createVec(-15, 5), 0.0, bloodpool);
					if (decap != null && decap.len() > 0)
					{
						decap[0].setBrightness(0.9);
						decap[0].Scale = 0.95;
						decap[0].setHorizontalFlipping(true);
					}
				}
				catch (e)
				{
				}
			}

			if (_skill != null && _skill.getProjectileType() == ::Const.ProjectileType.Arrow)
			{
				local arrowBrush = "bust_hound_0" + v + "_body_dead_arrows";
				if (::doesBrushExist(arrowBrush))
					_tile.spawnDetail(arrowBrush, ::Const.Tactical.DetailFlag.Corpse, flip);
			}
			else if (_skill != null && _skill.getProjectileType() == ::Const.ProjectileType.Javelin)
			{
				local javBrush = "bust_hound_0" + v + "_body_dead_javelin";
				if (::doesBrushExist(javBrush))
					_tile.spawnDetail(javBrush, ::Const.Tactical.DetailFlag.Corpse, flip);
			}

			this.spawnTerrainDropdownEffect(_tile);
			local corpse = clone ::Const.Corpse;
			corpse.CorpseName = this.getName();
			corpse.Tile = _tile;
			corpse.IsHeadAttached = _fatalityType != ::Const.FatalityType.Decapitated;
			corpse.IsResurrectable = false;
			::BGP.Necro.onGenerateCorpse(this, corpse, _fatalityType, _tile);
			_tile.Properties.set("Corpse", corpse);
			::Tactical.Entities.addCorpse(_tile);
		}

		this.actor.onDeath(_killer, _skill, _tile, _fatalityType);
	}

	function onBeforeCombatResult()
	{
		// Newly spawned equipment on raised minions is never dropped into post-combat loot.
	}
});
