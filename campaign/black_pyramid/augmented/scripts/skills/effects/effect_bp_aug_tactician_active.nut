// =============================================================================
//  Tactician status indicator — effects.bp_aug.tactician_active
//
//  Under-portrait icon that appears whenever Tactician currently has at least
//  one stack (i.e. the bro is actually getting the +weapon-damage bonus).
//  Mirrors the visibility model of effects.bp_aug.monk_stance: permanently
//  attached by the perk's onAdded, hidden/shown each render frame by the
//  overridden isHidden() method. The tooltip reports the live stack count and
//  current damage bonus.
// =============================================================================

this.effect_bp_aug_tactician_active <- this.inherit("scripts/skills/skill", {
	m = {},

	function create()
	{
		this.m.ID    = "effects.bp_aug.tactician_active";
		this.m.Name  = "战术家";
		this.m.Icon  = "ui/perks/BP_Augmenteds/perk_579.png";
		this.m.IconMini = "perk_bp_tactician_mini";
		this.m.Overlay = "perk_bp_tactician";
		this.m.Type  = ::Const.SkillType.StatusEffect;
		this.m.Order = ::Const.SkillOrder.Perk;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsRemovedAfterBattle = false;
		this.m.IsSerialized = false;          // re-attached on load by the perk
		// NOTE: do NOT set m.IsHidden — visibility is driven by isHidden().
	}

	function findPerk( _id )
	{
		local container = this.getContainer();
		if (container == null) return null;
		foreach (s in container.m.Skills)
		{
			if (s == null) continue;
			if (s.isGarbage()) continue;
			if (s.getID() == _id) return s;
		}
		return null;
	}

	function isHidden()
	{
		local p = this.findPerk("perk.bp_aug.tactician");
		if (p == null) return true;
		local stacks = ("m" in p && "Stacks" in p.m) ? p.m.Stacks : 0;
		return stacks <= 0;
	}

       function getDescription()
        {
                return "该角色能够洞察战局。士气处于自信状态时，每次闪避敌方攻击都会获得3层武器伤害加成；每次命中敌人则失去4层。";
        }

	function getTooltip()
	{
		local tooltip = [
			{ id = 1, type = "title",       text = this.getName() },
			{ id = 2, type = "description", text = this.getDescription() }
		];

		local p = this.findPerk("perk.bp_aug.tactician");
		local stacks = (p != null && "m" in p && "Stacks" in p.m) ? p.m.Stacks : 0;
		local pct = (p != null && "getBonusPct" in p) ? p.getBonusPct() : stacks;

		tooltip.push({
			id = 10, type = "text", icon = "ui/icons/regular_damage.png",
                        text = "当前层数：[color=" + ::Const.UI.Color.PositiveValue + "]"
                        + stacks + "[/color] 层：伤害提高[color=" + ::Const.UI.Color.PositiveValue + "]+"
                        + pct + "%[/color] 武器伤害（上限+40%）"
		});

		return tooltip;
	}
});
