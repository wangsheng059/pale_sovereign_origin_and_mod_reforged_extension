// Перк формы: окончательное превращение. Не сбрасывается.
this.perk_uc_form_necrosavant <- this.inherit("scripts/skills/skill", {
	m = {},
	function create()
	{
		this.m.ID = "perk.uc_form_necrosavant";
		local def = ::Const.Perks.findById(this.m.ID);
		this.m.Name = def.Name;
		this.m.Description = def.Tooltip;
		this.m.Icon = def.Icon;
		this.m.Type = ::Const.SkillType.Perk;
		this.m.Order = ::Const.SkillOrder.Perk;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsHidden = false;
		this.m.IsRefundable = false;
	}

	function onAdded()
	{
		local actor = this.getContainer().getActor();
		if (!actor.getSkills().hasSkill("effects.uc_form"))
		{
			::UndeadCurse.transform(actor, "uc_form_necrosavant_effect");
			actor.getFlags().set(::UndeadCurse.Const.FlagFormAwakening, true);   // событие пробуждения
			actor.getSkills().update();
		}
		// Происхождение нежити заменяет прежний фон — только при настоящем выборе перка, не при загрузке сохранения.
		if (this.m.IsNew) ::UndeadCurse.applyUndeadBackground(actor);
	}
});
