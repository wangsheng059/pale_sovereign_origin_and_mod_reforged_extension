// Raised undead Black Pyramid Direwolf Champion (04 obsidian / 05 silver-mane) with dedicated undead sprites.
this.bgp_undead_bp_direwolf_champion <- this.inherit("scripts/entity/tactical/enemies/direwolf_high", {
	m = {
		BGP_MinionName = "亡灵恐狼冠军",
		BPChampionVariant = 0
	},
	function getName()
	{
		return this.m.Name != "" ? this.m.Name : this.m.BGP_MinionName;
	}

	function create()
	{
		this.direwolf_high.create();
		::BGP.Necro.onMinionCreate(this);
	}

	function onInit()
	{
		this.direwolf_high.onInit();
		::BGP.Necro.onMinionInit(this);

		// Champion stat profile on top of direwolf_high.
		local b = this.m.BaseProperties;
		b.Hitpoints += 50;
		b.MeleeSkill += 12;
		b.MeleeDefense += 8;
		b.Initiative += 20;
		this.m.CurrentProperties = clone b;
		this.m.Hitpoints = b.Hitpoints;

		local skills = this.getSkills();
		foreach (p in ["colossus", "nimble", "fearsome", "sundering_strikes", "devastating_strikes"])
		{
			if (!skills.hasSkill("perk." + p))
				skills.add(::new("scripts/skills/perks/perk_" + p));
		}

		// Optional Black Pyramid champion actives & AI (guarded so standalone rules package has no hard dependency).
		try
		{
			if ("BP_DirewolfHowl" in ::Const.AI.Behavior.ID)
			{
				if (!skills.hasSkill("actives.direwolf_line_breaker"))
					skills.add(::new("scripts/skills/actives/direwolf_line_breaker"));
				if (!skills.hasSkill("actives.direwolf_warcry"))
					skills.add(::new("scripts/skills/actives/direwolf_warcry"));
				this.m.AIAgent = ::new("scripts/ai/tactical/agents/direwolf_champion_agent");
				this.m.AIAgent.setActor(this);
			}
		}
		catch (e)
		{
		}

		local initialVariant = ::Math.rand(4, 5);
		if (this.getFlags().has("BGP_BPVariant"))
		{
			local saved = this.getFlags().getAsInt("BGP_BPVariant");
			if (saved == 4 || saved == 5)
				initialVariant = saved;
		}
		this.applyBPChampionLook(initialVariant);
	}

	function applyBPChampionLook( _variant )
	{
		local v = 4;
		if (typeof _variant == "integer")
		{
			v = _variant;
		}
		else if (typeof _variant == "string")
		{
			try { v = _variant.tointeger(); } catch (e) { v = 4; }
		}
		if (v != 4 && v != 5)
			v = 4;

		this.m.BPChampionVariant = v;
		this.getFlags().set("BGP_BPVariant", v);
		this.onUpdateInjuryLayer();
		try { ::BGP.Necro.syncLeftBeastFacing(this); } catch (e) {}
	}

	function onUpdateInjuryLayer()
	{
		// During direwolf_high.onInit the native head must still accept its _frenzy suffix.
		// The champion's complete head is installed only after the inherited setup returns.
		if (this.m.BPChampionVariant == 0)
			return this.actor.onUpdateInjuryLayer();

		if (this.getFlags().has("BGP_BPVariant"))
		{
			local saved = this.getFlags().getAsInt("BGP_BPVariant");
			if (saved == 4 || saved == 5)
				this.m.BPChampionVariant = saved;
		}

		local tag = "0" + this.m.BPChampionVariant;
		local bodyBrush = "bgpu_bp_direwolf_" + tag;
		local headBrush = "bgpu_bp_direwolf_" + tag + "_head";

		if (this.hasSprite("body") && ::doesBrushExist(bodyBrush))
			this.getSprite("body").setBrush(bodyBrush);
		if (this.hasSprite("head") && ::doesBrushExist(headBrush))
			this.getSprite("head").setBrush(headBrush);

		// Champion heads include their own shaggy mane; keep direwolf_high's frenzy ruff hidden.
		if (this.hasSprite("head_frenzy"))
		{
			local hf = this.getSprite("head_frenzy");
			hf.resetBrush();
			hf.Visible = false;
		}

		if (this.hasSprite("injury"))
			this.getSprite("injury").Visible = this.getHitpointsPct() <= 0.66;

		this.setDirty(true);
	}

	function onDeath( _killer, _skill, _tile, _fatalityType )
	{
		if (_tile == null)
		{
			this.actor.onDeath(_killer, _skill, _tile, _fatalityType);
			return;
		}

		local flip = ::Math.rand(0, 100) < 50;
		this.m.IsCorpseFlipped = flip;

		local tag = "0" + this.m.BPChampionVariant;
		local bodySprite = this.getSprite("body");
		local headSprite = this.getSprite("head");
		local bodyDead = "bgpu_bp_direwolf_" + tag + "_body_dead";
		local headDead = "bgpu_bp_direwolf_" + tag + "_head_dead";

		if (!::doesBrushExist(bodyDead))
			bodyDead = "bust_direwolf_" + tag + "_body_dead";
		if (!::doesBrushExist(headDead))
			headDead = "bust_direwolf_" + tag + "_head_dead";

		if (::doesBrushExist(bodyDead))
		{
			local bodyDecal = _tile.spawnDetail(bodyDead, ::Const.Tactical.DetailFlag.Corpse, flip);
			if (bodyDecal != null)
			{
				bodyDecal.Color = bodySprite.Color;
				bodyDecal.Saturation = bodySprite.Saturation;
				bodyDecal.Scale = 0.95;
			}
		}

		if (::doesBrushExist(headDead))
		{
			if (_fatalityType != ::Const.FatalityType.Decapitated)
			{
				local headDecal = _tile.spawnDetail(headDead, ::Const.Tactical.DetailFlag.Corpse, flip);
				if (headDecal != null)
				{
					headDecal.Color = headSprite.Color;
					headDecal.Saturation = headSprite.Saturation;
					headDecal.Scale = 0.95;
				}
			}
			else
			{
				try
				{
					local decap = ::Tactical.spawnHeadEffect(_tile, [headDead], ::createVec(0, 0), 0.0, "bust_direwolf_head_bloodpool");
					if (decap != null && decap.len() > 0)
					{
						decap[0].Color = headSprite.Color;
						decap[0].Saturation = headSprite.Saturation;
						decap[0].Scale = 0.95;
					}
				}
				catch (e)
				{
				}
			}
		}

		if (_skill != null && _skill.getProjectileType() == ::Const.ProjectileType.Arrow)
		{
			local arrowBrush = "bust_direwolf_" + tag + "_body_dead_arrows";
			if (::doesBrushExist(arrowBrush))
			{
				local d = _tile.spawnDetail(arrowBrush, ::Const.Tactical.DetailFlag.Corpse, flip);
				if (d != null)
					d.Scale = 0.95;
			}
		}
		else if (_skill != null && _skill.getProjectileType() == ::Const.ProjectileType.Javelin)
		{
			local javBrush = "bust_direwolf_" + tag + "_body_dead_javelin";
			if (::doesBrushExist(javBrush))
			{
				local d = _tile.spawnDetail(javBrush, ::Const.Tactical.DetailFlag.Corpse, flip);
				if (d != null)
					d.Scale = 0.95;
			}
		}

		this.spawnTerrainDropdownEffect(_tile);
		this.spawnFlies(_tile);

		local corpse = this.generateCorpse(_tile, _fatalityType, _killer);
		_tile.Properties.set("Corpse", corpse);
		::Tactical.Entities.addCorpse(_tile);

		this.actor.onDeath(_killer, _skill, _tile, _fatalityType);
	}

	function onBeforeCombatResult()
	{
		// Newly generated equipment does not drop as loot.
	}
});
