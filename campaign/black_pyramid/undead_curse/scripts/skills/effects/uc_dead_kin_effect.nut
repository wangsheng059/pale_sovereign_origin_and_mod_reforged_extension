// Статус «Свой среди мёртвых»: виден, пока нежить на поле принимает брата за своего.
this.uc_dead_kin_effect <- ::inherit("scripts/skills/skill", {
	m = {},
	function create()
	{
		this.m.ID = "effects.uc_dead_kin";
		this.m.Name = ::UndeadCurse.L("One of the Dead", "Свой среди мёртвых", "亡者同类");
		this.m.Description = ::UndeadCurse.L("Enemy undead take this dead man for one of their own and leave him be — until he attacks. Necromancers, priests, liches and the vampire lord see the truth.", "Вражеская нежить принимает этого мертвеца за своего и не трогает его — пока он не нападёт сам. Некроманты, жрецы, личи и вампир-лорд видят правду.", "敌方亡灵会把这名死者当作同类，除非他主动攻击，否则不会理会他。死灵法师、祭司、巫妖和吸血鬼领主能够看穿伪装。");
		this.m.Icon = "ui/perks/perk_593.png";
		this.m.Type = ::Const.SkillType.StatusEffect;
		this.m.IsActive = false;
		this.m.IsSerialized = false;
		this.m.IsRemovedAfterBattle = true;
	}

	function isHidden()
	{
		if (this.getContainer() == null) return true;
		local actor = this.getContainer().getActor();
		return !::Tactical.isActive() || !::UndeadCurse.isDisguised(actor) || !::UndeadCurse.hasDisguiseTargets();
	}
});
