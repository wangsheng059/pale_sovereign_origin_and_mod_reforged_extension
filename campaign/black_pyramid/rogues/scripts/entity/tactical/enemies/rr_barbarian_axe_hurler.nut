// =============================================================================
//  Barbarian Axe Hurler — light skirmisher. Throws heavy axes from range
//  (Ranged Skill 85, ranged AI), carries three spare stacks in his bag
//  (Bags and Belts). Light hide armor + leather headband, Nimble and Quick.
//  When an enemy gets adjacent, or the axes run out, he Quick Hands to the
//  two-handed barbarian axe in his bag; when he holds the big axe and the
//  enemy is a few tiles away, he sprints in (Reforged Sprint, from Footwork).
// =============================================================================
this.rr_barbarian_axe_hurler <- ::inherit("scripts/entity/tactical/human", {
	m = {},

	function create()
	{
		this.m.Type = ::Const.EntityType.RR_BarbarianAxeHurler;
		this.m.BloodType = ::Const.BloodType.Red;
		this.m.XP = ::Const.Tactical.Actor.RR_BarbarianAxeHurler.XP;
		this.human.create();
		this.m.Faces = ::Const.Faces.AllMale;
		this.m.Hairs = ::Const.Hair.UntidyMale;
		this.m.HairColors = ::Const.HairColors.All;
		this.m.Beards = ::Const.Beards.Raider;
		this.m.AIAgent = ::new("scripts/ai/tactical/agents/rr_barbarian_axe_hurler_agent");   // ИИ метателя (бросок топориков, смена оружия); bandit_ranged_agent не знает throw_axe и стоял на месте
		this.m.AIAgent.setActor(this);
	}

	function onInit()
	{
		this.human.onInit();
		local b = this.m.BaseProperties;
		b.setValues(::Const.Tactical.Actor.RR_BarbarianAxeHurler);
		this.m.ActionPoints = b.ActionPoints;
		this.m.Hitpoints = b.Hitpoints;
		this.m.CurrentProperties = clone b;

		this.getSprite("socket").setBrush("bust_base_wildmen_01");
		local tattooNums = [3, 4, 5, 6];
		// Always tattooed — the Hurler marks his kills
		local body = this.getSprite("body");
		local tattoo = this.getSprite("tattoo_body");
		tattoo.setBrush("tattoo_0" + ::MSU.Array.rand(tattooNums) + "_" + body.getBrush().Name);
		tattoo.Visible = true;
		if (::Math.rand(1, 100) <= 55)
		{
			local th = this.getSprite("tattoo_head");
			th.setBrush("tattoo_0" + ::MSU.Array.rand(tattooNums) + "_head");
			th.Visible = true;
		}
		this.getSprite("armor").Saturation = 0.85;
		this.getSprite("helmet").Saturation = 0.85;

		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_mastery_throwing");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_berserk");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_pathfinder");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_quick_hands");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_rf_survival_instinct");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_nimble");
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bags_and_belts");   // 4 слота сумки: 3 стака топориков + двуручный топор
		::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_footwork");         // Reforged добавляет к нему Sprint

		if (::ReforgedRogues.HasAugmenteds)
		{
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_poke_and_kite");
			::ReforgedRogues.tryAddPerk(this, "scripts/skills/perks/perk_bp_aug_quick");   // +10% инициативы
		}
	}

	function onAppearanceChanged( _appearance, _setDirty = true )
	{
		this.actor.onAppearanceChanged(_appearance, false);
		this.setDirty(true);
	}

	function assignRandomEquipment()
	{
		// Bags and Belts уже дал 4 слота сумки; на случай, если перк не встал, — открываем сами.
		try { this.m.Items.setUnlockedBagSlots(4); } catch (e) {}

		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
			this.m.Items.equip(::new("scripts/items/weapons/barbarians/heavy_throwing_axe"));

		// Сумка: три запасных стака тяжёлых метательных топоров и двуручный варварский топор.
		for (local i = 0; i < 3; i++)
			if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
				this.m.Items.addToBag(::new("scripts/items/weapons/barbarians/heavy_throwing_axe"));
		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
			this.m.Items.addToBag(::new("scripts/items/weapons/barbarians/heavy_rusty_axe"));

		// Лёгкая варварская броня и повязка на голову.
		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
			this.m.Items.equip(::new("scripts/items/armor/barbarians/animal_hide_armor"));
		if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
			this.m.Items.equip(::new("scripts/items/helmets/barbarians/leather_headband"));
	}

	// ── Поведение в бою ──────────────────────────────────────────────────────
	// Решение принимаем в начале хода, ДО того как ИИ выберет действие:
	//  1) враг вплотную или топорики кончились — берём двуручный топор из сумки (Quick Hands: бесплатно);
	//  2) в руках двуручный топор, а ближайший враг в 2–5 клетках — спринт (−1 ОД за клетку пути).
	// Дальше всё делает обычный ИИ метателя (бросок, сближение, смена оружия обратно).
	function rr_isThrowing( _item )
	{
		return _item != null && _item.isItemType(::Const.Items.ItemType.Weapon) && _item.isWeaponType(::Const.Items.WeaponType.Throwing);
	}

	function rr_hasAmmo( _item )
	{
		if (!this.rr_isThrowing(_item)) return false;
		try { return _item.getAmmo() > 0; } catch (e) { return true; }
	}

	function rr_nearestEnemyDistance()
	{
		if (!this.isPlacedOnMap()) return 99;
		local myTile = this.getTile();
		local best = 99;
		foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
		{
			if (a == null || !a.isAlive() || !a.isPlacedOnMap() || a.getID() == this.getID()) continue;
			if (this.isAlliedWith(a)) continue;
			local d = myTile.getDistanceTo(a.getTile());
			if (d < best) best = d;
		}
		return best;
	}

	function rr_swapToBigAxe()
	{
		local items = this.m.Items;
		local axe = null;
		foreach (it in items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
			if (it != null && it.isItemType(::Const.Items.ItemType.Weapon) && !this.rr_isThrowing(it)) { axe = it; break; }
		if (axe == null) return false;

		local cur = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
		items.removeFromBag(axe);
		if (cur != null)
		{
			items.unequip(cur);
			if (this.rr_hasAmmo(cur)) items.addToBag(cur);   // пустой стак выбрасываем, с остатком — обратно в сумку
		}
		items.equip(axe);
		return true;
	}

	function onTurnStart()
	{
		this.human.onTurnStart();
		try
		{
			if (!this.isAlive() || !this.isPlacedOnMap()) return;
			local items = this.m.Items;
			local main = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
			local dist = this.rr_nearestEnemyDistance();

			if (main == null || this.rr_isThrowing(main))
			{
				local anyAmmo = this.rr_hasAmmo(main);
				if (!anyAmmo)
					foreach (it in items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
						if (this.rr_hasAmmo(it)) { anyAmmo = true; break; }
				if (dist <= 1 || !anyAmmo) this.rr_swapToBigAxe();
			}

			main = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
			if (main != null && !this.rr_isThrowing(main) && dist >= 2 && dist <= 5
				&& !this.getCurrentProperties().IsRooted && !this.getSkills().hasSkill("effects.rf_sprint"))
			{
				local cost = 10;   // как у навыка Sprint Reforged
				if (this.getFatigue() + cost < this.getFatigueMax())
				{
					this.setFatigue(this.getFatigue() + cost);
					this.getSkills().add(::new("scripts/skills/effects/rf_sprint_effect"));
				}
			}
		}
		catch (e) { ::logWarning("[Reforged Rogues] Axe Hurler turn start: " + e); }
	}

	function onSpawned()
	{
		::Reforged.Skills.addMasteryOfEquippedWeapon(this);
		// Мастерство двуручного топора из сумки.
		foreach (it in this.m.Items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
			if (it != null && it.isItemType(::Const.Items.ItemType.Weapon) && !this.rr_isThrowing(it))
			{
				try { ::Reforged.Skills.addMasteryOfWeapon(this, it); } catch (e) {}
				break;
			}
	}
});
