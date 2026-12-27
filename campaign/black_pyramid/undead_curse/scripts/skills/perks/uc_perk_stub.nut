// Общая база пассивных перков ветки «Живой Мертвец»: имя, описание и иконка берутся из описания перка
// (perk_defs.nut) по ID. Сам эффект живёт либо в наследнике, либо в коде форм/хуков через hasSkill(ID).
// (Имя файла историческое — когда-то здесь была заглушка; переименовывать нельзя: от неё наследуются перки.)
this.uc_perk_stub <- this.inherit("scripts/skills/skill", {
	m = {},
	function create()
	{
		local def = ::Const.Perks.findById(this.m.ID);
		this.m.Name = def.Name;
		this.m.Description = def.Tooltip;
		this.m.Icon = def.Icon;
		this.m.Type = ::Const.SkillType.Perk;
		this.m.Order = ::Const.SkillOrder.Perk;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsHidden = false;
	}
});
