// ============================================================
// Elemental Reforged — Naming Tables (Diablo 2 style)
//
// Structure: Prefix (element) + Base (weapon class) + Suffix (element)
//
// Valid combos: Fire+Thunder, Ice+Thunder, single any
// NEVER: Fire+Ice (opposites), never all three
//
// Parallel EN/RU tables selected via ::Elemental.L().
// ============================================================

::Elemental.NamesEN <- {
    Prefix = {
        Fire    = ["炽燃", "烈焰", "灼热", "燃烧", "焦灼", "焚尽"],
        Ice     = ["霜覆", "冰冷", "寒冷", "冰封", "凛寒", "冻结"],
        Thunder = ["雷鸣", "电光", "风暴", "雷击", "迸电", "雷暴"]
    },
    Suffix = {
        Fire    = ["烈焰", "火焰", "焚烧", "炽热", "灰烬", "余烬"],
        Ice     = ["冻伤", "严寒", "寒冷", "寒冬", "霜冻", "暴雪"],
        Thunder = ["雷霆", "闪电", "风暴", "雷暴", "电击", "电光"]
    },
    Base = {}
};

::Elemental.NamesRU <- {
    Prefix = {
        Fire    = ["炽燃", "烈焰", "灼热", "熔火", "焚灼", "焚尽"],
        Ice     = ["霜寒", "冰封", "凛寒", "冻结", "酷寒", "刺骨"],
        Thunder = ["雷鸣", "电光", "风暴", "雷击", "迸电", "雷暴"]
    },
    Suffix = {
        Fire    = ["烈焰", "火焰", "焚烧", "炽热", "灰烬", "余烬"],
        Ice     = ["冻伤", "严寒", "寒冷", "霜冻", "冰霜", "暴雪"],
        Thunder = ["雷霆", "闪电", "风暴", "雷暴", "电击", "电光"]
    },
    Base = {}
};

// Populate base names after table creation.
local bE = ::Elemental.NamesEN.Base;
local bR = ::Elemental.NamesRU.Base;

// Swords
bE["Sword"] <- {
    OneHand = ["利刃", "毒刺", "獠牙", "切割者", "剃刀", "锋尖"],
    TwoHand = ["掠夺者", "惩戒之刃", "长牙", "斩击者", "祸端", "灭绝者"]
};
bR["Sword"] <- {
    OneHand = ["利刃", "毒刺", "獠牙", "切割者", "剃刀", "锋尖"],
    TwoHand = ["掠夺者", "惩戒之刃", "长牙", "斩击者", "祸端", "灭绝者"]
};

// Axes
bE["Axe"] <- {
    OneHand = ["劈砍者", "裂解者", "断裂者", "粉碎者", "锯齿者", "缺口者"],
    TwoHand = ["屠夫", "刽子手", "劈颅者", "剁刀", "撕裂者", "碎骨者"]
};
bR["Axe"] <- {
    OneHand = ["劈砍者", "裂解者", "断裂者", "粉碎者", "锯齿", "缺口"],
    TwoHand = ["屠夫", "刽子手", "劈颅者", "剁刀", "撕裂者", "碎骨者"]
};

// Maces
bE["Mace"] <- {
    OneHand = ["碾压者", "粉碎者", "震昏者", "猛击者", "震颤者", "破坏者"],
    TwoHand = ["毁灭者", "蹂躏者", "歼灭者", "碎颅者", "碎石者", "撼地者"]
};
bR["Mace"] <- {
    OneHand = ["碾压者", "粉碎者", "震昏者", "猛击者", "震颤者", "破坏者"],
    TwoHand = ["毁灭者", "蹂躏者", "歼灭者", "碎颅者", "碎石者", "撼地者"]
};

// Hammers
bE["Hammer"] <- {
    OneHand = ["穿刺者", "铆击者", "猛捶者", "劈裂者", "压平者", "敲击者"],
    TwoHand = ["大锤", "锤拳", "惊雷", "铁砧", "破甲者", "凹痕者"]
};
bR["Hammer"] <- {
    OneHand = ["穿刺者", "铆击者", "猛捶者", "劈裂者", "压平者", "敲击者"],
    TwoHand = ["大锤", "锤拳", "惊雷", "铁砧", "破甲者", "凹痕"]
};

// Cleavers
bE["Cleaver"] <- {
    OneHand = ["剖腹者", "屠夫", "撕裂者", "剥皮者", "剥肤者", "放血者"],
    TwoHand = ["嗜血者", "剥皮者", "大屠夫", "斩断者", "劈肉者", "断骨者"]
};
bR["Cleaver"] <- {
    OneHand = ["剖腹者", "屠夫", "撕裂者", "剥皮者", "剥肤者", "放血者"],
    TwoHand = ["嗜血", "剥皮者", "大屠夫", "斩断者", "劈肉者", "断骨者"]
};

// Flails
bE["Flail"] <- {
    OneHand = ["鞭笞者", "锁链者", "天谴", "惩罚者", "脱谷者", "碎星者"],
    TwoHand = ["断链者", "大惩罚者", "砸枷者", "雷枷", "携暴者", "锁链恐惧"]
};
bR["Flail"] <- {
    OneHand = ["鞭笞者", "锁链者", "天谴", "惩罚者", "脱谷者", "碎星者"],
    TwoHand = ["断链者", "大惩罚者", "砸枷者", "雷枷", "携暴者", "锁链恐惧"]
};

// Spears
bE["Spear"] <- {
    OneHand = ["刺针", "穿刺者", "荆棘", "洞穿者", "尖刺", "蛇牙"],
    TwoHand = ["长棘", "穿刺者", "洞穿者", "串刺杆", "枪兵", "巨刺"]
};
bR["Spear"] <- {
    OneHand = ["刺针", "穿刺者", "荆棘", "洞穿者", "尖刺", "蛇牙"],
    TwoHand = ["长棘", "穿刺者", "洞穿者", "串刺杆", "枪兵", "巨刺"]
};

// Polearms
bE["Polearm"] <- {
    OneHand = ["收割者", "钩刃", "镰刀", "长钩", "弯镰", "切割者"],
    TwoHand = ["收魂者", "大镰", "长镰", "收获者", "断杆者", "断矛者"]
};
bR["Polearm"] <- {
    OneHand = ["收割者", "钩", "镰刀", "长钩", "弯镰", "切割者"],
    TwoHand = ["收魂者", "大镰", "长镰", "收获者", "断杆者", "断矛者"]
};

// Daggers (always 1H but fallback for 2H)
bE["Dagger"] <- {
    OneHand = ["细针", "锥子", "尖牙", "小刺", "尖刃", "针刺"],
    TwoHand = ["细针", "锥子", "尖牙", "小刺", "尖刃", "针刺"]
};
bR["Dagger"] <- {
    OneHand = ["细针", "锥子", "尖牙", "小刺", "尖刃", "针刺"],
    TwoHand = ["细针", "锥子", "尖牙", "小刺", "尖刃", "针刺"]
};

// Bows
bE["Bow"] <- {
    OneHand = ["短弓", "开弓", "弓弦", "低语", "箭矢", "射击"],
    TwoHand = ["长弓", "满弓", "箭雨", "远射", "天弓", "穿风者"]
};
bR["Bow"] <- {
    OneHand = ["短弓", "开弓", "弓弦", "低语", "箭矢", "射击"],
    TwoHand = ["长弓", "满弓", "箭雨", "远射", "天弓", "穿风者"]
};

// Crossbows
bE["Crossbow"] <- {
    OneHand = ["自发", "射矢者", "穿刺者", "射杆者", "弩", "神射手"],
    TwoHand = ["巨弩", "重穿者", "攻城弩矢", "破甲者", "射杆者", "穿墙者"]
};
bR["Crossbow"] <- {
    OneHand = ["自发", "射矢者", "穿刺者", "射杆者", "弩", "神射手"],
    TwoHand = ["巨弩", "重穿者", "攻城弩矢", "破甲者", "射杆者", "穿墙者"]
};

// Throwing
bE["Throwing"] <- {
    OneHand = ["投掷者", "投抛", "掷手", "飞刃", "猛掷", "旋风"],
    TwoHand = ["投掷者", "投抛", "掷手", "飞刃", "猛掷", "旋风"]
};
bR["Throwing"] <- {
    OneHand = ["投掷者", "投抛", "掷手", "飞刃", "猛掷", "旋风"],
    TwoHand = ["投掷者", "投抛", "掷手", "飞刃", "猛掷", "旋风"]
};

// Firearms
bE["Firearm"] <- {
    OneHand = ["雷鸣", "齐射", "火炮", "咆哮", "轰击", "枪管"],
    TwoHand = ["雷鸣", "齐射", "火炮", "咆哮", "轰击", "枪管"]
};
bR["Firearm"] <- {
    OneHand = ["雷鸣", "齐射", "炮", "咆哮", "轰击", "枪管"],
    TwoHand = ["雷鸣", "齐射", "炮", "咆哮", "轰击", "枪管"]
};

// Sling
bE["Sling"] <- {
    OneHand = ["投石索", "掷石者", "啸声", "投掷者", "击石者", "投石手"],
    TwoHand = ["投石索", "掷石者", "啸声", "投掷者", "击石者", "投石手"]
};
bR["Sling"] <- {
    OneHand = ["投石索", "掷石者", "啸声", "投掷者", "击石者", "投石手"],
    TwoHand = ["投石索", "掷石者", "啸声", "投掷者", "击石者", "投石手"]
};

// Fallback for unknown types
bE["Unknown"] <- {
    OneHand = ["兵刃", "利刃", "毒刺", "打击", "力量", "愤怒"],
    TwoHand = ["巨兵", "战争之器", "碾压者", "神之怒", "末日", "复仇"]
};
bR["Unknown"] <- {
    OneHand = ["兵刃", "利刃", "毒刺", "打击", "力量", "愤怒"],
    TwoHand = ["巨兵", "战争之器", "碾压者", "神之怒", "末日", "复仇"]
};


// ── Get the active naming table based on language ───────────
::Elemental.getNames <- function()
{
    if (::Elemental.Lang == "ru")
        return ::Elemental.NamesRU;
    return ::Elemental.NamesEN;
};


// ── Map WeaponType constant to name key ──────────────────────
::Elemental.getWeaponTypeKey <- function( _weapon )
{
    if (_weapon == null) return "Unknown";

    local WT = ::Const.Items.WeaponType;
    local checks = [
        [WT.Sword,    "Sword"],
        [WT.Axe,      "Axe"],
        [WT.Mace,     "Mace"],
        [WT.Hammer,   "Hammer"],
        [WT.Cleaver,  "Cleaver"],
        [WT.Flail,    "Flail"],
        [WT.Spear,    "Spear"],
        [WT.Polearm,  "Polearm"],
        [WT.Dagger,   "Dagger"],
        [WT.Bow,      "Bow"],
        [WT.Crossbow, "Crossbow"],
        [WT.Throwing, "Throwing"],
        [WT.Firearm,  "Firearm"],
        [WT.Sling,    "Sling"]
    ];

    foreach (pair in checks)
    {
        try {
            if (_weapon.isWeaponType(pair[0]))
                return pair[1];
        } catch(e) {}
    }

    return "Unknown";
};


// ── Build elemental weapon name ──────────────────────────────
::Elemental.buildWeaponName <- function( _weapon, _baseName, _primaryType, _secondaryType )
{
    local names = ::Elemental.getNames();

    local typeKey = ::Elemental.getWeaponTypeKey(_weapon);
    local baseNames = (typeKey in names.Base)
        ? names.Base[typeKey]
        : names.Base["Unknown"];

    local isTwoHand = false;
    try { isTwoHand = _weapon.isItemType(::Const.Items.ItemType.TwoHanded); } catch(e) {}

    local namePool = isTwoHand ? baseNames.TwoHand : baseNames.OneHand;
    local poeticBase = namePool[::Math.rand(0, namePool.len() - 1)];

    local prefixes = names.Prefix[_primaryType];
    local prefix = prefixes[::Math.rand(0, prefixes.len() - 1)];

    if (_secondaryType != null)
    {
        local suffixes = names.Suffix[_secondaryType];
        local suffix = suffixes[::Math.rand(0, suffixes.len() - 1)];
        return prefix + "的" + poeticBase + " " + suffix;
    }
    else
    {
        return prefix + "的" + poeticBase;
    }
};

// Legacy alias (in case any code still references ::Elemental.Names)
::Elemental.Names <- ::Elemental.NamesEN;
