local BP = ::LocalBlackPyramid;
local gt = this.getroottable();
local troop = gt.Const.World.Spawn.Troops;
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
    BP.Champions[troop[c].Script] <- c;
}

BP.upgrade <- function( _e, champion )
{
     local faction = this.World.FactionManager.getFaction(_e.getFaction());
     local orc = faction != null && faction.getType() == this.Const.FactionType.Orcs;
     _e.getSprite("miniboss").setBrush(orc ? "bust_miniboss_greenskins" : "bust_miniboss");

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
             if (::Elemental.enabled())
          {
            local hp={Vampire=620,Lindwurm=1280,GhoulHIGH=420,Spider=320,DirewolfHIGH=340,Serpent=260};
            if (stat=="Hitpoints" && champion in hp) value=hp[champion];
            if (champion=="Vampire" && stat=="Armor")
            {
              value=clone value;
              value[::Const.BodyPart.Head]=460;
              value[::Const.BodyPart.Body]=480;
              _e.getBaseProperties().ArmorMax=clone value;
            }
            if (champion=="Lindwurm" && stat=="DamageDirectMult") value=1.45;
          }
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
     if (champion == "Spider") BP.setupSpider(_e);
     if (champion == "GhoulHIGH") BP.setupGhoul(_e);

     if (champion == "Lindwurm")
     {
       _e.getFlags().add("isChampionLindwurm");

       _e.getSprite("body").setBrush("bust_lindwurm_body_02");
       _e.getSprite("head").setBrush("bust_lindwurm_head_02");
       _e.getSprite("body").Scale = 1.2;
       _e.getSprite("head").Scale = 1.4;

       if (_e.m.Tail != null && !::MSU.isNull(_e.m.Tail)) {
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

       BP.setupSerpent(_e);
     }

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
};
