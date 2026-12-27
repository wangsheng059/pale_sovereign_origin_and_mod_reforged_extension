// =============================================================================
//  Woe of Iron - perk.hr.woe_of_iron
//  Part of the "北方狂战士" SpecialPerkGroup (pg.hr.northern_berserker).
//
//  Mechanic: On landing a melee hit, deal bonus DIRECT ARMOR damage equal to
//  floor(target_current_armor_HP * ArmorScaling). No cap. The heavier the
//  armor (and less damaged), the more this perk strips away.
//
//  Numbers (Scaling 8%):
//    light armor  ~100 HP  -> +8  bonus armor damage
//    medium armor ~200 HP  -> +16 bonus armor damage
//    heavy plate  ~285 HP  -> +22 bonus armor damage
//    fresh top-tier armor  -> +30+ bonus armor damage
// =============================================================================

this.perk_hr_woe_of_iron <- this.inherit("scripts/skills/skill", {
	m = {
		ArmorScaling = 0.08
	},

	function create()
	{
		this.m.ID          = "perk.hr.woe_of_iron";
		this.m.Name        = "铁之苦难";
		this.m.Description = "铁甲不是盾牌，而是靶子。\n\n"
			+ "每次近战命中都会造成[color=" + ::Const.UI.Color.PositiveValue + "]额外护甲伤害[/color]，数值相当于目标当前护甲耐久的[color="
			+ ::Const.UI.Color.PositiveValue + "]8%[/color]。护甲越厚、耐久越高，额外造成的护甲伤害就越多。\n\n"
			+ "对没有护甲的目标无效。";
		this.m.Icon         = "ui/perks/BP_Augmenteds/perk_568.png";
		this.m.IconDisabled = "ui/perks/BP_Augmenteds/perk_568_sw.png";
		this.m.IconMini = "perk_bp_woe_of_iron_mini";
		this.m.Type         = ::Const.SkillType.Perk | ::Const.SkillType.StatusEffect;
		this.m.Order        = ::Const.SkillOrder.Perk;
		this.m.IsActive     = false;
		this.m.IsStacking   = false;
		this.m.IsHidden     = false;
	}

	function getTooltip()
	{
		local tooltip = this.skill.getTooltip();
		tooltip.push({
			id   = 10,
			type = "text",
			icon = "ui/icons/armor_body.png",
			text = "近战命中时额外护甲伤害：[color="
				+ ::Const.UI.Color.PositiveValue + "]8%[/color] 的目标护甲耐久（无上限）"
		});
		return tooltip;
	}

	function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
	{
		if (_skill.isRanged()) return;
		if (!_targetEntity.isAlive()) return;

		local armorItem = (_bodyPart == ::Const.BodyPart.Head)
			? _targetEntity.getItems().getItemAtSlot(::Const.ItemSlot.Head)
			: _targetEntity.getItems().getItemAtSlot(::Const.ItemSlot.Body);

		if (armorItem == null) return;
		if (!armorItem.isItemType(::Const.Items.ItemType.Armor)) return;

		local armorHP = armorItem.getCondition();
		if (armorHP <= 0) return;

		local bonus = ::Math.floor(armorHP * this.m.ArmorScaling);
		if (bonus <= 0) return;

		armorItem.setCondition(::Math.max(0, armorHP - bonus));
	}
});
