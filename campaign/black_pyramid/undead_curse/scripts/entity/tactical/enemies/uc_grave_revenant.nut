// ============================================================
// Undead Curse — восставший из разграбленной могилы (Legacy: Graves).
//
// Павший брат встаёт скелетом, когда его могилу разрывают (50%).
// Имя — его собственное (поле Name в записи спавна), характеристики и
// перки — из полного листа бойца, который Legacy хранит в могиле,
// снаряжение — то, с которым его похоронили (уже с упавшей прочностью).
// Победили — снаряжение падает в лут. Не подлежит повторному подъёму.
//
// Настройка — через Callback записи спавна (uc_setupFromGrave) ДО
// assignRandomEquipment, который и надевает снаряжение из могилы.
// ============================================================

this.uc_grave_revenant <- ::inherit("scripts/entity/tactical/enemies/rr_skeleton_base", {
	m = {
		UC_GraveEntry = null
	},

	function create()
	{
		this.rr_skeleton_base.create();
		this.m.Type = ("RR_SkeletonWarrior" in ::Const.EntityType) ? ::Const.EntityType.RR_SkeletonWarrior : ::Const.EntityType.SkeletonMedium;
		this.m.Name = ::UndeadCurse.L("Risen Brother", "Восставший брат", "复生的兄弟");
		this.m.IsResurrectable = false;     // повторно не поднять ни некроманту, ни кому-то ещё
		this.m.ResurrectWithScript = "";
	}

	function onInit()
	{
		this.rr_skeleton_base.onInit();
	}

	// Callback спавна: _entry — запись павшего из могилы Legacy.
	function uc_setupFromGrave( _entry )
	{
		this.m.UC_GraveEntry = _entry;
		if (_entry == null || !("Sheet" in _entry) || _entry.Sheet == null) return;
		local sheet = _entry.Sheet;

		// Характеристики листа бойца (поля в порядке ::LegacyGraves.BaseFields).
		try
		{
			local b = this.m.BaseProperties;
			local fields = ::LegacyGraves.BaseFields;
			for (local i = 0; i < fields.len() && i < sheet.Base.len(); i++)
			{
				local f = fields[i];
				if (f == "Bravery") continue;   // нежить без морали
				b[f] = sheet.Base[i];
			}
			this.m.Hitpoints = b.Hitpoints;
			this.m.CurrentProperties = clone b;
		}
		catch (e) { ::logWarning("[UC] revenant stats: " + e); }

		// Перки, которые он успел взять при жизни.
		if ("Perks" in sheet)
		{
			foreach (path in sheet.Perks)
			{
				// перки «про рост/опыт» мертвецу ни к чему и рассчитаны на игрока
				local skip = false;
				foreach (bad in ["student", "gifted", "promised_potential"])
					if (path.find(bad) != null) { skip = true; break; }
				if (skip) continue;
				try
				{
					local p = ::new(path);
					if (!this.m.Skills.hasSkill(p.getID())) this.m.Skills.add(p);
				}
				catch (e) { ::logWarning("[UC] revenant perk " + path + ": " + e); }
			}
		}
	}

	function assignRandomEquipment()
	{
		local e = this.m.UC_GraveEntry;
		if (e == null || !("Gear" in e) || e.Gear == null) return;

		// Сначала то, что было надето; оружие из сумки — в сумку.
		local rest = [];
		foreach (it in e.Gear)
		{
			::LegacyGraves.detachItem(it);
			it.m.IsDroppedAsLoot = true;
			local slot = it.getSlotType();
			if (slot != ::Const.ItemSlot.None && slot != ::Const.ItemSlot.Bag && this.m.Items.getItemAtSlot(slot) == null)
			{
				if (!this.m.Items.equip(it)) rest.push(it);
			}
			else rest.push(it);
		}
		foreach (it in rest)
		{
			if (!this.m.Items.addToBag(it))
				::logWarning("[UC] revenant: could not carry " + it.getName());
		}
	}
});
