// Raised undead Black Pyramid Mummy Champion (wrapped bandage body + 6 skull head variants 08..13).
this.bgp_undead_bp_mummy_champion <- this.inherit("scripts/entity/tactical/enemies/vampire", {
	m = {
		BGP_MinionName = "受缚古墓木乃伊",
		BPMummyHead = "08",
		BPWasInjured = false
	},
	function create()
	{
		this.vampire.create();
		::BGP.Necro.onMinionCreate(this);
	}

	function onInit()
	{
		this.vampire.onInit();
		::BGP.Necro.onMinionInit(this);

		// Mummies do not fly with Darkflight; use skeleton melee AI instead.
		local darkflight = this.getSkills().getSkillByID("actives.darkflight");
		if (darkflight != null)
			darkflight.removeSelf();

		this.m.AIAgent = ::new("scripts/ai/tactical/agents/skeleton_melee_agent");
		this.m.AIAgent.setActor(this);

		// Champion stat profile with innate bandage durability (no chest armor item obscures the wrapped torso).
		local b = this.m.BaseProperties;
		b.Hitpoints += 80;
		b.MeleeSkill += 10;
		b.Armor = [160, 160];
		b.ArmorMax = [160, 160];
		b.IsImmuneToPoison = true;
		b.IsImmuneToBleeding = true;
		this.m.CurrentProperties = clone b;
		this.m.Hitpoints = b.Hitpoints;

		local skills = this.getSkills();
		foreach (p in ["battle_forged", "colossus", "steel_brow"])
		{
			if (!skills.hasSkill("perk." + p))
				skills.add(::new("scripts/skills/perks/perk_" + p));
		}

		// Optional Black Pyramid miasma passive (guarded so standalone rules package has no hard dependency).
		try
		{
			if (!skills.hasSkill("effects.mummy_miasma_aura"))
				skills.add(::new("scripts/skills/effects/mummy_miasma_aura_skill"));
		}
		catch (e)
		{
		}

		local initialHead = ::Math.rand(8, 13);
		if (this.getFlags().has("BGP_BPVariant"))
		{
			local saved = this.getFlags().getAsInt("BGP_BPVariant");
			if (saved >= 8 && saved <= 13)
				initialHead = saved;
		}
		this.applyBPChampionLook(initialHead);
	}

	function assignRandomEquipment()
	{
		// Equip only an ancient khopesh so the dedicated wrapped mummy torso and skull stay visible.
		local items = this.getItems();
		if (items.getItemAtSlot(::Const.ItemSlot.Mainhand) == null)
		{
			try { items.equip(::new("scripts/items/weapons/ancient/khopesh")); } catch (e) {}
		}
	}

	function applyBPChampionLook( _head )
	{
		local v = 8;
		if (typeof _head == "integer")
		{
			v = _head;
		}
		else if (typeof _head == "string")
		{
			try { v = _head.tointeger(); } catch (e) { v = 8; }
		}
		if (v < 8 || v > 13)
			v = 8;

		local headStr = ::format("%02d", v);
		this.m.BPMummyHead = headStr;
		this.getFlags().set("BGP_BPVariant", v);

		local bodyBrush = "bgpu_bp_mummy_body";
		local headBrush = "bgpu_bp_mummy_head_" + headStr;

		// Keep Reforged vampire sprite arrays aligned to our undead mummy brushes.
		this.m.BodySprites = [bodyBrush, bodyBrush, bodyBrush];
		this.m.HeadSprites = [headBrush, headBrush, headBrush];
		try
		{
			this.m.VampireBloodHeadSprites = [
				["bust_base_undead"],
				["bust_base_undead"],
				["bust_base_undead"]
			];
		}
		catch (e)
		{
		}

		this.onUpdateInjuryLayer();
	}

	function onUpdateInjuryLayer()
	{
		if (this.getFlags().has("BGP_BPVariant"))
		{
			local saved = this.getFlags().getAsInt("BGP_BPVariant");
			if (saved >= 8 && saved <= 13)
				this.m.BPMummyHead = ::format("%02d", saved);
		}

		local bodyBrush = "bgpu_bp_mummy_body";
		local injuryBrush = "bgpu_bp_mummy_body_injured";
		local headBrush = "bgpu_bp_mummy_head_" + this.m.BPMummyHead;

		if (this.hasSprite("body") && ::doesBrushExist(bodyBrush))
			this.getSprite("body").setBrush(bodyBrush);
		if (this.hasSprite("head") && ::doesBrushExist(headBrush))
			this.getSprite("head").setBrush(headBrush);
		if (this.hasSprite("body_injury"))
		{
			local bi = this.getSprite("body_injury");
			if (::doesBrushExist(injuryBrush))
				bi.setBrush(injuryBrush);
			bi.Visible = this.m.BPWasInjured || this.getHitpointsPct() <= 0.5;
		}

		foreach (layer in [
			"hair", "beard", "beard_top", "head_detail", "body_detail",
			"dirt", "body_blood", "injury", "rf_vampire_blood_head", "old_rf_vampire_blood_head"
		])
		{
			if (this.hasSprite(layer))
			{
				local sp = this.getSprite(layer);
				sp.Visible = false;
				sp.Alpha = 0;
			}
		}

		foreach (layer in ["old_body", "old_head"])
		{
			if (this.hasSprite(layer))
			{
				local sp = this.getSprite(layer);
				sp.Visible = false;
				sp.Alpha = 0;
				if (::doesBrushExist("bust_base_undead"))
					sp.setBrush("bust_base_undead");
			}
		}

		this.setDirty(true);
	}

	function onDamageReceived( _attacker, _skill, _hitInfo )
	{
		if (this.getHitpointsPct() <= 0.5)
			this.m.BPWasInjured = true;
		this.actor.onDamageReceived(_attacker, _skill, _hitInfo);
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

		local bodyDead = "bgpu_bp_mummy_body_dead";
		local headDead = "bgpu_bp_mummy_head_" + this.m.BPMummyHead + "_dead";

		if (::doesBrushExist(bodyDead))
			_tile.spawnDetail(bodyDead, ::Const.Tactical.DetailFlag.Corpse, flip);

		if (::doesBrushExist(headDead))
		{
			if (_fatalityType != ::Const.FatalityType.Decapitated)
			{
				_tile.spawnDetail(headDead, ::Const.Tactical.DetailFlag.Corpse, flip);
			}
			else
			{
				try
				{
					local pool=::doesBrushExist("fh_unit_skeleton_boss_head_dead_bloodpool") ? "fh_unit_skeleton_boss_head_dead_bloodpool" : "bust_head_dead_bloodpool";
					if (::doesBrushExist(pool)) ::Tactical.spawnHeadEffect(_tile, [headDead], ::createVec(0, 0), 0.0, pool);
					else _tile.spawnDetail(headDead, ::Const.Tactical.DetailFlag.Corpse, flip);
				}
				catch (e)
				{
				}
			}
		}

		this.spawnTerrainDropdownEffect(_tile);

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
