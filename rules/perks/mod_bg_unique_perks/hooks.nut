// ---------------------------------------------------------------------------
// 背景特技树：在重铸的特技树蓝图基础上，把“专属”集合换成本 mod 的特技组
// ---------------------------------------------------------------------------
::BGP.setExclusive <- function( _tree, _groups )
{
	try
	{
		if (_tree.m.DynamicMap == null)
			_tree.m.DynamicMap = {};
		_tree.m.DynamicMap["pgc.rf_exclusive_1"] <- _groups;
	}
	catch (e)
	{
		::logError("mod_bg_unique_perks: 修改特技树蓝图失败: " + e);
	}
	return _tree;
}

// 通用：把某个背景的专属集合换成指定特技组（每个背景单独一个函数，避免在循环里用闭包捕获变量）
::BGP.ExclusiveMap <- {};
::BGP.hookExclusive <- function( _script, _group )
{
	::BGP.ExclusiveMap[_script] <- _group;
	::BGP.HooksMod.hook(_script, function(q)
	{
		q.createPerkTreeBlueprint = @(__original) function()
		{
			local tree = __original();
			local key = ::IO.scriptFilenameByHash(this.ClassNameHash);
			if (key in ::BGP.ExclusiveMap)
				{
				local groups = ::BGP.ExclusiveMap[key];
				::BGP.setExclusive(tree, typeof groups == "array" ? clone groups : [groups]);
			}
			return tree;
		}
	});
}

// 冒险贵族：1.2.0 起不再改，保持重铸原版的“贵族”组；“统帅”组改由本 mod 新背景“统帅”（bgp_commander_background）使用

// 成名剑师：重铸“士兵”组 → 成名剑师，保留“剑术大师”组
::BGP.HooksMod.hook("scripts/skills/backgrounds/rf_renowned_swordmaster_background", function(q)
{
	q.createPerkTreeBlueprint = @(__original) function()
	{
		return ::BGP.setExclusive(__original(), ["pg.bgp_renowned", "pg.rf_swordmaster"]);
	}
});

// ---------------------------------------------------------------------------
// 士气：兽群领袖（受伤不溃逃）
// 1.1.1：不再包装 checkMorale（和别的 mod 的可变参数包装叠在一起时会在实战中报
// wrong number of parameters，打断攻击和死亡流程）。狩猎时刻改为在效果的 onUpdate
// 里加决心；这里只包装 MV 提取出来的“受伤士气检定”，它是固定 3 个参数的 MV 自有函数。
// ---------------------------------------------------------------------------
::BGP.HooksMod.hook("scripts/entity/tactical/actor", function(q)
{
	q.MV_checkMoraleOnDamageReceived = @(__original) function( _skill, _attacker, _hitInfo )
	{
		local skip = false;
		try
		{
			// 再降一级就溃逃（当前为崩溃）时，有兽群领袖照看的野兽跳过这次受伤检定
			if (this.getMoraleState() - 1 <= ::Const.MoraleState.Fleeing)
			{
				local link = this.getSkills().getSkillByID("effects.bgp_beast_link");
				if (link != null && link.getPackLeader() != null)
					skip = true;
			}
		}
		catch (e)
		{
			skip = false;
		}

		if (skip)
			return;
		return __original(_skill, _attacker, _hitInfo);
	}
});

// ---------------------------------------------------------------------------
// 战争艺术：薪水、经验、扎营
// ---------------------------------------------------------------------------
::BGP.HooksMod.hook("scripts/entity/tactical/player", function(q)
{
	q.getDailyCost = @(__original) function()
	{
		local cost = __original();
		try
		{
			if (cost > 0 && ::BGP.companyHasPerk("perk.bgp_art_of_war") && ::BGP.isInRoster(this))
				cost = ::Math.round(cost * 0.9);
		}
		catch (e)
		{
		}
		return cost;
	}

	q.addXP = @(__original) function( _xp, _scale = true )
	{
		try
		{
			if (_scale && _xp > 0 && ::BGP.isInBattle() && ::BGP.companyHasPerk("perk.bgp_art_of_war"))
				_xp = _xp * 1.1;
		}
		catch (e)
		{
		}
		return __original(_xp, _scale);
	}

	// Sanitize legacy illegal pending attribute rolls on load (e.g. old Gambler dice +6/+7 rolls)
	// while preserving Reforged's native 2-star (+/-1 randomization, up to Max + 1) and 3-star rolls.
	q.onDeserialize = @(__original) function( _in )
	{
		__original(_in);
		try
		{
			for (local i = 0; i < ::Const.Attributes.COUNT && i < this.m.Talents.len() && i < this.m.Attributes.len(); ++i)
			{
				local talent = this.m.Talents[i];
				local def = ::Const.AttributesLevelUp[i];
				local maxAllowed = def.Max + (talent >= 2 ? 1 : 0);
				local rolls = this.m.Attributes[i];
				for (local j = 0; j < rolls.len(); ++j)
				{
					// Leave veteran +1 rolls and valid Reforged 2-star/3-star rolls intact; clamp only values above Reforged bounds.
					if (rolls[j] > maxAllowed)
						rolls[j] = maxAllowed;
				}
			}
		}
		catch (e)
		{
		}
	}
});

::BGP._ArtOfWarCache <- false;
::BGP._ArtOfWarCheckTime <- -10.0;

::BGP.HooksMod.hook("scripts/states/world/asset_manager", function(q)
{
	q.update = @(__original) function( _worldState )
	{
		local boosted = false;
		local oldRepair = null;
		local oldHeal = null;

		try
		{
			if (this.isCamping())
			{
				local now = ::Time.getRealTimeF();
				if (now - ::BGP._ArtOfWarCheckTime >= 1.0 || now < ::BGP._ArtOfWarCheckTime)
				{
					::BGP._ArtOfWarCheckTime = now;
					::BGP._ArtOfWarCache = ::BGP.companyHasPerk("perk.bgp_art_of_war");
				}
				if (::BGP._ArtOfWarCache)
				{
					boosted = true;
					if ("RepairSpeedMult" in this.m)
					{
						oldRepair = this.m.RepairSpeedMult;
						this.m.RepairSpeedMult = oldRepair * 1.2;
					}
					if ("HitpointsPerHourMult" in this.m)
					{
						oldHeal = this.m.HitpointsPerHourMult;
						this.m.HitpointsPerHourMult = oldHeal * 1.2;
					}
				}
			}
		}
		catch (e)
		{
			boosted = false;
		}

		local ret = __original(_worldState);

		if (boosted)
		{
			// 原函数如果自己重置了倍率就不再改回
			if (oldRepair != null && this.m.RepairSpeedMult == oldRepair * 1.2)
				this.m.RepairSpeedMult = oldRepair;
			if (oldHeal != null && this.m.HitpointsPerHourMult == oldHeal * 1.2)
				this.m.HitpointsPerHourMult = oldHeal;
		}

		return ret;
	}
});

// ---------------------------------------------------------------------------
// 1.1.0：刺客、流浪骑士、角斗士的专属组（老执誓者是本 mod 的新背景，自己在背景文件里换）
// ---------------------------------------------------------------------------
foreach (entry in [
	["scripts/skills/backgrounds/assassin_background", "pg.bgp_assassin"],
	["scripts/skills/backgrounds/assassin_southern_background", "pg.bgp_assassin"],
	["scripts/skills/backgrounds/hedge_knight_background", "pg.bgp_knight"],
	["scripts/skills/backgrounds/gladiator_background", "pg.bgp_gladiator"]
])
{
	::BGP.hookExclusive(entry[0], entry[1]);
}

// 不灭圣徒：MV 把原版“九命猫 / 博学者药水”的免死判断提取成了 MV_onBeforeDeathConfirmed，接在它后面
::BGP.HooksMod.hook("scripts/entity/tactical/actor", function(q)
{
	q.MV_onBeforeDeathConfirmed = @(__original) function( _attacker, _skill, _hitInfo )
	{
		__original(_attacker, _skill, _hitInfo);
		if (this.getHitpoints() > 0)
			return;
		try
		{
			local perk = this.getSkills().getSkillByID("perk.bgp_undying_saint");
			if (perk != null)
				perk.tryCheatDeath();
		}
		catch (e)
		{
			::logError("mod_bg_unique_perks: 不灭圣徒免死失败: " + e);
		}
		if (this.getHitpoints() > 0)
			return;

		// 1.5.2 死灵宠物特质“死而复生”
		try
		{
			local quirk = this.getSkills().getSkillByID("quirk.bgp_unlife");
			if (quirk != null)
				quirk.tryCheatDeath();
		}
		catch (e)
		{
			::logError("mod_bg_unique_perks: 死而复生免死失败: " + e);
		}
		if (this.getHitpoints() > 0)
			return;

		// 1.3.0 千面归一：深渊同体（相邻队友分担一半伤害免死）；没救下来时触发苦痛转嫁
		try
		{
			local link = this.getSkills().getSkillByID("effects.bgp_command_link");
			if (link != null && !link.tryShareDeath(_hitInfo))
				link.onLethal();
		}
		catch (e)
		{
			::logError("mod_bg_unique_perks: 千面归一致命伤处理失败: " + e);
		}
	}
});

// ---------------------------------------------------------------------------
// 1.3.0 统帅：神选者且等级 ≥ 11 时自动升为达库尔先知（不受“只能有一个先知”影响，不依赖原版事件）
// 在大地图上检查（战斗结束回到大地图后生效），每 2 秒（真实时间）检查一次名册
// ---------------------------------------------------------------------------
::BGP.ProphetCheckTime <- 0.0;
::BGP.checkCommanderProphet <- function()
{
	foreach (bro in ::World.getPlayerRoster().getAll())
	{
		try
		{
			if (!::BGP.isCommander(bro) || bro.getLevel() < 11)
				continue;
			local skills = bro.getSkills();
			if (!skills.hasSkill("trait.cultist_chosen") || skills.hasSkill("trait.cultist_prophet"))
				continue;
			skills.removeByID("trait.cultist_chosen");
			skills.add(::new("scripts/skills/traits/cultist_prophet_trait"));
			::logInfo("mod_bg_unique_perks: 统帅 " + bro.getName() + " 升为达库尔先知");
		}
		catch (e)
		{
			::logError("mod_bg_unique_perks: 统帅升先知失败: " + e);
		}
	}
}

::BGP.HooksMod.hook("scripts/states/world/asset_manager", function(q)
{
	q.update = @(__original) function( _worldState )
	{
		local ret = __original(_worldState);
		try
		{
			local now = ::Time.getRealTimeF();
			if (now - ::BGP.ProphetCheckTime >= 2.0 || now < ::BGP.ProphetCheckTime)
			{
				::BGP.ProphetCheckTime = now;
				::BGP.checkCommanderProphet();
				::BGP.Necro.ensureGrandmasterInPerkTrees();
			}
		}
		catch (e)
		{
		}
		return ret;
	}
});

// ---------------------------------------------------------------------------
// 1.3.1 驯兽组：任何单位放上地图时（队友放出宠物、召唤等），场上有驯兽组特技就马上给友方野兽挂联动效果。
// 之前只在驯兽师自己用技能、回合开始等时机补挂，队友放出的野兽要等到野兽或驯兽师行动才生效。
// 放出的野兽可能在放上地图之后才设置阵营，所以 1 毫秒后再补一次。
// ---------------------------------------------------------------------------
::BGP.BeastPerkIDs <- ["perk.bgp_pack_leader", "perk.bgp_hunting_fever", "perk.bgp_shared_hatred"];
::BGP.onActorPlaced <- function()
{
	if (!::BGP.isInBattle())
		return;
	foreach (id in ::BGP.BeastPerkIDs)
	{
		if (::BGP.getBrosWithSkill(id).len() > 0)
		{
			::BGP.ensureBeastLinks();
			return;
		}
	}
}

::BGP.HooksMod.hook("scripts/entity/tactical/actor", function(q)
{
	q.onPlacedOnMap = @(__original) function()
	{
		__original();
		try
		{
			if (!::BGP.isInBattle())
				return;
			::BGP.onActorPlaced();
			::Time.scheduleEvent(::TimeUnit.Virtual, 1, function( _data )
			{
				try { ::BGP.onActorPlaced(); } catch (e) {}
			}, null);
		}
		catch (e)
		{
		}
	}
});

// Ensure active skills natively owned by the equipped mainhand weapon always sort before non-weapon active skills.
::BGP.isOwnedWeaponActive <- function( _skill, _mainhand )
{
	if (_mainhand == null)
		return false;
	local item = null;
	try { item = _skill.m.Item; } catch (e) { item = null; }
	if (item == null || ::MSU.isNull(item))
		return false;
	if (typeof item == "instance")
		item = item.get();
	return item != null && ::MSU.isEqual(item, _mainhand);
}

::BGP.orderActiveWeaponSkillsFirst <- function( _container )
{
	if (_container == null || _container.m.IsUpdating)
		return;
	local actor = null;
	try { actor = _container.getActor(); } catch (e) { actor = null; }
	if (actor == null || ::MSU.isNull(actor))
		return;
	local isPlayer = false;
	try { isPlayer = ::isKindOf(actor, "player") || actor.isPlayerControlled(); } catch (e) { isPlayer = false; }
	if (!isPlayer)
		return;
	local items = null;
	try { items = actor.getItems(); } catch (e) { items = null; }
	if (items == null)
		return;
	local mainhand = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
	if (mainhand == null || !::isKindOf(mainhand, "weapon"))
		return;

	local skills = _container.m.Skills;
	local indices = [];
	local weaponActives = [];
	local otherActives = [];
	foreach (i, s in skills)
	{
		if (s.isGarbage() || !s.isActive())
			continue;
		indices.push(i);
		if (::BGP.isOwnedWeaponActive(s, mainhand))
			weaponActives.push(s);
		else
			otherActives.push(s);
	}
	if (weaponActives.len() == 0 || otherActives.len() == 0)
		return;

	// Preserve the weapon's own skill registration order first, then any remaining weapon skills, then non-weapon actives.
	local orderedWeapon = [];
	try
	{
		foreach (ws in mainhand.getSkills())
			if (weaponActives.find(ws) != null && orderedWeapon.find(ws) == null)
				orderedWeapon.push(ws);
	}
	catch (e) {}
	foreach (ws in weaponActives)
		if (orderedWeapon.find(ws) == null)
			orderedWeapon.push(ws);

	local merged = orderedWeapon;
	merged.extend(otherActives);
	foreach (k, idx in indices)
		skills[idx] = merged[k];
}

::BGP.HooksMod.hook("scripts/skills/skill_container", function(q)
{
	q.update = @(__original) function()
	{
		__original();
		try { ::BGP.orderActiveWeaponSkillsFirst(this); } catch (e) {}
	}
});

// Defensive guards for upstream Reforged delayed attack callbacks:
// 1. perk_rf_flail_spinner: fix null/dead entity/skill dereference on line 62 after 300ms delay,
//    always release setBusy(false) on early exit, and localize the combat log line.
::BGP.HooksMod.hook("scripts/skills/perks/perk_rf_flail_spinner", function(q)
{
	q.trySpinFlail = @(__original) function( _tag )
	{
		local c = null;
		try { c = this.getContainer(); } catch (e) { c = null; }

		local valid = false;
		try
		{
			if (_tag != null
				&& !::MSU.isNull(_tag.User) && !::MSU.isNull(_tag.TargetEntity) && !::MSU.isNull(_tag.Skill)
				&& !::MSU.isNull(_tag.Skill.getContainer())
				&& _tag.User.isAlive() && !_tag.User.isDying() && _tag.User.isPlacedOnMap()
				&& _tag.TargetEntity.isAlive() && !_tag.TargetEntity.isDying() && _tag.TargetEntity.isPlacedOnMap()
				&& _tag.TargetTile != null && _tag.TargetEntity.getTile().isSameTileAs(_tag.TargetTile))
			{
				valid = true;
			}
		}
		catch (e)
		{
			valid = false;
		}

		if (!valid)
		{
			try { if (!::MSU.isNull(c)) c.setBusy(false); } catch (e) {}
			return;
		}

		try
		{
			if (_tag.Skill.RF_isExecuting())
			{
				::Time.scheduleEvent(::TimeUnit.Virtual, 1, _tag.Callback, _tag);
				return;
			}
			this.doSpinAttack(_tag.Skill, _tag.User, _tag.TargetEntity, _tag.TargetTile);
		}
		catch (e)
		{
			::logWarning("mod_local_rules: perk_rf_flail_spinner.trySpinFlail guard caught: " + e);
		}

		try { if (!::MSU.isNull(c)) c.setBusy(false); } catch (e) {}
	};

	q.doSpinAttack = @(__original) function( _skill, _user, _targetEntity, _targetTile )
	{
		::logDebug(format("[%s] is using skill [%s] on target [%s (%i)] due to %s", _user.getName(), _skill.getName(), _targetEntity.getName(), _targetEntity.getID(), this.m.Name));
		if (!_user.isHiddenToPlayer() && _targetTile != null && _targetTile.IsVisibleForPlayer)
			::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_user) + "挥舞链枷追击");
		this.m.__SpinningWithSkill = _skill;
		::Const.SkillCounter++;
		_skill.useForFree(_targetTile);
	};
});

// 2. rf_follow_up: guard 300ms delayed follow-up procs against null/destroyed skills or actors and knocked-back mid-flight targets.
::BGP.HooksMod.hook("scripts/skills/special/rf_follow_up_proccer", function(q)
{
	q.onTargetHit = @(__original) function( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
	{
		if (::MSU.isNull(_targetEntity) || ("IsMoving" in _targetEntity.m && _targetEntity.m.IsMoving))
			return;
		return __original(_skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor);
	};
});

::BGP.HooksMod.hook("scripts/skills/effects/rf_follow_up_effect", function(q)
{
	q.proc = @(__original) function( _targetEntity )
	{
		try
		{
			if (::MSU.isNull(this.getContainer()) || ::MSU.isNull(this.getContainer().getActor())
				|| ::MSU.isNull(_targetEntity) || !_targetEntity.isAlive() || _targetEntity.isDying()
				|| !_targetEntity.isPlacedOnMap() || ("IsMoving" in _targetEntity.m && _targetEntity.m.IsMoving))
			{
				return;
			}
		}
		catch (e)
		{
			return;
		}
		return __original(_targetEntity);
	};
});

// 2b. Fix Reforged rf_grave_chill_effect.onTurnStart missing `<= 0` check
//     (upstream `--this.m.TurnsLeft` removes at 2->1 and leaks at 1->0; align with tooltip 2-turn decay).
::BGP.HooksMod.hook("scripts/skills/effects/rf_grave_chill_effect", function(q)
{
	q.onTurnStart = @(__original) function()
	{
		if (--this.m.TurnsLeft <= 0)
		{
			this.removeSelf();
		}
	};
});

// 3. Guard Reforged onAnySkillExecutedFully against dying/unplaced skill_container setDirty errors
//    and against 0-arg / mismatched-arity callbacks in TimeUnit.Virtual scheduleEvent, teleport, and switchEntities
//    so RF_Schedules and Reforged.LastCallback never leak across turns.
::BGP.HooksMod.hook("scripts/skills/skill_container", function(q)
{
	if ("onAnySkillExecutedFully" in q)
	{
		q.onAnySkillExecutedFully = @(__original) function( _skill, _targetTile, _targetEntity, _forFree )
		{
			try { return __original(_skill, _targetTile, _targetEntity, _forFree); } catch (e) {}
		};
	}
});

// 3b. Reforged runs RF_onSpawn (actor.onSpawned plus onActorSpawned for everybody) one frame after an actor enters
//     the map, without checking that it is still there. If it was removed in that frame (e.g. a rolled-back raise),
//     its native half may already be freed: isPlacedOnMap() then returns garbage, often true, and drawing the icon
//     of a perk added by onSpawned (Rebuke on a shielded draugr) crashes the engine. try/catch cannot stop that.
//     Keep the script-side flags first; no native call is safe on a removed actor.
//     Reforged's "already called" flag stays unset, so an actor that returns to the map still gets its perks.
::BGP.HooksMod.hook("scripts/entity/tactical/tactical_entity_manager", function(q)
{
	q.RF_onSpawn = @(__original) function( _actor )
	{
		if (::MSU.isNull(_actor) || !_actor.isAlive() || _actor.isDying() || !_actor.isPlacedOnMap())
			return;
		__original(_actor);
	};
});

::BGP.installReforgedScheduleGuards <- function()
{
	local function wrapCb1( _fn )
	{
		if (_fn == null)
			return null;
		return function( _arg = null )
		{
			try
			{
				local finfo = _fn.getinfos();
				local nParams = ("parameters" in finfo && finfo.parameters != null) ? finfo.parameters.len() : 2;
				local nDef = ("defparams" in finfo && finfo.defparams != null) ? finfo.defparams.len() : 0;
				local isVar = ("varargs" in finfo) && finfo.varargs != 0;
				local maxArgs = nParams - 1;
				local minArgs = maxArgs - nDef;
				if (!isVar && maxArgs <= 0)
					_fn();
				else if (!isVar && minArgs >= 2)
					_fn(_arg, null);
				else
					_fn(_arg);
			}
			catch (e) {}
		};
	}

	local function wrapCb2( _fn )
	{
		if (_fn == null)
			return null;
		return function( _arg1 = null, _arg2 = null )
		{
			try
			{
				local finfo = _fn.getinfos();
				local nParams = ("parameters" in finfo && finfo.parameters != null) ? finfo.parameters.len() : 3;
				local nDef = ("defparams" in finfo && finfo.defparams != null) ? finfo.defparams.len() : 0;
				local isVar = ("varargs" in finfo) && finfo.varargs != 0;
				local maxArgs = nParams - 1;
				local minArgs = maxArgs - nDef;
				if (!isVar && maxArgs <= 0)
					_fn();
				else if (!isVar && maxArgs == 1)
					_fn(_arg1);
				else if (!isVar && minArgs >= 3)
					_fn(_arg1, _arg2, null);
				else
					_fn(_arg1, _arg2);
			}
			catch (e) {}
		};
	}

	local rfScheduleEvent = ::Time.scheduleEvent;
	::Time.scheduleEvent = { function scheduleEvent( _timeUnit, _time, _func, _data )
	{
		local safeFunc = (_timeUnit == ::TimeUnit.Virtual && _func != null) ? wrapCb1(_func) : _func;
		rfScheduleEvent(_timeUnit, _time, safeFunc, _data);
	}}.scheduleEvent;

	try
	{
		local rfTeleport6 = ::TacticalNavigator["__sqrat_ol_ teleport_6"];
		::TacticalNavigator["__sqrat_ol_ teleport_6"] <- { function teleport( _user, _targetTile, _func, _data, _bool, _float )
		{
			rfTeleport6(_user, _targetTile, wrapCb2(_func), _data, _bool, _float);
		}}.teleport;
	}
	catch (e) {}

	try
	{
		local rfTeleport5 = ::TacticalNavigator["__sqrat_ol_ teleport_5"];
		::TacticalNavigator["__sqrat_ol_ teleport_5"] <- { function teleport( _user, _targetTile, _func, _data, _bool )
		{
			rfTeleport5(_user, _targetTile, wrapCb2(_func), _data, _bool);
		}}.teleport;
	}
	catch (e) {}

	try
	{
		local rfSwitchEntities = ::TacticalNavigator.switchEntities;
		::TacticalNavigator.switchEntities <- { function switchEntities( _user, _targetEntity, _func, _data, _float )
		{
			rfSwitchEntities(_user, _targetEntity, wrapCb2(_func), _data, _float);
		}}.switchEntities;
	}
	catch (e) {}

	::logInfo("[BGP] Installed Reforged Virtual schedule/teleport arity guards in AfterHooks.");
};

// Expose third-party passive stat-granting perks that lack SkillType.StatusEffect on the character panel bar.
try
{
	if (::Hooks.hasMod("mod_bp_augmenteds") || ::Hooks.hasMod("mod_black_pyramid") || ::Hooks.hasMod("black_pyramid"))
	{
		::BGP.HooksMod.hook("scripts/skills/perks/perk_bp_aug_quick", function(q)
		{
			q.create = @(__original) function()
			{
				__original();
				this.m.Type = ::Const.SkillType.Perk | ::Const.SkillType.StatusEffect;
			};
			q.isHidden <- function()
			{
				return false;
			};
			q.getTooltip <- function()
			{
				local ret = this.skill.getTooltip();
				ret.push({ id = 10, type = "text", icon = "ui/icons/initiative.png", text = "主动值上限 " + ::MSU.Text.colorPositive("+10%") });
				return ret;
			};
		});

		::BGP.HooksMod.hook("scripts/skills/perks/perk_bp_aug_qi_energy", function(q)
		{
			q.create = @(__original) function()
			{
				__original();
				this.m.Type = ::Const.SkillType.Perk | ::Const.SkillType.StatusEffect;
			};
			q.isHidden <- function()
			{
				local c = this.getContainer();
				if (c == null)
					return true;
				return !c.hasSkill("effects.bp_aug.monk_stance");
			};
		});
	}
}
catch (eBP) {}

try
{
	if (::Hooks.hasMod("mod_druid"))
	{
		::BGP.HooksMod.hook("scripts/skills/perks/perk_druid_beastform", function(q)
		{
			q.create = @(__original) function()
			{
				__original();
				this.m.Type = ::Const.SkillType.Perk | ::Const.SkillType.StatusEffect;
			};
			q.isHidden <- function()
			{
				return false;
			};
			q.getTooltip <- function()
			{
				local ret = this.skill.getTooltip();
				try
				{
					local B = ::Const.Druid.Beastform;
					local hpPct = ::Math.round((B.HitpointsMult - 1.0) * 100);
					local msPct = ::Math.round((B.MeleeSkillMult - 1.0) * 100);
					local mdPct = ::Math.round((B.MeleeDefenseMult - 1.0) * 100);
					ret.push({ id = 10, type = "text", icon = "ui/icons/health.png", text = "生命值 " + ::MSU.Text.colorPositive("+" + hpPct + "%") });
					ret.push({ id = 11, type = "text", icon = "ui/icons/melee_skill.png", text = "近战技能 " + ::MSU.Text.colorPositive("+" + msPct + "%") });
					ret.push({ id = 12, type = "text", icon = "ui/icons/melee_defense.png", text = "近战防御 " + ::MSU.Text.colorPositive("+" + mdPct + "%") });
				}
				catch (eD) {}
				return ret;
			};
		});
	}
}
catch (eDr) {}

// ---------------------------------------------------------------------------
// Reforged perk_rf_weapon_master (十八般兵器) & weapon mastery cleanup hooks
// ---------------------------------------------------------------------------
::BGP.HooksMod.hook("scripts/skills/perks/perk_rf_weapon_master", function(q)
{
	q.onEquip = @(__original) function( _item )
	{
		if (_item == null || !_item.isItemType(::Const.Items.ItemType.Weapon))
			return;
		// Only mainhand weapons drive RF_WeaponMaster so offhand dual-wield
		// weapons cannot clobber or clear the mainhand perks.
		if (_item.getCurrentSlotType() != ::Const.ItemSlot.Mainhand)
			return;
		// If a previous onEquip did not pass through onUnequip, remove stale
		// temporary perks instead of letting PerksAdded.clear() leak them.
		if (this.m.PerksAdded.len() > 0)
		{
			foreach (perkID in this.m.PerksAdded)
			{
				this.getContainer().removeByStackByID(perkID, false);
			}
			this.m.PerksAdded.clear();
		}
		return __original(_item);
	};

	q.onUnequip = @(__original) function( _item )
	{
		if (_item == null || !_item.isItemType(::Const.Items.ItemType.Weapon))
			return;
		if (_item.getCurrentSlotType() != ::Const.ItemSlot.Mainhand)
			return;
		if (::Tactical.isActive())
		{
			// Prevent a second unequip before onPayForItemAction from
			// overwriting and leaking the previous OldPerks batch.
			if (this.m.OldPerks.len() > 0)
				this.removeOldPerks();
			this.m.OldPerks = clone this.m.PerksAdded;
			this.m.PerksAdded.clear();
			return;
		}
		return __original(_item);
	};
});

// Clarify RF_WeaponMaster tooltip: only perk groups present in the actor's perk tree qualify.
::BGP.installWeaponMasterTooltip <- function()
{
	if (!("Reforged" in ::getroottable()) || !("UPD" in ::getroottable()))
		return;
	local applyDesc = function()
	{
		try
		{
			if (::Const.Perks.findById("perk.rf_weapon_master") == null)
				return;
			local desc = ::UPD.getDescription({
				Fluff = "你已经完全明白，武器就像工具，做成各种不同的样子来应对不同的任务。于是你随身携带着一个小武器库，准备应对任何情况！",
				Effects = [{
					Type = ::UPD.EffectType.Passive,
					Description = [
						"当你装备主手武器时，若你在任意武器[特技|Concept.Perk]组中习得了第一、二个[特技|Concept.Perk]，无视[特技|Concept.Perk]层级，临时获得它武器类型对应的[特技|Concept.Perk]。",
						"若是[非混种武器|Concept.HybridWeapon]，则也会获得第三个[特技|Concept.Perk]。",
						"仅限该角色自身特技树内存在的武器[特技|Concept.Perk]组（若对应分支不在特技树中或已被精简移除，则不会赋予）。"
					]
				}]
			});
			::UPD.setDescription("perk.rf_weapon_master", "RF_WeaponMaster", ::Reforged.Mod.Tooltips.parseString(desc));
		}
		catch (eWM) {}
	};
	::Reforged.QueueBucket.FirstWorldInit.push(applyDesc);
};
::BGP.installWeaponMasterTooltip();

// Remove active skills added onto weapons by axe/bow/crossbow/hammer mastery
// when the mastery itself is removed while the weapon remains equipped.
::BGP.removeWeaponSkillIDs <- function( _perk, _skillIDs )
{
	local c = null;
	try { c = _perk.getContainer(); } catch (e) { c = null; }
	if (c == null || ::MSU.isNull(c))
		return;
	local actor = null;
	try { actor = c.getActor(); } catch (e) { actor = null; }
	if (actor == null || ::MSU.isNull(actor))
		return;
	local items = actor.getItems();
	if (items == null)
		return;
	foreach (slot in [::Const.ItemSlot.Mainhand, ::Const.ItemSlot.Offhand])
	{
		local weapon = items.getItemAtSlot(slot);
		if (weapon == null || weapon == -1)
			continue;
		local list = null;
		try { list = clone weapon.m.SkillPtrs; } catch (e) { list = null; }
		if (list == null)
			continue;
		foreach (s in list)
		{
			if (s != null && !::MSU.isNull(s) && _skillIDs.find(s.getID()) != null)
				weapon.removeSkill(s);
		}
	}
};

::BGP.hookMasteryRemoved <- function( _script, _ids )
{
	::BGP.HooksMod.hook(_script, function(q)
	{
		q.onRemoved = @(__original) function()
		{
			if (__original != null)
				__original();
			::BGP.removeWeaponSkillIDs(this, _ids);
		};
	});
};

::BGP.hookMasteryRemoved("scripts/skills/perks/perk_mastery_axe", ["actives.rf_bearded_blade", "actives.rf_hook_shield"]);
::BGP.hookMasteryRemoved("scripts/skills/perks/perk_mastery_bow", ["actives.rf_arrow_to_the_knee"]);
::BGP.hookMasteryRemoved("scripts/skills/perks/perk_mastery_crossbow", ["actives.rf_take_aim"]);
::BGP.hookMasteryRemoved("scripts/skills/perks/perk_mastery_hammer", ["actives.rf_pummel"]);

// Guard modular_vanilla's quick_shot.onAfterUpdate against garbage/detached skills
// when perk_mastery_bow.onRemoved() removes rf_arrow_to_the_knee mid-update.
::BGP.HooksMod.hook("scripts/skills/actives/quick_shot", function(q)
{
	q.onAfterUpdate = @(__original) function( _properties )
	{
		if (this.isGarbage() || this.m.Item == null || ::MSU.isNull(this.m.Item))
			return;
		return __original(_properties);
	};
});

// ---------------------------------------------------------------------------
// Guard Reforged's event/contract nested-tooltip depth counter against leaks
// when setScreen, buildText, or onPrepareVariables throws an exception.
// Normal bucket with >mod_reforged places these wrappers strictly outside
// mod_reforged/hooks/events/event.nut and mod_reforged/hooks/contracts/contract.nut.
// ---------------------------------------------------------------------------
::BGP.getEventNestingDepth <- function()
{
	try
	{
		if ("Reforged" in ::getroottable() && "NestedTooltips" in ::Reforged && "__IsApplyingNestingForEvents" in ::Reforged.NestedTooltips)
			return ::Reforged.NestedTooltips.__IsApplyingNestingForEvents;
	}
	catch (e) {}
	return null;
};

::BGP.restoreEventNestingDepth <- function( _saved )
{
	if (_saved == null)
		return;
	try
	{
		if (::Reforged.NestedTooltips.__IsApplyingNestingForEvents != _saved)
			::Reforged.NestedTooltips.__IsApplyingNestingForEvents = _saved;
	}
	catch (e) {}
};

::BGP.HooksMod.hook("scripts/events/event", function(q)
{
	q.setScreen = @(__original) function( _screen )
	{
		local saved = ::BGP.getEventNestingDepth();
		local ret = null;
		try { ret = __original(_screen); }
		catch (e) { ::BGP.restoreEventNestingDepth(saved); throw e; }
		::BGP.restoreEventNestingDepth(saved);
		return ret;
	};

	q.buildText = @(__original) function( _text )
	{
		local saved = ::BGP.getEventNestingDepth();
		local ret = null;
		try { ret = __original(_text); }
		catch (e) { ::BGP.restoreEventNestingDepth(saved); throw e; }
		::BGP.restoreEventNestingDepth(saved);
		return ret;
	};
});

::BGP.HooksMod.hookTree("scripts/events/event", function(q)
{
	q.onPrepareVariables = @(__original) function( _vars )
	{
		local saved = ::BGP.getEventNestingDepth();
		local ret = null;
		try { ret = __original(_vars); }
		catch (e) { ::BGP.restoreEventNestingDepth(saved); throw e; }
		::BGP.restoreEventNestingDepth(saved);
		return ret;
	};
});

::BGP.HooksMod.hook("scripts/contracts/contract", function(q)
{
	q.setScreen = @(__original) function( _screen, _restartIfAlreadyActive = true )
	{
		local saved = ::BGP.getEventNestingDepth();
		local ret = null;
		try { ret = __original(_screen, _restartIfAlreadyActive); }
		catch (e) { ::BGP.restoreEventNestingDepth(saved); throw e; }
		::BGP.restoreEventNestingDepth(saved);
		return ret;
	};

	q.buildText = @(__original) function( _text )
	{
		local saved = ::BGP.getEventNestingDepth();
		local ret = null;
		try { ret = __original(_text); }
		catch (e) { ::BGP.restoreEventNestingDepth(saved); throw e; }
		::BGP.restoreEventNestingDepth(saved);
		return ret;
	};
});

::BGP.HooksMod.hookTree("scripts/contracts/contract", function(q)
{
	q.onPrepareVariables = @(__original) function( _vars )
	{
		local saved = ::BGP.getEventNestingDepth();
		local ret = null;
		try { ret = __original(_vars); }
		catch (e) { ::BGP.restoreEventNestingDepth(saved); throw e; }
		::BGP.restoreEventNestingDepth(saved);
		return ret;
	};
});
