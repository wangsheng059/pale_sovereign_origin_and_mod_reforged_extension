// ---------------------------------------------------------------------------
//  v5：审讯俘虏 —— 在地图上生成一处“藏着好东西”的高级据点
// ---------------------------------------------------------------------------
::HumanSlaveCapture.getDayCount <- function()
{
	try
	{
		return ::World.getTime().Days;
	}
	catch (e)
	{
		return 0;
	}
};

// 找一块可以放据点的空地：不在路上/河里/水里，离村镇与既有据点有距离，且能走到
::HumanSlaveCapture.findTreasureCampTile <- function()
{
	local mapSize = null;

	try { mapSize = ::World.getMapSize(); } catch (e) { mapSize = null; }

	if (mapSize == null) return null;

	local locations = [];

	try { locations = ::World.EntityManager.getLocations(); } catch (e) { locations = []; }

	local settlements = [];

	try { settlements = ::World.EntityManager.getSettlements(); } catch (e) { settlements = []; }

	local playerTile = null;

	try { playerTile = ::World.State.getPlayer().getTile(); } catch (e) { playerTile = null; }

	local navSettings = null;

	try
	{
		navSettings = ::World.getNavigator().createSettings();
		navSettings.ActionPointCosts = ::Const.World.TerrainTypeNavCost;
		navSettings.RoadMult = 1.0;
	}
	catch (e)
	{
		navSettings = null;
	}

	for (local attempt = 0; attempt < 600; attempt++)
	{
		local x = 0;
		local y = 0;

		try
		{
			x = ::Math.rand(3, mapSize.X - 4);
			y = ::Math.rand(3, mapSize.Y - 5);
		}
		catch (e)
		{
			continue;
		}

		local tile = null;

		try { tile = ::World.getTileSquare(x, y); } catch (e) { tile = null; }

		if (tile == null) continue;
		if (tile.IsOccupied || tile.HasRoad || tile.HasRiver) continue;

		local type = tile.Type;

		if (type == ::Const.World.TerrainType.Ocean || type == ::Const.World.TerrainType.Shore || type == ::Const.World.TerrainType.Mountains) continue;

		if (playerTile != null)
		{
			local d = playerTile.getDistanceTo(tile);

			if (d < 7 || d > 42) continue;
		}

		local blocked = false;

		foreach (s in settlements)
		{
			if (s.getTile().getDistanceTo(tile) < 8)
			{
				blocked = true;
				break;
			}
		}

		if (blocked) continue;

		foreach (l in locations)
		{
			if (l.getTile().getDistanceTo(tile) < 5)
			{
				blocked = true;
				break;
			}
		}

		if (blocked) continue;

		// 六个相邻格都必须存在且不是海
		for (local dir = 0; dir < 6; dir++)
		{
			if (!tile.hasNextTile(dir))
			{
				blocked = true;
				break;
			}

			if (tile.getNextTile(dir).Type == ::Const.World.TerrainType.Ocean)
			{
				blocked = true;
				break;
			}
		}

		if (blocked) continue;

		// 必须能走过去（避免生成在海岛或封闭区域）
		if (navSettings != null && playerTile != null)
		{
			try
			{
				local path = ::World.getNavigator().findPath(playerTile, tile, navSettings, 0);

				if (path == null || path.len() == 0) continue;
			}
			catch (e)
			{
			}
		}

		return tile;
	}

	return null;
};

// 随机挑一件原版“知名物品”的脚本路径（武器 / 盾牌 / 护甲 / 头盔）
::HumanSlaveCapture.pickNamedItemPath <- function()
{
	local list = [];

	try { list.extend(::Const.Items.NamedMeleeWeapons); } catch (e) {}
	try { list.extend(::Const.Items.NamedRangedWeapons); } catch (e) {}
	try { list.extend(::Const.Items.NamedShields); } catch (e) {}
	try { list.extend(::Const.Items.NamedArmors); } catch (e) {}
	try { list.extend(::Const.Items.NamedHelmets); } catch (e) {}

	// 兜底：列表异常时至少还能给出一把剑
	if (list.len() == 0) return "weapons/named/named_sword";

	return list[::Math.rand(0, list.len() - 1)];
};

// 确保据点战利品里至少有一件带名字的知名物品
::HumanSlaveCapture.ensureNamedLoot <- function( _loc )
{
	if (_loc == null) return false;

	local loot = null;

	try { loot = _loc.getLoot(); } catch (e) { loot = null; }

	if (loot == null) return false;

	local hasNamed = false;

	try
	{
		foreach (item in loot.getItems())
		{
			if (item == null) continue;

			try
			{
				if (item.isItemType(::Const.Items.ItemType.Named))
				{
					hasNamed = true;
					break;
				}
			}
			catch (e)
			{
			}
		}
	}
	catch (e)
	{
	}

	if (hasNamed) return true;

	local item = null;

	try
	{
		item = ::new("scripts/items/" + this.pickNamedItemPath());
	}
	catch (e)
	{
		this.logError("Could not create a named item: " + e);
		return false;
	}

	if (item == null) return false;

	// 让它带上随机名字，读起来才像“知名物品”
	try
	{
		local name = item.createRandomName();

		if (name != null && name != "") item.setName(name);
	}
	catch (e)
	{
	}

	try
	{
		if (loot.add(item) == null)
		{
			this.log("Treasure camp loot is full, the named item was dropped.");
			return false;
		}
	}
	catch (e)
	{
		this.logError("Could not add the named item to the camp loot: " + e);
		return false;
	}

	this.log("Treasure camp named item: " + item.getName());

	return true;
};

// 25% 概率塞一件原版特殊物品（水囊 / 绿色小瓶 / 蓝色小瓶 / 神秘水罐）
// 物品直接放进据点战利品里，只有打赢（清空据点）才能拿到。
::HumanSlaveCapture.addSpecialLoot <- function( _loc )
{
	if (_loc == null) return null;

	if (::Math.rand(1, 100) > 25) return null;

	local list = [
		"special/fountain_of_youth_item",
		"special/bodily_reward_item",
		"special/spiritual_reward_item",
		"special/trade_jug_01_item"
	];

	local path = list[::Math.rand(0, list.len() - 1)];
	local item = null;

	try
	{
		item = ::new("scripts/items/" + path);
	}
	catch (e)
	{
		this.logError("Could not create the special item: " + e);
		return null;
	}

	if (item == null) return null;

	try
	{
		if (_loc.getLoot().add(item) == null) return null;
	}
	catch (e)
	{
		return null;
	}

	this.log("Treasure camp special item: " + item.getName());

	return item;
};

// 原版各阵营的据点类型（v5.1：不再限定强盗营地）
// 每次审讯随机抽一种，坐标由 findTreasureCampTile() 决定。
::HumanSlaveCapture.getTreasureCampTypes <- function()
{
	local types = [];

	local defs = [
		{ Path = "scripts/entity/world/locations/bandit_camp_location", Faction = "Bandits",
		  ZH = "强盗营地", EN = "Bandit camp" },
		{ Path = "scripts/entity/world/locations/goblin_camp_location", Faction = "Goblins",
		  ZH = "地精营地", EN = "Goblin camp" },
		{ Path = "scripts/entity/world/locations/orc_camp_location", Faction = "Orcs",
		  ZH = "兽人营地", EN = "Orc camp" },
		{ Path = "scripts/entity/world/locations/undead_crypt_location", Faction = "Undead",
		  ZH = "亡灵地穴", EN = "Undead crypt" },
		{ Path = "scripts/entity/world/locations/barbarian_camp_location", Faction = "Barbarians",
		  ZH = "野蛮人营地", EN = "Barbarian camp" },
		{ Path = "scripts/entity/world/locations/nomad_hidden_camp_location", Faction = "Nomads",
		  ZH = "游牧民营地", EN = "Nomad camp" }
	];

	foreach (d in defs)
	{
		local factionId = null;

		try { factionId = ::Const.FactionType[d.Faction]; } catch (e) { factionId = null; }

		types.push({
			Path = d.Path,
			Faction = factionId,
			ZH = d.ZH,
			EN = d.EN
		});
	}

	return types;
};

// 队伍战力（原版玩家队伍对象上的 Strength，12 名 8 级兄弟大约 600~900）
::HumanSlaveCapture.getPartyStrength <- function()
{
	local party = null;

	try { party = ::World.State.getPlayer(); } catch (e) { party = null; }

	if (party != null)
	{
		try
		{
			local s = party.getStrength();

			if (s != null && s > 0) return s * 1.0;
		}
		catch (e)
		{
		}

		try
		{
			local s = party.m.Strength;

			if (s != null && s > 0) return s * 1.0;
		}
		catch (e)
		{
		}
	}

	// 退路：人数 + 等级粗估，保证据点不会小得离谱
	local sum = 0.0;

	try
	{
		foreach (bro in ::World.getPlayerRoster().getAll())
		{
			sum += 20.0 + bro.getLevel() * 8.0;
		}
	}
	catch (e)
	{
		sum = 0.0;
	}

	if (sum < 60.0) sum = 60.0;

	return sum;
};

// 把镜头拉到据点
// 原版写法（历史学家+制图师事件）：this.World.getCamera().moveTo(据点实体)
::HumanSlaveCapture.focusCameraOn <- function( _loc )
{
	if (_loc == null) return false;

	// 1) 原版接口：传实体
	try
	{
		local cam = ::World.getCamera();

		if (cam != null)
		{
			cam.moveTo(_loc);
			this.log("Camera moved to " + _loc.getName() + ".");
			return true;
		}
	}
	catch (e)
	{
	}

	// 2) 退路：有些版本接受坐标
	local pos = null;

	try { pos = _loc.getTile().Pos; } catch (e) { pos = null; }

	if (pos != null)
	{
		try
		{
			::World.getCamera().moveTo(pos);
			return true;
		}
		catch (e)
		{
		}
	}

	// 3) 再退一步：别的摄像机挂点
	local cams = [];

	try { local c = ::World.Camera; if (c != null) cams.push(c); } catch (e) {}
	try { local c = ::World.State.m.Camera; if (c != null) cams.push(c); } catch (e) {}

	foreach (cam in cams)
	{
		try
		{
			cam.flyTo(pos);
			return true;
		}
		catch (e)
		{
		}
	}

	this.log("Camera focus is not available on this build.");

	return false;
};

// 生成据点；返回 { Location = 据点, Special = 特殊物品名或 null, TypeZH/TypeEN = 据点类型 }
::HumanSlaveCapture.spawnTreasureCamp <- function(quality=0)
{
	local ret = {
		Location = null,
		Special = null,
		TypeZH = "",
		TypeEN = ""
	};

	local tile = this.findTreasureCampTile();

	if (tile == null)
	{
		this.logError("No valid tile for the treasure camp.");
		return ret;
	}

	// 在原版敌人据点里随机抽一种
	local types = this.getTreasureCampTypes();
	local pick = types[::Math.rand(0, types.len() - 1)];

	ret.TypeZH = pick.ZH;
	ret.TypeEN = pick.EN;

	local loc = null;

	try
	{
		loc = ::World.spawnLocation(pick.Path, tile.Coords);
	}
	catch (e)
	{
		this.logError("spawnLocation('" + pick.Path + "') failed: " + e);
		loc = null;
	}

	// 该类型不可用时退回强盗营地，至少不会什么也不给
	if (loc == null)
	{
		try
		{
			loc = ::World.spawnLocation("scripts/entity/world/locations/bandit_camp_location", tile.Coords);
			ret.TypeZH = "强盗营地";
			ret.TypeEN = "Bandit camp";
		}
		catch (e)
		{
			this.logError("spawnLocation fallback failed: " + e);
			loc = null;
		}
	}

	if (loc == null) return ret;

	// 归属阵营：抽到的类型对应阵营，取不到就用强盗
	local faction = null;

	try
	{
		if (pick.Faction != null) faction = ::World.FactionManager.getFactionOfType(pick.Faction);
	}
	catch (e)
	{
		faction = null;
	}

	if (faction == null)
	{
		try { faction = ::World.FactionManager.getFactionOfType(::Const.FactionType.Bandits); } catch (e) { faction = null; }
	}

	if (faction != null)
	{
		try
		{
			loc.setFaction(faction.getID());
			faction.addSettlement(loc, false);
		}
		catch (e)
		{
			this.logError("Could not assign the faction: " + e);
		}
	}

	// 规模 = 队伍战力 × 1.5（据点自身的守军表按资源量生成）
	local strength = this.getPartyStrength();
	local resources = ::Math.round(strength * 1.5);

	if (resources < 150) resources = 150;
	if (resources > 4000) resources = 4000;

	try { loc.setResources(resources); } catch (e) {}

	try { loc.onSpawned(); } catch (e) { this.logError("onSpawned failed: " + e); }

    local affixes="BBFusion" in ::getroottable() && ::BBFusion.Diablo.MSU.EnableRandomStats;
    if (affixes && (quality>=2 || ::Math.rand(1,100)<=(quality==1?55:20))) this.ensureNamedLoot(loc);
    else loc.getLoot().add(::new("scripts/items/weapons/arming_sword"));
    local special=affixes && quality>=2?this.addSpecialLoot(loc):null;

	if (special != null)
	{
		try { ret.Special = special.getName(); } catch (e) { ret.Special = null; }
	}

	// 揭示位置 + 驱散迷雾 + 镜头拉过去
	try { loc.setDiscovered(true); } catch (e) {}
	try { ::World.uncoverFogOfWar(loc.getTile().Pos, 700.0); } catch (e) {}

	this.focusCameraOn(loc);

	ret.Location = loc;

	this.log("Treasure camp spawned: " + loc.getName() + " | type=" + ret.TypeEN + " | resources=" + resources + " (party strength " + strength + ") | special=" + (ret.Special == null ? "-" : ret.Special));

	return ret;
};
