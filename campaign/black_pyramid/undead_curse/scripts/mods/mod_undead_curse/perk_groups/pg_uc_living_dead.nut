// Ветка «Живой Мертвец». Не входит ни в одну коллекцию Reforged, поэтому случайно
// не выпадает — её добавляет только трейт проклятия.
this.pg_uc_living_dead <- ::inherit(::DynamicPerks.Class.PerkGroup, {
	m = {},
	function create()
	{
		this.m.ID = "pg.uc_living_dead";
		this.m.Name = ::UndeadCurse.L("Living Dead", "Живой Мертвец", "活死人");
		this.m.Icon = "ui/perks/perk_593.png";
		this.m.Tree = [
			["perk.uc_living_dead", "perk.uc_child_of_night", "perk.uc_grave_miasma", "perk.uc_deferred_death"],   // индивидуальные
			["perk.uc_grave_cold", "perk.uc_decrepitude", "perk.uc_horrifying_presence"],   // дебаффы живых
			["perk.uc_consume_life"],   // отхил
			["perk.uc_dominion"],   // новые активки и функции
			["perk.uc_rot_restraint", "perk.uc_wave_of_terror"],   // отмена урона по своим
			["perk.uc_necrotic_resonance", "perk.uc_soul_harvest"],   // усиления
			["perk.uc_form_mummy", "perk.uc_form_necrosavant", "perk.uc_form_skeleton"]   // окончательная форма
		];
	}
});
