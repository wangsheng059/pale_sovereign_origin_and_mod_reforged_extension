// ---------- 0. 宠物永久伤辅助（驯服野兽 / 驯服亡灵 / 驱役亡灵共用） ----------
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

// ---------- 1. 驯服冠军与随机永久伤：给驯服得到的宠物加上冠军特质与 1 处随机永久伤 ----------
::AC_PH_Compat.HooksMod.hook("scripts/companions/player/companions_tame", function(q)
{
	q.onUse = @(__original) function( _user, _targetTile )
	{
		local actor = this.getContainer().getActor();
		local target = _targetTile.getEntity();
		local key = null;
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
