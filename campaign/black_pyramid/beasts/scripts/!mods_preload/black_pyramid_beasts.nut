// ================================================================
// black_pyramid_beasts — BEAST / UNDEAD CHAMPIONS
// Load order: second (after tnf_newChampions, if present)
// Works standalone even without tnf_newChampions.
// ================================================================
::mods_registerMod("black_pyramid_beasts", 1.0, "新冠军：野兽");

// ── Есть ли у отряда карточка босса ─────────────────────────────────
// Смотрим в обоз (а не в глобальный реестр ::black_pyramid_owned_cards):
// реестр ставится в true при ЛЮБОЙ загрузке карточки из сейва — в том
// числе проданной и лежащей в магазине города — и не сбрасывается при
// загрузке другого сохранения в той же игровой сессии. Из-за этого
// карточка могла больше никогда не выпасть.
// Карточка, выпавшая в ЭТОМ бою, ещё лежит на поле, а не в обозе: запоминаем
// время мира в момент выпадения (во время боя оно стоит на месте), чтобы
// второй такой же босс в том же бою не дал вторую карточку.
::black_pyramid_card_drop_time <- {};
::black_pyramid_markCardDropped <- function( _id )
{
    ::black_pyramid_owned_cards[_id] <- true;
    try { ::black_pyramid_card_drop_time[_id] <- ::World.getTime().Time; } catch (e) {}
};

::black_pyramid_hasCard <- function( _id )
{
    try {
        if ((_id in ::black_pyramid_card_drop_time) && ::black_pyramid_card_drop_time[_id] == ::World.getTime().Time)
            return true;
        foreach (item in ::World.Assets.getStash().getItems())
            if (item != null && item.getID() == _id) return true;
        return false;
    } catch (e) {}
    // нет мира/обоза — старое поведение
    return (_id in ::black_pyramid_owned_cards) && ::black_pyramid_owned_cards[_id];
};
::mods_queue("black_pyramid_beasts", null, function()
{
local gt = this.getroottable();
local troop = gt.Const.World.Spawn.Troops;

// ── КОЛЬЦА СО ЗВЕРЕЙ-БОССОВ (интеграция с модом BP_jewelry) ──────────
// Каждый зверь-босс гарантированно роняет одно ОЦЕНЕННОЕ кольцо. Цвет
// (редкость) определяется индивидуальной таблицей на каждого зверя:
//   индекс 0 = Magic = СИНЕЕ, 1 = Rare = ЖЁЛТОЕ, 2 = Legendary = ФИОЛЕТОВОЕ.
// _weights = [синее%, жёлтое%, фиолетовое%], сумма = 100.
//
// Хелпер глобальный (::), потому что вызывается и из preload-хуков (паук/
// линдвурм/нахцерер/змея), и из отдельных скриптов сущностей (волк/мумия).
// Если мод колец (BP_jewelry) не установлен — this.new(bp_ring) кинет
// исключение, мы его глушим и просто не роняем кольцо (мод BP работает сам).
if (!("bp_makeBeastRing" in gt))
{
  gt.bp_makeBeastRing <- function( _self, _weights )
  {
    try
    {
      local r = _self.Math.rand(1, 100);
      local rarity = (r <= _weights[0]) ? 0
                   : (r <= _weights[0] + _weights[1]) ? 1
                   : 2;
      local ring = _self.new("scripts/items/accessories/bp_ring");
      ring.create();
      ring.setupAppraised(_self.Math.rand(0, 17), rarity);
      ring.m.IsDroppedAsLoot = true;
      return ring;
    }
    catch (e)
    {
      // Мод BP_jewelry не установлен либо изменился API — кольца не падают.
      return null;
    }
  };
}

// ── Replace scripts for champion entities ────────────────────────
troop.Vampire.Script  = "scripts/entity/tactical/enemies/black_pyramid_mummy";

// Serpent: Script НЕ меняем, всю boss-логику ставим в setupEntity (гейт IsMiniboss)
// + mods_hookExactClass на ванильную змею. Иначе каждая змея становилась боссом.

// Lindwurm, Spider, GhoulHIGH — Script НЕ меняем, логика в setupEntity + hookExactClass

// DirewolfHIGH — не vanilla troop, требует clone + <-
local direwolfChampionTroop = clone troop.DirewolfHIGH;
direwolfChampionTroop.Script = "scripts/entity/tactical/enemies/black_pyramid_direwolf_champion";
troop.DirewolfHIGH <- direwolfChampionTroop;

local log = 3000;
local getChance = function(number, count)
{
	return this.Math.round(this.Math.pow(number,(this.log(log) / this.log(count))));
};

local rarity = {
     
     veryCommon     = 1,   // ≈ 0.03%  → самый редкий чемпион (1 на ~3000+); veryCommon означает что моб встречается очень часто, и потому мы ставим ему 0.03% шанса появления, то есть у каждого моба этого типа есть 0.03% шанс стать боссом. это работает у гоблинов, их много, много и их боссов.
     common         = 2,   // ≈ 0.10% 
     uncommon       = 3,   // ≈ 0.23%
     veryUncommon   = 5,   // ≈ 0.53%  
     rare           = 7,   // ≈ 0.97% 
     veryRare       = 11,  // ≈ 1.83% 
     extremelyRare  = 15   // ≈ 3.70%  → самый частый из разумных значений
  // everyRare   = 100=  // НЕ рекомендуется! Каждый моб будет чемпионом (100%)
};

// ── Beast / undead champions ─────────────────────────────────────
local beastChampions = {

  Spider        = rarity.veryCommon,     // ≈ 1 редкий на 280–320 пауков
  DirewolfHIGH  = rarity.veryUncommon,   // ≈ 1 редкий на 140–160 волков
  Serpent       = rarity.veryUncommon,   // ≈ 1 редкий на 140–160 змей
  GhoulHIGH     = rarity.rare,           // ≈ 1 редкий на 55–65 гулей тир-3
  Vampire       = rarity.veryRare,       // ≈ 1 редкий на 38–42 вампиров
  Lindwurm      = rarity.extremelyRare   // ≈ 1 редкий на 26–28 линдвурмов

};

// ── Merge human champions if that mod is loaded ─────────────────
local allChampions = clone beastChampions;
local allItems     = {};


// Beast items
local beastItems = {
  Vampire = {
    perk   = ["battle_forged", "colossus", "underdog", "steel_brow"],
    stat   = [{ActionPoints = 6}, {Hitpoints = 800}, {Bravery = 300}, {MeleeSkill = 90}, {MeleeDefense = 15}, {Armor = [600, 600]}, {Initiative = 10}, {DamageDirectMult = 1.55}],
    helmet = ["named_vampire_prince_crown", null, null, null, null, null, null, null]
  },
  Spider = {
    perk   = ["nimble", "fearsome"],
    stat   = [{ActionPoints = 12}, {Hitpoints = 400}, {Bravery = 300}, {MeleeSkill = 70}, {MeleeDefense = 30}, {DamageDirectMult = 1.5}]
  },
  GhoulHIGH = {
    perk   = ["nimble", "sundering_strikes", "devastating_strikes", "crippling_strikes"],
    stat   = [{Hitpoints = 500}, {MeleeSkill = 70}, {Bravery = 300}, {MeleeDefense = 15}, {DamageDirectMult = 1.3}]
  },
  DirewolfHIGH = {
    perk = [],
    stat = [{ActionPoints = 12}, {Hitpoints = 400}, {Stamina = 160}, {Bravery = 300}, {MeleeSkill = 80}, {MeleeDefense = 35}, {DamageDirectMult = 1.4}]
  },
  Serpent = {
    perk = ["nimble", "fearsome", "backstabber", "crippling_strikes", "relentless"],
    stat = [{ActionPoints = 12}, {Hitpoints = 300}, {Bravery = 300}, {MeleeSkill = 85}, {MeleeDefense = 40}, {DamageDirectMult = 1.0}]
  },
  Lindwurm = {
    perk = ["battle_forged", "sundering_strikes", "devastating_strikes", "fearsome", "reach_advantage"],
    stat = [{Hitpoints = 1600}, {MeleeSkill = 85}, {Bravery = 300}, {MeleeDefense = 25}, {DamageDirectMult = 1.6}]
  }
};

// ── Name / Title lists ──────────────────────────────────────────
local VampireTitles = [

"干枯者",
"受诅者",
"陵墓之主",
"远古诅咒",
"法老之怒",
"石棺之王",
"被遗忘者",
"干渴者",
"瘆人者",
"骇人者",
"丑陋者",
"阴险者",
"怀恨者",
"远古者",
"不朽者",
"永恒者",
"不腐者"

];

troop.Vampire.NameList <- this.Const.Strings.AncientDeadNames;
troop.Vampire.TitleList <- VampireTitles;

local SpiderTitles = [

"斯扎克索",
"奇夫苏兹",
"夸扎克斯",
"斯扎伊克拉",
"夸尔齐利克",
"克伦泽什",
"尔卡托兹",
"科罗克扎德",
"奎尔扎赫拉",
"斯泽克齐克",
"库雷利扎尔",
"斯齐夫库尔",
"拉夸佐克斯",
"克扎武尔",
"斯齐库克拉",
"雷尔佐",
"耶兹库拉",
"斯齐谢夫卡尔",
"兹雷尔奇斯",
"兹武库拉",
"卡夫祖尔",
"克拉里奇布"

];

troop.Spider.NameList <- ["蛛魔"];
troop.Spider.TitleList <- SpiderTitles;

local GhoulHIGHTitles = [

"卡格", 
"崖涎者", 
"骨髓者", 
"嚼骨者", 
"黏额", 
"考尔", 
"沃格", 
"佐德", 
"乌马格", 
"卡达克", 
"诺克斯", 
"比维斯", 
"暗夜守望者", 
"脓冠", 
"嚼暴者", 
"罗格", 
"瓦诺克", 
"炉悲", 
"暗誓者", 
"焰涎", 
"撕泥者", 
"吞噬者", 
"膨胀者", 
"墓生者"

];

troop.GhoulHIGH.NameList <- ["食尸鬼"];
troop.GhoulHIGH.TitleList <- GhoulHIGHTitles;

local DirewolfHIGHTitles = [

"乌比昆", 
"乌尔图克", 
"奥甘", 
"乌尔丹", 
"哈戈尔", 
"多特拉克", 
"叶尔马克", 
"特瓦兹", 
"内格雷克", 
"加拉赫", 
"扎尔卡", 
"塔格兰",  
"奥库梅克", 
"安古兹", 
"特克伦", 
"格鲁克萨", 
"克拉古尔", 
"赫罗斯加", 
"斯科尔格拉克", 
"芬鲁克", 
"血牙", 
"铁颚", 
"霜咬"

];

troop.DirewolfHIGH.NameList <- ["恐狼"];
troop.DirewolfHIGH.TitleList <- DirewolfHIGHTitles;

local HyenaTitles = [

"赤兽", 
"闪电噬咬", 
"血口", 
"凶兽", 
"迅捷杀手", 
"无餍残暴", 
"嗜食人肉者", 
"恶中之最"

];

troop.Hyena.NameList <- ["鬣狗"];
troop.Hyena.TitleList <- HyenaTitles;

local UnholdFrostTitles = [

"格拉隆", 
"提亚马特", 
"斯特鲁克托", 
"沃克托恩", 
"鲁佐恩", 
"埃兹索", 
"雪爪", 
"奥卡林", 
"萨拉扎", 
"克鲁宗", 
"乌尔库尔", 
"乌佐恩"

];

troop.UnholdFrost.NameList <- ["巨魔"];
troop.UnholdFrost.TitleList <- UnholdFrostTitles;

local SerpentTitles = [

"沙之低语者",
"毒牙",
"绿洲之祸",
"咒日者",
"沙漠幽灵",
"无声一击",
"舞风者",
"沙丘之蛇",
"蝎语者"

];

troop.Serpent.NameList <- ["大蛇"];
troop.Serpent.TitleList <- SerpentTitles;

local LindwurmTitles = [

"噬骑士者",
"撼地者",
"老暴君",
"翡翠恐惧",
"碎岩者",
"铁鳞暴君",
"裁决者",
"酸液君王",
"山岳蠕龙",
"骑士吞噬者"

];

troop.Lindwurm.NameList <- ["林德蠕龙"];
troop.Lindwurm.TitleList <- LindwurmTitles;

// ── Merge human data if available ───────────────────────────────
local hasHumans = ::mods_getRegisteredMod("tnf_newChampions") != null
               && ("tnf_humanChampions" in getroottable())
               && ("tnf_humanItems" in getroottable());

if (hasHumans)
{
  foreach (k, v in ::tnf_humanChampions) allChampions[k] <- v;
  foreach (k, v in ::tnf_humanItems)    allItems[k]     <- v;
}
foreach (k, v in beastChampions) allChampions[k] <- v;
foreach (k, v in beastItems)     allItems[k]     <- v;

// ── Set champion spawn chance ────────────────────────────────────
local slot = {
  weapon = "Mainhand",
  shield = "Offhand",
  bag    = "Bag",
  armor  = "Body",
  helmet = "Head"
};
local typeSuffix = { weapon = "s", shield = "s", bag = "", armor = "", helmet = "s" };
local itemSuffix = { weapon = "", shield = "_shield", bag = "", armor = "_armor", helmet = "" };
local itemPrefix = { weapon = "named_", shield = "named_", bag = "named_", armor = "", helmet = "" };

foreach(c, r in allChampions)
{
  troop[c].Variant = r;
}

// ── setupEntity hook ─────────────────────────────────────────────
::mods_hookNewObject("entity/tactical/tactical_entity_manager", function(o) {
o.setupEntity = function( _e, _t )
{
  _e.setWorldTroop(_t);
  _e.setFaction(_t.Faction);

  if (("Callback" in _t) && _t.Callback != null)
  {
    _t.Callback(_e, "Tag" in _t ? _t.Tag : null);
  }

  /* Modifications start */
  if (_t.Variant != 0 && this.Const.DLC.Wildmen)
  {
    local champion = null;
    foreach(c, r in allChampions)
    {
      if (troop[c].Script == _t.Script) { champion = c; break; }
    }

    local isBeast = ("AC_PH_Compat" in ::getroottable()) && ("isBeastScript" in ::AC_PH_Compat)
      && ::AC_PH_Compat.isBeastScript(_t.Script);
    local isScenario = this.Tactical.State.isScenarioMode();
    local days = !isScenario ? this.World.getTime().Days : 999;
    local inContract = !isScenario && ("Contracts" in this.World) && this.World.Contracts != null
      && this.World.Contracts.getActiveContract() != null;

    // Hard cap of 2 beast champions per battle (also guards pre-existing world parties from older saves).
    local skipMiniboss = false;
    if (isBeast && !isScenario)
    {
      if (!("AC_BeastChampionCount" in this.m)) this.m.AC_BeastChampionCount <- 0;
      if (this.m.AC_BeastChampionCount >= 2)
      {
        skipMiniboss = true;
        champion = null;
        if ("Name" in _t) _t.Name = "";
      }
    }

    // 6 Black Pyramid super-bosses: Day >= 100 globally, explicit contract Day >= 90 guard, hard cap 2 per battle.
    if (champion != null && !isScenario)
    {
      if (!("BPChampionTotal" in this.m)) this.m.BPChampionTotal <- 0;
      if (days < 100 || (inContract && days < 90) || this.m.BPChampionTotal >= 2)
      {
        champion = null;
      }
    }

    if (!skipMiniboss)
    {
      _e.makeMiniboss();
    }

    // Do not return early if makeMiniboss() fails; assignRandomEquipment(), setName(), and night_effect below must still run.
    if (!_e.m.IsMiniboss)
    {
      champion = null;
    }
    else
    {
      if (isBeast && !isScenario)
      {
        if (!("AC_BeastChampionCount" in this.m)) this.m.AC_BeastChampionCount <- 0;
        this.m.AC_BeastChampionCount += 1;
      }
      if (champion != null && !isScenario)
      {
        if (!("BPChampionTotal" in this.m)) this.m.BPChampionTotal <- 0;
        this.m.BPChampionTotal += 1;
      }
    }

    if (champion != null)
    {
      local orc = _e.getFaction() == this.World.FactionManager.getFactionOfType(this.Const.FactionType.Orcs) ? 1 : 0;
      orc ? _e.getSprite("miniboss").setBrush("bust_miniboss_greenskins") : _e.getSprite("miniboss").setBrush("bust_miniboss");

      local numItems = 1;
      local roll = this.Math.rand(1, log);
      if (roll > getChance(4, 5))
      {
        numItems = 2;
      }

      local types = [], toEquip = [], itemType, item;
      foreach(t, i in allItems[champion])
      {
        if (t == "perk")
        {
          foreach (perk in i)
          {
            _e.getSkills().add(this.new("scripts/skills/perks/perk_" + perk));
          }
        }
        else if (t == "stat")
        {
          foreach (set in i)
          {
            foreach (stat, value in set)
            {
              stat.find("Mult") != null ? _e.getBaseProperties()[stat] *= value : _e.getBaseProperties()[stat] = value;
            }
          }
        }
        else if (i.len() > 0) types.push(t);
      }
      if (numItems > types.len()) numItems = types.len();
      for (numItems; numItems > 0; --numItems)
      {
        roll = this.Math.rand(0, types.len() - 1);
        itemType = types[roll];
        types.remove(roll);
        toEquip.push(itemType);
      }
      toEquip.sort();
      toEquip.reverse();
      foreach (t in toEquip)
      {
        roll = this.Math.rand(0, allItems[champion][t].len() - 1);
        item = allItems[champion][t][roll];

        if (item == null || typeof item != "string" || item.len() == 0)
        {
          this.logInfo("Skipping invalid item for " + champion + " slot " + t);
          continue;
        }

        local tnfPrefix = item.len() > 4 && item.slice(0, 4) == "tnf_" ? "tnf_" : "";
        item = tnfPrefix.len() > 0 ? item.slice(4) : item;

        if (_e.getItems().hasBlockedSlot(this.Const.ItemSlot[slot[t]]) || t == "bag")
        {
          if (t == "bag") t = "weapon";
          _e.getItems().addToBag(this.new("scripts/items/" + t + typeSuffix[t] + "/named/" + tnfPrefix + itemPrefix[t] + item + itemSuffix[t]));
        }
        else
        {
          _e.getItems().equip(this.new("scripts/items/" + t + typeSuffix[t] + "/named/" + tnfPrefix + itemPrefix[t] + item + itemSuffix[t]));
        }
        // Add AI for handgonne
        if (champion == "DesertStalker" && item == "handgonne")
        {
          _e.getAIAgent().addBehavior(this.new("scripts/ai/tactical/behaviors/ai_attack_handgonne"));
          _e.getBaseProperties().IsSpecializedInCrossbows = true;
          _e.getItems().unequip(_e.getItems().getItemAtSlot(this.Const.ItemSlot.Ammo));
          _e.getItems().equip(this.new("scripts/items/ammo/powder_bag"));
        }
      }

      // === SPIDER BOSS ===
      if (champion == "Spider")
      {
        _e.getFlags().add("isChampionSpider");

        local v = 5;
        _e.getSprite("body").setBrush("bust_spider_body_0" + v);
        _e.getSprite("head").setBrush("bust_spider_head_0" + v);
        _e.getSprite("legs_back").setBrush("bust_spider_legs_back_0" + v);
        _e.getSprite("legs_front").setBrush("bust_spider_legs_front_0" + v);
        // FIX: bust_spider_01_injured нет в rarebeasts.brush. Существуют только
        // bust_spider_05_injured и bust_spider_06_injured. Несуществующая кисть
        // даёт пустой sprite image -> turnsequencebar валит "Failed to find
        // entity image object" на каждом ходе -> Coherent виснет, UI отваливается.
        _e.getSprite("injury").setBrush("bust_spider_0" + v + "_injured");
        _e.getSkills().add(this.new("scripts/skills/effects/spider_boss_phases_skill"));
        _e.getSkills().add(this.new("scripts/skills/actives/spider_boss_web_spawn_skill"));
        _e.m.AIAgent = this.new("scripts/ai/tactical/agents/spider_boss_agent");
        _e.m.AIAgent.setActor(_e);
      }

      // === GHOUL BOSS ===
      // troop.Script подмена для GhoulHIGH не работает — движок спаунит по оригинальному пути.
      // Вся логика здесь, в setupEntity, как в оригинальном tnf_newChampions.
      if (champion == "GhoulHIGH")
      {
        local variant = 5 + (this.Math.abs(_e.getID()) % 2);

        _e.getSprite("body").setBrush("bust_ghoul_body_0" + variant);
        _e.getSprite("head").setBrush("bust_ghoul_0" + variant + "_head_01");

        local injurySprite = _e.getSprite("injury");
        injurySprite.setBrush("bust_ghoul_0" + variant + "_injured");
        injurySprite.Visible = false;
        injurySprite.Alpha = 255;

        this.logInfo("black_pyramid | GhoulHIGH boss -> variant " + variant);

        _e.onBeforeUpdateAppearance <- function()
        {
          this.actor.onBeforeUpdateAppearance();
        }

_e.m.BossVariant <- variant;

_e.grow = function(_instant = false)
{
  if (this.m.Size < 3) this.m.Size = 3;
  // Коричневый фильтр при каждом пожирании
  local body = this.getSprite("body");
  body.Saturation = this.Math.maxf(0.5, body.Saturation - 0.05);
  body.varyColor(0.02, 0.01, 0.0);
  // Восстанавливаем HP полностью
  this.setHitpoints(this.getHitpointsMax());
  // Спрайты — всегда босс
  local v = this.m.BossVariant;
  this.getSprite("body").setBrush("bust_ghoul_body_0" + v);
  this.getSprite("head").setBrush("bust_ghoul_0" + v + "_head_01");
  this.getSprite("injury").setBrush("bust_ghoul_0" + v + "_injured");
  this.getSprite("injury").Visible = false;
  this.setDirty(true);
};

_e.onUpdateInjuryLayer = function()
{
  local v = this.m.BossVariant;
  this.getSprite("body").setBrush("bust_ghoul_body_0" + v);
  this.getSprite("head").setBrush("bust_ghoul_0" + v + "_head_01");
  this.getSprite("injury").setBrush("bust_ghoul_0" + v + "_injured");
  this.getSprite("injury").Visible = false;
  this.setDirty(true);
};

        _e.getSkills().add(this.new("scripts/skills/effects/ghoul_boss_phases_skill"));
        _e.getSkills().add(this.new("scripts/skills/actives/ghoul_boss_swallow_skill"));
        _e.getSkills().add(this.new("scripts/skills/actives/ghoul_boss_devour_ally_skill"));
        _e.m.AIAgent = this.new("scripts/ai/tactical/agents/ghoul_boss_agent");
        _e.m.AIAgent.setActor(_e);
        _e.getFlags().add("isChampionGhoul");
        this.logInfo("black_pyramid | GhoulHIGH champion flag set");
      }

      // === LINDWURM BOSS ===
      if (champion == "Lindwurm")
      {
        _e.getFlags().add("isChampionLindwurm");

        _e.getSprite("body").setBrush("bust_lindwurm_body_02");
        _e.getSprite("head").setBrush("bust_lindwurm_head_02");
        _e.getSprite("body").Scale = 1.2;
        _e.getSprite("head").Scale = 1.4;

        if ("m" in _e && _e.m.Tail != null && !_e.m.Tail.isNull()) {
          local tail = _e.m.Tail;
          tail.getFlags().add("isChampionLindwurm");
          tail.getSprite("body").setBrush("bust_lindwurm_tail_02");
          tail.getSprite("body").Scale = 1.2;
        }
      }

      // === SERPENT BOSS ===
      // Script НЕ подменяем — обычные змеи остаются ванильными. Всю boss-логику
      // ставим здесь, под гейтом IsMiniboss.
      if (champion == "Serpent")
      {
        _e.getFlags().add("isChampionSerpent");

        // Boss-вариант спрайта (4 или 5)
        local variant = 4 + (this.Math.abs(_e.getID()) % 2);
        _e.m.Variant = variant;
        _e.getSprite("body").setBrush("bust_snake_0" + variant + "_head_01");

        // Boss-статы (раньше применялись ко всем змеям через подменённый скрипт)
        local b = _e.getBaseProperties();
        b.Initiative          += this.Math.rand(0, 50);
        b.IsAffectedByNight    = false;
        b.IsImmuneToDisarm     = true;
        b.IsImmuneToPoison     = true;
        if (!this.Tactical.State.isScenarioMode() && this.World.getTime().Days >= 20)
        {
          b.MeleeDefense += 5;
          if (this.World.getTime().Days >= 50)
            b.DamageDirectMult += 0.15;
        }

        // Босс не тянет — он плюётся ядом и ротуется
        local hook = _e.getSkills().getSkillByID("actives.serpent_hook");
        if (hook != null) hook.removeSelf();

        _e.getSkills().add(this.new("scripts/skills/actives/serpent_boss_spit_skill"));
        _e.getSkills().add(this.new("scripts/skills/actives/serpent_boss_rotation_skill"));

        _e.m.AIAgent = this.new("scripts/ai/tactical/agents/serpent_boss_agent");
        _e.m.AIAgent.setActor(_e);

        this.logInfo("black_pyramid | Serpent champion: variant=" + variant + ", boss skills + agent applied");
      }

      // === DIREWOLF BOSS ===
      // ВАЖНО: к этому моменту _e.onInit() уже отработал и поставил дефолтного
      // direwolf_agent (без перков, без активок, без бафов). Здесь мы навешиваем
      // на чемпиона: ChampionVariant, флаг isChampionDirewolf, бафы статов,
      // перки (colossus / nimble / fearsome / sundering / devastating),
      // активки (direwolf_line_breaker, direwolf_warcry) и champion_agent.
      // Вся логика — в black_pyramid_direwolf_champion.applyChampionUpgrade().
      // Раньше код для всего этого жил в onInit под условием m.ChampionVariant!=0,
      // но onInit вызывается ДО setupEntity, и поэтому ветка чемпиона была
      // мёртвым кодом — волк-чемпион выпадал без перков/скиллов/агента.
      if (champion == "DirewolfHIGH")
      {
        local variant = 4 + (this.Math.abs(_e.getID()) % 2);
        _e.applyChampionUpgrade(variant);
      }

      // === VAMPIRE / MUMMY BOSS ===
      // Флаг ставим здесь — в самом скрипте мумии нет setupEntity
     if (champion == "Vampire")
      {
        _e.getFlags().add("isChampionMummy_confirmed");
        
        // Удаляем darkflight
        local df = _e.getSkills().getSkillByID("actives.darkflight");
        if (df != null) df.removeSelf();
        
        // Рандомная голова мумии
        local headVariant = this.Math.rand(8, 13);
        local headStr = format("%02d", headVariant);
        _e.m.MummyHead = headStr;
        _e.getSprite("body").setBrush("bust_skeleton_body_08");
        _e.getSprite("head").setBrush("bust_skeleton_head_" + headStr);
        
        // Массивы спрайтов для Reforged (все 3 уровня одинаковые)
        _e.m.BodySprites = [
            "bust_skeleton_body_08",
            "bust_skeleton_body_08",
            "bust_skeleton_body_08"
        ];
        _e.m.HeadSprites = [
            "bust_skeleton_head_" + headStr,
            "bust_skeleton_head_" + headStr,
            "bust_skeleton_head_" + headStr
        ];
        if ("VampireBloodHeadSprites" in _e.m)
        {
            _e.m.VampireBloodHeadSprites = [
                ["bust_base_undead"],
                ["bust_base_undead"],
                ["bust_base_undead"]
            ];
        }
        
        // Скрываем вампирские слои
        local toHide = [
            "hair", "beard", "beard_top", "head_detail", "body_detail",
            "dirt", "body_blood", "rf_vampire_blood_head", "old_rf_vampire_blood_head"
        ];
        foreach (name in toHide)
        {
            if (_e.hasSprite(name))
            {
                _e.getSprite(name).Visible = false;
                _e.getSprite(name).Alpha = 0;
            }
        }
        foreach (name in ["old_body", "old_head"])
        {
            if (_e.hasSprite(name))
            {
                _e.getSprite(name).Visible = false;
                _e.getSprite(name).Alpha = 0;
                _e.getSprite(name).setBrush("bust_base_undead");
            }
        }
        
        // AI скелета + иммунитеты
        _e.m.AIAgent = this.new("scripts/ai/tactical/agents/skeleton_melee_agent");
        _e.m.AIAgent.setActor(_e);
        _e.m.BaseProperties.IsImmuneToPoison = true;
        _e.m.BaseProperties.IsImmuneToBleeding = true;
        
        _e.getFlags().add("isChampionMummy");
        _e.getSkills().add(this.new("scripts/skills/effects/mummy_miasma_aura_skill"));
        this.logInfo("black_pyramid | Mummy champion flag set, darkflight removed, head=" + headStr);
      }

      // Логика спрайтов и скиллов GhoulHIGH выше ^

    }
  }
  /* Modifications end */

  _e.assignRandomEquipment();

  if (("Name" in _t) && _t.Name != "")
  {
    _e.setName(_t.Name);
    _e.m.IsGeneratingKillName = false;
  }

  if (!this.World.getTime().IsDaytime && _e.getBaseProperties().IsAffectedByNight)
  {
    _e.getSkills().add(this.new("scripts/skills/special/night_effect"));
  }
}
});

// Named throwing weapons (named_javelin / named_throwing_axe) should drop as
// loot even when the stack has been thrown empty (0/AmmoMax), where vanilla
// drops nothing. That is the ONLY behavioural difference from vanilla here.
//
// FIX: this used to OVERWRITE isDroppedAsLoot with a full copy of the vanilla
// body. mods_hookBaseClass fires at inherit time — AFTER Modern Hooks has
// already patched the class — so that assignment lands last and silently
// wipes every other mod's wrapper on weapon.isDroppedAsLoot (Reforged's
// guaranteed player-weapon drops, Challenges' drop-chance setting, Proper
// Necro's raise-without-losing-loot logic, etc.). It is now a WRAPPER: we
// capture the current isDroppedAsLoot (with all other mods' wrappers intact)
// and delegate to it, only temporarily faking Ammo for named throwables. The
// mod's behaviour is preserved, the hook chain is not broken, and this
// survives future vanilla changes to isDroppedAsLoot.
::mods_hookBaseClass("items/weapons/weapon", function (o) {
  while (!("isDroppedAsLoot" in o)) o = o[o.SuperName];
  local isDroppedAsLoot = o.isDroppedAsLoot;
  o.isDroppedAsLoot = function ()
  {
    if (this.m.AmmoMax <= 1 || !this.isItemType(this.Const.Items.ItemType.Named))
      return isDroppedAsLoot.call(this);
    local ammo = this.m.Ammo;
    this.m.Ammo = 1;   // named throwing weapon drops regardless of stack state
    local res = isDroppedAsLoot.call(this);
    this.m.Ammo = ammo;
    return res;
  }
});

});



// ────────────────────────────────────────────────
// Spider boss: восстановление спрайтов в onInit
// (spider.onInit() сбрасывает спрайты на случайный вариант 1-4)
// и кастомная смерть с разбеганием миньонов
// ────────────────────────────────────────────────
::mods_hookExactClass("entity/tactical/enemies/spider", function(o) {
    local originalOnDeath = o.onDeath;
    local originalOnInit  = o.onInit;

    o.onInit = function()
    {
        originalOnInit();

        if (!this.getFlags().has("isChampionSpider")) return;

        this.getSprite("socket").setBrush("bust_miniboss_beast_x");

        local v = 5;
        this.getSprite("body").setBrush("bust_spider_body_0" + v);
        this.getSprite("head").setBrush("bust_spider_head_0" + v);
        this.getSprite("legs_back").setBrush("bust_spider_legs_back_0" + v);
        this.getSprite("legs_front").setBrush("bust_spider_legs_front_0" + v);
        // FIX: bust_spider_01_injured отсутствует в моде -> пустой image на injury sprite
        this.getSprite("injury").setBrush("bust_spider_0" + v + "_injured");
        this.getSprite("injury").Visible = false;

        this.setSize(1.0);
        local liftOffset = this.createVec(0, -8.0);
        foreach (s in ["body", "head", "injury", "legs_back", "legs_front"])
        {
            this.setSpriteOffset(s, liftOffset);
        }

        if (this.getSkills().getSkillByID("actives.spider_boss_web_spawn") == null)
            this.getSkills().add(this.new("scripts/skills/actives/spider_boss_web_spawn_skill"));
        this.m.AIAgent = this.new("scripts/ai/tactical/agents/spider_boss_agent");
        this.m.AIAgent.setActor(this);

        this.logInfo("black_pyramid | Spider champion onInit sprites restored");
    }

    o.onDeath = function(_killer, _skill, _tile, _fatalityType)
    {
        // Элитный красный миньон
        if (this.getFlags().has("isEliteSpiderMinion"))
        {
            if (_tile != null)
            {
                local flip = this.Math.rand(0, 100) < 50;
                this.m.IsCorpseFlipped = flip;
                local scale = this.m.Size;
                local offsetY = -10.0 * (1.0 - scale);
                local offset = this.createVec(0, offsetY);

                local bodyDecal = _tile.spawnDetail("bust_spider_body_06_dead", this.Const.Tactical.DetailFlag.Corpse, flip, offset);
                if (bodyDecal != null) bodyDecal.Scale = scale;

                if (_fatalityType != this.Const.FatalityType.Decapitated) {
                    local headDecal = _tile.spawnDetail("bust_spider_head_06_dead", this.Const.Tactical.DetailFlag.Corpse, flip, offset);
                    if (headDecal != null) headDecal.Scale = scale;
                } else {
                    local layers = ["bust_spider_head_06_dead"];
                    local decap = this.Tactical.spawnHeadEffect(_tile, layers, offset, 0.0, "bust_spider_01_bloodpool");
                    if (decap != null && decap.len() > 0) decap[0].Scale = scale * 0.95;
                }

                this.spawnTerrainDropdownEffect(_tile);
                this.spawnFlies(_tile);
                local tileLoot = this.getLootForTile(_killer, []);
                this.dropLoot(_tile, tileLoot, !flip);
                local corpse = this.generateCorpse(_tile, _fatalityType, _killer);
                _tile.Properties.set("Corpse", corpse);
                this.Tactical.Entities.addCorpse(_tile);
            }
            this.actor.onDeath(_killer, _skill, _tile, _fatalityType);
            return;
        }

        // Обычный паук
        if (!this.getFlags().has("isChampionSpider")) {
            return originalOnDeath(_killer, _skill, _tile, _fatalityType);
        }

        // Босс — миньоны разбегаются
        this.logInfo("black_pyramid | Spider champion onDeath ACTIVE");

        // Все следующие операции (миньоны, спрайты трупа, лут) обёрнуты в
        // try/catch с подробным логированием. Если в одной из секций что-то
        // упадёт (например, отсутствующий brush для трупа или нул-сущность
        // в списке миньонов) — это НЕ должно блокировать дроп карты и
        // золота. Раньше любая ошибка в первой половине onDeath ломала
        // выполнение и лут не падал.
        try {
            local entities = this.Tactical.Entities.getInstancesOfFaction(this.getFaction());
            foreach (e in entities)
            {
                if (e == null) continue;
                if (e.getID() == this.getID()) continue;
                if (e.getFlags().has("isSpiderlingMinion"))
                {
                    e.getBaseProperties().Bravery = 0;
                    e.setMoraleState(this.Const.MoraleState.Fleeing);
                }
            }
        } catch (e1) {
            this.logError("black_pyramid | Spider boss onDeath: minion flee error: " + e1);
        }

        if (_tile == null) {
            // Тайла нет (босс умер вне сцены/при ретрите) — лут дропать некуда,
            // выходим штатно.
            this.actor.onDeath(_killer, _skill, _tile, _fatalityType);
            return;
        }

        local flip = this.Math.rand(0, 100) < 50;
        this.m.IsCorpseFlipped = flip;

        // ─── Спрайты трупа (визуал; ошибки в этой секции НЕ должны блокировать лут) ───
        try {
            local bodySprite = this.getSprite("body");
            local headSprite = this.getSprite("head");
            local bodyBrushDead = bodySprite.getBrush().Name + "_dead";
            local headBrushDead = headSprite.getBrush().Name + "_dead";
            local scale = bodySprite.Scale;
            local offset = this.createVec(0, -10.0 * (1.0 - scale));

            local bd = _tile.spawnDetail(bodyBrushDead, this.Const.Tactical.DetailFlag.Corpse, flip, offset);
            if (bd != null) { bd.Color = bodySprite.Color; bd.Saturation = bodySprite.Saturation; bd.Scale = scale; }

            if (_fatalityType != this.Const.FatalityType.Decapitated) {
                local hd = _tile.spawnDetail(headBrushDead, this.Const.Tactical.DetailFlag.Corpse, flip, offset);
                if (hd != null) { hd.Color = headSprite.Color; hd.Saturation = headSprite.Saturation; hd.Scale = scale; }
            } else {
                local fx = this.Tactical.spawnHeadEffect(_tile, [headBrushDead], offset, 0.0, "bust_spider_01_bloodpool");
                if (fx != null && fx.len() > 0) { fx[0].Color = headSprite.Color; fx[0].Saturation = headSprite.Saturation; fx[0].Scale = scale * 0.95; }
            }

            if (_skill && _skill.getProjectileType() == this.Const.ProjectileType.Arrow) {
                local ad = _tile.spawnDetail(bodyBrushDead + "_arrows", this.Const.Tactical.DetailFlag.Corpse, flip, offset);
                if (ad != null) ad.Scale = scale;
            }
            if (_fatalityType == this.Const.FatalityType.Disemboweled) {
                local gd = _tile.spawnDetail("bust_spider_gut", this.Const.Tactical.DetailFlag.Corpse, flip);
                if (gd != null) gd.Scale = scale;
            } else if (_fatalityType == this.Const.FatalityType.Smashed) {
                local sd = _tile.spawnDetail("bust_spider_skull", this.Const.Tactical.DetailFlag.Corpse, flip);
                if (sd != null) sd.Scale = scale;
            }

            this.spawnTerrainDropdownEffect(_tile);
            this.spawnFlies(_tile);
        } catch (e2) {
            this.logError("black_pyramid | Spider boss onDeath: corpse sprite error (loot will still drop): " + e2);
        }

        // ─── ЛУТ. КРИТИЧЕСКАЯ СЕКЦИЯ — должна выполниться при любых ошибках выше ───
        try {
            local deathLoot = this.getItems().getDroppableLoot(_killer);
            local tileLoot = this.getLootForTile(_killer, deathLoot);

            // Босс-паук с шансом 75% роняет золотой слиток.
            if (this.Math.rand(1, 100) <= 75)
            {
                tileLoot.push(this.new("scripts/items/loot/gold_ingot_item"));
                this.logInfo("black_pyramid | Spider boss: gold ingot added to loot");
            }

            // Карточка босса — 100% шанс пока у отряда её нет.
            local spiderHasCard = ::black_pyramid_hasCard("misc.spider_card");
            this.logInfo("black_pyramid | Spider card check. Boss: " + this.getName() + ". Already have: " + spiderHasCard.tostring());
            if (!spiderHasCard)
            {
                this.logInfo("black_pyramid | Spider card DROP!");
                ::black_pyramid_markCardDropped("misc.spider_card");
                local card = this.new("scripts/items/misc/spider_card_item");
                card.m.BossName = this.getName();
                tileLoot.push(card);
            }

            // Кольцо со зверя-босса: паук — 25% синее / 60% жёлтое / 15% фиолетовое
            local spiderRing = ::bp_makeBeastRing(this, [25, 60, 15]);
            if (spiderRing != null) tileLoot.push(spiderRing);

            this.dropLoot(_tile, tileLoot, !flip);
            this.logInfo("black_pyramid | Spider boss loot dropped: " + tileLoot.len() + " items");
        } catch (e3) {
            this.logError("black_pyramid | Spider boss onDeath: LOOT DROP FAILED: " + e3);
        }

        // ─── Труп для авто-loot после боя ───
        try {
            local corpse = this.generateCorpse(_tile, _fatalityType, _killer);
            _tile.Properties.set("Corpse", corpse);
            this.Tactical.Entities.addCorpse(_tile);
        } catch (e4) {
            this.logError("black_pyramid | Spider boss onDeath: corpse generation error: " + e4);
        }

        this.actor.onDeath(_killer, _skill, _tile, _fatalityType);
    }
});

// ── Lindwurm tail: кастомная смерть для хвоста чемпиона ─────────
::mods_hookExactClass("entity/tactical/enemies/lindwurm_tail", function(o) {
    local originalOnDeath = o.onDeath;

    o.onDeath = function(_killer, _skill, _tile, _fatalityType)
    {
        if (!this.getFlags().has("isChampionLindwurm")) {
            return originalOnDeath(_killer, _skill, _tile, _fatalityType);
        }

        local flip = this.Math.rand(0, 100) < 50;
        if (_tile != null) {
            this.m.IsCorpseFlipped = flip;
            local body = this.getSprite("body");
            // brush уже bust_lindwurm_tail_02 → + _dead
            local tailBrushDead = body.getBrush().Name + "_dead";
            local decal = _tile.spawnDetail(tailBrushDead, this.Const.Tactical.DetailFlag.Corpse, flip);
            if (decal != null) { decal.Color = body.Color; decal.Saturation = body.Saturation; decal.Scale = 0.95; }
            this.spawnTerrainDropdownEffect(_tile);
        }
        local tileLoot = this.getLootForTile(_killer, []);
        this.dropLoot(_tile, tileLoot, !flip);
        local corpse = this.generateCorpse(_tile, _fatalityType, _killer);
        if (_tile == null) this.Tactical.Entities.addUnplacedCorpse(corpse);
        else { _tile.Properties.set("Corpse", corpse); this.Tactical.Entities.addCorpse(_tile); }
        this.actor.onDeath(_killer, _skill, _tile, _fatalityType);
    }
});

// ── DEBUG: HP хвоста линдвурма (ищем основной баг) ─────────────────────────────
// Гипотеза про Hardened ПРОВЕРЕНА: Hardened ЗАДУМАЛ хвосту 500 HP
// (::Const.Tactical.Actor.HD_LindwurmTail.Hitpoints = 500) — 1 HP это НЕ задумка.
// Подозрение: в hd lindwurm_tail.onInit сперва actor.onInit() (ставит ТЕКУЩИЕ hp из
// базовых свойств), и лишь ПОТОМ HD_onInitStatsAndSkills() пишет базе Hitpoints=500;
// create у хвоста ВЫПИЛЕН (wipeClass), поэтому на момент actor.onInit() база = дефолт.
// Принудительную починку hp НЕ ставим — нужно увидеть в логе сырое текущее/макс hp,
// базу и позицию хвоста, чтобы подтвердить корень. Фикс добавим после прогона логов.
if (!("BP_DebugLindwurm" in this.getroottable())) ::BP_DebugLindwurm <- true;   // лог вкл.; выключить перед релизом

// ВНИМАНИЕ: не хукаем onSpawned у lindwurm_tail — такого метода у класса НЕТ
// (modern_hooks падает на "the index 'onSpawned' does not exist"). Всю инфу по хвосту
// (HP/база/позиция) логируем из хука головы — к концу её onInit хвост уже заспавнен
// (setupTail) и заполнен (общий post-onInit fill Hardened), так что HP уже итоговый.
::mods_hookExactClass("entity/tactical/enemies/lindwurm", function(o) {
    if (!("onInit" in o)) return;
    local origOnInit = o.onInit;
    o.onInit = function()
    {
        origOnInit();
        if (!::BP_DebugLindwurm) return;
        local tile = this.isPlacedOnMap() ? this.getTile() : null;
        local tail = ("Tail" in this.m && this.m.Tail != null && !this.m.Tail.isNull()) ? this.m.Tail : null;
        local tailInfo = "null (ещё не заспавнен?)";
        if (tail != null)
        {
            local ttile = tail.isPlacedOnMap() ? tail.getTile() : null;
            tailInfo = tail.getName() + " HP=" + tail.getHitpoints() + "/" + tail.getHitpointsMax()
                + " baseHP=" + tail.getBaseProperties().Hitpoints
                + " pos=" + (ttile != null ? (ttile.Coords.X + "," + ttile.Coords.Y) : "off-map");
        }
        this.logInfo("black_pyramid | DBG lindwurm onInit: " + this.getName()
            + " HP=" + this.getHitpoints() + "/" + this.getHitpointsMax()
            + " champion=" + this.getFlags().has("isChampionLindwurm")
            + " pos=" + (tile != null ? (tile.Coords.X + "," + tile.Coords.Y) : "off-map")
            + " | Tail: " + tailInfo);
    };
});

// ── Nachzehrer (GhoulHIGH) champion: восстановление скиллов + дроп карточки + освобождение проглоченных ──
::mods_hookExactClass("entity/tactical/enemies/ghoul", function(o) {
    local originalOnInit       = o.onInit;
    local originalOnDeath      = o.onDeath;
    local originalOnAfterDeath = o.onAfterDeath;

    o.onInit = function()
    {
        originalOnInit();
        if (!this.getFlags().has("isChampionGhoul")) return;

        local variant = 5 + (this.Math.abs(this.getID()) % 2);
        this.getSprite("body").setBrush("bust_ghoul_body_0" + variant);
        this.getSprite("head").setBrush("bust_ghoul_0" + variant + "_head_01");
        local inj = this.getSprite("injury");
        inj.setBrush("bust_ghoul_0" + variant + "_injured");
        inj.Visible = false; inj.Alpha = 255;
        if (this.hasSprite("socket")) this.getSprite("socket").setBrush("bust_miniboss_beast_x");

if (!("BossVariant" in this.m)) this.m.BossVariant <- variant;
this.m.BossVariant = variant;

this.grow = function(_instant = false)
{
  if (this.m.Size < 3) this.m.Size = 3;
  local body = this.getSprite("body");
  body.Saturation = this.Math.maxf(0.5, body.Saturation - 0.05);
  body.varyColor(0.02, 0.01, 0.0);
  this.setHitpoints(this.getHitpointsMax());
  local v = this.m.BossVariant;
  this.getSprite("body").setBrush("bust_ghoul_body_0" + v);
  this.getSprite("head").setBrush("bust_ghoul_0" + v + "_head_01");
  this.getSprite("injury").setBrush("bust_ghoul_0" + v + "_injured");
  this.getSprite("injury").Visible = false;
  this.setDirty(true);
};

this.onUpdateInjuryLayer = function()
{
  local v = this.m.BossVariant;
  this.getSprite("body").setBrush("bust_ghoul_body_0" + v);
  this.getSprite("head").setBrush("bust_ghoul_0" + v + "_head_01");
  this.getSprite("injury").setBrush("bust_ghoul_0" + v + "_injured");
  this.getSprite("injury").Visible = false;
  this.setDirty(true);
};

        if (this.getSkills().getSkillByID("effects.ghoul_boss_phases") == null)
            this.getSkills().add(this.new("scripts/skills/effects/ghoul_boss_phases_skill"));
        if (this.getSkills().getSkillByID("actives.ghoul_boss_swallow") == null)
            this.getSkills().add(this.new("scripts/skills/actives/ghoul_boss_swallow_skill"));
        if (this.getSkills().getSkillByID("actives.ghoul_boss_devour_ally") == null)
            this.getSkills().add(this.new("scripts/skills/actives/ghoul_boss_devour_ally_skill"));
        this.m.AIAgent = this.new("scripts/ai/tactical/agents/ghoul_boss_agent");
        this.m.AIAgent.setActor(this);
        this.logInfo("black_pyramid | GhoulHIGH boss onInit: sprites+skills restored");
    }

    o.onDeath = function(_killer, _skill, _tile, _fatalityType)
    {
        originalOnDeath(_killer, _skill, _tile, _fatalityType);
        if (!this.getFlags().has("isChampionGhoul")) return;
        if (_tile == null) return;

        local tileLoot = [];
        if (this.Math.rand(1, 100) <= 75)
            tileLoot.push(this.new("scripts/items/loot/gold_ingot_item"));

        // Нахцерер — один и тот же зверь, но с двумя скинами (m.BossVariant: 5 или 6,
        // выбирается детерминированно от ID босса в setupEntity/onInit).
        //   скин 5 (bust_ghoul_05) -> обычная карточка нахцерера
        //   скин 6 (bust_ghoul_06) -> карточка Старого Нахцерера
        // Это карта-ключ: всего одна на прохождение. Если у отряда уже есть
        // ЛЮБАЯ из двух карточек — больше никакая не выпадает.
        local hasAnyNachCard =
            ::black_pyramid_hasCard("misc.nachzehrer_card") ||
            ::black_pyramid_hasCard("misc.nachzehrer_old_card");

        local variant = ("BossVariant" in this.m) ? this.m.BossVariant
                                                  : (5 + (this.Math.abs(this.getID()) % 2));

        local cardId     = null;
        local cardScript = null;
        if (!hasAnyNachCard)
        {
            if (variant == 6)
            {
                cardId     = "misc.nachzehrer_old_card";
                cardScript = "scripts/items/misc/nachzehrer_old_card_item";
            }
            else
            {
                cardId     = "misc.nachzehrer_card";
                cardScript = "scripts/items/misc/nachzehrer_card_item";
            }
        }

        this.logInfo("black_pyramid | Nachzehrer card check. Boss: " + this.getName() + ". variant=" + variant + " hasAnyNachCard=" + hasAnyNachCard.tostring() + " -> " + (cardId == null ? "none" : cardId));
        if (cardScript != null)
        {
            this.logInfo("black_pyramid | Nachzehrer card DROP: " + cardId);
            ::black_pyramid_markCardDropped(cardId);
            local card = this.new(cardScript);
            card.m.BossName = this.getName();
            tileLoot.push(card);
        }
        // Кольцо со зверя-босса: нахцерер — 25% синее / 60% жёлтое / 15% фиолетовое
        local nachRing = ::bp_makeBeastRing(this, [25, 60, 15]);
        if (nachRing != null) tileLoot.push(nachRing);
        if (tileLoot.len() > 0) this.dropLoot(_tile, tileLoot, false);
    }

    o.onAfterDeath = function(_tile)
    {
        if (!this.getFlags().has("isChampionGhoul")) { originalOnAfterDeath(_tile); return; }
        if (_tile == null) return;
        // Освобождаем братьев из кастомного swallow
        local bossSwallow = this.getSkills().getSkillByID("actives.ghoul_boss_swallow");
        if (bossSwallow != null) bossSwallow.releaseAll(_tile);
        // Освобождаем из ванильного swallow_whole на случай если он тоже сработал
        local vanillaSwallow = this.getSkills().getSkillByID("actives.swallow_whole");
        if (vanillaSwallow != null && vanillaSwallow.getSwallowedEntity() != null)
        {
            local e = vanillaSwallow.getSwallowedEntity();
            this.Tactical.addEntityToMap(e, _tile.Coords.X, _tile.Coords.Y);
            e.getFlags().set("Devoured", false);
            local slime = e.getSprite("dirt");
            slime.setBrush("bust_slime"); slime.Visible = true;
        }
    }
});
::mods_hookExactClass("entity/tactical/enemies/lindwurm", function(o) {
    local originalOnDeath = o.onDeath;

    o.onDeath = function(_killer, _skill, _tile, _fatalityType)
    {
        if (!this.getFlags().has("isChampionLindwurm")) {
            return originalOnDeath(_killer, _skill, _tile, _fatalityType);
        }

        this.logInfo("black_pyramid | Lindwurm champion onDeath ACTIVE");

        if (_tile == null) { this.actor.onDeath(_killer, _skill, _tile, _fatalityType); return; }

        local flip = this.Math.rand(0, 100) < 50;
        this.m.IsCorpseFlipped = flip;
        local bodySprite = this.getSprite("body");
        local headSprite = this.getSprite("head");
        local bodyBrushDead = bodySprite.getBrush().Name + "_dead";
        local headBrushDead = headSprite.getBrush().Name + "_dead";

        local bd = _tile.spawnDetail(bodyBrushDead, this.Const.Tactical.DetailFlag.Corpse, flip);
        if (bd != null) { bd.Color = bodySprite.Color; bd.Saturation = bodySprite.Saturation; bd.Scale = 1.05; }

        if (_fatalityType != this.Const.FatalityType.Decapitated) {
            local hd = _tile.spawnDetail(headBrushDead, this.Const.Tactical.DetailFlag.Corpse, flip);
            if (hd != null) { hd.Color = headSprite.Color; hd.Saturation = headSprite.Saturation; hd.Scale = 0.95; }
        } else {
            local fx = this.Tactical.spawnHeadEffect(_tile, [headBrushDead], this.createVec(0, 0), 0.0, "bust_lindwurm_head_01_bloodpool");
            if (fx != null && fx.len() > 0) { fx[0].Color = headSprite.Color; fx[0].Saturation = headSprite.Saturation; fx[0].Scale = 0.95; }
        }

        if (_skill && _skill.getProjectileType() == this.Const.ProjectileType.Arrow) {
            local d = _tile.spawnDetail(bodyBrushDead + "_arrows", this.Const.Tactical.DetailFlag.Corpse, flip);
            if (d) d.Scale = 1.05;
        } else if (_skill && _skill.getProjectileType() == this.Const.ProjectileType.Javelin) {
            local d = _tile.spawnDetail(bodyBrushDead + "_javelin", this.Const.Tactical.DetailFlag.Corpse, flip);
            if (d) d.Scale = 1.05;
        }

        this.spawnTerrainDropdownEffect(_tile);
        this.spawnFlies(_tile);
        local tileLoot = this.getLootForTile(_killer, []);

        // Линдвурм: шанс слитка 85%
        if (this.Math.rand(1, 100) <= 85)
        {
            tileLoot.push(this.new("scripts/items/loot/gold_ingot_item"));
        }
        local lindwurmRoll = this.Math.rand(1, 100);
        local lindwurmHasCard = ::black_pyramid_hasCard("misc.lindwurm_card");
        this.logInfo("black_pyramid | Lindwurm card roll: " + lindwurmRoll + "/100. Boss: " + this.getName() + ". Already have: " + lindwurmHasCard.tostring());
        if (lindwurmRoll <= 100 && !lindwurmHasCard)
        {
            this.logInfo("black_pyramid | Lindwurm card DROP!");
            ::black_pyramid_markCardDropped("misc.lindwurm_card");
            local card = this.new("scripts/items/misc/lindwurm_card_item");
            card.m.BossName = this.getName();
            tileLoot.push(card);
        }

        // Кольцо со зверя-босса: линдвурм — 20% синее / 55% жёлтое / 25% фиолетовое
        local lindwurmRing = ::bp_makeBeastRing(this, [20, 55, 25]);
        if (lindwurmRing != null) tileLoot.push(lindwurmRing);

        this.dropLoot(_tile, tileLoot, !flip);
        local corpse = this.generateCorpse(_tile, _fatalityType, _killer);
        _tile.Properties.set("Corpse", corpse);
        this.Tactical.Entities.addCorpse(_tile);
        this.actor.onDeath(_killer, _skill, _tile, _fatalityType);
    }
});


// ────────────────────────────────────────────────
// Serpent boss: восстановление boss-навыков/AI после загрузки сейва
// + дроп слитка золота и карточки змеи (только для босса)
// Гейт: флаг isChampionSerpent. Обычные змеи идут по ванильным веткам.
// ────────────────────────────────────────────────
::mods_hookExactClass("entity/tactical/enemies/serpent", function(o) {
    local originalOnInit         = o.onInit;
    local originalGetLootForTile = o.getLootForTile;

    o.onInit = function()
    {
        originalOnInit();

        if (!this.getFlags().has("isChampionSerpent")) return;

        // На случай восстановления из сейва: переcоздаём boss-скиллы / AI / спрайт
        if (this.getSkills().getSkillByID("actives.serpent_boss_spit") == null)
            this.getSkills().add(this.new("scripts/skills/actives/serpent_boss_spit_skill"));
        if (this.getSkills().getSkillByID("actives.serpent_boss_rotation") == null)
            this.getSkills().add(this.new("scripts/skills/actives/serpent_boss_rotation_skill"));

        local hook = this.getSkills().getSkillByID("actives.serpent_hook");
        if (hook != null) hook.removeSelf();

        this.m.AIAgent = this.new("scripts/ai/tactical/agents/serpent_boss_agent");
        this.m.AIAgent.setActor(this);

        if (("Variant" in this.m) && this.m.Variant >= 4)
            this.getSprite("body").setBrush("bust_snake_0" + this.m.Variant + "_head_01");
    }

    o.getLootForTile = function( _killer, _loot )
    {
        if (!this.getFlags().has("isChampionSerpent"))
            return originalGetLootForTile(_killer, _loot);

        // Boss-only: слиток золота + карточка змеи (если ещё не получена)
        if (_killer == null
            || _killer.getFaction() == this.Const.Faction.Player
            || _killer.getFaction() == this.Const.Faction.PlayerAnimals)
        {
            if (this.Math.rand(1, 100) <= 75)
                _loot.push(this.new("scripts/items/loot/gold_ingot_item"));

            local serpentHasCard = ::black_pyramid_hasCard("misc.serpent_card");
            this.logInfo("black_pyramid | Serpent card check. Boss: " + this.getName() + ". Already have: " + serpentHasCard.tostring());
            if (!serpentHasCard)
            {
                this.logInfo("black_pyramid | Serpent card DROP!");
                ::black_pyramid_markCardDropped("misc.serpent_card");
                local card = this.new("scripts/items/misc/serpent_card_item");
                card.m.BossName = this.getName();
                _loot.push(card);
            }

            // Кольцо со зверя-босса: змея — 20% синее / 55% жёлтое / 25% фиолетовое
            local serpentRing = ::bp_makeBeastRing(this, [20, 55, 25]);
            if (serpentRing != null) _loot.push(serpentRing);
        }

        return originalGetLootForTile(_killer, _loot);
    }
});

// ────────────────────────────────────────────────
// Spider boss: восстановление boss-навыков и AI-агента после загрузки сейва.
// Гейт: флаг isChampionSpider (он serialized через Flags). Обычные пауки идут
// мимо — без изменений.
//
// Почему это нужно: на свежем спавне setupEntity уже добавил skills и поставил
// agent, но agent не сериализуется, а у части скиллов IsSerialized=false. После
// save/load босс-паук оставался с правильным флагом и спрайтом, но без агента
// и без active web spawn.
// ────────────────────────────────────────────────
::mods_hookExactClass("entity/tactical/enemies/spider", function(o) {
    local originalOnInit = o.onInit;

    o.onInit = function()
    {
        originalOnInit();

        if (!this.getFlags().has("isChampionSpider")) return;

        // Восстановление скиллов (если их нет)
        if (this.getSkills().getSkillByID("effects.spider_boss_phases") == null)
            this.getSkills().add(this.new("scripts/skills/effects/spider_boss_phases_skill"));
        if (this.getSkills().getSkillByID("actives.spider_boss_web_spawn") == null)
            this.getSkills().add(this.new("scripts/skills/actives/spider_boss_web_spawn_skill"));

        // Восстановление спрайтов босса (вариант 5)
        local v = 5;
        this.getSprite("body").setBrush("bust_spider_body_0" + v);
        this.getSprite("head").setBrush("bust_spider_head_0" + v);
        this.getSprite("legs_back").setBrush("bust_spider_legs_back_0" + v);
        this.getSprite("legs_front").setBrush("bust_spider_legs_front_0" + v);
        // FIX: bust_spider_01_injured отсутствует в моде, используем существующий 05
        this.getSprite("injury").setBrush("bust_spider_0" + v + "_injured");

        // Восстановление AI-агента
        this.m.AIAgent = this.new("scripts/ai/tactical/agents/spider_boss_agent");
        this.m.AIAgent.setActor(this);

        this.logInfo("black_pyramid | Spider boss onInit: skills + agent + sprites restored");
    }
});
