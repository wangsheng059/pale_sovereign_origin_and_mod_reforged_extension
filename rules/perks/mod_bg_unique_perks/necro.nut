// 1.4.0 死灵法师：尸体记录、复活、仆从、尸爆的公用逻辑
//
// 尸体记录：每个单位死亡时（actor.kill 前后 + 所有类的 generateCorpse），在尸体表里记下
//   BGP_Necro = { Script = 死者类路径, IsHuman = 是否人类（含战团成员）, MaxHP = 生前最大生命, Armor = 死亡瞬间头甲 + 身甲剩余耐久 }
// 复活：
//   人类尸体：沿用原版复活（尸体本身可复活时），变成原版僵尸。
//   野兽 / 亡灵 / 兽人 / 哥布林尸体：要有“死灵法术”，按 RaiseMap 在尸体格生成本 mod 单独的类
//   （scripts/entity/tactical/bgp_undead/）。有生前装备记录时按原装备脚本实例化无掉落镜像装备（保留具名词条、外观变体与残甲），
//   若掉落到地上的主/副手武器已被拾走则该栏位空手；无装备记录或纯野兽回退 assignRandomEquipment()。
//   原尸体身上掉落的战利品留在地上（格子的 Items），复活不碰它们；击杀经验在死亡时就已经给过，复活也不收回。
// 复活出来的单位都是战团的野兽阵营（PlayerAnimals，AI 控制），带 undead 旗标和“死灵仆从”效果。

::BGP.Necro <- {
	MinionEffect = "effects.bgp_necro_minion",
	WrapperDir = "scripts/entity/tactical/bgp_undead/",
	// 死者类路径 -> 复活后的类路径（由 1.4.0 生成的类文件对应，见 necro_raise_map.nut）
	RaiseMap = {},
	// 复活后的类路径 -> 类别（beast / undead / orc / goblin）
	WrapperCategory = {},
	DeathStash = {},
	ActiveRaise = null,
	CategoryNames = {
		beast = "野兽",
		undead = "亡灵",
		orc = "兽人",
		goblin = "地精"
	},
	// 心灵交融：只复制这些被动的防御 / 属性类特技
	MindMeldPerks = [
		"perk.colossus",
		"perk.steel_brow",
		"perk.nimble",
		"perk.rf_poise",
		"perk.hold_out",
		"perk.underdog",
		"perk.dodge",
		"perk.anticipation",
		"perk.nine_lives",
		"perk.stalwart",
		"perk.rf_survival_instinct"
	],
	ActiveIDs = [
		"actives.bgp_necro_raise",
		"actives.possess_undead",
		"actives.bgp_necro_infusion",
		"actives.bgp_corpse_explosion",
		"actives.bgp_necro_flesh_reforge",
		"actives.bgp_necro_curse_of_ages"
	],
	// 1.6.0 两个互斥的特技组：学了一组的独有特技后，另一组的独有特技锁定（死灵精通两组共用，不参与互斥）
	ChampionPerks = [
		"perk.bgp_necro_possess",
		"perk.bgp_necro_flesh_reforge",
		"perk.bgp_necro_mind_meld",
		"perk.bgp_necro_infusion",
		"perk.bgp_necro_undying_champion"
	],
	ScourgePerks = [
		"perk.bgp_necro_flesh_of_iron",
		"perk.bgp_necro_regeneration",
		"perk.bgp_necro_blood_sucking",	// 1.6.1 起不在天灾组里，留着让学过它的老角色仍算“天灾”
		"perk.bgp_necro_fly_swarm",
		"perk.bgp_necro_curse_of_ages",
		"perk.bgp_corpse_explosion"
	]
};

::BGP.Necro.addRaise <- function( _deadClass, _wrapperName, _category )
{
	local wrapper = ::BGP.Necro.WrapperDir + _wrapperName;
	local key = _deadClass.find("scripts/") == 0 ? _deadClass : ("scripts/entity/tactical/" + _deadClass);
	::BGP.Necro.RaiseMap[key] <- wrapper;
	// 复活出来的单位死后可以再复活成同一个类
	::BGP.Necro.RaiseMap[wrapper] <- wrapper;
	::BGP.Necro.WrapperCategory[wrapper] <- _category;
}

// ---------------------------------------------------------------------------
// 死灵精通：本组主动技能 -1 行动点、疲劳 -25%（四舍五入）
// ---------------------------------------------------------------------------
::BGP.Necro.hasMastery <- function( _skill )
{
	try { return _skill.getContainer().hasSkill("perk.bgp_necro_mastery"); } catch (e) { return false; }
	return false;
}

::BGP.Necro.applyCost <- function( _skill, _baseAP, _baseFatigue )
{
	if (::BGP.Necro.hasMastery(_skill))
	{
		_skill.m.ActionPointCost = ::Math.max(0, _baseAP - 1);
		_skill.m.FatigueCost = ::Math.floor(_baseFatigue * 0.75 + 0.5);
	}
	else
	{
		_skill.m.ActionPointCost = _baseAP;
		_skill.m.FatigueCost = _baseFatigue;
	}
}

// ---------------------------------------------------------------------------
// 尸体记录
// ---------------------------------------------------------------------------
::BGP.Necro.getArmorRemaining <- function( _actor )
{
	local total = 0;
	foreach (slot in [::Const.ItemSlot.Head, ::Const.ItemSlot.Body])
	{
		try
		{
			local piece = _actor.getItems().getItemAtSlot(slot);
			if (piece != null)
				total += ::Math.max(0, piece.getArmor());
		}
		catch (e)
		{
		}
	}
	return total;
}

::BGP.Necro.getPartArmorRemaining <- function( _actor, _slot, _bodyPart )
{
	try
	{
		local piece = _actor.getItems().getItemAtSlot(_slot);
		if (piece != null && typeof piece != "integer")
			return ::Math.max(0, ::Math.floor(piece.getArmor()));
	}
	catch (e)
	{
	}
	try
	{
		local b = _actor.getBaseProperties();
		if (b != null)
			return ::Math.max(0, ::Math.floor(b.Armor[_bodyPart]));
	}
	catch (e)
	{
	}
	return 0;
}

// Fields preserved when mirroring pre-death equipment onto spawn-mode resurrected units.
::BGP.Necro.MirrorItemFields <- [
	"Name",
	"RegularDamage",
	"RegularDamageMax",
	"ArmorDamageMult",
	"DirectDamageMult",
	"DirectDamageAdd",
	"ChanceToHitHead",
	"ShieldDamage",
	"AdditionalAccuracy",
	"FatigueOnSkillUse",
	"StaminaModifier",
	"MeleeDefense",
	"RangedDefense",
	"Initiative",
	"AmmoCost",
	"Vision"
];

::BGP.Necro.wrapRef <- function( _obj )
{
	if (_obj == null)
		return null;
	try
	{
		if ("MSU" in ::getroottable() && ::MSU != null && "asWeakTableRef" in ::MSU)
			return ::MSU.asWeakTableRef(_obj);
	}
	catch (e)
	{
	}
	try { return _obj.weakref(); } catch (e) {}
	return _obj;
}

::BGP.Necro.unwrapRef <- function( _ref )
{
	if (_ref == null)
		return null;
	try
	{
		if ("MSU" in ::getroottable() && ::MSU != null && "isNull" in ::MSU && ::MSU.isNull(_ref))
			return null;
	}
	catch (e)
	{
	}
	try
	{
		if (typeof _ref == "weakref")
			return _ref.ref();
	}
	catch (e)
	{
	}
	try
	{
		if ("get" in _ref && typeof _ref.get == "function")
			return _ref.get();
	}
	catch (e)
	{
	}
	return _ref;
}

::BGP.Necro.isSameItem <- function( _a, _b )
{
	if (_a == null || _b == null)
		return false;
	if (_a == _b)
		return true;
	try
	{
		if ("MSU" in ::getroottable() && ::MSU != null && "isEqual" in ::MSU)
			return ::MSU.isEqual(_a, _b);
	}
	catch (e)
	{
	}
	return false;
}

::BGP.Necro.snapshotEquippedItem <- function( _item )
{
	if (_item == null || typeof _item == "integer")
		return null;
	local script = "";
	try { script = ::IO.scriptFilenameByHash(_item.ClassNameHash); } catch (e) { script = ""; }
	if (script == null || script == "")
	{
		try { script = _item.m.Script; } catch (e) { script = ""; }
	}
	if (script == null || script == "")
		return null;

	try { if (_item.m.NoSoulInheritClone) return null; } catch (e) {}
	try { if (_item.isItemType(::Const.Items.ItemType.Legendary)) return null; } catch (e) {}
	local snap = {
		Script = script,
		Variant = null,
		ConditionMax = null,
		Condition = null,
		AmmoMax = null,
		Ammo = null,
		UpgradeScript = "",
		Fields = {},
		ItemRef = ::BGP.Necro.wrapRef(_item),
		DroppedOnTile = false,
		DropTileRef = null
	};
	try { snap.Variant = _item.m.Variant; } catch (e) {}
	try { snap.ConditionMax = _item.m.ConditionMax; } catch (e) {}
	try { snap.Condition = _item.m.Condition; } catch (e) {}
	try { snap.AmmoMax = _item.m.AmmoMax; } catch (e) {}
	try { snap.Ammo = _item.m.Ammo; } catch (e) {}
	try
	{
		local upg = _item.m.Upgrade;
		if (upg != null)
		{
			local us = ::IO.scriptFilenameByHash(upg.ClassNameHash);
			if (us != null && us != "")
				snap.UpgradeScript = us;
		}
	}
	catch (e)
	{
	}
	foreach (key in ::BGP.Necro.MirrorItemFields)
	{
		try
		{
			local val = _item.m[key];
			if (val != null)
				snap.Fields[key] <- val;
		}
		catch (e)
		{
		}
	}
	return snap;
}

::BGP.Necro.makeDeathInfo <- function( _actor )
{
	local info = {
		Script = "",
		IsHuman = false,
		MaxHP = 0,
		Armor = 0,
		HeadArmor = 0,
		BodyArmor = 0,
		WasChampion = false,
		BPChampion = false,
		BPVariant = null,
		DogVariant = null,
		BodyArmorScript = "",
		GhoulSize = 1,
		GhoulSkin = null,
		UnholdWrapper = null,
		GearRecorded = false,
		HasAnyGearItem = false,
		EquippedGear = null
	};
	try { info.Script = ::IO.scriptFilenameByHash(_actor.ClassNameHash); } catch (e) {}
	try { info.IsHuman = ::isKindOf(_actor, "human"); } catch (e) {}
	if ("PaleSovereign" in ::getroottable() && "isHumanBrother" in ::PaleSovereign && ::isKindOf(_actor,"player"))
	{
		info.IsHuman=::PaleSovereign.isHumanBrother(_actor);
		if (::PaleSovereign.isGoblinBrother(_actor))
			info.Script="scripts/entity/tactical/enemies/"+(_actor.getFlags().get("FH_GoblinBrother")=="goblin_poisoner"?"goblin_ambusher":"goblin_fighter");
	}
	try { info.MaxHP = _actor.getHitpointsMax(); } catch (e) {}
	info.Armor = ::BGP.Necro.getArmorRemaining(_actor);
	info.HeadArmor = ::BGP.Necro.getPartArmorRemaining(_actor, ::Const.ItemSlot.Head, ::Const.BodyPart.Head);
	info.BodyArmor = ::BGP.Necro.getPartArmorRemaining(_actor, ::Const.ItemSlot.Body, ::Const.BodyPart.Body);

	// Capture equipped and bag items before death drops loot onto the tile.
	try
	{
		local items = _actor.getItems();
		if (items != null)
		{
			local gear = {
				Mainhand = ::BGP.Necro.snapshotEquippedItem(items.getItemAtSlot(::Const.ItemSlot.Mainhand)),
				Offhand = ::BGP.Necro.snapshotEquippedItem(items.getItemAtSlot(::Const.ItemSlot.Offhand)),
				Head = ::BGP.Necro.snapshotEquippedItem(items.getItemAtSlot(::Const.ItemSlot.Head)),
				Body = ::BGP.Necro.snapshotEquippedItem(items.getItemAtSlot(::Const.ItemSlot.Body)),
				Ammo = ::BGP.Necro.snapshotEquippedItem(items.getItemAtSlot(::Const.ItemSlot.Ammo)),
				Bag = []
			};
			try
			{
				local bagItems = items.getAllItemsAtSlot(::Const.ItemSlot.Bag);
				if (bagItems != null)
				{
					foreach (bi in bagItems)
					{
						local snap = ::BGP.Necro.snapshotEquippedItem(bi);
						if (snap != null)
							gear.Bag.push(snap);
					}
				}
			}
			catch (eBag)
			{
			}
			info.EquippedGear = gear;
			info.GearRecorded = true;
			info.HasAnyGearItem = gear.Mainhand != null || gear.Offhand != null || gear.Head != null
				|| gear.Body != null || gear.Ammo != null || gear.Bag.len() > 0;
		}
	}
	catch (eGear)
	{
	}

	local rawBody = "";
	try
	{
		if (_actor.hasSprite("body") && _actor.getSprite("body").HasBrush)
		{
			local bn = _actor.getSprite("body").getBrush().Name;
			rawBody = bn.find("bgpu_") == 0 ? bn.slice(5) : bn;
		}
	}
	catch (e)
	{
		rawBody = "";
	}

	if (rawBody == "bust_ghoul_body_05" || rawBody == "bust_ghoul_body_06"
		|| _actor.getFlags().has("isChampionGhoul") || _actor.getFlags().has("bgp_ghoul_skin"))
		info.GhoulSkin = ::BGP.Necro.ghoulSkin(_actor);

	if (rawBody.find("bust_dog_01_body_0") == 0)
	{
		try { info.DogVariant = ::Math.max(1, ::Math.min(4, rawBody.slice(18).tointeger())); } catch (e) {}
	}
	else if (rawBody.find("bust_hound_0") == 0 && rawBody.find("_body") != null)
	{
		try { info.DogVariant = ::Math.max(1, ::Math.min(2, rawBody.slice(12, 13).tointeger())); } catch (e) {}
	}

	local hasBodyItem = false;
	try
	{
		local bodyPiece = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Body);
		if (bodyPiece != null && typeof bodyPiece != "integer")
		{
			hasBodyItem = true;
			local armScript = ::IO.scriptFilenameByHash(bodyPiece.ClassNameHash);
			if (armScript.find("scripts/items/armor/special/wardog_") == 0)
				info.BodyArmorScript = armScript;
		}
	}
	catch (e)
	{
	}

	if (info.Script == "scripts/companions/types/companions_nacho")
	{
		try { info.GhoulSize = ::Math.max(1, ::Math.min(3, _actor.m.Size)); } catch (e) { info.GhoulSize = 1; }
	}
	else if (info.Script == "scripts/companions/types/companions_unhold")
	{
		if (rawBody == "bust_unhold_body_01")
			info.UnholdWrapper = hasBodyItem ? "bgp_undead_unhold_frost_armored" : "bgp_undead_unhold_frost";
		else if (rawBody == "bust_unhold_body_03")
			info.UnholdWrapper = "bgp_undead_unhold_bog";
		else if (hasBodyItem)
			info.UnholdWrapper = "bgp_undead_unhold_armored";
	}

	// Detect Black Pyramid champion variants (and fallen dedicated champion wrappers/pets).
	// Read inherited Squirrel m-fields directly inside try blocks because `in _actor.m` is false on subclass instances.
	local flags = null;
	try { flags = _actor.getFlags(); } catch (e) { flags = null; }
	if (flags != null && flags.has("isChampionDirewolf"))
	{
		local cv = 0;
		try { cv = _actor.m.ChampionVariant; } catch (e) { cv = 0; }
		if (cv == 4 || cv == 5)
		{
			info.BPChampion = true;
			info.BPVariant = cv;
		}
	}
	if (!info.BPChampion)
	{
		try
		{
			local bv = _actor.m.BPChampionVariant;
			if (bv == 4 || bv == 5)
			{
				info.BPChampion = true;
				info.BPVariant = bv;
			}
		}
		catch (e)
		{
		}
	}
	if (!info.BPChampion && flags != null && flags.has("isChampionMummy_confirmed"))
	{
		local mh = "08";
		try
		{
			if (_actor.m.MummyHead != null)
				mh = _actor.m.MummyHead;
		}
		catch (e)
		{
		}
		info.BPChampion = true;
		info.BPVariant = mh;
	}
	if (!info.BPChampion)
	{
		try
		{
			local bmh = _actor.m.BPMummyHead;
			if (bmh != null && bmh != "")
			{
				info.BPChampion = true;
				info.BPVariant = bmh;
			}
		}
		catch (e)
		{
		}
	}
	if (!info.BPChampion)
	{
		if (rawBody == "bust_direwolf_04" || rawBody == "bp_direwolf_04")
		{
			info.BPChampion = true;
			info.BPVariant = 4;
		}
		else if (rawBody == "bust_direwolf_05" || rawBody == "bp_direwolf_05")
		{
			info.BPChampion = true;
			info.BPVariant = 5;
		}
	}
	local isChamp = info.BPChampion;
	if (!isChamp)
	{
		try { if (_actor.m.IsMiniboss == true) isChamp = true; } catch (eCh0) {}
	}
	if (!isChamp)
	{
		try { if ("isMiniboss" in _actor && _actor.isMiniboss()) isChamp = true; } catch (eCh1) {}
	}
	if (!isChamp && flags != null && flags.has("PaleWasChampion") && flags.get("PaleWasChampion"))
		isChamp = true;
	if (!isChamp && info.Script != "" && info.Script.find("_champion") != null)
		isChamp = true;
	info.WasChampion = isChamp;
	return info;
}

// actor.kill 之前：记下生前最大生命和护甲（死亡流程里装备可能先掉落）
::BGP.Necro.beforeKill <- function( _actor )
{
	if (!::BGP.isInBattle())
		return null;
	local info = ::BGP.Necro.makeDeathInfo(_actor);
	try { ::BGP.Necro.DeathStash[_actor.getID()] <- info; } catch (e) {}
	return info;
}

::BGP.Necro.annotate <- function( _corpse, _info )
{
	if (_corpse == null || _info == null)
		return;
	if ("BGP_Necro" in _corpse)
		return;
	_corpse.BGP_Necro <- _info;
}

// Record which pre-death items actually dropped onto the ground so raise() can detect looted weapons.
::BGP.Necro.markDroppedGearOnTile <- function( _info, _tile )
{
	if (_info == null || _tile == null || !("EquippedGear" in _info) || _info.EquippedGear == null)
		return;
	local tiles = [_tile];
	try
	{
		if (!_tile.IsCorpseSpawned)
		{
			for (local dir = 0; dir < 6; ++dir)
			{
				if (_tile.hasNextTile(dir))
				{
					local nt = _tile.getNextTile(dir);
					if (nt != null && nt.IsCorpseSpawned)
						tiles.push(nt);
				}
			}
		}
	}
	catch (e)
	{
	}

	local g = _info.EquippedGear;
	local entries = [];
	foreach (slotKey in ["Mainhand", "Offhand", "Head", "Body", "Ammo"])
	{
		if (slotKey in g && g[slotKey] != null)
			entries.push(g[slotKey]);
	}
	if ("Bag" in g && g.Bag != null)
	{
		foreach (bi in g.Bag)
		{
			if (bi != null)
				entries.push(bi);
		}
	}

	foreach (entry in entries)
	{
		local rawIt = ::BGP.Necro.unwrapRef(entry.ItemRef);
		if (rawIt == null)
			continue;
		local found = false;
		foreach (candTile in tiles)
		{
			try
			{
				if (candTile.Items == null)
					continue;
				foreach (ti in candTile.Items)
				{
					if (::BGP.Necro.isSameItem(ti, rawIt))
					{
						entry.DroppedOnTile = true;
						entry.DropTileRef = ::BGP.Necro.wrapRef(candTile);
						found = true;
						break;
					}
				}
			}
			catch (e)
			{
			}
			if (found)
				break;
		}
	}
}

// actor.kill 之后：尸体所在格（死者原来的格）还没记的话补上
::BGP.Necro.afterKill <- function( _actor, _tile, _info )
{
	try { delete ::BGP.Necro.DeathStash[_actor.getID()]; } catch (e) {}
	if (_tile == null || _info == null)
		return;
	::BGP.Necro.markDroppedGearOnTile(_info, _tile);
	try
	{
		if (_tile.IsCorpseSpawned)
		{
			local c = _tile.Properties.get("Corpse");
			::BGP.Necro.annotate(c, _info);
			if (c != null && (("WasChampion" in _info && _info.WasChampion) || ("BPChampion" in _info && _info.BPChampion)))
			{
				if ("PaleWasChampion" in c) c.PaleWasChampion = true;
				else c.PaleWasChampion <- true;
			}
		}
	}
	catch (e)
	{
	}
	try { ::BGP.Champion.onGuardAfterKill(_actor, _tile); } catch (e) { ::logError("mod_bg_unique_perks: 永恒禁卫阵亡后登记失败: " + e); }
}

// generateCorpse：优先用 kill 之前记下的数据
::BGP.Necro.onGenerateCorpse <- function( _actor, _corpse, _fatalityType = null, _tile = null )
{
	if (_corpse == null)
		return;
	if (_fatalityType == ::Const.FatalityType.Unconscious)
		_corpse.BGP_Unconscious <- true;
	local actorChamp = false;
	try { if (_actor != null && _actor.m.IsMiniboss == true) actorChamp = true; } catch (eAC0) {}
	if (!actorChamp) { try { if (_actor != null && "isMiniboss" in _actor && _actor.isMiniboss()) actorChamp = true; } catch (eAC1) {} }
	if (!actorChamp) { try { if (_actor != null && _actor.getFlags() != null && _actor.getFlags().has("PaleWasChampion") && _actor.getFlags().get("PaleWasChampion")) actorChamp = true; } catch (eAC2) {} }
	if (actorChamp)
	{
		if ("PaleWasChampion" in _corpse) _corpse.PaleWasChampion = true;
		else _corpse.PaleWasChampion <- true;
	}
	if ("BGP_Necro" in _corpse)
		return;
	local info = null;
	try
	{
		local id = _actor.getID();
		if (id in ::BGP.Necro.DeathStash)
			info = ::BGP.Necro.DeathStash[id];
	}
	catch (e)
	{
	}
	if (info == null)
		info = ::BGP.Necro.makeDeathInfo(_actor);
	if (info != null && (("WasChampion" in info && info.WasChampion) || ("BPChampion" in info && info.BPChampion)))
	{
		if ("PaleWasChampion" in _corpse) _corpse.PaleWasChampion = true;
		else _corpse.PaleWasChampion <- true;
	}
	::BGP.Necro.annotate(_corpse, info);
	// 1.6.0 永恒禁卫倒下时在残骸上记下主人和复活需要的东西（necro_champion.nut）
	try { ::BGP.Champion.tagGuardCorpse(_actor, _corpse, _tile); } catch (e) { ::logError("mod_bg_unique_perks: 永恒禁卫残骸记录失败: " + e); }
}

::BGP.Necro.getInfo <- function( _corpse )
{
	if (_corpse == null)
		return null;
	if ("BGP_Necro" in _corpse)
		return _corpse.BGP_Necro;
	return null;
}

::BGP.Necro.getCorpse <- function( _tile )
{
	try
	{
		if (_tile.IsCorpseSpawned)
			return _tile.Properties.get("Corpse");
	}
	catch (e)
	{
	}
	return null;
}

// 1.6.0 死灵法术并入背景：死灵法师背景能复活野兽 / 亡灵 / 兽人 / 地精
::BGP.Necro.canRaiseAll <- function( _user )
{
	try
	{
		if (_user.getSkills().hasSkill("background.bgp_necromancer"))
			return true;
	}
	catch (e)
	{
	}
	return false;
}

::BGP.Necro.isGuardCorpse <- function( _corpse )
{
	try { return _corpse != null && ("BGP_Guard" in _corpse); } catch (e) {}
	return false;
}

::BGP.Necro.isUnconsciousCorpse <- function( _corpse )
{
	try { return _corpse != null && ("BGP_Unconscious" in _corpse) && _corpse.BGP_Unconscious; } catch (e) {}
	return false;
}

::BGP.Necro.isConsecratedCorpse <- function( _corpse )
{
	try { return _corpse != null && ("PaleConsecratedCorpse" in _corpse) && _corpse.PaleConsecratedCorpse; } catch (e) {}
	return false;
}

// Sealed corpses remain on the field for ordinary corpse interactions and soul marks.
::BGP.Necro.blocksResurrection <- function( _corpse )
{
	if (_corpse == null || typeof _corpse != "table") return false;
	if (("FH_Reserved" in _corpse && _corpse.FH_Reserved) || ("PaleNoResurrection" in _corpse && _corpse.PaleNoResurrection) || ::BGP.Necro.isConsecratedCorpse(_corpse)) return true;
	local i = ::BGP.Necro.getInfo(_corpse);
	return i != null && "PaleNoResurrection" in i && i.PaleNoResurrection;
}

::BGP.Necro.hasBrokenPlayerCorpseItems <- function( _corpse )
{
	try
	{
		if (_corpse == null || _corpse.Type != "scripts/entity/tactical/enemies/zombie_player")
			return false;
		return !("Items" in _corpse) || _corpse.Items == null || !("transferTo" in _corpse.Items);
	}
	catch (e)
	{
		return true;
	}
}

// 原版 / 重铸“过几回合自己爬起来”的尸体：IsResurrectable 和 IsConsumable 同时被设为 false
// 排除倒地昏迷（Unconscious）的活人兄弟、无头尸以及缺少装备容器的 zombie_player 尸体，防止 onResurrect 触发 transferTo 报错
::BGP.Necro.isPendingResurrection <- function( _corpse )
{
	try
	{
		if (_corpse == null || ::BGP.Necro.isUnconsciousCorpse(_corpse) || ::BGP.Necro.blocksResurrection(_corpse))
			return false;
		if (("IsHeadAttached" in _corpse) && !_corpse.IsHeadAttached)
			return false;
		if (::BGP.Necro.hasBrokenPlayerCorpseItems(_corpse))
			return false;
		return !_corpse.IsResurrectable && !_corpse.IsConsumable && _corpse.Type != null && _corpse.Type != "";
	}
	catch (e)
	{
		return false;
	}
	return false;
}

// 返回 null 表示不能复活；否则 { Mode = "vanilla" / "spawn", Script, Category }
::BGP.Necro.getRaisePlan <- function( _user, _corpse )
{
	if (_corpse == null || ::BGP.Necro.isUnconsciousCorpse(_corpse) || ::BGP.Necro.blocksResurrection(_corpse))
		return null;
	// 1.6.5 即将自行爬起的尸体（僵尸等）也能复活：复活时取消它原本排好的自行复活（见 raise 和 necro_hooks.nut）
	// 1.6.0 永恒禁卫的残骸由“不灭勇士”在下一回合自动复活，不能被复活死者消耗
	if (::BGP.Necro.isGuardCorpse(_corpse))
		return null;

	local info = ::BGP.Necro.getInfo(_corpse);
	local isHuman = info != null ? info.IsHuman : false;

	if (info == null)
	{
		// 没有记录的尸体（例如本 mod 装上之前的）：只按原版规则当人类尸体处理
		try { isHuman = (_corpse.IsResurrectable || ::BGP.Necro.isPendingResurrection(_corpse)) && _corpse.Type != null && _corpse.Type.find("orc") == null; } catch (e) { isHuman = false; }
	}

	if (isHuman)
	{
		try
		{
			if (::BGP.Necro.hasBrokenPlayerCorpseItems(_corpse))
				return null;
			// 1.6.6 被僵尸感染、即将化为行尸爬起的人类尸体（IsResurrectable 被置为 false）也能复活
			if ((_corpse.IsResurrectable || ::BGP.Necro.isPendingResurrection(_corpse)) && _corpse.Type != null && _corpse.Type != "")
				return { Mode = "vanilla", Script = _corpse.Type, Category = "human" };
		}
		catch (e)
		{
		}
		return null;
	}

	if (info == null || !(info.Script in ::BGP.Necro.RaiseMap))
		return null;
	// Goblin Wolfriders split/double-corpse in vanilla onDeath; raising them is disabled.
	if (info.Script.find("goblin_wolfrider") != null)
		return null;
	if (!::BGP.Necro.canRaiseAll(_user))
		return null;

	local wrapper = ::BGP.Necro.RaiseMap[info.Script];
	if (("BPChampion" in info) && info.BPChampion)
	{
		if (info.Script.find("black_pyramid_direwolf_champion") != null || info.Script == "scripts/companions/types/companions_direwolf")
			wrapper = ::BGP.Necro.WrapperDir + "bgp_undead_bp_direwolf_champion";
		else if (info.Script.find("black_pyramid_mummy") != null)
			wrapper = ::BGP.Necro.WrapperDir + "bgp_undead_bp_mummy_champion";
	}
	else if (info.Script == "scripts/companions/types/companions_nacho" && ("GhoulSize" in info))
	{
		if (info.GhoulSize >= 3)
			wrapper = ::BGP.Necro.WrapperDir + "bgp_undead_ghoul_high";
		else if (info.GhoulSize == 2)
			wrapper = ::BGP.Necro.WrapperDir + "bgp_undead_ghoul_medium";
	}
	else if (("UnholdWrapper" in info) && info.UnholdWrapper != null)
	{
		wrapper = ::BGP.Necro.WrapperDir + info.UnholdWrapper;
	}
	return { Mode = "spawn", Script = wrapper, Category = ::BGP.Necro.WrapperCategory[wrapper] };
}

// 1.6.5 尸体被复活或引爆消耗后，取消它排好的自行复活（本 mod 的 resurrect 钩子；亡灵诅咒认 UC_Consumed）
::BGP.Necro.consumeCorpse <- function( _corpse )
{
	if (_corpse == null || typeof _corpse != "table")
		return;
	try { if ("BGP_Consumed" in _corpse) _corpse.BGP_Consumed = true; else _corpse.BGP_Consumed <- true; } catch (e) {}
	if (::BGP.Necro.isPendingResurrection(_corpse))
	{
		try { if ("UC_Consumed" in _corpse) _corpse.UC_Consumed = true; else _corpse.UC_Consumed <- true; } catch (e) {}
	}
}

// Defensive guard for `tactical_entity_manager.resurrect` / `onResurrect` (`IsCorpseSpawned` missing key when stacked-corpse `generateCorpse(null)` left `Tile == null` or corpse was overwritten)
::BGP.Necro.isValidResurrectCorpse <- function( _info, _force = false )
{
	if (_info == null || typeof _info != "table")
		return false;
	if (::BGP.Necro.blocksResurrection(_info))
		return false;
	if (("BGP_Consumed" in _info) && _info.BGP_Consumed)
		return false;
	if (("UC_Consumed" in _info) && _info.UC_Consumed)
		return false;
	if (!("Tile" in _info) || _info.Tile == null || ::MSU.isNull(_info.Tile))
		return false;
	try
	{
		if (!_info.Tile.IsCorpseSpawned)
			return false;
		if (!_info.Tile.Properties.has("Corpse"))
			return false;
		if (_force && ::BGP.Necro.blocksResurrection(_info.Tile.Properties.get("Corpse"))) return false;
		if (!_force && _info.Tile.Properties.get("Corpse") != _info)
			return false;
	}
	catch (e)
	{
		return false;
	}
	return true;
}

// Never invoke kill, loot or corpse generation for a partially initialized actor.
::BGP.Necro.discardIncomplete <- function( _e, _beforeRemove = null )
{
	if (_e == null || ::MSU.isNull(_e)) return true;
	try
	{
		if (_e.isPlacedOnMap() && ::Tactical.getNavigator().isTravelling(_e)) return false;
		if (_beforeRemove != null) _beforeRemove(_e);
		if (_e.isPlacedOnMap())
		{
			_e.m.IsDying = true;
			_e.m.IsAlive = false;
			_e.removeFromMap();
		}
		return ::MSU.isNull(_e) || !_e.isPlacedOnMap();
	}
	catch (err)
	{
		::logError("[BGP] Unable to discard incomplete actor: " + err);
		return false;
	}
}

::BGP.Necro.removeCorpse <- function( _tile )
{
	try { ::Tactical.Entities.removeCorpse(_tile); } catch (e) {}
	try { _tile.clear(::Const.Tactical.DetailFlag.Corpse); } catch (e) {}
	try { _tile.Properties.remove("Corpse"); } catch (e) {}
	try { _tile.Properties.remove("IsSpawningFlies"); } catch (e) {}
}

::BGP.Necro.copySocket <- function( _user, _e )
{
	try { _e.getSprite("socket").setBrush(_user.getSprite("socket").getBrush().Name); } catch (e) {}
}

::BGP.Necro.RaisePct <- 0.45;

// Preserve pre-death remaining armor on raised units (vanilla human resurrection keeps corpse items as-is;
// spawned non-human wrappers copy pre-death HeadArmor / BodyArmor before Flesh of Iron runs).
::BGP.Necro.applyRaisedArmorPct <- function( _e, _isSpawn, _corpse = null )
{
	if (_e == null || !_isSpawn)
		return;
	local info = ::BGP.Necro.getInfo(_corpse);
	if (info == null || !("HeadArmor" in info) || !("BodyArmor" in info))
		return;
	local b = null;
	try { b = _e.getBaseProperties(); } catch (err) { b = null; }
	foreach (pair in [
		[::Const.ItemSlot.Head, ::Const.BodyPart.Head, info.HeadArmor],
		[::Const.ItemSlot.Body, ::Const.BodyPart.Body, info.BodyArmor]
	])
	{
		try
		{
			local target = ::Math.max(0, pair[2]);
			local piece = _e.getItems().getItemAtSlot(pair[0]);
			if (piece != null && typeof piece != "integer" && piece.getArmorMax() > 0)
				piece.setArmor(::Math.min(piece.getArmorMax(), target));
			else if (piece == null && b != null && b.ArmorMax[pair[1]] > 0)
				b.Armor[pair[1]] = ::Math.min(b.ArmorMax[pair[1]], target);
		}
		catch (err)
		{
		}
	}
}

::BGP.Necro.applyRaisedHitpointsPct <- function( _e )
{
	if (_e == null)
		return;
	try
	{
		local hp = ::Math.max(1, ::Math.floor(_e.getHitpointsMax() * ::BGP.Necro.RaisePct));
		_e.setHitpoints(hp);
	}
	catch (err)
	{
	}
}

// Return true only when an item actually dropped onto the ground at death and is no longer there (picked up).
::BGP.Necro.isGroundGearPickedUp <- function( _entry, _raiseTile )
{
	if (_entry == null || !("DroppedOnTile" in _entry) || !_entry.DroppedOnTile)
		return false;
	local rawIt = ::BGP.Necro.unwrapRef(_entry.ItemRef);
	if (rawIt == null)
		return true;
	local checkTile = ::BGP.Necro.unwrapRef(_entry.DropTileRef);
	local tiles = [];
	if (checkTile != null)
		tiles.push(checkTile);
	if (_raiseTile != null && _raiseTile != checkTile)
		tiles.push(_raiseTile);
	foreach (t in tiles)
	{
		try
		{
			if (t.Items == null)
				continue;
			foreach (ti in t.Items)
			{
				if (::BGP.Necro.isSameItem(ti, rawIt))
					return false;
			}
		}
		catch (e)
		{
		}
	}
	return true;
}

// Instantiate a non-loot mirror of a pre-death item, restoring visual variant before stats and durability.
::BGP.Necro.instantiateMirrorItem <- function( _entry, _isArmorSlot = false )
{
	if (_entry == null || !("Script" in _entry) || _entry.Script == null || _entry.Script == "")
		return null;
	local item = null;
	try { item = ::new(_entry.Script); } catch (e) { return null; }
	if (item == null)
		return null;

	// Apply Variant and updateVariant() first so icon/brush updates never overwrite saved stats.
	if ("Variant" in _entry && _entry.Variant != null)
	{
		try { item.m.Variant = _entry.Variant; } catch (e) {}
		try { item.updateVariant(); } catch (e) {}
	}
	if (_isArmorSlot && ("UpgradeScript" in _entry) && _entry.UpgradeScript != null && _entry.UpgradeScript != "")
	{
		try
		{
			local upg = ::new(_entry.UpgradeScript);
			if (upg != null)
				item.setUpgrade(upg);
		}
		catch (e)
		{
		}
	}
	if ("Fields" in _entry && _entry.Fields != null)
	{
		foreach (key, val in _entry.Fields)
		{
			try { item.m[key] = val; } catch (e) {}
		}
	}
	if ("ConditionMax" in _entry && _entry.ConditionMax != null)
	{
		try { item.m.ConditionMax = _entry.ConditionMax; } catch (e) {}
	}
	if (!_isArmorSlot)
	{
		if ("Condition" in _entry && _entry.Condition != null && _entry.Condition > 0)
		{
			try { item.setCondition(::Math.min(item.getConditionMax(), _entry.Condition)); }
			catch (e) { try { item.m.Condition = _entry.Condition; } catch (e2) {} }
		}
		else
		{
			try { item.setCondition(item.getConditionMax()); } catch (e) {}
		}
	}
	else if ("Condition" in _entry && _entry.Condition != null)
	{
		try { item.setArmor(::Math.max(0, ::Math.min(item.getArmorMax(), _entry.Condition))); }
		catch (e) { try { item.m.Condition = ::Math.max(0, _entry.Condition); } catch (e2) {} }
	}
	if ("AmmoMax" in _entry && _entry.AmmoMax != null)
	{
		try { item.m.AmmoMax = _entry.AmmoMax; } catch (e) {}
	}
	if ("Ammo" in _entry && _entry.Ammo != null)
	{
		try { item.m.Ammo = _entry.Ammo; } catch (e) {}
	}
	try { item.m.IsDroppedAsLoot = false; } catch (e) {}
	return item;
}

// Equip mirrored pre-death gear on a spawn-mode resurrected entity; return false to fall back to assignRandomEquipment().
::BGP.Necro.applyRaisedGear <- function( _e, _info, _raiseTile, _category )
{
	if (_e == null || _info == null || !("GearRecorded" in _info) || !_info.GearRecorded || _info.EquippedGear == null)
		return false;
	if (_category == "beast" && !("HasAnyGearItem" in _info && _info.HasAnyGearItem))
		return false;

	local g = _info.EquippedGear;
	local items = null;
	try { items = _e.getItems(); } catch (e) { return false; }
	if (items == null)
		return false;

	local equippedAny = false;

	// Mirror Head/Body armor only if the slot is empty (avoids double-equipping wardog armor from applyRaisedLook).
	foreach (pair in [[g.Head, ::Const.ItemSlot.Head], [g.Body, ::Const.ItemSlot.Body]])
	{
		local existing = null;
		try { existing = items.getItemAtSlot(pair[1]); } catch (e) { existing = null; }
		if (existing != null && typeof existing != "integer")
		{
			equippedAny = true;
			continue;
		}
		if (pair[0] != null)
		{
			local armorIt = ::BGP.Necro.instantiateMirrorItem(pair[0], true);
			if (armorIt != null)
			{
				try
				{
					items.equip(armorIt);
					equippedAny = true;
				}
				catch (e)
				{
				}
			}
		}
	}

	// Mirror Mainhand weapon unless it dropped onto the ground and was picked up before resurrection.
	if (g.Mainhand != null && !::BGP.Necro.isGroundGearPickedUp(g.Mainhand, _raiseTile))
	{
		local mhIt = ::BGP.Necro.instantiateMirrorItem(g.Mainhand, false);
		if (mhIt != null)
		{
			try
			{
				items.equip(mhIt);
				equippedAny = true;
			}
			catch (e)
			{
			}
		}
	}

	// Mirror Offhand item unless blocked by a two-handed Mainhand or picked up from the ground.
	if (g.Offhand != null && !::BGP.Necro.isGroundGearPickedUp(g.Offhand, _raiseTile))
	{
		local offBlocked = false;
		try
		{
			local curMh = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
			if (curMh != null && curMh.getBlockedSlotType() == ::Const.ItemSlot.Offhand)
				offBlocked = true;
		}
		catch (e)
		{
		}
		if (!offBlocked)
		{
			local ohIt = ::BGP.Necro.instantiateMirrorItem(g.Offhand, false);
			if (ohIt != null)
			{
				try
				{
					items.equip(ohIt);
					equippedAny = true;
				}
				catch (e)
				{
				}
			}
		}
	}

	// Mirror Ammo and Bag items unless picked up from the ground.
	if (g.Ammo != null && !::BGP.Necro.isGroundGearPickedUp(g.Ammo, _raiseTile))
	{
		local ammoIt = ::BGP.Necro.instantiateMirrorItem(g.Ammo, false);
		if (ammoIt != null)
		{
			try
			{
				items.equip(ammoIt);
				equippedAny = true;
			}
			catch (e)
			{
			}
		}
	}
	if ("Bag" in g && g.Bag != null)
	{
		foreach (bEntry in g.Bag)
		{
			if (bEntry == null || ::BGP.Necro.isGroundGearPickedUp(bEntry, _raiseTile))
				continue;
			local bagIt = ::BGP.Necro.instantiateMirrorItem(bEntry, false);
			if (bagIt != null)
			{
				try
				{
					items.addToBag(bagIt);
					equippedAny = true;
				}
				catch (e)
				{
				}
			}
		}
	}

	if (_category == "beast" && !equippedAny)
		return false;
	return true;
}

// 复活一具尸体，成功返回新单位
::BGP.Necro.raise <- function( _user, _tile )
{
	local corpse = ::BGP.Necro.getCorpse(_tile);
	local plan = ::BGP.Necro.getRaisePlan(_user, corpse);
	if (plan == null)
		return null;

	local isPaleShot = ("PaleShot" in corpse) && corpse.PaleShot;
	local wasChampCorpse = ("PaleWasChampion" in corpse) && corpse.PaleWasChampion;
	local preRaiseInfo = ::BGP.Necro.getInfo(corpse);
	if (!wasChampCorpse && preRaiseInfo != null && (("WasChampion" in preRaiseInfo && preRaiseInfo.WasChampion) || ("BPChampion" in preRaiseInfo && preRaiseInfo.BPChampion)))
		wasChampCorpse = true;
	local e = null;
	local isSpawn = plan.Mode != "vanilla";
	local tx = ::BGP.Necro.ActiveRaise;
	if (tx != null && tx.Corpse != corpse) tx = null;
	if (!isSpawn)
	{
		if (::BGP.Necro.hasBrokenPlayerCorpseItems(corpse))
			return null;
		if (!("Tile" in corpse) || corpse.Tile == null)
			corpse.Tile = _tile;
		if (tx != null) tx.Gear = tx.SaveGear(_tile, corpse);
		corpse.Faction = ::Const.Faction.PlayerAnimals;
		e = ::Tactical.Entities.onResurrect(corpse, true);
		if (tx != null)
		{
			if (e != null) tx.Unit = e;
			if (tx.FailAfterSpawn) return null;
		}
		if (e == null)
			return null;
		::BGP.Necro.consumeCorpse(corpse);
		try { e.setFaction(::Const.Faction.PlayerAnimals); } catch (err) {}
	}
	else
	{
		local x = _tile.Coords.X;
		local y = _tile.Coords.Y;
		::BGP.Necro.consumeCorpse(corpse);
		::BGP.Necro.removeCorpse(_tile);
		e = ::Tactical.spawnEntity(plan.Script, x, y);
		if (tx != null)
		{
			if (e != null) tx.Unit = e;
			if (tx.FailAfterSpawn) return null;
		}
		if (e == null)
			return null;
		local bpInfo = ::BGP.Necro.getInfo(corpse);
		if (bpInfo != null && ("BPVariant" in bpInfo) && bpInfo.BPVariant != null)
		{
			try { e.applyBPChampionLook(bpInfo.BPVariant); } catch (err) {}
		}
		if (bpInfo != null)
		{
			try { e.applyRaisedLook(bpInfo); } catch (err) {}
		}
		try { e.setFaction(::Const.Faction.PlayerAnimals); } catch (err) {}
		// Use mirrored pre-death gear when recorded; fall back to assignRandomEquipment() only for unrecorded corpses or pure beasts.
		if (!::BGP.Necro.applyRaisedGear(e, bpInfo, _tile, plan.Category))
		{
			try { e.assignRandomEquipment(); } catch (err) {}
		}
		if (bpInfo == null || !("GhoulSkin" in bpInfo) || !::BGP.Necro.applyGhoulSkin(e, bpInfo.GhoulSkin))
			::BGP.Necro.applyBoundArt(e, true);
		try { e.onFactionChanged(); } catch (err) {}
		// 新生成的装备不掉落（死亡时不进战利品，战斗结束时复活类的 onBeforeCombatResult 也不放出来）
		::BGP.Necro.markGearNoLoot(e);
		try { e.m.Name = e.m.BGP_MinionName; } catch (err) {}
		try { e.riseFromGround(); } catch (err) {}
		try { e.getSkills().update(); } catch (err) {}
	}

	if (!isPaleShot)
		::BGP.Necro.applyRaisedArmorPct(e, isSpawn, corpse);
	::BGP.Necro.copySocket(_user, e);
	::BGP.Necro.markMinion(_user, e);
	if (wasChampCorpse)
	{
		try { e.getFlags().set("PaleWasChampion", true); } catch (errCh) {}
	}
	try { e.getSkills().update(); } catch (err) {}
	if (isPaleShot)
	{
		try { e.setHitpoints(e.getHitpointsMax()); } catch (err) {}
	}
	else
	{
		::BGP.Necro.applyRaisedHitpointsPct(e);
	}
	try { e.updateVisibilityForFaction(); } catch (err) {}
	try { e.setDirty(true); } catch (err) {}
	if (tx != null) tx.Ready = true;
	return e;
}

// ---------------------------------------------------------------------------
// 1.6.1 腐毒蝇群
// ---------------------------------------------------------------------------
::BGP.Necro.FlySwarmPerk <- "perk.bgp_necro_fly_swarm";
::BGP.Necro.FlySwarmEffect <- "effects.bgp_fly_swarm";

// 召唤亡灵 = 主人有腐毒蝇群的死灵仆从（含死灵宠物、永恒禁卫）
::BGP.Necro.isFlySwarmMinion <- function( _e )
{
	try
	{
		if (!_e.isAlive() || _e.isDying())
			return false;
		local m = ::BGP.Necro.getMaster(_e);
		return m != null && m.isAlive() && m.getSkills().hasSkill(::BGP.Necro.FlySwarmPerk);
	}
	catch (e)
	{
	}
	return false;
}

::BGP.Necro.forEachActor <- function( _f )
{
	foreach (faction in ::Tactical.Entities.getAllInstances())
	{
		foreach (a in faction)
		{
			if (a != null && a.isAlive())
				_f(a);
		}
	}
}

// 给场上所有和死灵法师敌对的活体（没有 undead 旗标）单位挂上效果
::BGP.Necro.spreadFlySwarm <- function( _necro )
{
	::BGP.Necro.forEachActor(function( _a )
	{
		try
		{
			if (_a.isAlliedWith(_necro) || _a.getFlags().has("undead"))
				return;
			if (!_a.getSkills().hasSkill(::BGP.Necro.FlySwarmEffect))
				_a.getSkills().add(::new("scripts/skills/effects/bgp_fly_swarm_effect"));
		}
		catch (e)
		{
		}
	});
}

// 召唤亡灵移动 / 倒下后，让带效果的单位重新计算相邻数量
::BGP.Necro.refreshFlySwarm <- function()
{
	::BGP.Necro.forEachActor(function( _a )
	{
		try
		{
			if (_a.getSkills().hasSkill(::BGP.Necro.FlySwarmEffect))
				_a.getSkills().update();
		}
		catch (e)
		{
		}
	});
}

::BGP.Necro.markGearNoLoot <- function( _e )
{
	try
	{
		foreach (item in _e.getItems().getAllItems())
			item.m.IsDroppedAsLoot = false;
	}
	catch (err)
	{
	}
}

// 给复活的单位挂上“死灵仆从”效果；不死再生、钢铁之躯、嗜血者、心灵交融按复活时主人的特技生效
::BGP.Necro.markMinion <- function( _user, _e )
{
	try
	{
		if (!_e.getFlags().has("undead"))
			_e.getFlags().add("undead");
		if (!_e.getFlags().has("bgp_necro_minion"))
			_e.getFlags().add("bgp_necro_minion");
		local fx = _e.getSkills().getSkillByID(::BGP.Necro.MinionEffect);
		if (fx == null)
		{
			fx = ::new("scripts/skills/effects/bgp_necro_minion_effect");
			_e.getSkills().add(fx);
		}
		fx.setMaster(_user);
		// 1.6.7 仆从造成的伤害记到主人名下（配件兄弟×潘多拉补丁的 xp_share.nut 认这个旗标），
		// 重铸按伤害比例分经验时，主人拿出手者那 20%
		try { _e.getFlags().set("AC_PH_OwnerID", _user.getID()); } catch (err) {}
	}
	catch (e)
	{
		::logError("mod_bg_unique_perks: 死灵仆从标记失败: " + e);
	}
	::BGP.Necro.applyZombieFear(_e, _user);
	::BGP.Necro.addBannerEffect(_e);
}

// A coffin restores its earned perks before markMinion. Neither this pass nor a
// later resurrection may replace them with the temporary minion's free perks.
::BGP.Necro.isCapturedPet <- function(a)
{
    if (a==null || ::MSU.isNull(a) || a.ClassName.find("bgp_pet_")!=0) return false;
    local it=a.m.Item;
    return it==null || ::MSU.isNull(it) || !::BGP.NecroPet.isExcludedRestraintPet(it);
};

// Raised / friendly zombies use a fixed default Bravery of 80.
::BGP.Necro.ZombieFearBravery <- 80;
::BGP.Necro.isZombieKind <- function( _e )
{
	try { if (::isKindOf(_e, "zombie")) return true; } catch (e) {}
	try { return _e.ClassName.tolower().find("zombie") != null; } catch (e) {}
	return false;
}

::BGP.Necro.applyZombieFear <- function( _e, _user = null )
{
	try
	{
		if (_e == null || !::BGP.Necro.isZombieKind(_e) || ::BGP.Necro.isCapturedPet(_e))
			return;
		local skills = _e.getSkills();
		local changed = false;
		if (skills.hasSkill("perk.overwhelm"))
		{
			skills.removeByID("perk.overwhelm");
			changed = true;
		}
		if (!skills.hasSkill("perk.fearsome"))
		{
			skills.add(::new("scripts/skills/perks/perk_fearsome"));
			changed = true;
		}
		local b = _e.getBaseProperties();
		if (b.Bravery != ::BGP.Necro.ZombieFearBravery)
		{
			b.Bravery = ::BGP.Necro.ZombieFearBravery;
			changed = true;
		}
		if (changed)
			skills.update();
	}
	catch (e)
	{
		::logError("mod_bg_unique_perks: 僵尸换恐惧失败: " + e);
	}
}

// 1.6.9 战旗光环：原版“为了战团！”只看与自己同一阵营的掌旗者，复活 / 召唤的仆从（PlayerAnimals）拿不到；
// 仆从身上补挂这个效果，具体加成由 necro_hooks.nut 里的 battle_standard_effect 钩子补算
::BGP.Necro.addBannerEffect <- function( _e )
{
	try
	{
		if (!_e.getSkills().hasSkill("effects.battle_standard"))
			_e.getSkills().add(::new("scripts/skills/effects/battle_standard_effect"));
	}
	catch (err)
	{
	}
}

// 4 格内我方掌旗者（玩家或玩家宠物阵营）给的决心：掌旗者决心的 10%，加完不超过掌旗者的决心（同原版说明）
::BGP.Necro.bannerBraveryBonus <- function( _actor, _currentBravery )
{
	if (!::Tactical.isActive() || !_actor.isPlacedOnMap())
		return 0;
	local faction = _actor.getFaction();
	if (faction != ::Const.Faction.Player && faction != ::Const.Faction.PlayerAnimals)
		return 0;
	local myTile = _actor.getTile();
	local best = 0;
	foreach (f in [::Const.Faction.Player, ::Const.Faction.PlayerAnimals])
		foreach (ally in ::Tactical.Entities.getInstancesOfFaction(f))
		{
			if (ally.getID() == _actor.getID() || !ally.isPlacedOnMap() || !ally.isAlive() || ally.getTile().getDistanceTo(myTile) > 4)
				continue;
			local weapon = ally.getMainhandItem();
			if (weapon == null || !::isKindOf(weapon, "player_banner"))
				continue;
			local bearer = ally.getCurrentProperties().getBravery();
			local bonus = ::Math.min(::Math.floor(bearer * 0.1), ::Math.max(0, bearer - _currentBravery));
			if (bonus > best)
				best = bonus;
		}
	return best;
}

// 复活的仆从击杀时，主人的出手经验是否已经由伤害归属给了（xp_share.nut 存在时为 true）
::BGP.Necro.isMinionDamageShared <- function()
{
	return "AC_PH_Compat" in ::getroottable() && "moveDamageToOwner" in ::AC_PH_Compat && "Reforged" in ::getroottable();
}

::BGP.Necro.getMaster <- function( _e )
{
	try
	{
		local fx = _e.getSkills().getSkillByID(::BGP.Necro.MinionEffect);
		if (fx != null)
			return fx.getMaster();
	}
	catch (e)
	{
	}
	return null;
}

// 护甲恢复：头甲、身甲各按自身上限的比例恢复
::BGP.Necro.restoreArmorPct <- function( _actor, _pct )
{
	local restored = false;
	foreach (slot in [::Const.ItemSlot.Head, ::Const.ItemSlot.Body])
	{
		try
		{
			local piece = _actor.getItems().getItemAtSlot(slot);
			if (piece == null)
				continue;
			local armor = piece.getArmor();
			local armorMax = piece.getArmorMax();
			if (armor >= armorMax)
				continue;
			piece.setArmor(::Math.min(armorMax, armor + armorMax * _pct));
			restored = true;
		}
		catch (e)
		{
		}
	}
	if (restored)
	{
		try { _actor.getSkills().update(); } catch (e) {}
		try { _actor.setDirty(true); } catch (e) {}
	}
	return restored;
}

// 固定数值护甲恢复（优先恢复临时/基础护甲至上限，剩余点数恢复受损装备护甲至上限）
::BGP.Necro.restoreFlatArmor <- function( _actor, _amount )
{
	if (_actor == null || _amount <= 0)
		return false;
	local restored = false;
	local parts = [
		{ Slot = ::Const.ItemSlot.Head, BodyPart = ::Const.BodyPart.Head },
		{ Slot = ::Const.ItemSlot.Body, BodyPart = ::Const.BodyPart.Body }
	];
	foreach (part in parts)
	{
		try
		{
			local rem = _amount;
			local b = _actor.getBaseProperties();
			if (b.Armor[part.BodyPart] < b.ArmorMax[part.BodyPart])
			{
				local gain = ::Math.min(rem, b.ArmorMax[part.BodyPart] - b.Armor[part.BodyPart]);
				if (gain > 0)
				{
					b.Armor[part.BodyPart] += gain;
					rem -= gain;
					restored = true;
				}
			}
			if (rem > 0)
			{
				local piece = _actor.getItems().getItemAtSlot(part.Slot);
				if (piece != null && typeof piece != "integer" && piece.getArmor() < piece.getArmorMax())
				{
					local gain = ::Math.min(rem, piece.getArmorMax() - piece.getArmor());
					if (gain > 0)
					{
						piece.setArmor(piece.getArmor() + gain);
						restored = true;
					}
				}
			}
		}
		catch (e)
		{
		}
	}
	if (restored)
	{
		try { _actor.getSkills().update(); } catch (e) {}
		try { _actor.setDirty(true); } catch (e) {}
	}
	return restored;
}

// Flesh of Iron: grant flat temporary natural armor (20 + floor(W/4)) to both Head and Body on all raised units & undead pets
// (including 0-armor Corpse Shot zombies; absorbed before equipped armor and cleared after battle).
::BGP.Necro.applyFleshOfIron <- function( _actor, _flatArmor, _unused = false )
{
	local bonus = ::Math.max(0, ::Math.floor(_flatArmor));
	local tempAdded = { Head = 0, Body = 0 };
	if (_actor == null || bonus <= 0)
		return tempAdded;
	local changed = false;
	local parts = [
		{ BodyPart = ::Const.BodyPart.Head, Key = "Head" },
		{ BodyPart = ::Const.BodyPart.Body, Key = "Body" }
	];
	foreach (part in parts)
	{
		try
		{
			local b = _actor.getBaseProperties();
			b.Armor[part.BodyPart] += bonus;
			b.ArmorMax[part.BodyPart] += bonus;
			tempAdded[part.Key] = bonus;
			changed = true;
		}
		catch (e)
		{
		}
	}
	if (changed)
	{
		try { _actor.getSkills().update(); } catch (e) {}
		try { _actor.setDirty(true); } catch (e) {}
	}
	return tempAdded;
}

// 复活类（bgp_undead_*）的 create / onInit 里调用
::BGP.Necro.onMinionCreate <- function( _e )
{
	try
	{
		if (!_e.getFlags().has("undead"))
			_e.getFlags().add("undead");
		if (!_e.getFlags().has("bgp_necro_minion"))
			_e.getFlags().add("bgp_necro_minion");
	}
	catch (e)
	{
	}
	try { _e.m.Name = _e.m.BGP_MinionName; } catch (e) {}
}

::BGP.Necro.onMinionInit <- function( _e )
{
	::BGP.Necro.applyBoundArt(_e);
	try { _e.m.Name = _e.m.BGP_MinionName; } catch (e) {}
	try
	{
		local b = _e.m.BaseProperties;
		b.IsImmuneToBleeding = true;
		b.IsImmuneToPoison = true;
		b.IsAffectedByNight = false;
		b.IsAffectedByInjuries = false;
		_e.m.CurrentProperties = clone b;
	}
	catch (e)
	{
	}
	try { _e.m.MoraleState = ::Const.MoraleState.Ignore; } catch (e) {}
	try { _e.m.XP = 0; } catch (e) {}
}

// ---------------------------------------------------------------------------
// 仆从击杀：经验和击杀数算给死灵法师（只给击杀者那一份，不触发他的击杀类特技）
// ---------------------------------------------------------------------------
::BGP.Necro.onMinionKill <- function( _master, _killer, _victim )
{
	try
	{
		if (_killer == null || _victim == null || _master == null)
			return;
		if (!_master.isAlive() || _master.isDying())
			return;
		local m = ::BGP.Necro.getMaster(_killer);
		if (m == null || m.getID() != _master.getID())
			return;
		// 1.6.0 死灵宠物也挂仆从效果，但它们的击杀经验按配件兄弟宠物的方式分（NecroPet.onKill），这里不再给
		local isPet = false;
		try { isPet = _killer.m.Item != null; } catch (e) { isPet = false; }
		if (isPet)
			return;
		if (_victim.isAlliedWith(_master))
			return;
		// 1.6.7 装了重铸和 xp_share 时，出手经验已按仆从造成的伤害比例记给主人，这里不再重复给
		if (!::BGP.Necro.isMinionDamageShared())
		{
			local xp = ::Math.floor(_victim.getXPValue() * ::Const.XP.XPForKillerPct);
			if (xp > 0)
				_master.addXP(xp);
		}
		try { _master.m.LifetimeStats.Kills += 1; } catch (e) {}
		try { _master.m.CombatStats.Kills += 1; } catch (e) {}
	}
	catch (e)
	{
		::logError("mod_bg_unique_perks: 死灵仆从击杀经验失败: " + e);
	}
}

// ---------------------------------------------------------------------------
// 尸爆
// ---------------------------------------------------------------------------
::BGP.Necro.spawnBloodbath <- function( _tile )
{
	try
	{
		for (local i = 0; i != ::Const.CorpsePart.len(); i++)
			_tile.spawnDetail(::Const.CorpsePart[i]);
	}
	catch (e)
	{
	}
	try
	{
		local decals = ::Const.BloodDecals[::Const.BloodType.Red];
		for (local i = 0; i != 6; i++)
		{
			if (!_tile.hasNextTile(i))
				continue;
			local next = _tile.getNextTile(i);
			for (local n = ::Math.rand(0, 2); n != 0; n--)
				next.spawnDetail(decals[::Math.rand(0, decals.len() - 1)]);
		}
	}
	catch (e)
	{
	}
}

::BGP.Necro.applyBlast <- function( _user, _skill, _target, _damage, _armorMult, _injuriesBody, _injuriesHead, _damageType )
{
	if (_damage <= 0)
		return;
	if (!_target.isAlive() || _target.isDying())
		return;
	local hitInfo = clone ::Const.Tactical.HitInfo;
	local head = ::Math.rand(1, 100) <= 25;
	hitInfo.DamageRegular = _damage;
	hitInfo.DamageArmor = _damage * _armorMult;
	hitInfo.DamageDirect = 0.0;
	hitInfo.BodyPart = head ? ::Const.BodyPart.Head : ::Const.BodyPart.Body;
	hitInfo.BodyDamageMult = 1.0;
	hitInfo.FatalityChanceMult = 1.0;
	hitInfo.Injuries = head ? _injuriesHead : _injuriesBody;
	try { hitInfo.DamageType = _damageType; } catch (e) {}
	try { hitInfo.Tile = _target.getTile(); } catch (e) {}
	_target.onDamageReceived(_user, _skill, hitInfo);
}

// 1.6.2 决心加成：W = 死灵法师当前决心 − WillOffset（1.6.3 起 20；1.6.2 不减）。决心含装备、光环，取整；W 最低 0
//   主动技能在施放时取值；不死再生每回合取主人当前值（主人不在场时用复活时记下的值）；
//   钢铁之躯在复活时取值；岁月诅咒在施放时记进效果。
::BGP.Necro.WillOffset <- 20;

// 当前决心（含装备、光环，取整）
::BGP.Necro.getResolve <- function( _actor )
{
	if (_actor == null)
		return 0;
	local w = 0;
	try
	{
		w = _actor.getCurrentProperties().getBravery();
	}
	catch (e)
	{
		try
		{
			local p = _actor.getCurrentProperties();
			w = p.Bravery * p.BraveryMult;
		}
		catch (e2)
		{
			w = 0;
		}
	}
	return ::Math.max(0, ::Math.floor(w));
}

::BGP.Necro.getWill <- function( _actor )
{
	return ::Math.max(0, ::BGP.Necro.getResolve(_actor) - ::BGP.Necro.WillOffset);
}

::BGP.Necro.WillScale <- {
	// 支配亡灵：受到伤害 -(W/4 - 5)%，0~30%（返回百分数）；近战技能 +W/5
	PossessReduction = function( _w ) { return ::Math.minf(15.0, ::Math.maxf(0.0, _w / 4.0 - 5.0)); },
	PossessMeleeSkill = function( _w ) { return ::Math.floor(_w / 5.0); },
	// 血肉重铸 骨刺外甲：骨甲 40 + W/2，反伤 5 + W/4
	BoneArmor = function( _w ) { return 40 + ::Math.floor(_w / 2.0); },
	BoneThorns = function( _w ) { return 5 + ::Math.floor(_w / 4.0); },
	// 死灵灌注：回 10 + W/4 生命、减 10 + W/6 疲劳
	InfusionHeal = function( _w ) { return 10 + ::Math.floor(_w / 4.0); },
	InfusionFatigue = function( _w ) { return 10 + ::Math.floor(_w / 6.0); },
	// Undying Champion passive auto-revive: 15% + W/5 % HP and Head/Body armor, capped at 50%.
	RevivePct = function( _w ) { return ::Math.minf(0.5, 0.15 + _w / 500.0); },
	// 不死再生：每回合 5 + W/5 生命
	Regen = function( _w ) { return 5 + ::Math.floor(_w / 5.0); },
	// 钢铁之躯：复活或放出亡灵宠物时头甲、身甲各获得 20 + W/4 点固定临时护甲；有不死再生时每回合恢复 14 点护甲
	IronArmor = function( _w ) { return 20 + ::Math.floor(_w / 4.0); },
	IronRegen = 14,
	// Curse of Ages: hit body part armor additionally decays by -(10 + W/4) per attack hit (including Corpse Explosion)
	CurseDecay = function( _w ) { return 10 + ::Math.floor(_w / 4.0); },
	// 尸爆：钝器伤害 = 生前最大生命 ×(20% + W/4 %)；被炸到的敌人士气检定难度 -W/5
	BlastPct = function( _w ) { return 0.2 + _w / 400.0; },
	BlastMorale = function( _w ) { return ::Math.floor(_w / 5.0); }
};

::BGP.Necro.pctText <- function( _ratio )
{
	return ::Math.round(_ratio * 100) + "%";
}

::BGP.Necro.willText <- function( _w )
{
	return "（W = 当前决心 − " + ::BGP.Necro.WillOffset + " = " + _w + "）";
}

// 支配亡灵按决心替换原版的近战技能和受伤减免：先记下改动前的值，原函数跑完后把改了的项换成新倍率
::BGP.Necro.DamageMultKeys <- [
	"DamageReceivedTotalMult",
	"DamageReceivedRegularMult",
	"DamageReceivedArmorMult",
	"DamageReceivedDirectMult",
	"DamageReceivedMeleeMult",
	"DamageReceivedRangedMult"
];

::BGP.Necro.snapKeys <- function( _t, _keys )
{
	local s = {};
	foreach (k in _keys)
	{
		try
		{
			if (k in _t)
				s[k] <- _t[k];
		}
		catch (e)
		{
		}
	}
	return s;
}

::BGP.Necro.rescaleKeys <- function( _t, _snap, _mult )
{
	local changed = 0;
	foreach (k, v in _snap)
	{
		if (_t[k] != v)
		{
			_t[k] = v * _mult;
			changed++;
		}
	}
	return changed;
}

// ---------------------------------------------------------------------------
// Tier 7 Grandmaster: spell registry, duration bonus, Hunger passive, 4-tile pulse, old-save tree fix
// ---------------------------------------------------------------------------
::BGP.Necro.SpellIDs <- {
	["actives.bgp_necro_raise"] = true,
	["actives.possess_undead"] = true,
	["actives.bgp_necro_infusion"] = true,
	["actives.bgp_corpse_explosion"] = true,
	["actives.bgp_necro_flesh_reforge"] = true,
	["actives.bgp_necro_curse_of_ages"] = true,
	["actives.bgp_necro_bind"] = true,
	["actives.pale_weaken"] = true,
	["actives.pale_summon_zombie"] = true,
	["actives.pale_summon_skeleton"] = true,
	["actives.pale_soul_chain"] = true
};

::BGP.Necro.hasGrandmaster <- function( _actor )
{
	if (_actor == null || ::MSU.isNull(_actor))
		return false;
	try { return _actor.getSkills().hasSkill("perk.bgp_necro_grandmaster"); } catch (e) {}
	return false;
}

::BGP.Necro.spellDurationBonus <- function( _actor )
{
	return ::BGP.Necro.hasGrandmaster(_actor) ? 1 : 0;
}

// Non-permanent friendly undead (undead pets, Eternal Guard, raised/summoned minions);
// excludes permanent undead (Pale Sovereign roster undead / Soulbound).
::BGP.Necro.isNonPermanentFriendlyUndead <- function( _a )
{
	if (!::BGP.isValid(_a))
		return false;
	try
	{
		if (_a.getFaction() != ::Const.Faction.PlayerAnimals)
			return false;
		if (!_a.getFlags().has("undead"))
			return false;
		if (::isKindOf(_a, "player"))
			return false;
		if ("PaleSovereign" in ::getroottable() && ::PaleSovereign.isUndead(_a))
			return false;
		return true;
	}
	catch (e)
	{
	}
	return false;
}

// All friendly undead (permanent undead, Soulbound, undead pets/champions, Eternal Guard, temporary minions).
::BGP.Necro.isAllFriendlyUndead <- function( _caster, _a )
{
	if (!::BGP.isValid(_a) || _caster == null || ::MSU.isNull(_caster))
		return false;
	try
	{
		if (_a.getID() == _caster.getID() || !_a.isAlliedWith(_caster))
			return false;
		if (_a.getFlags().has("undead"))
			return true;
		if ("PaleSovereign" in ::getroottable() && ::PaleSovereign.isPaleUndeadActor(_a))
			return true;
	}
	catch (e)
	{
	}
	return false;
}

// Legacy no-op kept for backward compatibility (Grandmaster Tier 7 now grants +1 free Zombie/Skeleton summon charge instead of Hex-Eater).
::BGP.Necro.ensureHunger <- function()
{
}

::BGP.Necro.triggerGrandmasterPulse <- function( _caster )
{
	if (!::BGP.isInBattle() || !::BGP.isValid(_caster))
		return;
	local count = 0;
	foreach (a in ::BGP.getAllActors())
	{
		if (!::BGP.Necro.isAllFriendlyUndead(_caster, a))
			continue;
		if (::BGP.distance(_caster, a) > 4)
			continue;
		try
		{
			local missing = a.getHitpointsMax() - a.getHitpoints();
			local heal = ::Math.min(missing, 8);
			if (heal > 0)
				::BGP.heal(a, heal);
			a.setFatigue(::Math.max(0, a.getFatigue() - 5));
			a.setDirty(true);
			++count;
		}
		catch (e)
		{
			::logError("mod_bg_unique_perks: 亡灵法术大师余波失败: " + e);
		}
	}
	if (count > 0)
		::BGP.log(_caster, "施法引发死灵余波，" + count + " 名友方亡灵回复 8 点生命并恢复 5 点疲劳");
}

::BGP.Necro.ensureGrandmasterInPerkTrees <- function()
{
	if (!("World" in ::getroottable()) || ::World == null || !("State" in ::World) || ::World.State == null)
		return;
	local roster = null;
	try { roster = ::World.getPlayerRoster(); } catch (e) { roster = null; }
	if (roster == null)
		return;
	foreach (bro in roster.getAll())
	{
		try
		{
			if (bro == null || ::MSU.isNull(bro))
				continue;
			local skills = bro.getSkills();
			if (skills == null)
				continue;
			local isNecro = skills.hasSkill("background.bgp_necromancer") || skills.hasSkill("background.pale_necromancer");
			local tree = bro.getPerkTree();
			if (tree == null)
				continue;
			if (!isNecro && !tree.hasPerkGroup("pg.bgp_necro_champion") && !tree.hasPerkGroup("pg.bgp_necro_scourge"))
				continue;
			if (!tree.hasPerk("perk.bgp_necro_summon_mastery"))
				tree.addPerk("perk.bgp_necro_summon_mastery", 7, true);
			if (!tree.hasPerk("perk.bgp_necro_grandmaster"))
				tree.addPerk("perk.bgp_necro_grandmaster", 7, true);
		}
		catch (e)
		{
		}
	}
}
