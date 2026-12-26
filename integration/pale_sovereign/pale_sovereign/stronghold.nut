local S = ::PaleSovereign;

S.CastleBuildings <- {
    pale_soul_furnace = { Name = "魂炉", Cost = 1500, Icon = "pale_soul_furnace", Page = "castle_forge",
        Flavor = "炉膛里烧的不是木炭，而是碾碎的骨粉和魂玉残渣，火苗是冷的。", Effect = "提供 11 种古堡独占配方（勇士 10 种 / 天灾 9 种），耗时 5 天（120 小时，离城照常运转），可同时淬炼 1–4 项（随古堡等级提升）。" },
    pale_salt_cellar = { Name = "盐窖", Cost = 850, Icon = "pale_salt_cellar", Page = "castle",
        Flavor = "盐桶一直堆到拱顶，腌好的尸骸在这里能放上许多年。", Effect = "防腐尸骸上限 +20，每 5 天产出 1 袋矿盐。在古堡停留时，每天免费修补全体常驻亡灵；可消耗防腐尸骸与矿盐施加防腐秘仪（5 场）。" },
    pale_soul_anvil = { Name = "缚魂锻台", Cost = 1200, Icon = "pale_soul_anvil", Page = "castle",
        Flavor = "这座黄铜锻台取自古帝国的刑场，铸在上面的每一环铜链都缠着死者的哀嚎。", Effect = "每 10 天可用 200 克朗、10 工具和 1 块铜锭铸一条缚魂锁链（队里有学徒或铁匠时冷却缩短 2 天）。" },
    pale_mausoleum = { Name = "勇士陵寝", Cost = 1300, Icon = "pale_mausoleum", Page = "castle_tombs",
        Flavor = "三座墓室的棺盖上刻着勇士的名字，它们在长眠中也不会停止变强。", Effect = "可寄存 3 口候补棺椁。每口棺椁每日恢复 10% 最大生命值并获得 10 经验。" },
    pale_dead_barracks = { Name = "亡者兵营", Cost = 1200, Icon = "pale_dead_barracks", Page = "castle_barracks",
        Flavor = "这里没有床铺，也没有伙房，只有一排排等着被唤起的尸体。", Effect = "从待选名单征召常驻亡灵，每名 3 点防腐尸骸；名单 8 名，每 7 天刷新。古堡升至 3 级及以上后直接刷新中阶常驻亡灵（勇士与天灾路线均生效）。升级兵营需 1000 克朗，之后新兵起始等级 +2。" },
    pale_sacrifice_pit = { Name = "献祭坑", Cost = 700, Icon = "pale_sacrifice_pit", Page = "castle_sacrifice",
        Flavor = "坑底的泥土从来没有干过。", Effect = "每日自动产出 2 点防腐尸骸；此外每名俘虏可换取 2 点防腐尸骸，或为导师提供 200 经验。" }
};

foreach (definition in S.CastleBuildings)
    definition.Description <- definition.Flavor + definition.Effect;

S.CastleIntro <- "古堡的石门在雾中敞开，铰链发出一声干涩的长鸣。守门的骷髅仍穿着生前那副锈透的鳞甲，听见脚步声便垂下长戟，让出通道。庭院里铺满了从旧墓里撬来的墓碑，碑文一律朝下，被往来的脚步磨得发亮。大厅的长桌旁没有一把椅子，这里的住客从来不需要坐下。墙上挂着从讨伐者手里缴来的旗帜，有几面还沾着没洗掉的血，烛台上燃着掺了骨油的蜡，火光幽绿，照不出任何人的影子。地窖深处隐约传来锻台的敲击声和盐袋落地的闷响，那是亡灵们在替战团日夜干着永远干不完的活计。盗墓贼们一进门就钻进了厨房，那是整座古堡里唯一还烧着寻常炉火的地方，也是唯一闻不到腐味的地方。导师踏上台阶，满堂的魂火都朝着导师的方向低伏下去，像是在迎接它们归来的主人。";

S.isCastle <- function( _town )
{
    return _town != null && !::MSU.isNull(_town) && S.scriptBase(::IO.scriptFilenameByHash(_town.ClassNameHash)) == "stronghold_player_base";
};

S.castleHas <- function( _town, _key )
{
    return this.isCastle(_town) && _town.hasBuilding("building." + _key);
};

S.castleBuildingAllowed <- function( _key )
{
    if (!this.isActive())
        return false;
    if (_key == "pale_mausoleum")
        return this.oath() == this.Oath.Champion;
    if (_key == "pale_sacrifice_pit")
        return "HumanSlaveCapture" in ::getroottable();
    return true;
};

S.castles <- function()
{
    return ::World.EntityManager.getSettlements().filter(@(_, town) S.isCastle(town) && town.isAlive());
};

S.castleHere <- function( _range = 1 )
{
    local player = ::World.State.getPlayer();
    if (player == null || ::MSU.isNull(player))
        return null;
    foreach (town in this.castles())
        if (town.isActive() && !town.isUpgrading() && town.getTile().getDistanceTo(player.getTile()) <= _range)
            return town;
    return null;
};

S.castleReserveBonus = function()
{
    local bonus = 0;
    foreach (town in this.castles())
    {
        // 1.6.12：每座古堡尸骸上限 +30，盐窖再 +20
        bonus += 30;
        if (this.castleHas(town, "pale_salt_cellar"))
            bonus += 20;
    }
    return bonus;
};

S.CastleForbidden <- ["building.crowd", "building.hiring", "building.tavern", "building.temple"];
S.CastleForbiddenKeys <- ["Hire", "Hireable", "Hireables", "Hireling", "Hiring", "Crowd", "Tavern", "Temple"];

S.castleBuildingPriceScale <- function()
{
    try
    {
        if ("Barber" in ::Stronghold.Buildings && ::Stronghold.Buildings.Barber.Price <= 20)
            return 0.001;
    }
    catch (e) {}
    return 1.0;
};

S.registerCastleBuildings <- function()
{
    local scale = this.castleBuildingPriceScale();
    foreach (key, definition in this.CastleBuildings)
    {
        if (key in ::Stronghold.Buildings)
        {
            ::Stronghold.Buildings[key].ConstID <- key;
            ::Stronghold.Buildings[key].Name = definition.Name;
            ::Stronghold.Buildings[key].Description = definition.Description;
            ::Stronghold.Buildings[key].Price = definition.Cost * scale;
            continue;
        }
        ::Stronghold.Buildings[key] <- {
            ConstID = key,
            Name = definition.Name,
            Description = definition.Description,
            ID = "building." + key,
            Path = key + "_building",
            SouthPath = "",
            Requirements = [],
            Price = definition.Cost * scale,
            ImagePath = "ui/settlements/" + definition.Icon + ".png"
        };
    }
};
S.registerCastleBuildings();

S.sanitizeCastleBuildings <- function( _town )
{
    if (!this.isCastle(_town))
        return;
    local list = _town.m.Buildings;
    if (list.len() < 7)
        list.resize(7, null);
    local displaced = [];
    for (local i = 6; i < list.len(); ++i)
    {
        local b = list[i];
        if (b != null && b.getID() != "building.management_building")
        {
            displaced.push(b);
            list[i] = null;
        }
    }
    if (list.len() > 7)
        list.resize(7);
    if (list[6] == null)
    {
        local mgmt = ::new("scripts/entity/world/settlements/buildings/stronghold_management_building");
        mgmt.setSettlement(_town);
        list[6] = mgmt;
    }
    foreach (b in displaced)
    {
        if (_town.hasBuilding(b.getID()))
            continue;
        for (local j = 0; j < 6; ++j)
        {
            if (list[j] == null)
            {
                list[j] = b;
                b.setSettlement(_town);
                break;
            }
        }
    }
    if (list[6] != null)
    {
        try { list[6].updateSprite(); } catch (e) {}
    }
};

S.snapshotCastleBuildings <- function( _town )
{
    local snap = [];
    if (!this.isCastle(_town))
        return snap;
    local maxSlot = ::Math.min(6, _town.m.Buildings.len());
    for (local i = 0; i < maxSlot; ++i)
    {
        local b = _town.m.Buildings[i];
        if (b == null || b.getID() == "building.management_building")
            continue;
        if (this.isActive() && this.CastleForbidden.find(b.getID()) != null)
            continue;
        snap.push({ Slot = i, Building = b });
    }
    return snap;
};

S.restoreCastleBuildings <- function( _town, _snap )
{
    if (!this.isCastle(_town) || _snap == null)
        return;
    this.sanitizeCastleBuildings(_town);
    foreach (entry in _snap)
    {
        if (_town.hasBuilding(entry.Building.getID()))
            continue;
        if (entry.Slot >= 0 && entry.Slot < 6 && _town.m.Buildings[entry.Slot] == null)
        {
            _town.m.Buildings[entry.Slot] = entry.Building;
            entry.Building.setSettlement(_town);
            continue;
        }
        for (local j = 0; j < 6; ++j)
        {
            if (_town.m.Buildings[j] == null)
            {
                _town.m.Buildings[j] = entry.Building;
                entry.Building.setSettlement(_town);
                break;
            }
        }
    }
};

S.Mod.hook("scripts/entity/world/settlements/stronghold_player_base", function(q)
{
    q.getSizeName = @(__original) function( _next = false )
    {
        return (S.isActive() && S.isCastle(this)) ? "古堡" : __original(_next);
    };

    q.onVisualsChanged = @(__original) function( _newSprite )
    {
        this.getFlags().set("PaleLookInit", true);
        return __original(_newSprite);
    };

    q.updateLook = @(__original) function()
    {
        if (S.isActive() && S.isCastle(this) && !this.getFlags().has("PaleLookInit"))
        {
            this.getFlags().set("PaleLookInit", true);
            if (this.m.Spriteset == "Default")
                this.m.Spriteset = "Luft_Necro";
        }
        return __original();
    };

    q.updateTown = @(__original) function()
    {
        local result = __original();
        if (S.isActive() && S.isCastle(this))
        {
            foreach (building in clone this.m.Buildings)
                if (building != null && S.CastleForbidden.find(building.getID()) != null)
                    this.removeBuilding(building.getID());
            S.sanitizeCastleBuildings(this);
        }
        return result;
    };

    q.startUpgrading = @(__original) function()
    {
        local snap = S.isCastle(this) ? S.snapshotCastleBuildings(this) : null;
        local result = __original();
        if (snap != null)
            S.restoreCastleBuildings(this, snap);
        return result;
    };

    q.finishUpgrading = @(__original) function( _success )
    {
        local snap = S.isCastle(this) ? S.snapshotCastleBuildings(this) : null;
        local result = __original(_success);
        if (snap != null)
            S.restoreCastleBuildings(this, snap);
        return result;
    };

    q.onSerialize = @(__original) function( _out )
    {
        if (S.isCastle(this))
            S.sanitizeCastleBuildings(this);
        return __original(_out);
    };

    q.getUIInformation = @(__original) function()
    {
        local info = __original();
        if (S.isActive() && S.isCastle(this))
        {
            local tier = ("effectiveCastleTier" in S) ? S.effectiveCastleTier(this) : ::Math.max(1, ::Math.min(4, this.getSize()));
            local isNight = !::World.getTime().IsDaytime;
            info.Background <- "ui/settlements/pale_castle_bg_0" + tier + (isNight ? "_night.jpg" : ".jpg");
            foreach (layer in ["BackgroundCenter", "BackgroundLeft", "BackgroundRight", "Ramp", "RampPathway"])
                info[layer] <- "";
        }
        return info;
    };

    q.updateRoster = @(__original) function( _force = false )
    {
        if (!S.isActive() || !S.isCastle(this))
            return __original(_force);
        // Clear only the town's hireable recruits roster (this.getID()); NEVER clear RosterSeed (getLocalRoster),
        // which stores the player's garrisoned brothers in the Stronghold Roster tab.
        local roster = ::World.getRoster(this.getID());
        local seed = this.getFlags().get("RosterSeed");
        if (roster != null && (typeof seed != "integer" || seed != this.getID()))
            roster.clear();
    };
});

// Mason living craft: -15% Stronghold building & attached-location build/upgrade price.
S.withMasonPriceMult <- function( _fn )
{
    local mult = (this.isActive() && ("masonBuildCostMult" in this)) ? this.masonBuildCostMult() : 1.0;
    if (mult == 1.0 || !("Stronghold" in ::getroottable()) || !("GeneralSettings" in ::Stronghold))
        return _fn();
    local prev = ::Stronghold.GeneralSettings.PriceMult;
    ::Stronghold.GeneralSettings.PriceMult = prev * mult;
    local ret = null;
    try
    {
        ret = _fn();
    }
    catch (e)
    {
        ::Stronghold.GeneralSettings.PriceMult = prev;
        throw e;
    }
    ::Stronghold.GeneralSettings.PriceMult = prev;
    return ret;
};

S.Mod.hook("scripts/ui/screens/stronghold/modules/stronghold_screen_buildings_module", function(q)
{
    q.getUIData = @(__original) function( _result )
    {
        S.registerCastleBuildings();
        local self = this;
        local result = S.withMasonPriceMult(@() __original.call(self, _result));
        foreach (key, building in ::Stronghold.Buildings)
        {
            if ((key in S.CastleBuildings && !S.castleBuildingAllowed(key))
                || (S.isActive() && (S.CastleForbiddenKeys.find(key) != null || S.CastleForbidden.find(building.ID) != null)))
                delete result[key];
        }
        return result;
    };

    q.addBuilding = @(__original) function( _key )
    {
        if (_key == null)
            return;
        S.registerCastleBuildings();
        local mult = (S.isActive() && ("masonBuildCostMult" in S)) ? S.masonBuildCostMult() : 1.0;
        if (_key in S.CastleBuildings)
        {
            if (!S.castleBuildingAllowed(_key) || this.getTown().getActiveBuildings().len() >= this.getTown().getMaxBuildings()
                || S.castleHas(this.getTown(), _key)
                || ::World.Assets.getMoney() < ::Stronghold.Buildings[_key].Price * ::Stronghold.GeneralSettings.PriceMult * mult)
                return;
        }
        else if (S.isActive() && (S.CastleForbiddenKeys.find(_key) != null || S.CastleForbidden.find(::Stronghold.Buildings[_key].ID) != null))
            return;
        local self = this;
        return S.withMasonPriceMult(@() __original.call(self, _key));
    };

    q.removeBuilding = @(__original) function( _key )
    {
        if (S.isActive() && _key == "pale_mausoleum" && S.castleTombs(this.getTown()).len() > 0)
            return;
        local result = __original(_key);
        if (S.isActive() && _key == "pale_salt_cellar")
            S.changeReserve(0);
        return result;
    };
});

S.Mod.hook("scripts/ui/screens/stronghold/modules/stronghold_screen_locations_module", function(q)
{
    q.getUIData = @(__original) function( _result )
    {
        local self = this;
        local data = S.withMasonPriceMult(@() __original.call(self, _result));
        if (S.isActive() && "Stone_Watchtower" in data)
        {
            data.Stone_Watchtower.Name = "骨塔";
            data.Stone_Watchtower.Description = "塔顶的骨灯整夜不熄，守望的骷髅能看清黑暗里的每一处动静。夜间在古堡势力范围内视野 +50%。围攻时每回合召来一具随古堡等级升阶的骷髅（每场最多 4 具）。";
        }
        if (S.isActive() && "Militia_Trainingcamp" in data)
        {
            data.Militia_Trainingcamp.Name = "骸骨校场";
            data.Militia_Trainingcamp.Description = "亡灵军团在冰冷的校场上日夜演练阵型。驻留兄弟仍可获得经验，古堡禁卫、冥途巡逻队与随军冥卫团额外增加 1 名 T2 军团步兵。";
        }
        return data;
    };

    q.addLocation = @(__original) function( _data )
    {
        local self = this;
        return S.withMasonPriceMult(@() __original.call(self, _data));
    };

    q.upgradeLocation = @(__original) function( _data )
    {
        if (_data == null || !(_data in ::Stronghold.Locations))
            return;
        local locationDef = ::Stronghold.Locations[_data];
        local location = this.getTown().getLocation(locationDef.ID);
        if (location == null)
            return;
        local mult = (S.isActive() && ("masonBuildCostMult" in S)) ? S.masonBuildCostMult() : 1.0;
        location.upgrade();
        ::Stronghold.addRoundedMoney(-locationDef.UpgradePrice * ::Stronghold.GeneralSettings.PriceMult * mult);
        this.updateData(["TownAssets", "Assets", "LocationsModule"]);
    };
});

S.Mod.hook("scripts/entity/world/attached_location/stone_watchtower_location", function(q)
{
    q.getName = @(__original) function()
    {
        return S.isActive() && S.isCastle(this.m.Settlement) ? "骨塔" : __original();
    };
});

S.Mod.hook("scripts/entity/world/attached_location/militia_trainingcamp_location", function(q)
{
    q.getName = @(__original) function()
    {
        return S.isActive() && S.isCastle(this.m.Settlement) ? "骸骨校场" : __original();
    };
});

// Upgrade Luft_Necro visuals to complete Tier 1-4 worldmap progression & window lights.
S.upgradeCastleVisualsMap <- function()
{
    if (!("Stronghold" in ::getroottable()) || !("VisualsMap" in ::Stronghold) || !("Luft_Necro" in ::Stronghold.VisualsMap))
        return;
    local v = ::Stronghold.VisualsMap["Luft_Necro"];
    v.Name = "苍白古堡";
    v.Author = "Luftwaffle & PaleSovereign";
    v.Base = [
        ["pale_castle_01", "pale_castle_01_light"],
        ["luft_necro_02", "luft_necro_02_light"],
        ["luft_necro_03", "luft_necro_03_light"],
        ["luft_necro_04", "luft_necro_04_light"]
    ];
    v.Upgrading = [
        ["pale_castle_01u", "pale_castle_01u_light"],
        ["luft_necro_02u", "pale_castle_02u_light"],
        ["luft_necro_03u", "luft_necro_03u_light"],
        ["luft_necro_04u", "luft_necro_04u_light"]
    ];
    v.Houses = [
        ["luft_necro_houses_01", "pale_castle_houses_01_light"],
        ["luft_necro_houses_02", "pale_castle_houses_02_light"],
        ["luft_necro_houses_03", "pale_castle_houses_03_light"]
    ];
};
S.upgradeCastleVisualsMap();

S.Mod.hook("scripts/entity/world/settlements/buildings/stronghold_management_building", function(q)
{
    q.updateSprite = @(__original) function()
    {
        __original();
        if (S.isActive() && S.isCastle(this.m.Settlement))
        {
            local tier = ("effectiveCastleTier" in S) ? S.effectiveCastleTier(this.m.Settlement) : ::Math.max(1, ::Math.min(4, this.m.Settlement.getSize()));
            this.m.UIImage = "ui/settlements/pale_castle_keep_0" + tier;
            this.m.UIImageNight = "ui/settlements/pale_castle_keep_0" + tier + "_night";
        }
    };
});

S.Mod.hook("scripts/entity/world/player_party", function(q)
{
    q.getVisionRadius = @(__original) function()
    {
        local result = __original();
        if (!S.isActive() || ::World.getTime().IsDaytime || !this.isAlive())
            return result;
        foreach (town in S.castles())
            if (S.castleHasTower(town) && town.getTile().getDistanceTo(this.getTile()) <= town.getEffectRadius())
                return result * 1.50;
        return result;
    };
});

S.castleHasTower <- function( _town )
{
    if (!this.isCastle(_town))
        return false;
    local tower = _town.getLocation("attached_location.stone_watchtower");
    return tower != null && tower.isActive();
};

// Gate first Pale Castle construction prompt / intro event to Day >= 80 in Pale Sovereign campaigns.
S.CastleIntroMinDay <- 80;

S.Mod.hook("scripts/events/mod_stronghold/stronghold_intro_event", function(q)
{
    q.onUpdateScore = @(__original) function()
    {
        if (S.isActive() && ::World.getTime().Days < S.CastleIntroMinDay && S.castles().len() == 0)
        {
            this.m.Score = 0;
            return;
        }
        return __original();
    };

    q.create = @(__original) function()
    {
        __original();
        if (!S.isActive())
            return;
        this.m.Title = "筑造亡灵古堡";
        local day = ::World.getTime().Days;
        local hasExistingCastle = S.castles().len() > 0;
        local hasDay = hasExistingCastle || day >= S.CastleIntroMinDay;
        local color = hasDay ? ::Const.UI.Color.PositiveEventValue : ::Const.UI.Color.NegativeEventValue;
        local dayLine = "\n[color=" + color + "]-战役达到至少第 " + S.CastleIntroMinDay + " 天(当前：第 " + day + " 天)。[/color]";
        foreach (screen in this.m.Screens)
        {
            if (screen.ID != "A")
                continue;
            local anchor = screen.Text.find("\n-拥有至少");
            if (anchor != null)
                screen.Text = screen.Text.slice(0, anchor) + dayLine + screen.Text.slice(anchor);
            else
                screen.Text += dayLine;
            if (!hasDay)
            {
                screen.Options = [{
                    Text = "时机未到（需战役第 " + S.CastleIntroMinDay + " 天后方可筑堡）。",
                    function getResult( _event )
                    {
                        _event.removeEvent();
                        return 0;
                    }
                }];
            }
        }
    };
});
