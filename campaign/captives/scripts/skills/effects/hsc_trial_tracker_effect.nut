// 八重试炼伤害记录器 / Trial Tracker
// 只在本 mod 的试炼战斗中生效，战斗结束后由 HumanSlaveCapture.finishTrial 移除。
this.hsc_trial_tracker_effect <- this.inherit("scripts/skills/skill", {
	m = {
		Damage = 0,
		ArmorDamage = 0
	},

	function create()
	{
		this.m.ID = "effects.hsc_trial_tracker";
		this.m.Name = "八重试炼记录";
		this.m.Description = "记录此角色在八重试炼中对俘虏造成的伤害。";
		this.m.Icon = "ui/icons/special.png";
		this.m.Type = this.Const.SkillType.Special;
		this.m.Order = this.Const.SkillOrder.Any;
		this.m.IsActive = false;
		this.m.IsHidden = true;
		this.m.IsSerialized = false;
		this.m.IsRemovedAfterBattle = false;
	},

	function getName()
	{
		return ::HumanSlaveCapture.L("八重试炼记录", "Trial Tracker");
	},

	function getDescription()
	{
		return ::HumanSlaveCapture.L("记录此角色在八重试炼中对俘虏造成的伤害。", "Records the damage this character deals to the captives during the Eightfold Trial.");
	},

	function onCombatStarted()
	{
		if (::HumanSlaveCapture != null) ::HumanSlaveCapture.setupTrialBattle(true);
	},

	function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
	{
		if (_targetEntity == null) return;
		if (::HumanSlaveCapture == null) return;

		local trial = ::HumanSlaveCapture.Trial;

		if (trial == null || trial.Active != true) return;

		local faction = null;

		try { faction = _targetEntity.getFaction(); } catch (e) { faction = null; }

		if (faction != ::Const.Faction.Enemy) return;

		this.m.Damage += _damageInflictedHitpoints;
		this.m.ArmorDamage += _damageInflictedArmor;
	}
});
