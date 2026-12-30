// 1.4.0 死灵法师用到的钩子

// 1.6.5 已被死灵法师复活的尸体不再按原计划自行爬起
::BGP.HooksMod.hook("scripts/entity/tactical/tactical_entity_manager", function(q)
{
	q.resurrect = @(__original) function( _info, _delay = 0 )
	{
		// Guard against stacked-corpse `generateCorpse(null)` leaving `_info.Tile == null` or overwritten corpses (`IsCorpseSpawned` missing key at L814)
		if (!::BGP.Necro.isValidResurrectCorpse(_info, false))
			return null;
		return __original(_info, _delay);
	};

	// Friendly zombies that auto-resurrect keep Fearsome and default 80 Bravery.
	q.onResurrect = @(__original) function( _info, _force = false )
	{
		if (!::BGP.Necro.isValidResurrectCorpse(_info, _force))
			return null;
		local e = __original(_info, _force);
		// Retain the engine result before later resurrection hooks run.
		local tx = ::BGP.Necro.ActiveRaise;
		if (tx != null && tx.Corpse == _info && e != null) tx.Unit = e;
		try
		{
			if (e != null && e.getFaction() == ::Const.Faction.PlayerAnimals)
			{
				::BGP.Necro.applyZombieFear(e);
				::BGP.Necro.addBannerEffect(e);
			}
		}
		catch (err)
		{
		}
		return e;
	};
});

// 1.6.9 亡灵（常驻亡灵、复活 / 召唤的仆从，旗标 undead）在原版没给加成时补算战旗决心，原版已给的不重复加
// Vanilla battle_standard_effect calculates m.Difference and m.IsHidden in onAfterUpdate,
// so hook onAfterUpdate rather than onUpdate to avoid vanilla resetting Difference to 0 on PlayerAnimals.
::BGP.HooksMod.hook("scripts/skills/effects/battle_standard_effect", function(q)
{
	q.onAfterUpdate = @(__original) function( _properties )
	{
		__original(_properties);
		try
		{
			if (this.m.Difference > 0)
				return;
			local actor = this.getContainer().getActor();
			if (!actor.getFlags().has("undead"))
				return;
			local bonus = ::BGP.Necro.bannerBraveryBonus(actor, _properties.getBravery());
			if (bonus <= 0)
				return;
			_properties.Bravery += bonus;
			this.m.Difference = bonus;
			this.m.IsHidden = false;
		}
		catch (err)
		{
		}
	};
});

// Some deaths replace the actor or remove its faction before onTargetKilled.
// Store only scalars on this actor, never a strong reference or a global ID cache.
::BGP.wasEnemyKill <- function( killer, victim )
{
    if (killer == null || victim == null || ::MSU.isNull(killer) || ::MSU.isNull(victim)
        || !killer.isAlive() || killer.isDying() || killer == victim) return false;
    if ("BGP_DeathRelation" in victim.m && victim.m.BGP_DeathRelation != null)
        return victim.m.BGP_DeathRelation == killer.getID();
    return victim.isAlive() && victim.isPlacedOnMap() && killer.isPlacedOnMap()
        && !victim.isAlliedWith(killer);
};

// 尸体记录（复活和尸爆要知道尸体生前是什么、最大生命、剩余护甲）
::BGP.HooksMod.hook("scripts/entity/tactical/actor", function(q)
{
	q.kill = @(__original) function( _killer = null, _skill = null, _fatalityType = ::Const.FatalityType.None, _silent = false )
	{
		local info = null;
		local tile = null;
		if (this.isAlive())
		{
			this.m.BGP_DeathRelation <- null;
			this.m.BGP_DeathRelation = ::BGP.wasEnemyKill(_killer, this) ? _killer.getID() : -1;
		}
		try
		{
			// Do not gate on !isDying(): onDamageReceived sets IsDying = true before calling kill().
			if (this.isAlive() && this.isPlacedOnMap())
			{
				tile = this.getTile();
				info = ::BGP.Necro.beforeKill(this);
				// 1.6.0 不灭冠军的主人死亡：倒下等待唤回的宠物禁卫随之失去
				if (::BGP.Champion.hasPerk(this))
					::BGP.Champion.onOwnerDeath(this);
			}
		}
		catch (e)
		{
			info = null;
		}

		local ret = __original(_killer, _skill, _fatalityType, _silent);
		if (this.isAlive()) this.m.BGP_DeathRelation <- null;

		if (info != null)
		{
			if (!this.isAlive())
			{
				try { ::BGP.Necro.afterKill(this, tile, info); } catch (e) {}
			}
			else
			{
				try { delete ::BGP.Necro.DeathStash[this.getID()]; } catch (e) {}
			}
		}
		return ret;
	}
});

// MV 说明：所有单位死亡时都通过 generateCorpse 生成尸体表（子类各自覆盖），所以用 hookTree
::BGP.HooksMod.hookTree("scripts/entity/tactical/actor", function(q)
{
	q.generateCorpse = @(__original) function( _tile, _fatalityType, _killer )
	{
		local ret = __original(_tile, _fatalityType, _killer);
		try { ::BGP.Necro.onGenerateCorpse(this, ret, _fatalityType, _tile); } catch (e) {}
		return ret;
	}
});

// 支配亡灵：支配中的效果不在战斗结束时移除的话，下一场开局不能再支配（mod_necro 的修正）
::BGP.HooksMod.hook("scripts/skills/effects/possessing_undead_effect", function(q)
{
	q.m.BGP_KeepWhilePossessed <- false;

	q.create = @(__original) function()
	{
		__original();
		this.m.IsRemovedAfterBattle = true;
	}

	// Keep caster possession active across turn starts while a multi-turn BGP-possessed target still has turns left.
	q.onTurnStart = @(__original) function()
	{
		if (this.m.BGP_KeepWhilePossessed)
		{
			local p = null;
			try { p = this.m.Possessed; } catch (e) { p = null; }
			if (p != null && !::MSU.isNull(p) && p.isAlive() && !p.isDying())
			{
				local pfx = null;
				try { pfx = p.getSkills().getSkillByID("effects.possessed_undead"); } catch (e) { pfx = null; }
				if (pfx != null && !pfx.isGarbage() && pfx.m.BGP_TurnsLeft > 0)
					return;
			}
		}
		__original();
	}

	q.onRemoved = @(__original) function()
	{
		local container = this.getContainer();
		if (!this.m.IsAlive || container == null || !container.hasSkill("actives.bgp_necro_raise"))
			return __original();

		// Keep the native unlink and fade. The delayed redraw needs a live tactical actor.
		local actor = container.getActor();
		local redraw = !::MSU.isNull(actor) && actor.isAlive() && actor.hasSprite("permanent_injury_4");
		this.m.IsAlive = false;
		try { __original(); }
		catch (e) { this.m.IsAlive = true; throw e; }
		this.m.IsAlive = true;
		if (redraw)
			::Time.scheduleEvent(::TimeUnit.Real, 1800, function(ref) {
				if (!::MSU.isNull(ref) && ref.isAlive() && !ref.isDying() && ref.isPlacedOnMap())
					ref.setDirty(true);
			}, ::MSU.asWeakTableRef(actor));
	};
});


// 1.6.2 支配亡灵（本 mod 死灵法师施放的）按施放时的 W（决心 − 20，见 necro.nut）：近战技能 +W/5，受到伤害 -(W/4 - 5)%（0~30%），
// 替换原版 / 重铸的 +15 和 -25%；行动点 12、近防 / 远防 +10、主动 +50 不变。敌方死灵法师的支配不受影响（BGP_Will 为 null）。
::BGP.HooksMod.hook("scripts/skills/effects/possessed_undead_effect", function(q)
{
	q.m.BGP_Will <- null;
	q.m.BGP_TurnsLeft <- 1;
	q.m.BGP_Extended <- false;

	q.onTurnEnd = @(__original) function()
	{
		if (this.m.BGP_TurnsLeft > 1)
		{
			this.m.BGP_TurnsLeft--;
			try { this.getContainer().getActor().setDirty(true); } catch (e) {}
			return;
		}
		this.m.BGP_TurnsLeft = 0;
		__original();
	}

	q.onUpdate = @(__original) function( _properties )
	{
		if (this.m.BGP_Will == null)
			return __original(_properties);
		local ms = _properties.MeleeSkill, md = _properties.MeleeDefense, rd = _properties.RangedDefense, init = _properties.Initiative;
		local snap = ::BGP.Necro.snapKeys(_properties, ::BGP.Necro.DamageMultKeys);
		__original(_properties);
		_properties.MeleeDefense = md + 6;
		_properties.RangedDefense = rd + 6;
		_properties.Initiative = init + 30;
		_properties.MeleeSkill = ms + ::BGP.Necro.WillScale.PossessMeleeSkill(this.m.BGP_Will);
		::BGP.Necro.rescaleKeys(_properties, snap, 1.0 - ::BGP.Necro.WillScale.PossessReduction(this.m.BGP_Will) / 100.0);
	}

	q.onBeforeDamageReceived = @(__original) function( _attacker, _skill, _hitInfo, _properties )
	{
		if (this.m.BGP_Will == null)
			return __original(_attacker, _skill, _hitInfo, _properties);
		local mult = 1.0 - ::BGP.Necro.WillScale.PossessReduction(this.m.BGP_Will) / 100.0;
		local snapP = ::BGP.Necro.snapKeys(_properties, ::BGP.Necro.DamageMultKeys);
		local snapH = ::BGP.Necro.snapKeys(_hitInfo, ["DamageRegular", "DamageArmor", "DamageDirect"]);
		__original(_attacker, _skill, _hitInfo, _properties);
		::BGP.Necro.rescaleKeys(_properties, snapP, mult);
		::BGP.Necro.rescaleKeys(_hitInfo, snapH, mult);
	}

	q.getTooltip = @(__original) function()
	{
		local ret = __original();
		if (this.m.BGP_Will != null)
		{
			local w = this.m.BGP_Will;
			foreach (row in ret)
			{
				if (!("id" in row))
					continue;
				if (row.id == 11)
					row.text = ::MSU.Text.colorPositive("+" + ::BGP.Necro.WillScale.PossessMeleeSkill(w)) + " 近战技能（W = 施放者决心 − " + ::BGP.Necro.WillOffset + " = " + w + "）";
				else if ("text" in row && row.text.find("近战防御")!=null) row.text="+6 近战防御";
				else if ("text" in row && row.text.find("远程防御")!=null) row.text="+6 远程防御";
				else if ("text" in row && row.text.find("主动值")!=null) row.text="+30 主动值";
				else if (row.id == 16)
					row.text = "受到的所有伤害降低 " + ::MSU.Text.colorPositive(::Math.round(::BGP.Necro.WillScale.PossessReduction(w)) + "%") + "（W = 施放者决心 − " + ::BGP.Necro.WillOffset + " = " + w + "）";
			}
		}
		if (this.m.BGP_Will != null && this.m.BGP_TurnsLeft > 0)
			ret.push({ id = 17, type = "text", icon = "ui/icons/special.png", text = "支配持续：还剩 " + ::MSU.Text.colorPositive(this.m.BGP_TurnsLeft) + " 个回合" });
		return ret;
	}
});


// Sync horizontal flipping for vanilla left-facing beast species when allied with the player (raised undead / pets).
local leftFacingBeastLayers = ["body", "head", "injury", "body_blood", "head_frenzy", "legs_front", "legs_back", "armor", "helmet"];
::BGP.Necro.syncLeftBeastFacing <- function( _actor )
{
	local flip = _actor.isAlliedWithPlayer();
	foreach (layer in leftFacingBeastLayers)
		if (_actor.hasSprite(layer))
			_actor.getSprite(layer).setHorizontalFlipping(flip);
};

// Sync horizontal flipping for raised/allied goblins (vanilla goblin sprites natively face left,
// like left-facing beasts/orcs; actor.onFactionChanged already flips arms_icon and shield_icon).
local goblinFacingLayers = [
	"quiver", "body", "injury_body", "body_blood", "body_detail", "dirt",
	"armor", "armor_upgrade_back", "armor_upgrade_front",
	"head", "injury", "helmet", "helmet_damage"
];
::BGP.Necro.syncGoblinFacing <- function( _actor )
{
	local flip = _actor.isAlliedWithPlayer();
	foreach (layer in goblinFacingLayers)
		if (_actor.hasSprite(layer))
			_actor.getSprite(layer).setHorizontalFlipping(flip);
};

::BGP.HooksMod.hook("scripts/entity/tactical/goblin", function(q)
{
	q.onFactionChanged = @(__original) function()
	{
		__original();
		::BGP.Necro.syncGoblinFacing(this);
	};
});

foreach (beastClass in ["ghoul", "direwolf", "hyena", "wolf", "alp", "schrat", "serpent", "spider", "unhold", "unhold_bog", "unhold_frost"])
{
	::BGP.HooksMod.hook("scripts/entity/tactical/enemies/" + beastClass, function(q)
	{
		q.onFactionChanged = @(__original) function()
		{
			__original();
			::BGP.Necro.syncLeftBeastFacing(this);
		};
	});
}

// Native growth replaces the head and body brushes. Restore the raised ghoul's selected look and facing immediately.
::BGP.HooksMod.hook("scripts/entity/tactical/enemies/ghoul", function(q)
{
	// A ghoul outside the rendered area can miss every frame, including the
	// last one. Finish that specific animation once, using the engine's own
	// onRender logic. Never touch a later animation, dead unit or new battle.
	q.riseFromGround = @(__original) function( _speedMult = 1.0 )
	{
		local result = __original(_speedMult);
		if (!this.m.IsRaising || (this.getFaction() != ::Const.Faction.PlayerAnimals
			&& !this.getFlags().has("bgp_necro_minion"))) return result;
		local duration = ::Const.Combat.ResurrectAnimationTime * this.m.RenderAnimationSpeed;
		::Time.scheduleEvent(::TimeUnit.Virtual, (duration * 1000).tointeger() + 80, function( event )
		{
			local unit = event.Ghoul;
			if (::MSU.isNull(unit) || !unit.isAlive() || unit.isDying() || !unit.isPlacedOnMap()
				|| !unit.m.IsRaising || unit.m.RenderAnimationStartTime != event.Start) return;
			if (::Time.getVirtualTimeF() - event.Start < event.Duration) return;
			unit.onRender();
		}, { Ghoul = ::MSU.asWeakTableRef(this), Start = this.m.RenderAnimationStartTime, Duration = duration });
		return result;
	};

	// Size 2+ ghouls finish their short growth animation by disabling the
	// render callback. Keep the native raise running until actor.onRender
	// restores the position and attackability. This also covers guard pets.
	q.onRender = @(__original) function()
	{
		__original();
		if (this.m.IsRaising && this.m.Size >= 2)
			this.setRenderCallbackEnabled(true);
	};

	q.grow = @(__original) function( _instant = false )
	{
		__original(_instant);
		local flags = this.getFlags();
		if (flags.has("bgp_bound_variant") || flags.has("bgp_necro_minion"))
			::BGP.Necro.applyBoundArt(this);
		::BGP.Necro.syncLeftBeastFacing(this);
	};
});

// Reforged refreshes vampire head art as hitpoints cross injury thresholds.
::BGP.HooksMod.hook("scripts/entity/tactical/enemies/vampire", function(q)
{
	q.onUpdateInjuryLayer = @(__original) function()
	{
		__original();
		if (this.getFlags().has("bgp_bound_variant"))
			::BGP.Necro.applyBoundArt(this);
	};
});

// Guard upstream Reforged rf_zombie_orc injury layer & self-resurrection against custom/bound head brushes
// and unset sprite brushes (`injury.HasBrush == false` -> `the index 'Name' does not exist` at lines 480/485).
::BGP.HooksMod.hook("scripts/entity/tactical/enemies/rf_zombie_orc", function(q)
{
	q.generateCorpse = @(__original) function( _tile, _fatalityType, _killer )
	{
		local corpse = __original(_tile, _fatalityType, _killer);
		if (corpse != null && ("Custom" in corpse) && corpse.Custom != null)
		{
			local flags = this.getFlags();
			if (flags.has("bgp_bound_orc_injury"))
				corpse.Custom.BGP_BoundOrcInjury <- flags.get("bgp_bound_orc_injury");
		}
		return corpse;
	};

	q.onResurrected = @(__original) function( _info )
	{
		if (_info != null && ("Custom" in _info) && _info.Custom != null)
		{
			if (("BGP_BoundOrcInjury" in _info.Custom) && _info.Custom.BGP_BoundOrcInjury != null)
				this.getFlags().set("bgp_bound_orc_injury", _info.Custom.BGP_BoundOrcInjury);
		}
		__original(_info);
	};

	q.onUpdateInjuryLayer = @(__original) function()
	{
		if (!this.hasSprite("injury"))
			return;
		local injury = this.getSprite("injury");
		local brushName = this.getZombifyBrushNameHead();
		if (brushName == null || brushName == "")
			return;

		local targetBrush = this.getHitpointsPct() > 0.5 ? brushName : (brushName + "_injured");
		if (this.getFlags().has("bgp_bound_variant"))
		{
			if (targetBrush in ::BGP.Necro.BoundBrushes)
				targetBrush = ::BGP.Necro.BoundBrushes[targetBrush];
			else if (::doesBrushExist("bgpu_" + targetBrush))
				targetBrush = "bgpu_" + targetBrush;
		}
		if (!::doesBrushExist(targetBrush))
		{
			if (::doesBrushExist(brushName))
				targetBrush = brushName;
			else
				return;
		}

		local curName = injury.HasBrush ? injury.getBrush().Name : "";
		if (curName != targetBrush)
			injury.setBrush(targetBrush);

		this.setDirty(true);
	};
});

// The native method derives an injury sprite ID by slicing 5 chars off the head brush name, which produces
// a non-existent brush when the head uses `bgpv_orc_berserker_01..12` or another non-standard head brush.
::BGP.HooksMod.hook("scripts/entity/tactical/enemies/rf_zombie_orc_berserker", function(q)
{
	q.getZombifyBrushNameHead = @(__original) function()
	{
		local flags = this.getFlags();
		if (flags.has("bgp_bound_orc_injury"))
		{
			local saved = flags.get("bgp_bound_orc_injury");
			if (saved != null && ::doesBrushExist(saved))
				return saved;
		}

		local injIdx = ::Math.max(1, ::Math.min(4, this.m.InjuryType));
		local headIdx = 1;
		if (this.hasSprite("head") && this.getSprite("head").HasBrush)
		{
			local headName = this.getSprite("head").getBrush().Name;
			local rawHead = headName.find("bgpu_") == 0 ? headName.slice(5) : headName;
			local stem = rawHead.find("bust_") == 0 ? rawHead.slice(5) : rawHead;
			local cand = "rf_zombify_" + stem + (this.m.InjuryType < 10 ? "_0" : "_") + this.m.InjuryType;
			if (::doesBrushExist(cand))
				return cand;
			if (headName.find("bgpv_orc_berserker_") == 0)
			{
				try { headIdx = ((headName.slice(19).tointeger() - 1) % 3) + 1; } catch (e) { headIdx = 1; }
			}
		}

		local fallback = ::format("rf_zombify_orc_02_head_%02d_%02d", headIdx, injIdx);
		flags.set("bgp_bound_orc_injury", fallback);
		return fallback;
	};
});

// Tier 7 Grandmaster: extend staggered_effect duration & mark Corpse Explosion origin for Hex-Eater (嗜咒).
::BGP.HooksMod.hook("scripts/skills/effects/staggered_effect", function(q)
{
	q.m.BGP_ExtraTurns <- 0;
	q.m.BGP_FromCorpseExplosion <- false;

	q.getTooltip = @(__original) function()
	{
		local ret = __original();
		if (this.m.BGP_ExtraTurns > 0)
			ret.push({ id = 15, type = "text", icon = "ui/icons/special.png", text = "亡灵法术大师延长：额外持续 " + this.m.BGP_ExtraTurns + " 回合" });
		return ret;
	};

	q.onTurnEnd = @(__original) function()
	{
		if (this.m.BGP_ExtraTurns > 0)
		{
			this.m.BGP_ExtraTurns -= 1;
			return;
		}
		return __original();
	};
});

// Old-save migration: ensure Tier 7 Grandmaster exists on existing necromancer / mentor perk trees.
::BGP.HooksMod.hook("scripts/states/world_state", function(q)
{
	q.onDeserialize = @(__original) function( _in )
	{
		__original(_in);
		try { ::BGP.Necro.ensureGrandmasterInPerkTrees(); } catch (e) {}
	};
});

// Fix Reforged rf_draugr_shaman skills when revived onto player's side (bgp_undead_rf_draugr_shaman / bgp_pet_rf_draugr_shaman):
// 1. Disallow actives.rf_ancestral_summons for player-allied shamans (also stripped in bgp_undead_rf_draugr_shaman.onInit)
//    and guard enemy setupPossibleSpawns() against WeightedContainer.remove(null) when allied draugrs have XP=0.
// 2. rf_barrow_chant_effect.onActorSpawned() applies rf_barrow_chant_debuff to ALL actors including friendly player brothers.
local function bgpIsPlayerAlliedActor( _actor )
{
	if (_actor == null || ::MSU.isNull(_actor))
		return false;
	try
	{
		if (_actor.isAlliedWith(::Const.Faction.Player))
			return true;
		local fac = _actor.getFaction();
		if (fac == ::Const.Faction.Player || fac == ::Const.Faction.PlayerAnimals)
			return true;
		if (_actor.getFlags().has("bgp_necro_minion"))
			return true;
	}
	catch (e) {}
	return false;
}

::BGP.HooksMod.hook("scripts/skills/actives/rf_ancestral_summons_skill", function(q)
{
	q.isUsable = @(__original) function()
	{
		local actor = null;
		try { actor = this.getContainer().getActor(); } catch (e) { actor = null; }
		if (bgpIsPlayerAlliedActor(actor))
			return false;
		return __original();
	};

	q.onActorSpawned = @(__original) function( _actor )
	{
		local owner = null;
		try { owner = this.getContainer().getActor(); } catch (e) { owner = null; }
		if (bgpIsPlayerAlliedActor(owner))
		{
			this.m.Barrows.clear();
			this.m.PossibleSpawns = ::MSU.Class.WeightedContainer();
			return;
		}
		return __original(_actor);
	};

	q.setupPossibleSpawns = @(__original) function()
	{
		local actor = null;
		try { actor = this.getContainer().getActor(); } catch (e) { actor = null; }
		if (bgpIsPlayerAlliedActor(actor))
		{
			this.m.PossibleSpawns = ::MSU.Class.WeightedContainer();
			return;
		}
		try
		{
			return __original();
		}
		catch (err)
		{
			this.m.PossibleSpawns = ::MSU.Class.WeightedContainer();
			this.m.PossibleSpawns.addMany(1, [
				"scripts/entity/tactical/enemies/rf_draugr_thrall",
				"scripts/entity/tactical/enemies/rf_draugr_warrior",
				"scripts/entity/tactical/enemies/rf_draugr_huskarl"
			]);
		}
	};

	q.spawnUndead = @(__original) function( _user, _tile )
	{
		if (bgpIsPlayerAlliedActor(_user))
			return;
		if (this.m.PossibleSpawns == null || this.m.PossibleSpawns.len() == 0)
			this.setupPossibleSpawns();
		return __original(_user, _tile);
	};
});

::BGP.HooksMod.hook("scripts/skills/effects/rf_barrow_chant_effect", function(q)
{
	q.onActorSpawned = @(__original) function( _actor )
	{
		local owner = null;
		try { owner = this.getContainer().getActor(); } catch (e) { owner = null; }
		if (owner == null || ::MSU.isNull(owner))
			return;

		if (::MSU.isEqual(_actor, owner))
		{
			foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
			{
				if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isAlliedWith(owner))
					continue;
				if (!a.getSkills().hasSkill("effects.rf_barrow_chant_debuff"))
					a.getSkills().add(::new("scripts/skills/effects/rf_barrow_chant_debuff_effect"));
			}
		}
		else if (_actor != null && !::MSU.isNull(_actor) && _actor.isAlive() && !_actor.isAlliedWith(owner))
		{
			if (!_actor.getSkills().hasSkill("effects.rf_barrow_chant_debuff"))
				_actor.getSkills().add(::new("scripts/skills/effects/rf_barrow_chant_debuff_effect"));
		}
	};

	q.onDeath = @(__original) function( _fatalityType )
	{
		local owner = null;
		try { owner = this.getContainer().getActor(); } catch (e) { owner = null; }
		if (owner == null || ::MSU.isNull(owner))
			return;

		local allActors = ::Tactical.Entities.getAllInstancesAsArray();
		local otherChantCasters = [];
		foreach (a in allActors)
		{
			if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || ::MSU.isEqual(a, owner))
				continue;
			if (a.getSkills().hasSkill("effects.rf_barrow_chant"))
				otherChantCasters.push(a);
		}

		foreach (a in allActors)
		{
			if (a == null || ::MSU.isNull(a) || !a.isAlive())
				continue;
			if (!a.isAlliedWith(owner))
			{
				local stillAffected = false;
				foreach (caster in otherChantCasters)
				{
					if (!a.isAlliedWith(caster))
					{
						stillAffected = true;
						break;
					}
				}
				if (!stillAffected)
					a.getSkills().removeByID("effects.rf_barrow_chant_debuff");
			}
			else if (!::MSU.isEqual(a, owner) && ::MSU.isKindOf(a, "rf_draugr") && ::Math.rand(1, 100) <= this.m.RestlessnessChance)
			{
				a.getSkills().add(::new("scripts/skills/effects/rf_draugr_restless_effect"));
			}
		}
	};
});

// Allied-safe Unhold & Schrat monster AoE/displacement skills when fighting on the player's side
// (covers resurrected bgp_undead_unhold* / bgp_undead_schrat, bound bgp_pet_unhold*, and living companions_unhold):
// 1. sweep_skill / sweep_zoc_skill / uproot_skill / uproot_zoc_skill never directly target an allied tile and skip
//    allied units (`isAlliedWith(_user)`, both Player brothers and PlayerAnimals resurrected zombies/minions/pets)
//    inside attackEntity so side-arc / line tiles inflict 0 friendly attacks, 0 damage, 0 knockback, and 0 stagger.
// 2. fling_back_skill never targets or displaces an allied unit.
foreach (safeArcSkill in [
	"scripts/skills/actives/sweep_skill",
	"scripts/skills/actives/sweep_zoc_skill",
	"scripts/skills/actives/uproot_skill",
	"scripts/skills/actives/uproot_zoc_skill"
])
{
	::BGP.HooksMod.hook(safeArcSkill, function(q)
	{
		q.onVerifyTarget = @(__original) function( _originTile, _targetTile )
		{
			if (!__original(_originTile, _targetTile))
				return false;
			if (_targetTile != null && _targetTile.IsOccupiedByActor)
			{
				local actor = null;
				try { actor = this.getContainer().getActor(); } catch (e) { actor = null; }
				if (bgpIsPlayerAlliedActor(actor))
				{
					local tgt = _targetTile.getEntity();
					if (tgt != null && !::MSU.isNull(tgt) && (tgt.isAlliedWith(actor) || bgpIsPlayerAlliedActor(tgt)))
						return false;
				}
			}
			return true;
		};

		q.attackEntity = @(__original) function( _user, _targetEntity, _allowDiversion = true )
		{
			if (_user != null && _targetEntity != null && !::MSU.isNull(_user) && !::MSU.isNull(_targetEntity)
				&& bgpIsPlayerAlliedActor(_user) && (_targetEntity.isAlliedWith(_user) || bgpIsPlayerAlliedActor(_targetEntity)))
				return false;
			return __original(_user, _targetEntity, _allowDiversion);
		};
	});
}

::BGP.HooksMod.hook("scripts/skills/skill", function(q)
{
	q.attackEntity = @(__original) function( _user, _targetEntity, _allowDiversion = true )
	{
		if (_user != null && _targetEntity != null && !::MSU.isNull(_user) && !::MSU.isNull(_targetEntity))
		{
			local sid = this.m.ID;
			if ((sid == "actives.sweep" || sid == "actives.sweep_zoc" || sid == "actives.uproot" || sid == "actives.uproot_zoc")
				&& bgpIsPlayerAlliedActor(_user) && (_targetEntity.isAlliedWith(_user) || bgpIsPlayerAlliedActor(_targetEntity)))
			{
				return false;
			}
		}
		return __original(_user, _targetEntity, _allowDiversion);
	};
});

::BGP.HooksMod.hook("scripts/skills/actives/fling_back_skill", function(q)
{
	q.onVerifyTarget = @(__original) function( _originTile, _targetTile )
	{
		if (!__original(_originTile, _targetTile))
			return false;
		if (_targetTile == null || !_targetTile.IsOccupiedByActor)
			return false;
		local actor = null;
		try { actor = this.getContainer().getActor(); } catch (e) { actor = null; }
		if (bgpIsPlayerAlliedActor(actor))
		{
			local tgt = _targetTile.getEntity();
			if (tgt == null || ::MSU.isNull(tgt) || tgt.isAlliedWith(actor) || bgpIsPlayerAlliedActor(tgt))
				return false;
		}
		return true;
	};

	q.onUse = @(__original) function( _user, _targetTile )
	{
		if (bgpIsPlayerAlliedActor(_user))
		{
			if (_targetTile == null || !_targetTile.IsOccupiedByActor)
				return false;
			local tgt = _targetTile.getEntity();
			if (tgt == null || ::MSU.isNull(tgt) || tgt.isAlliedWith(_user) || bgpIsPlayerAlliedActor(tgt))
				return false;
		}
		return __original(_user, _targetTile);
	};
});
