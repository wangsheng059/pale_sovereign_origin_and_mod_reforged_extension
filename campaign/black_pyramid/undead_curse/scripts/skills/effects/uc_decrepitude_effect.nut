// Одряхление: проклятие мертвеца на того, кто ударил его в ближнем бою.
// −10 ко всем характеристикам, кроме здоровья, и −25% максимума здоровья. Держится до конца боя, не повторяется.
this.uc_decrepitude_effect <- ::inherit("scripts/skills/skill", {
	m = {},
	function create()
	{
		this.m.ID = "effects.uc_decrepitude";
		this.m.Name = ::UndeadCurse.L("Decrepitude", "Одряхление", "衰朽");
		this.m.Description = ::UndeadCurse.L("The touch of the dead has withered this body: the muscles have weakened, the joints creak, the skin sags.", "Касание мертвеца высушило тело: мышцы ослабли, суставы скрипят, кожа обвисла.", "死者的触碰令这具身体迅速衰朽：肌肉逐渐无力，关节吱呀作响，皮肤也松弛下垂。");
		this.m.Icon = "ui/perks/perk_605.png";
		this.m.IconMini = ::UndeadCurse.Const.MiniIcons.Decrepitude;
		this.m.Overlay = "perk_uc_decrepitude";
		this.m.Type = ::Const.SkillType.StatusEffect;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsRemovedAfterBattle = true;
	}

	function getTooltip()
	{
		local c = ::UndeadCurse.Const.Perks;
		local ret = this.skill.getTooltip();
		ret.push({ id = 10, type = "text", icon = "ui/icons/special.png",
			text = "[color=" + ::Const.UI.Color.NegativeValue + "]-" + c.DecrepitudeStat + ::UndeadCurse.L("[/color] to all attributes except hitpoints", "[/color] ко всем характеристикам, кроме здоровья", "[/color]，除生命值外的所有属性") });
		ret.push({ id = 11, type = "text", icon = "ui/icons/health.png",
			text = "[color=" + ::Const.UI.Color.NegativeValue + "]-" + ::Math.round((1.0 - c.DecrepitudeHPMult) * 100) + ::UndeadCurse.L("%[/color] maximum hitpoints", "%[/color] максимума здоровья", "%[/color]最大生命值") });
		return ret;
	}

	function onAdded()
	{
		local actor = this.getContainer().getActor();
		if (!actor.isHiddenToPlayer())
		{
			this.spawnIcon(this.m.Overlay, actor.getTile());
			::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor) + ::UndeadCurse.L(" is struck by Decrepitude", " поражён Одряхлением", "遭受了衰朽诅咒"));
		}
	}

	function onUpdate( _properties )
	{
		local s = ::UndeadCurse.Const.Perks.DecrepitudeStat;
		_properties.MeleeSkill -= s;
		_properties.RangedSkill -= s;
		_properties.MeleeDefense -= s;
		_properties.RangedDefense -= s;
		_properties.Bravery -= s;
		_properties.Initiative -= s;
		_properties.Stamina -= s;
		_properties.HitpointsMult *= ::UndeadCurse.Const.Perks.DecrepitudeHPMult;
	}

	// Если текущее здоровье выше нового максимума — обрезаем.
	function onAfterUpdate( _properties )
	{
		local actor = this.getContainer().getActor();
		if (actor.isAlive() && actor.getHitpoints() > actor.getHitpointsMax() && !::UndeadCurse.isDeathless(actor))
			actor.m.Hitpoints = actor.getHitpointsMax();
	}
});
