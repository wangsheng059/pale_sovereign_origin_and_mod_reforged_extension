// На краю: живого брата спасла Отсроченная смерть скелета. Если до конца его следующего хода его не перевяжут,
// он умирает — смертельный удар проходит через обычную обработку, так что может сработать Nine Lives.
this.uc_on_the_edge_effect <- ::inherit("scripts/skills/skill", {
	m = { TurnsSeen = 0 },
	function create()
	{
		this.m.ID = "effects.uc_on_the_edge";
		this.m.Name = ::UndeadCurse.L("On the Edge", "На краю", "濒死边缘");
		this.m.Description = ::UndeadCurse.L("A skeleton's bony hand has held this fighter at the very edge of death. Not for long.", "Костлявая рука скелета удержала этого бойца на самом краю смерти. Ненадолго.", "骷髅的骨手将这名战士拖在死亡边缘，但这种状态维持不了多久。");
		this.m.Icon = "ui/perks/perk_599.png";
		this.m.IconMini = ::UndeadCurse.Const.MiniIcons.OnTheEdge;
		this.m.Overlay = "perk_uc_deferred_death";
		this.m.Type = ::Const.SkillType.StatusEffect;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsRemovedAfterBattle = true;
	}

	function getTooltip()
	{
		local ret = this.skill.getTooltip();
		ret.push({ id = 10, type = "text", icon = "ui/icons/warning.png",
			text = "[color=" + ::Const.UI.Color.NegativeValue + ::UndeadCurse.L("]Will die at the end of his turn unless he is bandaged[/color]", "]Умрёт в конце своего хода, если его не перевяжут[/color]", "]若不进行包扎，他将在自己的回合结束时死亡[/color]") });
		return ret;
	}

	function onTurnEnd()
	{
		local actor = this.getContainer().getActor();
		if (!actor.isAlive()) return;
		this.removeSelf();
		local hitInfo = ::MSU.Table.merge(clone ::Const.Tactical.HitInfo, {
			DamageRegular = actor.getHitpoints() + 1000, DamageDirect = 1.0, BodyPart = ::Const.BodyPart.Body, BodyDamageMult = 1.0, FatalityChanceMult = 0.0
		});
		actor.getFlags().set("uc.DeferredDeathUsed", true);
		actor.onDamageReceived(null, this, hitInfo);   // как кровотечение: источник — сам эффект
	}
});
