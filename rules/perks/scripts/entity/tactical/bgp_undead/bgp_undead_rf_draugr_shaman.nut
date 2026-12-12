// 死灵法师“死灵法术”复活出来的亡灵：受缚墓穴先知
// 父类：scripts/entity/tactical/enemies/rf_draugr_shaman（属性、技能、AI 都沿用父类）
// 改显示名：改下面的 BGP_MinionName；改模型 / 贴图：在 onInit 里 ::BGP.Necro.onMinionInit(this) 之后改各个 sprite 的 brush
this.bgp_undead_rf_draugr_shaman <- this.inherit("scripts/entity/tactical/enemies/rf_draugr_shaman", {
	m = {
		BGP_MinionName = "受缚墓穴先知"
	},
	function create()
	{
		this.rf_draugr_shaman.create();
		::BGP.Necro.onMinionCreate(this);
	}

	function onInit()
	{
		this.rf_draugr_shaman.onInit();
		::BGP.Necro.onMinionInit(this);
		// Remove Ancestral Summons from raised and pet Draugr Shamans to prevent infinite full-HP barrow summons
		// while preserving Barrow Chant, Unnerving Presence, and melee combat capabilities.
		try { this.m.Skills.removeByID("actives.rf_ancestral_summons"); } catch (e) {}
		try
		{
			if (this.m.AIAgent != null && "RF_AncestralSummons" in ::Const.AI.Behavior.ID)
				this.m.AIAgent.removeBehavior(::Const.AI.Behavior.ID.RF_AncestralSummons);
		}
		catch (e) {}
	}

	function onBeforeCombatResult()
	{
		// 复活时新生成的装备不放进战利品
	}
});
