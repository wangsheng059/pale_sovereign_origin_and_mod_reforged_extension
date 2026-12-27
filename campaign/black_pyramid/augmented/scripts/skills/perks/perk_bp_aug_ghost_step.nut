// =============================================================================
//  Ghost Step - perk.bp_aug.ghost_step
//  Tier 5 of pg.bp_aug.martial_arts_master.
//  Locked behind perk.bp_aug.monk_training (verified at pick time).
//
//  Two effects, both gated on Monk Stance (see Monastery Training file header):
//
//    1. Defense kicker: +5% of current Initiative as both Melee and Ranged
//       Defense — deliberately small. The perk's value is the discount below.
//
//    2. Movement skill discount: Rotation and Footwork cost 0 Fatigue and 2 AP
//       (vanilla 25/4 and 15/3). Implemented via mods_hookExactClass on the
//       skill classes — see mods_preload, function ghostStepActive().
// =============================================================================

this.perk_bp_aug_ghost_step <- this.inherit("scripts/skills/skill", {
	m = {
		InitiativeCoeff = 0.05
	},

	function create()
	{
		this.m.ID          = "perk.bp_aug.ghost_step";
		this.m.Name        = "幽灵步";
		this.m.Description = "\"世间皆为幻象，战斗不过是影之舞。\" "
			+ "你的师父总爱这样说——直到他在某一天永远消失，"
			+ "从那间上锁的牢房中不见踪影。\n\n"
			+ "掌握幽灵步后，你如同烟雾般穿行于战场，"
			+ "仿佛从葬火中升起。敌人愤怒挥刃，却只能砍中空无一物的空气。"
			+ "重甲骑士陷在泥泞中，在头盔里喘不过气时，"
			+ "你只需轻轻一吸、一迈步，便已来到他的身后，"
			+ "整个过程不费吹灰之力。\n\n"
			+ "处于僧侣架势时：\n"
			+ " - [color=" + ::Const.UI.Color.PositiveValue + "]旋身[/color]和"
			+ "[color=" + ::Const.UI.Color.PositiveValue + "]步法[/color]消耗"
			+ "[color=" + ::Const.UI.Color.PositiveValue + "]0 点疲劳[/color]和"
			+ "[color=" + ::Const.UI.Color.PositiveValue + "]2 点行动力[/color]。\n"
			+ " - 获得相当于当前主动值[color=" + ::Const.UI.Color.PositiveValue + "]5%[/color]的近战防御与"
			+ "远程防御。";
		this.m.Icon         = "ui/perks/BP_Augmenteds/perk_570.png";
		this.m.IconDisabled = "ui/perks/BP_Augmenteds/perk_570_sw.png";
		this.m.Type         = ::Const.SkillType.Perk;
		this.m.Order        = ::Const.SkillOrder.Perk;
		this.m.IsActive     = false;
		this.m.IsStacking   = false;
		this.m.IsHidden     = false;
	}

function isMonkStance()
{
    local container = this.getContainer();
    if (container == null) return false;

    local actor = container.getActor();
    if (actor == null || actor.isNull()) return false;

    local items = actor.getItems();
    if (items == null) return false;

    local body = items.getItemAtSlot(::Const.ItemSlot.Body);
    if (body != null && body.getConditionMax() > 20) return false;

    local head = items.getItemAtSlot(::Const.ItemSlot.Head);
    if (head != null && head.getConditionMax() > 30) return false;

    if (items.getItemAtSlot(::Const.ItemSlot.Mainhand) != null) return false;
    if (items.getItemAtSlot(::Const.ItemSlot.Offhand)  != null) return false;

    return true;
}

	// Soft-gate: even though verifyPrerequisites blocks pick without monk_training,
	// re-check here in case the perk gets onto an actor through another path.
	// Renamed from isActive() in 1.5.16 -- the original name shadowed the base
	// Skill.isActive() method, which made the engine treat the perk as an
	// active combat skill and put its icon on the action bar.
	function BP_isMonkPerkActive()
	{
		return this.isMonkStance()
			&& this.getContainer().hasSkill("perk.bp_aug.monk_training");
	}

	function getDefenseBonus()
	{
		if (!this.BP_isMonkPerkActive()) return 0;
		return ::Math.floor(this.getContainer().getActor().getInitiative() * this.m.InitiativeCoeff);
	}

	function getTooltip()
	{
		local tooltip = this.skill.getTooltip();
		if (this.BP_isMonkPerkActive())
		{
			tooltip.push({
				id = 10, type = "text", icon = "ui/icons/melee_defense.png",
				text = "当前提供[color=" + ::Const.UI.Color.PositiveValue + "]+"
					+ this.getDefenseBonus() + "[/color]点近战防御与远程防御（由主动值转化）"
			});
		}
		else if (!this.isMonkStance())
		{
			tooltip.push({
				id = 10, type = "hint", icon = "ui/icons/icon_locked.png",
				text = "未生效：需要进入僧侣架势"
			});
		}
		else
		{
			tooltip.push({
				id = 10, type = "hint", icon = "ui/icons/icon_locked.png",
				text = "未生效：需要先学习‘修道院训练’特技"
			});
		}
		return tooltip;
	}

	function onUpdate( _properties )
	{
		if (!this.BP_isMonkPerkActive()) return;
		local bonus = ::Math.floor(this.getContainer().getActor().getInitiative() * this.m.InitiativeCoeff);
		_properties.MeleeDefense  += bonus;
		_properties.RangedDefense += bonus;
	}

	// ----- Under-portrait status indicator --------------------------------
	// 1.6.2: give Ghost Step its own under-portrait icon, mirroring
	// Spiritual Armor. The effect is permanently attached; its own
	// isHidden() keeps it invisible unless the Monk Stance is held.
	function onAdded()
	{
		this.skill.onAdded();
		local container = this.getContainer();
		if (container != null && !container.hasSkill("effects.bp_aug.ghost_step_active"))
		{
			container.add(::new("scripts/skills/effects/effect_bp_aug_ghost_step_active"));
		}
	}

	function onRemoved()
	{
		this.skill.onRemoved();
		local container = this.getContainer();
		if (container != null && container.hasSkill("effects.bp_aug.ghost_step_active"))
		{
			container.removeByID("effects.bp_aug.ghost_step_active");
		}
	}
});
