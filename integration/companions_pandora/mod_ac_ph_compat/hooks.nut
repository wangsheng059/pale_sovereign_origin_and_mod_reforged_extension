// ---------- 0. 宠物永久伤与战中制约辅助（驯服野兽 / 驯服亡灵 / 驱役亡灵共用） ----------
::AC_PH_Compat.RestrainedBeastKeys <- [
	"Direwolf",
	"DirewolfFrenzied",
	"Hyena",
	"HyenaFrenzied",
	"Spider",
	"Snake",
	"Nacho",
	"Alp",
	"Unhold",
	"UnholdArmor",
	"Schrat",
	"Noodle",
	"Hollenhund"
];

::AC_PH_Compat.getPetStatPenaltyPct <- function()
{
	local defVal = ("DefaultStatPenaltyPct" in ::AC_PH_Compat) ? ::AC_PH_Compat.DefaultStatPenaltyPct : 20;
	try
	{
		if (("AC" in ::getroottable()) && ::AC != null && ("Mod" in ::AC) && ::AC.Mod != null && ::AC.Mod.ModSettings != null)
		{
			local s = ::AC.Mod.ModSettings.getSetting("PetTameStatPenaltyPct");
			if (s != null)
			{
				local v = s.getValue().tointeger();
				return ::Math.max(0, ::Math.min(30, v));
			}
		}
	}
	catch (e) {}
	return defVal;
}

// Only wild tamed beasts (12 wild species) and Hollenhund receive combat stat restraint.
// Store dogs, crafted Warwolf/Dreadwolf, and unique NE_Ghost remain excluded.
::AC_PH_Compat.isRestrainedBeastPet <- function( _item )
{
	if (_item == null)
		return false;
	try
	{
		if (_item instanceof ::WeakTableRef)
			_item = _item.get();
	}
	catch (e) {}
	if (_item == null || ::MSU.isNull(_item) || !("getType" in _item))
		return false;
	local t = null;
	try { t = _item.getType(); } catch (e) { t = null; }
	if (t == null)
		return false;
	local TL = ::Const.Companions.TypeList;
	foreach (key in ::AC_PH_Compat.RestrainedBeastKeys)
	{
		if ((key in TL) && TL[key] == t)
			return true;
	}
	return false;
}

::AC_PH_Compat.applyTamedRestraint <- function( _actor )
{
	if (_actor == null || ::MSU.isNull(_actor))
		return;
	local item = null;
	try { item = _actor.m.Item; } catch (e) { return; }
	::AC_PH_Compat.syncTarnishedChampion(_actor,item);
	if (!::AC_PH_Compat.isRestrainedBeastPet(item))
		return;
	try
	{
		local skills = _actor.getSkills();
		if (skills != null && !skills.hasSkill("effects.ac_tamed_restraint"))
			skills.add(::new("scripts/skills/effects/ac_tamed_restraint_effect"));
	}
	catch (e)
	{
		::logError("mod_ac_ph_compat: 添加驯化制约效果失败: " + e);
	}
}

::AC_PH_Compat.isPetPermanentInjuryEnabled <- function()
{
	try
	{
		if (("AC" in ::getroottable()) && ::AC != null && ("Mod" in ::AC) && ::AC.Mod != null && ::AC.Mod.ModSettings != null)
		{
			local s = ::AC.Mod.ModSettings.getSetting("PetTamePermanentInjury");
			if (s != null)
				return s.getValue() == true;
		}
	}
	catch (e) {}
	return true;
}

::AC_PH_Compat.isPermanentInjuryScript <- function( _script )
{
	if (_script == null || typeof _script != "string")
		return false;
	return _script.find("scripts/skills/injury_permanent/") == 0;
}

::AC_PH_Compat.hasPermanentInjury <- function( _item )
{
	if (_item == null || !("m" in _item) || !("Quirks" in _item.m) || _item.m.Quirks == null)
		return false;
	foreach (q in _item.m.Quirks)
	{
		if (::AC_PH_Compat.isPermanentInjuryScript(q))
			return true;
	}
	return false;
}

// Store-bought dogs, alchemically crafted wolves, unique event wolf, and spellbook never receive taming permanent injuries.
::AC_PH_Compat.isExcludedInjuryPetType <- function( _type )
{
	if (_type == null)
		return true;
	local TL = ::Const.Companions.TypeList;
	foreach (key in [
		"Wardog", "WardogArmor", "WardogArmorHeavy",
		"Warhound", "WarhoundArmor", "WarhoundArmorHeavy",
		"Warwolf", "Dreadwolf", "NE_Ghost", "TomeReanimation"
	])
	{
		if ((key in TL) && TL[key] == _type)
			return true;
	}
	return false;
}

// Decoupled anatomical permanent-injury pools for living wild beast pets (12 vanilla + 12 flight/frontier).
// Never touches BGP.NecroPet.usesUndeadInjuryPool, so living beasts retain living-only injuries where anatomically valid.
::AC_PH_Compat.LivingAnatomy <- {};
::AC_PH_Compat.LivingAnatomyKeys <- {
	Direwolf = "quadruped",
	DirewolfFrenzied = "quadruped",
	Hyena = "quadruped",
	HyenaFrenzied = "quadruped",
	Spider = "spider",
	Snake = "serpent",
	Nacho = "biped",
	Alp = "biped",
	Unhold = "biped",
	UnholdArmor = "biped",
	Schrat = "schrat",
	Noodle = "drake",
	WildWyvern = "winged",
	WildWyvernYoung = "winged",
	WildGryphon = "winged",
	WildEagle = "winged",
	FrostEagle = "winged",
	BPAshVulture = "winged",
	WildGiantSpider = "spider",
	WildTundraMammoth = "quadruped",
	BarbarianTundraMammoth = "quadruped",
	WildRockUnhold = "biped",
	OrcRockUnhold = "biped",
	OrcBogUnhold = "biped"
};
::AC_PH_Compat.LivingInjuryPools <- {
	biped = [
		"injury.missing_nose",
		"injury.missing_eye",
		"injury.missing_ear",
		"injury.brain_damage",
		"injury.traumatized",
		"injury.broken_knee",
		"injury.weakened_heart",
		"injury.collapsed_lung_part",
		"injury.missing_finger",
		"injury.maimed_foot",
		"injury.broken_elbow_joint"
	],
	quadruped = [
		"injury.missing_nose",
		"injury.missing_eye",
		"injury.missing_ear",
		"injury.brain_damage",
		"injury.traumatized",
		"injury.broken_knee",
		"injury.weakened_heart",
		"injury.collapsed_lung_part",
		"injury.maimed_foot",
		"injury.broken_elbow_joint"
	],
	winged = [
		"injury.missing_eye",
		"injury.brain_damage",
		"injury.traumatized",
		"injury.broken_knee",
		"injury.weakened_heart",
		"injury.collapsed_lung_part",
		"injury.maimed_foot",
		"injury.broken_elbow_joint"
	],
	drake = [
		"injury.missing_eye",
		"injury.brain_damage",
		"injury.traumatized",
		"injury.broken_knee",
		"injury.weakened_heart",
		"injury.collapsed_lung_part",
		"injury.maimed_foot",
		"injury.broken_elbow_joint"
	],
	spider = [
		"injury.missing_eye",
		"injury.brain_damage",
		"injury.broken_knee",
		"injury.maimed_foot",
		"injury.broken_elbow_joint"
	],
	serpent = [
		"injury.missing_eye",
		"injury.brain_damage",
		"injury.traumatized",
		"injury.weakened_heart",
		"injury.collapsed_lung_part"
	],
	schrat = [
		"injury.broken_knee",
		"injury.broken_elbow_joint",
		"injury.maimed_foot"
	]
};

::AC_PH_Compat.getLivingAnatomyGroup <- function( _type )
{
	if (_type == null)
		return null;
	if ("LivingAnatomy" in ::AC_PH_Compat && _type in ::AC_PH_Compat.LivingAnatomy)
	{
		local g = ::AC_PH_Compat.LivingAnatomy[_type];
		if (g in ::AC_PH_Compat.LivingInjuryPools)
			return g;
	}
	try
	{
		if ("Companions" in ::Const && "TypeList" in ::Const.Companions)
		{
			local TL = ::Const.Companions.TypeList;
			foreach (key, groupName in ::AC_PH_Compat.LivingAnatomyKeys)
			{
				if ((key in TL) && TL[key] == _type)
					return groupName;
			}
		}
	}
	catch (e) {}
	return null;
}

::AC_PH_Compat.getValidLivingPermanentInjuries <- function( _type )
{
	local group = ::AC_PH_Compat.getLivingAnatomyGroup(_type);
	if (group == null || !(group in ::AC_PH_Compat.LivingInjuryPools))
		return null;
	local allowed = ::AC_PH_Compat.LivingInjuryPools[group];
	local out = [];
	foreach (pair in ::AC_PH_Compat.PermanentInjuries)
	{
		if (allowed.find(pair[0]) != null)
			out.push(pair);
	}
	return out.len() > 0 ? out : null;
}

::AC_PH_Compat.grantRandomPermanentInjury <- function( _item )
{
	if (!::AC_PH_Compat.isPetPermanentInjuryEnabled())
		return null;
	if (_item == null || !("getType" in _item))
		return null;
	local t = null;
	try { t = _item.getType(); } catch (e) { t = null; }
	if (::AC_PH_Compat.isExcludedInjuryPetType(t) || ::AC_PH_Compat.hasPermanentInjury(_item))
		return null;
	local list = ::AC_PH_Compat.PermanentInjuries;
	if (("BGP" in ::getroottable()) && ::BGP != null && ("NecroPet" in ::BGP) && ::BGP.NecroPet != null
		&& ("getValidPermanentInjuries" in ::BGP.NecroPet)
		&& ((("usesUndeadInjuryPool" in ::BGP.NecroPet) && ::BGP.NecroPet.usesUndeadInjuryPool(t))
			|| (("isOwnType" in ::BGP.NecroPet) && ::BGP.NecroPet.isOwnType(t))))
	{
		local filtered = ::BGP.NecroPet.getValidPermanentInjuries(_item);
		if (filtered != null && filtered.len() > 0)
			list = filtered;
	}
	else
	{
		local livingFiltered = ::AC_PH_Compat.getValidLivingPermanentInjuries(t);
		if (livingFiltered != null && livingFiltered.len() > 0)
			list = livingFiltered;
	}
	if (list == null || list.len() == 0)
		return null;
	local pick = list[::Math.rand(0, list.len() - 1)];
	local script = pick[1];
	if (_item.m.Quirks.find(script) == null)
		_item.m.Quirks.push(script);
	local name = pick[0];
	try
	{
		local inst = ::new(script);
		if ("getName" in inst)
			name = inst.getName();
		else if ("Name" in inst.m)
			name = inst.m.Name;
	}
	catch (e) {}
	return { ID = pick[0], Script = script, Name = name };
}

// Strip pre-filled BasicQuirks perks from any newly tamed pet (including tamed dogs/wolves),
// preserving only permanent injuries or champion markers; extra skills are learned later on level-up.
::AC_PH_Compat.stripTamedStartingQuirks <- function( _item )
{
	if (_item == null || !("m" in _item) || !("Quirks" in _item.m) || _item.m.Quirks == null)
		return;
	local kept = [];
	foreach (q in _item.m.Quirks)
	{
		if (::AC_PH_Compat.isPermanentInjuryScript(q)
			|| (typeof q == "string" && q.find("scripts/companions/quirks/ac_ph_champion") == 0))
		{
			kept.push(q);
		}
	}
	_item.m.Quirks = kept;
}

// ---------- 0.5 驯兽虚弱状态（与亡灵法师驯化亡灵一致：3 天全属性 -50%、行动点 -3，互不叠乘） ----------
::AC_PH_Compat.TamingBeastDays <- 3;

::AC_PH_Compat.applyTamingBeastDebuff <- function( _actor )
{
	if (_actor == null || ::MSU.isNull(_actor) || !_actor.isAlive() || _actor.isDying())
		return;
	try
	{
		local days = ::AC_PH_Compat.TamingBeastDays;
		local skills = _actor.getSkills();
		// Never double-stack with Necromancer's "驯化亡灵"; refresh its duration if already present.
		local undeadFx = skills.getSkillByID("effects.bgp_taming_undead");
		if (undeadFx != null)
		{
			local nextDays = ::Math.max(days, undeadFx.getDays());
			undeadFx.setDays(nextDays);
			skills.update();
			return;
		}
		_actor.getFlags().set("AC_TamingBeastDays", days);
		local fx = skills.getSkillByID("effects.ac_taming_beast");
		if (fx == null)
		{
			fx = ::new("scripts/skills/effects_world/ac_taming_beast_effect");
			skills.add(fx);
		}
		fx.setDays(days);
		skills.update();
		if (_actor.getHitpoints() > _actor.getHitpointsMax())
			_actor.setHitpoints(::Math.max(1, _actor.getHitpointsMax()));
		try
		{
			if (::Tactical.isActive() && _actor.getActionPoints() > _actor.getActionPointsMax())
				_actor.setActionPoints(::Math.max(0, _actor.getActionPointsMax()));
		}
		catch (e2)
		{
		}
		try
		{
			if (::Tactical.isActive() && !_actor.isHiddenToPlayer())
				::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_actor) + "陷入【驯化野兽】状态（持续 " + days + " 天）");
		}
		catch (e3)
		{
		}
	}
	catch (e)
	{
		::logError("mod_ac_ph_compat: 施加驯化野兽状态失败: " + e);
	}
};

// Restore active 3-day "驯化野兽" debuff from brother flags on save load.
::AC_PH_Compat.HooksMod.hook("scripts/entity/tactical/player", function(q)
{
	q.onDeserialize = @(__original) function( _in )
	{
		__original(_in);
		try
		{
			local days = this.getFlags().getAsInt("AC_TamingBeastDays");
			if (days > 0)
			{
				if (this.getSkills().hasSkill("effects.bgp_taming_undead"))
				{
					this.getFlags().set("AC_TamingBeastDays", 0);
				}
				else if (!this.getSkills().hasSkill("effects.ac_taming_beast"))
				{
					local fx = ::new("scripts/skills/effects_world/ac_taming_beast_effect");
					this.getSkills().add(fx);
					fx.setDays(days);
					this.getSkills().update();
				}
			}
		}
		catch (e)
		{
			::logError("mod_ac_ph_compat: 读档恢复驯化野兽状态失败: " + e);
		}
	};
});

// Card rewards belong to successful captures, including a direct stash delivery.
::AC_PH_Compat.HooksMod.hook("scripts/companions/player/companions_tame", function(q)
{
	q.getTooltip = @(__original) function()
	{
		local ret = __original();
		if (ret != null)
		{
			ret.push({
				id = 14,
				type = "text",
				icon = "ui/icons/warning.png",
				text = "驯服活兽后进入 " + ::MSU.Text.colorNegative("3") + " 天「驯化野兽」状态（全属性 " + ::MSU.Text.colorNegative("-50%") + "、行动点 " + ::MSU.Text.colorNegative("-3") + "）"
			});
		}
		return ret;
	};

});

::AC_PH_Compat.dropTameRewards <- function(key, targetName, _user, _targetTile)
{
		if (key.find("bp_") == 0 && _targetTile != null && ("black_pyramid_hasCard" in ::getroottable()))
		{
			try
			{
				local cardMap = {
					bp_spider = ["misc.spider_card", "scripts/items/misc/spider_card_item", [25, 60, 15]],
					bp_direwolf = ["misc.wolf_card", "scripts/items/misc/wolf_card_item", [25, 60, 15]],
					bp_serpent = ["misc.serpent_card", "scripts/items/misc/serpent_card_item", [20, 55, 25]],
					bp_lindwurm = ["misc.lindwurm_card", "scripts/items/misc/lindwurm_card_item", [20, 55, 25]],
					bp_ghoul = ["misc.nachzehrer_card", "scripts/items/misc/nachzehrer_card_item", [25, 60, 15]]
				};
				if (key in cardMap)
				{
					local info = cardMap[key];
					local hasCard = ::black_pyramid_hasCard(info[0]) || (key == "bp_ghoul" && ::black_pyramid_hasCard("misc.nachzehrer_old_card"));
					if (!hasCard)
					{
						::black_pyramid_markCardDropped(info[0]);
						local card = ::new(info[1]);
						card.m.BossName = targetName;
						card.drop(_targetTile);
					}
					if ("bp_makeBeastRing" in ::getroottable())
					{
						local ring = ::bp_makeBeastRing(_user, info[2]);
						if (ring != null)
							ring.drop(_targetTile);
					}
				}
			}
			catch (e) {}
		}
};

// ---------- 2. 恐惧战狼接入配件兄弟 ----------
// 配件兄弟的 accessory_foundation 已经把这个物品的方法整套换成宠物逻辑，
// 但它不认识恐惧战狼，种类一直是 null。这里在创建时补上种类。
::AC_PH_Compat.HooksMod.hook("scripts/items/accessory/ph_dreadwolf_item", function(q)
{
	q.create = @(__original) function()
	{
		__original();

		if ("Dreadwolf" in ::Const.Companions.TypeList)
			this.setType(::Const.Companions.TypeList.Dreadwolf);
	}
});

// ---------- 3. 制作恐惧战狼时继承原宠物 ----------
::AC_PH_Compat.isCompanionItem <- function( _item )
{
	if (_item == null)
		return false;

	try { return ::isKindOf(_item, "accessory") && _item.getType() != null && _item.getLevel() >= 1; }
	catch (e) { return false; }
}

// 把 _src 宠物的名字、等级、经验、成长属性、后天特质转到新做出来的恐惧战狼 _dst 上。
::AC_PH_Compat.transferCompanion <- function( _src, _dst )
{
	local lib = ::Const.Companions.Library;
	local oldDef = lib[_src.getType()];
	local newDef = lib[_dst.getType()];

	local attrs = {};
	foreach (key, value in newDef.BasicAttributes)
	{
		local growth = 0;
		if (key in _src.m.Attributes && key in oldDef.BasicAttributes)
			growth = _src.m.Attributes[key] - oldDef.BasicAttributes[key];

		attrs[key] <- value + growth;
	}
	_dst.m.Attributes = attrs;

	local quirks = [];
	foreach (quirk in newDef.BasicQuirks)
	{
		if (quirks.find(quirk) == null)
			quirks.push(quirk);
	}
	foreach (quirk in _src.m.Quirks)
	{
		// 原种类自带的特质不继承（例如战犬自带的开路先锋、铁额），后天学会的都保留
		if (oldDef.BasicQuirks.find(quirk) != null)
			continue;

		if (quirks.find(quirk) == null)
			quirks.push(quirk);
	}
	_dst.m.Quirks = quirks;

	_dst.m.Level = _src.m.Level;
	_dst.m.XP = _src.m.XP;
	_dst.m.Wounds = 0;
	_dst.m.Name = _src.m.Name;
	_dst.updateCompanion();
}

::AC_PH_Compat.HooksMod.hook("scripts/crafting/blueprint", function(q)
{
	q.craft = @(__original) function()
	{
		if (this.m.ID.find("blueprint.ph_dreadwolf_") != 0)
			return __original();

		local stash = ::World.Assets.getStash();
		local before = [];
		foreach (item in stash.getItems())
		{
			if (item != null)
				before.push(item);
		}

		local ret = __original();

		try
		{
			local after = stash.getItems();
			local src = null;
			local dst = null;

			foreach (item in before)
			{
				if (src == null && after.find(item) == null && ::AC_PH_Compat.isCompanionItem(item))
					src = item;
			}

			foreach (item in after)
			{
				if (dst == null && item != null && before.find(item) == null && ::isKindOf(item, "ph_dreadwolf_item"))
					dst = item;
			}

			if (src != null && dst != null && ::AC_PH_Compat.isCompanionItem(dst))
			{
				::AC_PH_Compat.transferCompanion(src, dst);
				::logInfo("mod_ac_ph_compat: 恐惧战狼继承了 " + src.m.Name + "（等级 " + dst.m.Level + "）");
			}
		}
		catch (e)
		{
			::logError("mod_ac_ph_compat: 恐惧战狼继承宠物数据失败: " + e);
		}

		return ret;
	}
});
