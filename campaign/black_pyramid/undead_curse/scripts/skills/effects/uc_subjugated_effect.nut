// «Подчинён» — Укус Некросаванта. Это ванильное очарование ведьмы (charmed_effect: смена фракции на союзную
// игроку, ИИ решает сам), только со своей иконкой, мини-иконкой, без сердечек и со звуком альпа.
// ID оставлен ванильный — на него опираются хозяин-навык и ИИ.
this.uc_subjugated_effect <- this.inherit("scripts/skills/effects/charmed_effect", {
	m = {},
	function create()
	{
		this.charmed_effect.create();
		this.m.Name = ::UndeadCurse.L("Subjugated", "Подчинён", "被奴役");
		this.m.Icon = "ui/perks/perk_616.png";
		this.m.IconMini = ::UndeadCurse.Const.MiniIcons.Subjugated;
		this.m.Overlay = "perk_uc_subjugated";
		this.m.SoundOnUse = ::UndeadCurse.Const.BiteSounds;
	}

	function getDescription()
	{
		return ::UndeadCurse.L("A necrosavant has sunk its fangs in and bent this fighter to its will. He fights for the dead, against his own wishes. Wears off in [color=", "Некросавант вонзил клыки и подчинил этого бойца своей воле. Он сражается на стороне мертвеца, сам того не желая. Пройдёт через [color=", "死灵吸血鬼将獠牙刺入这名战士体内，并使其屈从于自己的意志。他违背本心为死者而战。效果将在[color=")
			+ ::Const.UI.Color.NegativeValue + "]" + this.m.TurnsLeft + ::UndeadCurse.L("[/color] turn(s).\n\nThe higher the Resolve, the better the chance to resist.", "[/color] ход(а).\n\nЧем выше решимость, тем выше шанс устоять.", "[/color]回合后结束。\n\n决心越高，抵抗成功的几率越大。");
	}

	// Как у ванили, но без облака сердечек.
	function onAdded()
	{
		local actor = this.getContainer().getActor();
		this.m.TurnsLeft = ::Math.max(1, 2 + actor.getCurrentProperties().NegativeStatusEffectDuration);
		if (actor.isPlayerControlled())
		{
			this.m.OriginalAgent = actor.getAIAgent();
			actor.setAIAgent(::new("scripts/ai/tactical/agents/charmed_player_agent"));
			actor.getAIAgent().setActor(actor);
		}
		this.m.OriginalFaction = actor.getFaction();
		actor.setFaction(this.m.MasterFaction);
		this.m.OriginalSocket = actor.getSprite("socket").getBrush().Name;
		actor.getSprite("socket").setBrush("bust_base_beasts");
		actor.getFlags().set("Charmed", true);
		actor.setDirty(true);
		::Sound.play(::MSU.Array.rand(this.m.SoundOnUse), ::Const.Sound.Volume.Skill, actor.getPos());
	}
});
