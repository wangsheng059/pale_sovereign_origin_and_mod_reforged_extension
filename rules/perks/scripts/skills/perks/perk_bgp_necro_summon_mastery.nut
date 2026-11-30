// Tier 7 shared necromancy perk: upgrades Summon Zombie and Summon Skeleton to their elite tier
// (Bound Fallen Knight / Bound Elite Legionnaire [Triarius] with Terrifying Visage) and grants +1 free use each per battle.
this.perk_bgp_necro_summon_mastery <- ::inherit("scripts/skills/skill", {
	m = {},
	function create()
	{
		this.m.ID = "perk.bgp_necro_summon_mastery";
		this.m.Name = ::BGP.PerkNames.NecroSummonMastery;
		this.m.Description = ::BGP.PerkDescriptions.NecroSummonMastery;
		this.m.Icon = "ui/perks/perk_bgp_necro_summon_mastery.png";
		this.m.Type = ::Const.SkillType.Perk;
		this.m.Order = ::Const.SkillOrder.Perk;
	}
});
