// Менеджер аур нежити на каждом бойце (по образцу rf_frostbound_manager Reforged).
// Могильный Холод: в конце своего хода живой боец рядом с мертвецом теряет 5% макс. ХП (не больше 15, без брони).
// Ужасающий Лик (для живых союзников; врагов пугает Threat перка): −10 решимости рядом с мертвецом.
// Ни то, ни другое не складывается от нескольких мертвецов. Своих не трогает с Обузданием Праха.
this.uc_aura_manager <- ::inherit("scripts/skills/skill", {
	m = { IsDreaded = false },
	function create()
	{
		this.m.ID = "special.uc_aura_manager";
		this.m.Name = ::UndeadCurse.L("Undead Dread", "Ужас нежити", "亡灵威慑");
		this.m.Description = ::UndeadCurse.L("A dead man stands nearby, and the sight of his face chills the blood.", "Рядом стоит мертвец, и от его лица стынет кровь.", "附近站着一名亡者；仅仅看见他的面容，就足以令人不寒而栗。");
		this.m.Icon = "ui/perks/perk_603.png";
		this.m.IconMini = ::UndeadCurse.Const.MiniIcons.HorrifyingPresence;
		this.m.Type = ::Const.SkillType.StatusEffect;
		this.m.IsSerialized = false;
		this.m.IsRemovedAfterBattle = true;
		this.m.IsActive = false;
	}

	function isHidden() { return !this.m.IsDreaded; }

	function getTooltip()
	{
		local ret = this.skill.getTooltip();
		ret.push({ id = 10, type = "text", icon = "ui/icons/bravery.png",
			text = "[color=" + ::Const.UI.Color.NegativeValue + "]-" + ::UndeadCurse.Const.Perks.DreadResolve + ::UndeadCurse.L("[/color] Resolve", "[/color] решимости", "[/color]决心") });
		return ret;
	}

	function getActor() { return this.getContainer().getActor(); }

	function getAdjacent()
	{
		local actor = this.getActor();
		if (!actor.isPlacedOnMap()) return [];
		return ::Tactical.Entities.getAdjacentActors(actor.getTile());
	}

	function isDreadSource( _a )
	{
		if (!::UndeadCurse.hasActivePerk(_a, "perk.uc_horrifying_presence")) return false;
		return ::UndeadCurse.getHelmetVision(_a) >= ::UndeadCurse.Const.Perks.DreadMinVision;
	}

	function onUpdate( _properties )
	{
		this.m.IsDreaded = false;
		local actor = this.getActor();
		if (!::Tactical.isActive() || actor.getFlags().has("undead")) return;
		foreach (a in this.getAdjacent())
		{
			// Врагов пугает Threat самого перка; здесь — только живые союзники (если у мертвеца нет Обуздания Праха).
			if (this.isDreadSource(a) && a.isAlliedWith(actor) && ::UndeadCurse.isAffectedByUndead(a, actor))
			{
				this.m.IsDreaded = true;
				_properties.Bravery -= ::UndeadCurse.Const.Perks.DreadResolve;
				break;
			}
		}
	}

	function onTurnStart() { this.getContainer().update(); }

	function onTurnEnd()
	{
		local actor = this.getActor();
		if (!actor.isAlive() || actor.getFlags().has("undead")) return;
		local source = null;
		foreach (a in this.getAdjacent())
		{
			if (::UndeadCurse.hasActivePerk(a, "perk.uc_grave_cold") && ::UndeadCurse.isAffectedByUndead(a, actor)) { source = a; break; }
		}
		if (source == null) return;

		local c = ::UndeadCurse.Const.Perks;
		local dmg = ::Math.min(c.GraveColdCap, ::Math.max(1, ::Math.round(actor.getHitpointsMax() * c.GraveColdPct)));
		local hitInfo = ::MSU.Table.merge(clone ::Const.Tactical.HitInfo, {
			DamageRegular = dmg, DamageDirect = 1.0, BodyPart = ::Const.BodyPart.Body, BodyDamageMult = 1.0, FatalityChanceMult = 0.0
		});
		if (!actor.isHiddenToPlayer())
		{
			::Sound.play(::MSU.Array.rand(::UndeadCurse.Const.GraveColdSounds), ::Const.Sound.Volume.Actor, actor.getPos());
			::Tactical.EventLog.logEx(::Const.UI.getColorizedEntityName(actor) + ::UndeadCurse.L(" freezes in the grave chill (", " мёрзнет от могильного холода (", "被墓穴寒气冻得发抖（") + dmg + ")");
		}
		if (::Elemental.enabled()) ::Elemental.deal(actor,source,this,3,dmg,"periodic",0,false);
        else actor.onDamageReceived(source, null, hitInfo);
	}
});
