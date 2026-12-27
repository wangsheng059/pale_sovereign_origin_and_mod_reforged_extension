// Стойка Погребальных Пелен. Держится до выключения или конца боя.
// Слетает сама, если мумия надела слишком тяжёлую броню или глухой шлем.
this.uc_funeral_shrouds_effect <- ::inherit("scripts/skills/skill", {
	m = {},
	function create()
	{
		this.m.ID = "effects.uc_funeral_shrouds";
		this.m.Name = ::UndeadCurse.L("Funeral Shrouds", "Погребальные Пелены", "葬仪裹布");
		this.m.Description = ::UndeadCurse.L("The mummy stands frozen in its shrouds like a statue in a tomb.", "Мумия застыла в пеленах, как изваяние в гробнице.", "木乃伊裹着布条静止不动，宛如墓穴中的雕像。");
		this.m.Icon = "ui/perks/perk_607.png";
		this.m.IconMini = ::UndeadCurse.Const.MiniIcons.FuneralShrouds;
		this.m.Overlay = "uc_funeral_shrouds_skill";
		this.m.Type = ::Const.SkillType.StatusEffect;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsRemovedAfterBattle = true;
		this.m.IsSerialized = false;
	}

	function getMummy()
	{
		return ::UndeadCurse.getMummyForm(this.getContainer().getActor());
	}

	// «Целые бинты»: все забинтованные части на максимуме прочности (и хотя бы одна часть забинтована).
	function areWrapsIntact()
	{
		local mummy = this.getMummy();
		if (mummy == null) return false;
		local any = false;
		foreach (part in [::Const.BodyPart.Body, ::Const.BodyPart.Head])
		{
			if (!mummy.isPartCovered(part)) continue;
			any = true;
			if (mummy.m.Shell[part] < mummy.getShellMax(part)) return false;
		}
		return any;
	}

	function getTooltip()
	{
		local ret = this.skill.getTooltip();
		ret.push({ id = 10, type = "text", icon = "ui/icons/special.png",
			text = this.areWrapsIntact() ? ::UndeadCurse.L("The wraps are whole: the mummy cannot be moved — no knockback or pull", "Бинты целы: мумию не сдвинуть с места: нельзя оттолкнуть или притянуть", "裹布完好：木乃伊不会被移动，无法击退或拉拽") : ::UndeadCurse.L("The wraps are damaged: no protection against being moved right now", "Бинты повреждены: защиты от смещения сейчас нет", "裹布已受损：目前无法抵御位移效果") });
		ret.push({ id = 11, type = "text", icon = "ui/icons/special.png", text = ::UndeadCurse.L("The wraps mend even on turns with an attack (at half speed)", "Бинты восстанавливаются и в ходы с атакой (вдвое медленнее)", "即使在发动攻击的回合，裹布也会修复（速度减半）") });
		return ret;
	}

	function onUpdate( _properties )
	{
		local c = ::UndeadCurse.Const.Mummy;
		_properties.ActionPoints -= c.ShroudsAPPenalty;
		_properties.MovementAPCostAdditional += c.ShroudsMoveAPCost;
		if (this.areWrapsIntact()) _properties.IsImmuneToKnockBackAndGrab = true;
	}

	function checkGear()
	{
		if (::UndeadCurse.getFormGearProblem(this.getContainer().getActor(), "uc_form_mummy_effect") != "")
			this.removeSelf();
	}

	function onTurnStart() { this.checkGear(); }
	function onEquip( _item ) { this.checkGear(); }
});
