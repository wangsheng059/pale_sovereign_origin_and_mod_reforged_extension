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
	local defVal = ("DefaultStatPenaltyPct" in ::AC_PH_Compat) ? ::AC_PH_Compat.DefaultStatPenaltyPct : 15;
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
		&& ("isOwnType" in ::BGP.NecroPet) && ::BGP.NecroPet.isOwnType(t)
		&& ("getValidPermanentInjuries" in ::BGP.NecroPet))
	{
		local filtered = ::BGP.NecroPet.getValidPermanentInjuries(_item);
		if (filtered != null && filtered.len() > 0)
			list = filtered;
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

// ---------- 1. 驯服冠军与随机永久伤：给驯服得到的宠物加上冠军特质与 1 处随机永久伤 ----------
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
				text = "驯服成功后进入 " + ::MSU.Text.colorNegative("3") + " 天「驯化野兽」状态（全属性 " + ::MSU.Text.colorNegative("-50%") + "、行动点 " + ::MSU.Text.colorNegative("-3") + "）"
			});
		}
		return ret;
	};

	q.onUse = @(__original) function( _user, _targetTile )
	{
		local actor = this.getContainer().getActor();
		local target = _targetTile.getEntity();
		local key = null;
		local wasChamp = false;
		local targetName = "";
		local beforeAcc = null;
		local stashBefore = [];

		try { beforeAcc = actor.getItems().getItemAtSlot(::Const.ItemSlot.Accessory); } catch (e) { beforeAcc = null; }
		try
		{
			foreach (it in ::World.Assets.getStash().getItems())
			{
				if (it != null)
					stashBefore.push(it);
			}
		}
		catch (e) {}

		try
		{
			if (target != null)
			{
				key = ::AC_PH_Compat.getChampionKey(target);
				wasChamp = (key != null);
				if (!wasChamp)
				{
					try { if (target.m.IsMiniboss == true) wasChamp = true; } catch (eC0) {}
				}
				if (!wasChamp)
				{
					try { if ("isMiniboss" in target && target.isMiniboss()) wasChamp = true; } catch (eC1) {}
				}
				if (!wasChamp)
				{
					try
					{
						local fl = target.getFlags();
						if (fl != null && fl.has("PaleWasChampion") && fl.get("PaleWasChampion"))
							wasChamp = true;
					}
					catch (eC2) {}
				}
				targetName = target.getName();
			}
		}
		catch (e) { key = null; }

		local ret = __original(_user, _targetTile);

		// 驯服成功时配件兄弟会把目标标记为死亡并移出地图，同时把宠物装备到饰品栏（导师仓库模式则放进仓库）。
		local tamed = false;
		try { tamed = target != null && !target.isAlive(); } catch (e) { tamed = false; }

		if (!tamed)
			return ret;

		// Locate the newly created companion item (equipped slot first, then stash fallback for Mentor stash mode).
		local newPet = null;
		try
		{
			local acc = actor.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
			if (acc != null && acc != beforeAcc && ("getType" in acc) && acc.getType() != null)
				newPet = acc;
		}
		catch (e) {}
		if (newPet == null)
		{
			try
			{
				foreach (it in ::World.Assets.getStash().getItems())
				{
					if (it != null && stashBefore.find(it) == null && ("getType" in it) && it.getType() != null)
					{
						newPet = it;
						break;
					}
				}
			}
			catch (e) {}
		}

		if (newPet != null)
		{
			::AC_PH_Compat.stripTamedStartingQuirks(newPet);
			if (wasChamp && "PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Pets" in ::PaleSovereign.Mounts)
			{
				try { ::PaleSovereign.Mounts.Pets.setPetMetaField(newPet, "ch", "1"); } catch (eCh) {}
			}
			try
			{
				local inj = ::AC_PH_Compat.grantRandomPermanentInjury(newPet);
				if (inj != null && !actor.isHiddenToPlayer())
					::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor) + " 驯服的 " + newPet.m.Name + " 带有永久伤：" + ::MSU.Text.colorNegative(inj.Name));
			}
			catch (e)
			{
				::logError("mod_ac_ph_compat: 给驯服宠物添加永久伤失败: " + e);
			}
		}

		// Apply 3-day "驯化野兽" debuff for non-undead beast tames (undead tames use BGP.NecroPet.applyTamingUndeadDebuff).
		local isUndeadPet = false;
		try
		{
			if (newPet != null && ("BGP" in ::getroottable()) && ("NecroPet" in ::BGP) && ::BGP.NecroPet.isOwnType(newPet.getType()))
				isUndeadPet = true;
		}
		catch (e) {}
		if (!isUndeadPet)
			::AC_PH_Compat.applyTamingBeastDebuff(actor);

		if (key == null)
			return ret;

		try
		{
			if (newPet != null && newPet.getType() != null)
			{
				local script = ::AC_PH_Compat.getChampionQuirkScript(key);

				if (newPet.m.Quirks.find(script) == null)
					newPet.m.Quirks.push(script);

				::logInfo("mod_ac_ph_compat: 驯服冠军 " + key + "，已加上冠军特质");
			}
		}
		catch (e)
		{
			::logError("mod_ac_ph_compat: 给驯服的冠军加特质失败: " + e);
		}

		// Ensure taming a Black Pyramid boss beast also drops its unique trophy card and appraised boss ring onto the tile.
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

		return ret;
	}
});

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
