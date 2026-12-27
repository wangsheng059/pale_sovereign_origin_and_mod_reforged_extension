// =============================================================================
//  Brigand Stalker — light, very fast dual-dagger killer (rondel / qatal only).
//  Extreme initiative, Backstabber + Nimble, Duelist, Fast Adaptation.
// =============================================================================
this.rr_bandit_stalker <- ::inherit("scripts/entity/tactical/human", {
	m = {},

	function create()
	{
		this.m.Type = ::Const.EntityType.RR_BanditStalker;
		this.m.BloodType = ::Const.BloodType.Red;
		this.m.XP = ::Const.Tactical.Actor.RR_BanditStalker.XP;
		this.human.create();
		this.m.Faces = ::Const.Faces.AllMale;
		this.m.Hairs = ::Const.Hair.UntidyMale;
		this.m.HairColors = ::Const.HairColors.All;
		this.m.Beards = ::Const.Beards.Raider;
		this.m.AIAgent = ::new("scripts/ai/tactical/agents/rf_bandit_fast_agent");
		this.m.AIAgent.setActor(this);
	}

	function onInit()
	{
		this.human.onInit();
		local b = this.m.BaseProperties;
		b.setValues(::Const.Tactical.Actor.RR_BanditStalker);
		this.m.ActionPoints = b.ActionPoints;
		this.m.Hitpoints = b.Hitpoints;
		this.m.CurrentProperties = clone b;
		this.setAppearance();
		this.getSprite("socket").setBrush("bust_base_bandits");
		local dirt = this.getSprite("dirt");
		dirt.Visible = true;
		dirt.Alpha = ::Math.rand(180, 255);
		this.getSprite("armor").Saturation = 0.85;
		this.getSprite("helmet").Saturation = 0.85;

		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_nimble");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_backstabber");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_killing_frenzy");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_mastery_dagger");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_duelist");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_fast_adaption");   // +10% к попаданию за каждый промах

		// --- Optional mod perks -----------------------------------------------
		// This archetype is built around high Initiative — all three Aug perks
		// that scale with Init apply:
		//   Quick          — +10% to maximum Init (his base 165 → ~181)
		//   Poke and Kite  — 8% of current Init as damage, cap +15
		//   Shadow Reaper  — at night: +10% to MS/RS/Init/Resolve + fat recovery
		// A terrifying combo after dark.
		if (::ReforgedRogues.HasAugmenteds)
		{
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_quick");
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_two_weapon_fighter");
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_florentine_stance");
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_poke_and_kite");
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_shadow_reaper");
		}
	}

	function onAppearanceChanged( _appearance, _setDirty = true )
	{
		this.actor.onAppearanceChanged(_appearance, false);
		this.setDirty(true);
	}

	function assignRandomEquipment()
	{
		// Только кинжалы: рондель или катал, в каждой руке.
		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
			this.m.Items.equip(::new(this.rr_rollDagger()));
		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Offhand))
			this.m.Items.equip(::new(this.rr_rollDagger()));


		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
		{
			local armor = ::Reforged.ItemTable.BanditArmorFast.roll({
				Apply = function ( _script, _weight )
				{
					local conditionMax = ::ItemTables.ItemInfoByScript[_script].ConditionMax;
					if (conditionMax < 80 || conditionMax > 160) return 0.0;
					return _weight;
				}
			});
			if (armor != null) this.m.Items.equip(::new(armor));
		}

		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
		{
			local helmet = ::Reforged.ItemTable.BanditHelmetFast.roll({
				Apply = function ( _script, _weight )
				{
					local conditionMax = ::ItemTables.ItemInfoByScript[_script].ConditionMax;
					if (conditionMax < 60 || conditionMax > 160) return 0.0;
					return _weight;
				}
			});
			if (helmet != null) this.m.Items.equip(::new(helmet));
		}
	}

	function rr_rollDagger()
	{
		return ::Math.rand(1, 100) <= 50 ? "scripts/items/weapons/rondel_dagger" : "scripts/items/weapons/oriental/qatal_dagger";
	}

	function rr_isAllowedDagger( _item )
	{
		if (_item == null) return false;
		local id = _item.getID();
		return id.find("rondel_dagger") != null || id.find("qatal_dagger") != null;
	}

	// Если другой мод (или общий генератор снаряжения) вложил ему в руки меч или что-то ещё —
	// меняем на рондель/катал. Только кинжалы, никаких мечей.
	function rr_enforceDaggers()
	{
		local items = this.m.Items;
		foreach (slot in [::Const.ItemSlot.Mainhand, ::Const.ItemSlot.Offhand])
		{
			local it = items.getItemAtSlot(slot);
			if (it != null && this.rr_isAllowedDagger(it)) continue;
			if (it != null) items.unequip(it);
			items.equip(::new(this.rr_rollDagger()));
		}
	}

	function onSpawned()
	{
		try { this.rr_enforceDaggers(); } catch (e) { ::logWarning("[Reforged Rogues] Stalker daggers: " + e); }
		if (this.getMainhandItem() != null)
			::Reforged.Skills.addPerkGroupOfEquippedWeapon(this);   // ветка кинжалов Reforged
		::ReforgedRogues.applyHardenedPerks(this);   // Hardened: щит / парирование
	}

	// Champion: see mod_reforged_rogues/champions.nut
	function makeMiniboss()
	{
		if (!this.actor.makeMiniboss()) return false;
		this.getSprite("miniboss").setBrush("bust_miniboss");
		::ReforgedRogues.Champ.make(this, "rr_bandit_stalker");
		return true;
	}
});
