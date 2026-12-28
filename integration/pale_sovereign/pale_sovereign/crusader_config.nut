// Crusader Faction (PaleCrusaders) configuration, tail-appended enums, entity stats, and MSU settings helpers.
local S = ::PaleSovereign;

S.CrusaderDefaults <- {
    PaleCrusaders_Enabled = true,
    PaleCrusaders_AllOrigins = false,
    PaleCrusaders_Intensity = 1.0,
    PaleCrusaders_DayFallback = 0,
    PaleCrusaders_EnhanceDavkul = true
};

S.getCrusaderSetting <- function( _id, _fallback = null )
{
    try
    {
        if ("MSU" in this && this.MSU != null)
        {
            local setting = this.MSU.ModSettings.getSetting(_id);
            if (setting != null)
                return setting.getValue();
        }
    }
    catch (e) {}
    if (_id in this.CrusaderDefaults)
        return this.CrusaderDefaults[_id];
    return _fallback;
};

S.isCrusadersEnabled <- function()
{
    if (!this.getCrusaderSetting("PaleCrusaders_Enabled", true))
        return false;
    return this.isActive() || this.getCrusaderSetting("PaleCrusaders_AllOrigins", false);
};

S.crusaderIntensityMult <- function()
{
    local v = 1.0;
    try { v = this.getCrusaderSetting("PaleCrusaders_Intensity", 1.0).tofloat(); } catch (e) { v = 1.0; }
    return ::Math.maxf(0.5, ::Math.minf(2.0, v));
};

// Late-game Crusader resource scaling: 1.0 before Day 120; steps to 1.20 (+20%) at Day 120 and scales linearly to 1.45 (+45%) at Day 240+.
S.crusaderLateGameResourceMult <- function( _days = null )
{
    local d = 0;
    try
    {
        if (_days != null)
            d = _days;
        else if (("World" in ::getroottable()) && ::World != null && ("getTime" in ::World) && ::World.getTime() != null)
            d = ::World.getTime().Days;
    }
    catch (e) { d = 0; }
    if (d < 120)
        return 1.0;
    local progress = ::Math.minf(1.0, ::Math.maxf(0.0, (d - 120.0) / 120.0));
    return 1.20 + 0.25 * progress;
};

// Returns true strictly for dedicated PaleCrusader* entity types (excluding Northern Noble / Southern City-State coalition auxiliaries).
S.isPureCrusaderEntityType <- function( _entityType )
{
    if (_entityType == null)
        return false;
    return ("PaleCrusaderMonk" in ::Const.EntityType) && _entityType >= ::Const.EntityType.PaleCrusaderMonk
        && ("PaleCrusaderBossChiefWitchHunter" in ::Const.EntityType) && _entityType <= ::Const.EntityType.PaleCrusaderBossChiefWitchHunter;
};

S.isSouthernAuxEntityType <- function( _entityType )
{
    if (_entityType == null)
        return false;
    local E = ::Const.EntityType;
    foreach (k in ["Conscript", "ConscriptPolearm", "Officer", "Gunner", "Assassin", "Engineer", "Mortar", "Slave"])
    {
        if ((k in E) && _entityType == E[k])
            return true;
    }
    return false;
};

S.ActiveAuxBannerOverride <- null;
S.AuxBattleNobleBanner <- null;
S.AuxBattleSouthBanner <- null;

S.resetCrusaderAuxBattleBanners <- function()
{
    this.ActiveAuxBannerOverride = null;
    this.AuxBattleNobleBanner = null;
    this.AuxBattleSouthBanner = null;
};

// Pick a valid NobleHouse banner (1..10) or OrientalCityState banner (12..14) so auxiliary human troops inside PaleCrusaders parties never request missing brush ID 91.
S.resolveCrusaderAuxBanner <- function( _isSouthern )
{
    if (_isSouthern)
    {
        if (this.AuxBattleSouthBanner != null)
            return this.AuxBattleSouthBanner;
        local southBanners = [];
        try
        {
            if (("World" in ::getroottable()) && ::World != null && ("FactionManager" in ::World) && ::World.FactionManager != null)
            {
                foreach (f in ::World.FactionManager.getFactionsOfType(::Const.FactionType.OrientalCityState))
                {
                    if (f != null)
                    {
                        local b = f.getBanner();
                        if (b >= 12 && b <= 14 && southBanners.find(b) == null)
                            southBanners.push(b);
                    }
                }
            }
        }
        catch (e) {}
        this.AuxBattleSouthBanner = southBanners.len() > 0
            ? southBanners[::Math.rand(0, southBanners.len() - 1)]
            : ::Math.rand(12, 14);
        return this.AuxBattleSouthBanner;
    }

    if (this.AuxBattleNobleBanner != null)
        return this.AuxBattleNobleBanner;
    local nobleBanners = [];
    try
    {
        if (("World" in ::getroottable()) && ::World != null && ("FactionManager" in ::World) && ::World.FactionManager != null)
        {
            foreach (f in ::World.FactionManager.getFactionsOfType(::Const.FactionType.NobleHouse))
            {
                if (f != null)
                {
                    local b = f.getBanner();
                    if (b >= 1 && b <= 10 && nobleBanners.find(b) == null)
                        nobleBanners.push(b);
                }
            }
        }
    }
    catch (e2) {}
    this.AuxBattleNobleBanner = nobleBanners.len() > 0
        ? nobleBanners[::Math.rand(0, nobleBanners.len() - 1)]
        : ::Math.rand(1, 10);
    return this.AuxBattleNobleBanner;
};

S.getAuxBannerOverrideForActor <- function( _actor )
{
    if (_actor == null || ::MSU.isNull(_actor))
        return null;
    local et = null;
    try { et = _actor.getType(); } catch (e) { et = null; }
    if (this.isPureCrusaderEntityType(et))
        return null;
    local inCrusaderFac = false;
    try
    {
        if (("PaleCrusaders" in ::Const.Faction) && _actor.getFaction() == ::Const.Faction.PaleCrusaders)
            inCrusaderFac = true;
    }
    catch (e2) {}
    if (!inCrusaderFac)
    {
        try
        {
            local cfac = this.getCrusaderFaction();
            if (cfac != null && _actor.getFaction() == cfac.getID())
                inCrusaderFac = true;
        }
        catch (e3) {}
    }
    if (!inCrusaderFac)
        return null;
    return this.resolveCrusaderAuxBanner(this.isSouthernAuxEntityType(et));
};

// Helper identifying Sanctified Crusader faction actors (for "Avenge Sanctum" ambition damage bonus).
S.isCrusaderActor <- function( _actor )
{
    if (_actor == null || ::MSU.isNull(_actor))
        return false;
    try
    {
        if (("PaleCrusaders" in ::Const.Faction) && _actor.getFaction() == ::Const.Faction.PaleCrusaders)
            return true;
    }
    catch (e) {}
    try
    {
        local cfac = this.getCrusaderFaction();
        if (cfac != null && _actor.getFaction() == cfac.getID())
            return true;
    }
    catch (e2) {}
    try
    {
        local t = _actor.getType();
        if (("PaleCrusaderMonk" in ::Const.EntityType) && t >= ::Const.EntityType.PaleCrusaderMonk
            && ("PaleCrusaderBossChiefWitchHunter" in ::Const.EntityType) && t <= ::Const.EntityType.PaleCrusaderBossChiefWitchHunter)
            return true;
    }
    catch (e3) {}
    return false;
};

// Unified check for undead entities targeted by Crusader +25% Holy Bane and Righteousness Oath.
// Living Necromancers and the living Mentor are intentionally excluded (hunted by Witch Hunter Champions instead).
S.isUndeadTarget <- function( _target )
{
    if (_target == null || ::MSU.isNull(_target))
        return false;
    try
    {
        local flags = _target.getFlags();
        if (flags != null && (flags.has("undead") || flags.has("PalePermanentUndead") || flags.has("PaleSoulbound")
            || flags.has("PaleRaised") || flags.has("PaleGhost") || flags.has("BGP_Guard")))
            return true;
    }
    catch (e) {}
    try
    {
        if (this.isUndead(_target) || this.isSoulbound(_target) || this.isGhost(_target) || this.isChampionActor(_target))
            return true;
    }
    catch (e2) {}
    return false;
};

// ---------------- Tail-append FactionType / Faction / FactionTrait (idempotent) ----------------
if (!("PaleCrusaders" in ::Const.FactionType))
{
    local highestTrait = 0;
    foreach (v in ::Const.FactionTrait)
    {
        if (typeof v == "integer" && v > highestTrait)
            highestTrait = v;
    }

    ::Const.FactionType.PaleCrusaders <- ::Const.FactionType.COUNT;
    ::Const.FactionType.COUNT++;

    ::Const.Faction.PaleCrusaders <- ::Const.Faction.COUNT;
    ::Const.Faction.COUNT++;

    ::Const.FactionColor.push(::createColor("#d49b2a"));
    ::Const.FactionBase.push("bust_base_pale_crusader");
    ::Const.FactionAlliance.push([::Const.Faction.PaleCrusaders]);

    local traitIdx = ++highestTrait;
    ::Const.FactionTrait.PaleCrusaders <- traitIdx;
    while (::Const.FactionTrait.Actions.len() <= traitIdx)
        ::Const.FactionTrait.Actions.push([]);
    ::Const.FactionTrait.Actions[traitIdx] = [
        "scripts/factions/actions/pale_crusader_build_camp_action",
        "scripts/factions/actions/pale_crusader_send_patrol_action",
        "scripts/factions/actions/pale_crusader_send_inquisition_action"
    ];

    if (!("PaleCrusaderTracks" in ::Const.Music))
    {
        ::Const.Music.PaleCrusaderTracks <- [
            "music/pale_crusader_battle_01.ogg",
            "music/pale_crusader_battle_02.ogg"
        ];
    }
    if (!("PaleCrusaderBossTracks" in ::Const.Music))
    {
        ::Const.Music.PaleCrusaderBossTracks <- [
            "music/pale_crusader_hq_boss.ogg"
        ];
    }

    ::Const.Music.BattleTracks.push(::Const.Music.PaleCrusaderTracks);
}

if (::Const.FactionBase.find("bust_base_pale_crusader") == null)
    ::Const.FactionBase.push("bust_base_pale_crusader");

// ---------------- Tail-append AI Behaviors and Agent IDs (idempotent) ----------------
local function registerCrusaderBehavior( _id, _name, _order, _score )
{
    if (_id in ::Const.AI.Behavior.ID)
        return;
    ::MSU.AI.addBehavior(_id, _name, _order, _score);
}

local indictOrder = 18;
try
{
    if ("AttackBow" in ::Const.AI.Behavior.Order && ::Const.AI.Behavior.Order.AttackBow <= indictOrder)
        indictOrder = ::Math.max(1, ::Const.AI.Behavior.Order.AttackBow - 1);
}
catch (e) {}

registerCrusaderBehavior("PaleCrusaderIndictment", "PaleCrusader.Indictment", indictOrder, 180);
registerCrusaderBehavior("PaleCrusaderRedemption", "PaleCrusader.Redemption", ::Const.AI.Behavior.Order.Rally - 1, 220);
registerCrusaderBehavior("PaleCrusaderBlessing", "PaleCrusader.Blessing", ::Const.AI.Behavior.Order.BoostMorale, 150);
registerCrusaderBehavior("PaleCrusaderSanctify", "PaleCrusader.Sanctify", ::Const.AI.Behavior.Order.Hex, 145);
registerCrusaderBehavior("PaleCrusaderHolySmite", "PaleCrusader.HolySmite", ::Const.AI.Behavior.Order.AttackDefault - 1, 165);
registerCrusaderBehavior("PaleCrusaderMercy", "PaleCrusader.Mercy", ::Const.AI.Behavior.Order.BoostMorale, 135);
registerCrusaderBehavior("PaleCrusaderInspiration", "PaleCrusader.Inspiration", ::Const.AI.Behavior.Order.BoostMorale, 140);
registerCrusaderBehavior("PaleCrusaderFlagellate", "PaleCrusader.Flagellate", ::Const.AI.Behavior.Order.Adrenaline, 115);
registerCrusaderBehavior("PaleCrusaderCleanse", "PaleCrusader.Cleanse", ::Const.AI.Behavior.Order.BoostMorale, 145);
registerCrusaderBehavior("PaleCrusaderDevastatingBlow", "PaleCrusader.DevastatingBlow", ::Const.AI.Behavior.Order.AttackDefault - 1, 160);

::MSU.Table.merge(::Const.AI.Agent.ID, {
    PaleCrusaderMonk = "agent.pale_crusader.monk",
    PaleCrusaderPaladin = "agent.pale_crusader.paladin",
    PaleCrusaderPriest = "agent.pale_crusader.priest",
    PaleCrusaderWitchHunter = "agent.pale_crusader.witch_hunter"
});

// ---------------- Names, Titles, and Camp Names ----------------
S.CrusaderNames <- {
    Monk = ["修士安瑟姆", "修士贝内迪克", "修士克莱门特", "修士多米尼克", "修士杰罗姆", "修士格雷戈里", "修士马丁", "修士奥斯瓦德", "修士保禄", "修士托马斯", "修士乌尔里希", "修士维克托"],
    Paladin = ["罗兰爵士", "高文爵士", "雷纳德爵士", "博德温爵士", "齐格弗里德爵士", "特里斯坦爵士", "戈弗雷爵士", "洛萨爵士", "阿尔布雷希特爵士", "康拉德爵士", "亨利希爵士", "迪特里希爵士"],
    Oathbringer = ["宣誓者阿达尔伯特", "宣誓者伯恩哈德", "宣誓者埃克哈特", "宣誓者弗里德里希", "宣誓者冈瑟", "宣誓者哈特曼", "宣誓者利奥波德", "宣誓者鲁道夫", "宣誓者沃尔夫冈"],
    WitchHunter = ["猎巫人所罗门", "猎巫人范海辛", "猎巫人马修", "猎巫人吉迪恩", "猎巫人约书亚", "猎巫人迦勒", "猎巫人以斯拉", "猎巫人撒迦利亚", "猎巫人科尔"],
    Priest = ["神父奥古斯丁", "执事安布罗斯", "神父西里尔", "执事伊格纳修斯", "神父利奥", "执事皮乌斯", "神父西尔维斯特", "神父泰奥多尔"],
    HighPriest = ["大审判官贝尔纳", "大审判官英诺森", "大审判官托尔克马达", "大审判官乌尔班", "大审判官格里高利", "大审判官博尼法斯"],
    OutpostNames = ["圣焰前哨营", "净世巡查垒", "白银岗哨营", "祝圣木栅营", "圣十字前哨", "赎罪巡逻营", "晨曦哨垒", "圣印前哨营"],
    BastionNames = ["净世圣殿大营", "圣光裁决壁垒", "白银十字军垒", "枢机讨伐大营", "晨星圣战军营", "圣焰远征大营", "圣誓铁壁军营"]
};

S.CrusaderTitles <- {
    BattleMonk = ["净血苦修士", "苦行圣拳", "圣火行者", "荆棘苦修者", "铁链赎罪僧", "断罪武僧"],
    Paladin = ["圣殿捍卫者", "白银铁骑", "圣焰执剑者", "净世铁卫", "圣徽骑士"],
    PaladinExemplar = ["圣光裁决官", "圣殿剑圣", "净世先锋", "晨星守卫", "永昼圣骑", "圣焰破阵者"],
    Oathbringer = ["誓约殉道者", "铁血宣誓者", "圣誓先锋", "不屈持誓者", "断骨守誓人"],
    HighPriest = ["枢机审判官", "净世执法者", "圣焰宣道者", "红衣裁决者", "圣典护法"],
    WitchHunterChamp = ["圣银处刑者", "猎魔死神", "暗影裁决手", "焚巫猎手", "断罪银弩"]
};

// ---------------- Named Consecrated Item Pools ----------------
S.CrusaderNamedWeapons <- [
    "weapons/named/named_pale_crusader_greatsword",
    "weapons/named/named_pale_crusader_great_hammer",
    "weapons/named/named_pale_crusader_sword",
    "weapons/named/named_pale_crusader_lance",
    "weapons/named/named_pale_crusader_warhammer",
    "weapons/named/named_pale_crusader_mace",
    "weapons/named/named_pale_crusader_flail",
    "weapons/named/named_pale_crusader_monk_staff",
    "weapons/named/named_pale_crusader_censer_staff",
    "weapons/named/named_pale_crusader_crossbow",
    "weapons/named/named_pale_crusader_inquisitor_crossbow"
];

S.CrusaderNamedShields <- [
    "shields/named/named_pale_crusader_kite_shield",
    "shields/named/named_pale_crusader_tower_shield"
];

S.CrusaderNamedArmors <- [
    "armor/named/named_pale_crusader_battle_monk_coat",
    "armor/named/named_pale_crusader_inquisitor_coat",
    "armor/named/named_pale_crusader_cardinal_plate",
    "armor/named/named_pale_crusader_oath_hauberk",
    "armor/named/named_pale_crusader_paladin_plate",
    "armor/named/named_pale_crusader_exemplar_plate"
];

S.CrusaderNamedHelmets <- [
    "helmets/named/named_pale_crusader_battle_monk_cap",
    "helmets/named/named_pale_crusader_inquisitor_hat",
    "helmets/named/named_pale_crusader_cardinal_crown",
    "helmets/named/named_pale_crusader_oath_helm",
    "helmets/named/named_pale_crusader_paladin_helm",
    "helmets/named/named_pale_crusader_exemplar_helm"
];

// ---------------- Tail-append Crusader Entities via Reforged.Entities.addEntity ----------------
local function registerCrusaderEntity( _key, _name, _icon, _troopDef, _actorDef )
{
    if (_key in ::Const.EntityType)
        return;
    ::Reforged.Entities.addEntity(
        _key,
        _name,
        _name,
        _icon,
        ::Const.FactionType.PaleCrusaders,
        _troopDef,
        _actorDef,
        null
    );
}

registerCrusaderEntity(
    "PaleCrusaderMonk",
    "苦修僧侣",
    "pale_crusader_monk_orientation",
    {
        Variant = 0,
        Strength = 30,
        Cost = 25,
        Row = 0,
        Script = "scripts/entity/tactical/humans/pale_crusader_monk"
    },
    {
        XP = 280,
        ActionPoints = 9,
        Hitpoints = 90,
        Bravery = 90,
        Stamina = 135,
        MeleeSkill = 78,
        RangedSkill = 55,
        MeleeDefense = 18,
        RangedDefense = 12,
        Initiative = 120,
        FatigueRecoveryRate = 18,
        FatigueEffectMult = 1.0,
        MoraleEffectMult = 1.0,
        Armor = [0, 0]
    }
);

registerCrusaderEntity(
    "PaleCrusaderBattleMonk",
    "圣战武僧",
    "pale_crusader_monk_orientation",
    {
        Variant = 2,
        Strength = 44,
        Cost = 38,
        Row = 0,
        Script = "scripts/entity/tactical/humans/pale_crusader_battle_monk",
        NameList = S.CrusaderNames.Monk,
        TitleList = S.CrusaderTitles.BattleMonk
    },
    {
        XP = 400,
        ActionPoints = 9,
        Hitpoints = 115,
        Bravery = 105,
        Stamina = 145,
        MeleeSkill = 88,
        RangedSkill = 60,
        MeleeDefense = 28,
        RangedDefense = 20,
        Initiative = 135,
        FatigueRecoveryRate = 20,
        FatigueEffectMult = 1.0,
        MoraleEffectMult = 1.0,
        Armor = [0, 0]
    }
);

registerCrusaderEntity(
    "PaleCrusaderOathbringer",
    "圣教执誓者",
    "pale_crusader_paladin_orientation",
    {
        Variant = 2,
        Strength = 46,
        Cost = 38,
        Row = 1,
        Script = "scripts/entity/tactical/humans/pale_crusader_oathbringer",
        NameList = S.CrusaderNames.Oathbringer,
        TitleList = S.CrusaderTitles.Oathbringer
    },
    {
        XP = 425,
        ActionPoints = 9,
        Hitpoints = 140,
        Bravery = 135,
        Stamina = 155,
        MeleeSkill = 86,
        RangedSkill = 50,
        MeleeDefense = 25,
        RangedDefense = 8,
        Initiative = 135,
        FatigueRecoveryRate = 17,
        FatigueEffectMult = 1.0,
        MoraleEffectMult = 1.0,
        Armor = [0, 0]
    }
);

registerCrusaderEntity(
    "PaleCrusaderWitchHunter",
    "圣教猎巫人",
    "pale_crusader_witch_orientation",
    {
        Variant = 0,
        Strength = 42,
        Cost = 35,
        Row = 1,
        Script = "scripts/entity/tactical/humans/pale_crusader_witch_hunter"
    },
    {
        XP = 395,
        ActionPoints = 9,
        Hitpoints = 68,
        Bravery = 95,
        Stamina = 135,
        MeleeSkill = 84,
        RangedSkill = 84,
        MeleeDefense = 20,
        RangedDefense = 20,
        Initiative = 132,
        FatigueRecoveryRate = 18,
        FatigueEffectMult = 1.0,
        MoraleEffectMult = 1.0,
        Armor = [0, 0]
    }
);

registerCrusaderEntity(
    "PaleCrusaderWitchHunterChamp",
    "猎巫人冠军",
    "pale_crusader_witch_orientation",
    {
        Variant = 5,
        Strength = 62,
        Cost = 54,
        Row = 2,
        Script = "scripts/entity/tactical/humans/pale_crusader_witch_hunter_champion",
        NameList = S.CrusaderNames.WitchHunter,
        TitleList = S.CrusaderTitles.WitchHunterChamp
    },
    {
        XP = 620,
        ActionPoints = 9,
        Hitpoints = 115,
        Bravery = 115,
        Stamina = 145,
        MeleeSkill = 76,
        RangedSkill = 96,
        MeleeDefense = 24,
        RangedDefense = 38,
        Initiative = 145,
        FatigueRecoveryRate = 20,
        FatigueEffectMult = 1.0,
        MoraleEffectMult = 1.0,
        Armor = [0, 0]
    }
);

registerCrusaderEntity(
    "PaleCrusaderPaladin",
    "圣殿骑士",
    "pale_crusader_paladin_orientation",
    {
        Variant = 2,
        Strength = 54,
        Cost = 46,
        Row = 0,
        Script = "scripts/entity/tactical/humans/pale_crusader_paladin",
        NameList = S.CrusaderNames.Paladin,
        TitleList = S.CrusaderTitles.Paladin
    },
    {
        XP = 525,
        ActionPoints = 9,
        Hitpoints = 155,
        Bravery = 120,
        Stamina = 165,
        MeleeSkill = 96,
        RangedSkill = 55,
        MeleeDefense = 30,
        RangedDefense = 12,
        Initiative = 120,
        FatigueRecoveryRate = 18,
        FatigueEffectMult = 1.0,
        MoraleEffectMult = 1.0,
        Armor = [0, 0]
    }
);

registerCrusaderEntity(
    "PaleCrusaderPaladinExemplar",
    "圣光裁决骑士",
    "pale_crusader_paladin_orientation",
    {
        Variant = 3,
        Strength = 72,
        Cost = 64,
        Row = 1,
        Script = "scripts/entity/tactical/humans/pale_crusader_paladin_exemplar",
        NameList = S.CrusaderNames.Paladin,
        TitleList = S.CrusaderTitles.PaladinExemplar
    },
    {
        XP = 750,
        ActionPoints = 9,
        Hitpoints = 185,
        Bravery = 145,
        Stamina = 185,
        MeleeSkill = 106,
        RangedSkill = 60,
        MeleeDefense = 36,
        RangedDefense = 18,
        Initiative = 130,
        FatigueRecoveryRate = 20,
        FatigueEffectMult = 1.0,
        MoraleEffectMult = 1.0,
        Armor = [0, 0]
    }
);

registerCrusaderEntity(
    "PaleCrusaderPriest",
    "圣教牧师",
    "pale_crusader_priest_orientation",
    {
        Variant = 0,
        Strength = 48,
        Cost = 42,
        Row = 2,
        Script = "scripts/entity/tactical/humans/pale_crusader_priest"
    },
    {
        XP = 475,
        ActionPoints = 9,
        Hitpoints = 105,
        Bravery = 125,
        Stamina = 145,
        MeleeSkill = 72,
        RangedSkill = 50,
        MeleeDefense = 22,
        RangedDefense = 24,
        Initiative = 120,
        FatigueRecoveryRate = 22,
        FatigueEffectMult = 1.0,
        MoraleEffectMult = 1.0,
        Armor = [0, 0]
    }
);

registerCrusaderEntity(
    "PaleCrusaderHighPriest",
    "大审判官",
    "pale_crusader_priest_orientation",
    {
        Variant = 2,
        Strength = 68,
        Cost = 62,
        Row = 3,
        Script = "scripts/entity/tactical/humans/pale_crusader_high_priest",
        NameList = S.CrusaderNames.HighPriest,
        TitleList = S.CrusaderTitles.HighPriest
    },
    {
        XP = 725,
        ActionPoints = 9,
        Hitpoints = 135,
        Bravery = 155,
        Stamina = 175,
        MeleeSkill = 84,
        RangedSkill = 55,
        MeleeDefense = 28,
        RangedDefense = 30,
        Initiative = 130,
        FatigueRecoveryRate = 26,
        FatigueEffectMult = 1.0,
        MoraleEffectMult = 1.0,
        Armor = [0, 0]
    }
);

registerCrusaderEntity(
    "PaleCrusaderBossGrandmaster",
    "圣廷大团长 · 瓦勒里安",
    "pale_crusader_paladin_orientation",
    {
        Variant = 0,
        Strength = 110,
        Cost = 95,
        Row = 0,
        Script = "scripts/entity/tactical/humans/boss/pale_crusader_boss_grandmaster"
    },
    {
        XP = 1200,
        ActionPoints = 9,
        Hitpoints = 260,
        Bravery = 175,
        Stamina = 210,
        MeleeSkill = 115,
        RangedSkill = 65,
        MeleeDefense = 44,
        RangedDefense = 24,
        Initiative = 138,
        FatigueRecoveryRate = 24,
        FatigueEffectMult = 1.0,
        MoraleEffectMult = 1.0,
        Armor = [0, 0]
    }
);

registerCrusaderEntity(
    "PaleCrusaderBossCardinal",
    "红衣主教 · 塞巴斯蒂安",
    "pale_crusader_priest_orientation",
    {
        Variant = 0,
        Strength = 100,
        Cost = 90,
        Row = 3,
        Script = "scripts/entity/tactical/humans/boss/pale_crusader_boss_cardinal"
    },
    {
        XP = 1100,
        ActionPoints = 9,
        Hitpoints = 195,
        Bravery = 185,
        Stamina = 195,
        MeleeSkill = 92,
        RangedSkill = 60,
        MeleeDefense = 34,
        RangedDefense = 36,
        Initiative = 138,
        FatigueRecoveryRate = 28,
        FatigueEffectMult = 1.0,
        MoraleEffectMult = 1.0,
        Armor = [0, 0]
    }
);

registerCrusaderEntity(
    "PaleCrusaderBossChiefWitchHunter",
    "首席猎巫人 · 马尔科姆",
    "pale_crusader_witch_orientation",
    {
        Variant = 0,
        Strength = 100,
        Cost = 90,
        Row = 2,
        Script = "scripts/entity/tactical/humans/boss/pale_crusader_boss_chief_witch_hunter"
    },
    {
        XP = 1100,
        ActionPoints = 9,
        Hitpoints = 165,
        Bravery = 145,
        Stamina = 170,
        MeleeSkill = 88,
        RangedSkill = 108,
        MeleeDefense = 32,
        RangedDefense = 46,
        Initiative = 155,
        FatigueRecoveryRate = 24,
        FatigueEffectMult = 1.0,
        MoraleEffectMult = 1.0,
        Armor = [0, 0]
    }
);

// Initialize fallback spawn list tables prior to AfterHooks DynamicSpawns registration.
foreach (partyID in ["PaleCrusaderPatrol", "PaleCrusaderOutpostSmall", "PaleCrusaderBastion", "PaleCrusaderCrusade", "PaleCrusaderInquisition"])
{
    if (!(partyID in ::Const.World.Spawn))
    {
        local isMixedPatrol = (partyID == "PaleCrusaderPatrol" || partyID == "PaleCrusaderCrusade");
        local fallbackTroops = isMixedPatrol
            ? [
                { Type = ::Const.World.Spawn.Troops.PaleCrusaderMonk, Num = 2 },
                { Type = ::Const.World.Spawn.Troops.PaleCrusaderWitchHunter, Num = 1 },
                { Type = ::Const.World.Spawn.Troops.PaleCrusaderPaladin, Num = 1 },
                { Type = ::Const.World.Spawn.Troops.PaleCrusaderPriest, Num = 1 },
                { Type = ::Const.World.Spawn.Troops.Footman, Num = 1 },
                { Type = ::Const.World.Spawn.Troops.Arbalester, Num = 1 },
                { Type = ::Const.World.Spawn.Troops.Conscript, Num = 1 },
                { Type = ::Const.World.Spawn.Troops.Gunner, Num = 1 }
            ]
            : [
                { Type = ::Const.World.Spawn.Troops.PaleCrusaderMonk, Num = 3 },
                { Type = ::Const.World.Spawn.Troops.PaleCrusaderWitchHunter, Num = 2 },
                { Type = ::Const.World.Spawn.Troops.PaleCrusaderPaladin, Num = 2 },
                { Type = ::Const.World.Spawn.Troops.PaleCrusaderPriest, Num = 1 }
            ];
        ::Const.World.Spawn[partyID] <- [
            {
                Cost = 100,
                Body = "figure_pale_crusader_01",
                Troops = fallbackTroops
            }
        ];
    }
}

// ---------------- Tactical Combat Hooks for Crusader Skills & T4 Sanctuary Aura ----------------
S.isSuppressedByCrusaderT4Aura <- function( _actor )
{
    if (_actor == null || ::MSU.isNull(_actor) || !_actor.isAlive() || !_actor.isPlacedOnMap())
        return false;
    if (!this.isUndeadTarget(_actor))
        return false;
    if (!("State" in ::Tactical) || ::Tactical.State == null || !("Entities" in ::Tactical) || ::Tactical.Entities == null)
        return false;
    local myTile = _actor.getTile();
    foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
    {
        if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !a.isPlacedOnMap())
            continue;
        if (a.isAlliedWith(_actor))
            continue;
        local t4 = a.getSkills().getSkillByID("effects.pale_crusader_aura_t4");
        if (t4 != null && a.getTile().getDistanceTo(myTile) <= t4.getEffectiveRadius())
            return true;
    }
    return false;
};

if ("heal" in ::BGP)
{
    local baseCrusaderBGPHeal = ::BGP.heal;
    ::BGP.heal = function( _a, _amount )
    {
        try
        {
            if (_amount > 0 && S.isSuppressedByCrusaderT4Aura(_a))
                _amount = ::Math.max(1, ::Math.round(_amount * 0.65));
        }
        catch (e) {}
        return baseCrusaderBGPHeal(_a, _amount);
    };
}

if (("Necro" in ::BGP) && ("restoreFlatArmor" in ::BGP.Necro))
{
    local baseCrusaderRestoreArmor = ::BGP.Necro.restoreFlatArmor;
    ::BGP.Necro.restoreFlatArmor = function( _actor, _amount )
    {
        try
        {
            if (_amount > 0 && S.isSuppressedByCrusaderT4Aura(_actor))
                _amount = ::Math.max(1, ::Math.round(_amount * 0.65));
        }
        catch (e) {}
        return baseCrusaderRestoreArmor(_actor, _amount);
    };
}

S.Mod.hook("scripts/skills/racial/vampire_racial", function(q)
{
    q.onTargetHit = @(__original) function( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
    {
        try
        {
            local actor = this.getContainer().getActor();
            if (_damageInflictedHitpoints > 0 && S.isSuppressedByCrusaderT4Aura(actor))
                _damageInflictedHitpoints = ::Math.max(1, ::Math.round(_damageInflictedHitpoints * 0.65));
        }
        catch (e) {}
        return __original(_skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor);
    };
});

S.Mod.hook("scripts/entity/tactical/actor", function(q)
{
    q.MV_onBeforeDeathConfirmed = @(__original) function( _attacker, _skill, _hitInfo )
    {
        __original(_attacker, _skill, _hitInfo);
        if (this.getHitpoints() > 0 || !this.isAlive() || !this.isPlacedOnMap())
            return;
        try
        {
            local saint = this.getSkills().getSkillByID("perk.pale_crusader_undying_saint");
            if (saint != null)
                saint.tryCheatDeath();
        }
        catch (e)
        {
            ::logError("[PaleSovereign] pale_crusader_undying_saint cheat death failed: " + e);
        }
    };

    q.checkMorale = @(__original) function( _change, _difficulty, _type = ::Const.MoraleCheckType.Default, _showIconBeforeMoraleIcon = "", _noNewLine = false )
    {
        if (_change < 0 && _type == ::Const.MoraleCheckType.MentalAttack && this.getSkills().hasSkill("effects.pale_crusader_cleansed_zeal"))
            return false;
        return __original(_change, _difficulty, _type, _showIconBeforeMoraleIcon, _noNewLine);
    };

    q.MV_checkMoraleOnDamageReceived = @(__original) function( _skill, _attacker, _hitInfo )
    {
        try
        {
            if (_hitInfo != null && this.getSkills().hasSkill("trait.pale_crusader_monk_stoic"))
            {
                if (_hitInfo.DamageRegular < ::Math.max(15, ::Math.floor(this.getHitpointsMax() * 0.25)))
                    return;
            }
        }
        catch (e) {}

        // Cleansed Zeal fear immunity: neutralize attacker's Fearsome / ThreatOnHit morale penalty while keeping normal HP-loss morale checks.
        local suppressThreat = false;
        local savedThreat = 0;
        local atkProps = null;
        try
        {
            if (this.getSkills().hasSkill("effects.pale_crusader_cleansed_zeal")
                && _attacker != null && !::MSU.isNull(_attacker) && _attacker.getID() != this.getID())
            {
                atkProps = _attacker.getCurrentProperties();
                if (atkProps != null && atkProps.ThreatOnHit > 0)
                {
                    savedThreat = atkProps.ThreatOnHit;
                    atkProps.ThreatOnHit = 0;
                    suppressThreat = true;
                }
            }
        }
        catch (e2) {}

        local ret = null;
        try
        {
            ret = __original(_skill, _attacker, _hitInfo);
        }
        catch (e3)
        {
            if (suppressThreat && atkProps != null)
                atkProps.ThreatOnHit = savedThreat;
            throw e3;
        }
        if (suppressThreat && atkProps != null)
            atkProps.ThreatOnHit = savedThreat;
        return ret;
    };
});

// Cleansed Zeal fear immunity: reject Horrified and wail-fear status effects while active.
S.Mod.hook("scripts/skills/skill_container", function(q)
{
    q.add = @(__original) function( _skill, _order = 0 )
    {
        if (_skill != null && this.hasSkill("effects.pale_crusader_cleansed_zeal"))
        {
            local id = _skill.getID();
            if (id == "effects.horrified" || id == "effects.rf_grieving_malaise"
                || id == "effects.pale_wail_shaken" || id == "effects.pale_daunted")
                return;
        }
        return __original(_skill, _order);
    };
});

// Cleansed Zeal fear immunity: prevent Fearsome's 1-14 HP morale trigger.
S.Mod.hook("scripts/skills/perks/perk_fearsome", function(q)
{
    if (!q.contains("onTargetHit"))
        return;
    q.onTargetHit = @(__original) function( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
    {
        if (_targetEntity != null && !::MSU.isNull(_targetEntity) && _targetEntity.getSkills().hasSkill("effects.pale_crusader_cleansed_zeal"))
            return;
        return __original(_skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor);
    };
});

// Consecrated Crusader corpses cannot be resurrected (neither by player/enemy necromancers nor zombie infection),
// while remaining usable as physical remains for Corpse Explosion, Flesh Reforge, Sanctify, and post-battle harvest.
S.Mod.hookTree("scripts/entity/tactical/human", function(q)
{
    q.assignRandomEquipment = @(__original) function()
    {
        local bannerOverride = S.getAuxBannerOverrideForActor(this);
        if (bannerOverride == null)
            return __original();
        local prev = S.ActiveAuxBannerOverride;
        S.ActiveAuxBannerOverride = bannerOverride;
        local ret = null;
        try { ret = __original(); }
        catch (e)
        {
            S.ActiveAuxBannerOverride = prev;
            throw e;
        }
        S.ActiveAuxBannerOverride = prev;
        return ret;
    };

    q.makeMiniboss = @(__original) function()
    {
        local bannerOverride = S.getAuxBannerOverrideForActor(this);
        if (bannerOverride == null)
            return __original();
        local prev = S.ActiveAuxBannerOverride;
        S.ActiveAuxBannerOverride = bannerOverride;
        local ret = false;
        try { ret = __original(); }
        catch (e)
        {
            S.ActiveAuxBannerOverride = prev;
            throw e;
        }
        S.ActiveAuxBannerOverride = prev;
        return ret;
    };

    q.generateCorpse = @(__original) function( _tile, _fatalityType, _killer )
    {
        local corpse = __original(_tile, _fatalityType, _killer);
        if (corpse != null && typeof corpse == "table" && S.isCrusaderActor(this))
        {
            corpse.IsResurrectable = false;
            corpse.Type = "";
            corpse.PaleConsecratedCorpse <- true;
        }
        return corpse;
    };
});

// Witch Hunters & Witch Hunter Champions prioritize indicted targets by x1.6 (other Crusaders by x1.25).
S.Mod.hook("scripts/ai/tactical/behavior", function(q)
{
    q.queryTargetValue = @(__original) function( _entity, _target, _skill = null )
    {
        local score = __original(_entity, _target, _skill);
        try
        {
            if (_entity != null && _target != null && _target.getSkills().hasSkill("effects.pale_crusader_indicted"))
            {
                local et = _entity.getType();
                if (et == ::Const.EntityType.PaleCrusaderWitchHunter
                    || et == ::Const.EntityType.PaleCrusaderWitchHunterChamp
                    || et == ::Const.EntityType.PaleCrusaderBossChiefWitchHunter)
                {
                    score *= 1.6;
                }
                else
                {
                    local cfac = S.getCrusaderFaction();
                    if (_entity.getFaction() == ::Const.Faction.PaleCrusaders || (cfac != null && _entity.getFaction() == cfac.getID()))
                        score *= 1.25;
                }
            }
        }
        catch (e) {}
        return score;
    };
});
