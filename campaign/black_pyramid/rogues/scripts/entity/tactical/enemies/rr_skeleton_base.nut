// Чистая база для наших скелетов — на БАЗОВОМ skeleton (как делают все кастомные
// скелеты Reforged), НЕ на skeleton_light. skeleton_light насильно выдаёт «Ancient
// Auxiliary» (экипировку/имя/onSpawned) — поэтому его наследовать нельзя.
// Здесь: расовые скиллы + база внешности от skeleton.onInit (Reforged), базовые статы
// скелета, пара перков как у light. Экипировку НЕ задаём — её определяет каждая роль.
this.rr_skeleton_base <- ::inherit("scripts/entity/tactical/skeleton", {
	m = {},
	function create()
	{
		this.skeleton.create();
		this.m.AIAgent = ::new("scripts/ai/tactical/agents/skeleton_melee_agent");
		this.m.AIAgent.setActor(this);
	}
	function onInit()
	{
		this.skeleton.onInit();
		local b = this.m.BaseProperties;
		b.setValues(::Const.Tactical.Actor.SkeletonLight);
		this.m.ActionPoints = b.ActionPoints;
		this.m.Hitpoints = b.Hitpoints;
		this.m.CurrentProperties = clone b;
		this.m.ActionPointCosts = ::Const.DefaultMovementAPCost;
		this.m.FatigueCosts = ::Const.DefaultMovementFatigueCost;
		this.m.Skills.add(::new("scripts/skills/perks/perk_rf_exploit_opening"));
		this.m.Skills.add(::new("scripts/skills/perks/perk_rotation"));
	}
});
