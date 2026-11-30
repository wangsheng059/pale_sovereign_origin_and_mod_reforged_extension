// 不灭勇士召唤的永恒禁卫：墓穴王禁卫
// 父类：本 mod 的复活类“受缚古代军团士兵”（skeleton_medium 面板），召唤后固定配装古代直剑 + 棺材盾
this.bgp_eternal_guard <- this.inherit("scripts/entity/tactical/bgp_undead/bgp_undead_skeleton_medium", {
	m = {},
	function create()
	{
		this.bgp_undead_skeleton_medium.create();
		this.m.BGP_MinionName = "墓穴王禁卫";
		this.m.Name = this.m.BGP_MinionName;
	}

	function onInit()
	{
		this.bgp_undead_skeleton_medium.onInit();
		this.m.Name = this.m.BGP_MinionName;
	}
});
