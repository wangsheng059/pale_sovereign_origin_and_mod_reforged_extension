// Arms, population and mounts are priced independently. The original barbarian king remains reserved for contracts.
local S=::PaleSovereign, F=S.FH, M=S.Mounts;
F.Tribes <- ["orc_bloodfang","orc_mirefang","orc_skullsplitter"];
F.Frontiers <- {
    barbarian=["霜鬃大帐","北地部族","Barbarians","marauder","figure_barbarian_01",20,"frost_necropolis"],
    orc_bloodfang=["血牙铁巨垒","血牙部","Orcs","warrior","figure_orc_01",20,"orc_necropolis"],
    orc_mirefang=["腐鳞毒沼大寨","腐鳞毒沼氏族","Orcs","warrior","figure_orc_01",20,"orc_necropolis"],
    orc_skullsplitter=["赤疤颅骨营","赤疤狂战群","Orcs","bone_flayer","figure_orc_01",20,"orc_necropolis"],
    undead=["黑石方尖碑","古帝军团","Undead","aux_light","figure_skeleton_03",24,"black_monolith_necropolis"]
};
foreach (k,row in F.Frontiers)
{
    F.SideNames[k] <- row[1];
    F.supplyRole[k] <- row[3];
    F.worldFigures[k] <- row[4];
}
local slot=function(id,name,terrain,income,gold=0)
{
    return {Role=id,Name=name,Bases=[],Terrain=::split(terrain," "),Income=income,Gold=gold,Beast=""};
};
F.Facilities.barbarian <- [
    slot("barbarian_mammoth_pen","冻原猛犸围栏","Snow Tundra",{MammothHerd=12}),
    slot("barbarian_frost_aerie","寒岭巨鹰峭壁","Highlands Hills Snow",{FrostEaglePool=14}),
    slot("barbarian_war_totem","极北战鼓祭坛","Tundra Snow Hills",{TribalWarband=28},25)];
F.Facilities.orc_bloodfang <- [
    slot("bloodfang_boar_pen","铁鬃战猪圈","Plains Hills",{BoarHerd=12}),
    slot("bloodfang_rock_pit","岩魔锁链坑","Highlands Hills",{RockTrollCage=10}),
    slot("bloodfang_forge","黑铁重锻炉","Highlands Hills",{WarbandStock=30},25)];
F.Facilities.orc_mirefang <- [
    slot("mirefang_wyvern_nest","双足飞龙峭壁巢","Hills Highlands Forest",{WyvernBrood=12}),
    slot("mirefang_bog_pit","毒沼巨魔坑","Swamp LeaveForest",{BogTrollCage=8}),
    slot("mirefang_totem","巫骨图腾坛","Swamp Forest LeaveForest",{WarbandStock=28,ShamanTotem=12},25)];
F.Facilities.orc_skullsplitter <- [
    slot("skullsplitter_pit","狂战血斗坑","Steppe Hills",{WarbandStock=26,BerserkFury=22}),
    slot("skullsplitter_boar_pen","荒原狂猪圈","Steppe Plains",{BoarHerd=10}),
    slot("skullsplitter_slag","掠夺熔渣营","Steppe Hills",{},200)];
F.Facilities.undead <- [
    slot("undead_siphon_obelisk","古代黑石尖碑","Steppe Desert Forest",{SoulEssence=16}),
    slot("undead_legion_foundry","古帝军团铸甲陵","Steppe Hills Highlands",{LegionCohort=24},25),
    slot("undead_chariot_ossuary","冥渊骸兽骨厩","Steppe Desert Tundra",{NecroSteedPool=8,NecroAirPool=6})];
F.Defense.barbarian <- [
    ["barbarian_khan_boss",1,"war_mammoth"],["lord",1,"tundra_mammoth"],["chosen",1,"tundra_mammoth",1],
    ["battle_mammoth",1],["eagle_rider",3,"frost_eagle_mount",1],["ironbreaker",4,"",1],["chosen",4,"",1],["frost_unhold",1],
    ["drummer",1],["beastmaster",1],["wolf_marauder",2,"tamed_direwolf"],
    ["battle_mammoth",1,"",0,0,1],["eagle_beast",2,"",0,1,2],["frost_unhold",1,"",0,0,1],
    ["ironbreaker",2,"",0,2,2],["marauder",2,"",0,0,2],["marauder",2,"",0,1,2],["skald",2,"",0,2,2]];
F.Defense.orc_bloodfang <- [
    ["orc_bloodfang_boss",1,"ironmane_boar"],["warlord",1],["rock_guard",2],["warrior",3,"ironmane_boar",1],
    ["warrior",8,"",2],["berserker",4,"",1],["shaman",1],
    ["warrior",4,"war_boar",0,0,4],["rock_guard",1,"",0,1,1],["berserker",3,"",0,1,3],["warrior",4,"",0,2,4],["young",2]];
F.Defense.orc_mirefang <- [
    ["orc_mirefang_boss",1,"wyvern_tamed"],["shaman",2],["bog_guard",2],["sky_raider",3,"wyvern_young",1],
    ["wyvern_rider",2,"wyvern_tamed",1],["warrior",6,"",1],["berserker",4,"",1],
    ["dragon_beast",2,"",0,0,2],["sky_raider",2,"wyvern_young",0,0,2],["bog_guard",1,"",0,1,1],
    ["warrior",3,"",0,1,3],["shaman",1,"",0,2,1],["berserker",3,"",0,2,3],["young",2]];
F.Defense.orc_skullsplitter <- [
    ["orc_skullsplitter_boss",1],["ironscar_ravager",4,"",1],["crimson_chanter",2],["feral_boar_reaver",4,"war_boar",1],
    ["bone_flayer",6,"",2],["scar_snatcher",3],
    ["ironscar_ravager",1,"",0,0,1],["bone_flayer",3,"",0,0,3],["feral_boar_reaver",4,"war_boar",0,1,4],
    ["bone_flayer",4,"",0,2,4],["scar_snatcher",2]];
F.Defense.undead <- [
    ["skeleton_boss",1,"nightmare"],["legatus",1,"undead_gryphon"],["vampire_lord",1],
    ["centurion",1,"bone_warhorse",1],["centurion",1,"gilded_necroserpent"],["priest",2,"",1],["undead_vampire",3,"",1],
    ["undead_bat",2],["honor_guard",8,"",2],["veteran_pole",4,"",1],
    ["honor_guard",4,"",0,1,4],["charred_elite",2,"",0,1,2],["decanus",2,"",0,1,2],
    ["gargoyle",2,"",0,2,2],["honor_guard",2,"bone_warhorse",0,2,2],["undead_vampire",2,"",0,0,2],["legion_med",2,"",0,0,2]];
F.IndependentPrice <- {battle_mammoth="barbarian_tundra_mammoth",eagle_beast="frost_eagle",rock_guard="orc_rock_unhold",
    bog_guard="orc_bog_unhold",dragon_whelp="wild_wyvern_young",dragon_beast="wild_wyvern",undead_bat="vampiric_bat",gargoyle="bp_gargoyle"};
F.Troop.barbarian <- {thrall="BarbarianThrall",marauder="BarbarianMarauder",drummer="BarbarianDrummer",beastmaster="BarbarianBeastmaster",
    skald="WildmanSkald",axe_hurler="FH_AxeHurler",warhound="Warhound",wolf_marauder="BarbarianWolfMarauder",ironbreaker="FH_Ironbreaker",
    chosen="BarbarianChampion",firstborn="BarbarianFirstborn",eagle_rider="BarbarianFrostEagleRider",lord="FH_BarbarianLord",
    frost_unhold="FH_FrostUnhold",battle_mammoth="BarbarianTundraMammoth",eagle_beast="FrostEagle"};
F.Troop.orc_bloodfang <- {rock_guard="OrcRockUnhold",young="OrcYoung",berserker="OrcBerserker",warrior="OrcWarrior",shaman="OrcShaman",warlord="OrcWarlord"};
F.Troop.orc_mirefang <- {bog_guard="OrcBogUnhold",dragon_whelp="WildWyvernYoung",dragon_beast="WildWyvern",young="OrcYoung",berserker="OrcBerserker",warrior="OrcWarrior",
    sky_raider="OrcSkyRaider",wyvern_rider="OrcWyvernRider",shaman="OrcShaman",warlord="OrcWarlord"};
F.Troop.orc_skullsplitter <- {warlord="OrcWarlord",scar_snatcher="OrcScarSnatcher",bone_flayer="OrcBoneFlayer",crimson_chanter="OrcCrimsonChanter",
    feral_boar_reaver="OrcFeralBoarReaver",ironscar_ravager="OrcIronscarRavager"};
F.Troop.undead <- {aux_light="SkeletonLight",legion_med="SkeletonMedium",veteran_pole="RF_SkeletonMediumElitePolearm",
    praetorian="SkeletonHeavy",decanus="RF_SkeletonDecanus",honor_guard="RF_SkeletonHeavyElite",centurion="RF_SkeletonCenturion",
    charred_elite="FH_CharredElite",priest="SkeletonPriest",undead_vampire="Vampire",undead_bat="VampiricBat",
    gargoyle="BPGargoyle",ghost="Ghost",banshee="RF_Banshee",spirit_elite="Ghost",necromancer="Necromancer",
    draugr_seer="RF_DraugrShaman",legatus="RF_SkeletonLegatus",vampire_lord="RF_VampireLord"};
F.FrontierLeaders <- {
    barbarian_khan_boss=["霜鬃大汗 · 哈尔瓦尔",102,95,"BarbarianChosen","KhanAxe","khan_cleaver",[220,175,110,102,94,70,28,16,9],22,1.0],
    orc_bloodfang_boss=["铁颚督军 · 格罗姆克",112,105,"OrcWarlord","BloodfangCleaver","bloodfang_cleaver",[325,270,105,85,92,0,22,12,9],30,1.30],
    orc_mirefang_boss=["腐鳞龙酋 · 斯卡格",108,100,"OrcWarlord","MirefangAxe","mirefang_axe",[285,240,100,92,90,0,24,16,9],28,1.25],
    orc_skullsplitter_boss=["赤疤霸主 · 乌尔扎格",110,102,"OrcWarlord","SkullsplitterHammer","skullsplitter_hammer",[320,285,115,108,95,0,20,12,9],32,1.35],
    skeleton_boss=["征服者 · 黑石不朽大帝",135,125,"SkeletonBoss","BlackMonolith","conqueror_blade",[280,100,140,92,98,0,34,26,9],15,1.0]
};
foreach (role,x in F.FrontierLeaders)
{
    F.BossFallback[role] <- x[3];
    F.BossData[role] <- {Name=x[0],Power=x[1],Stats=x[6],Loot=x[4],Weapon=x[5]};
}
F.frontierUnit <- function(h,u,flight,mounts)
{
    local role=u.Role, m=u.Mount, k=h.Kind, boss=role in this.FrontierLeaders, tribes=this.isTribe(k);
    if (u.Durability<=0 || !mounts || !flight && S.Flight.isFlyingMount(m)) m="";
    if (m=="" && !boss)
    {
        if (role=="eagle_rider") role="axe_hurler";
        if (role=="sky_raider" || role=="wyvern_rider") role="warrior";
    }
    if (k=="barbarian")
    {
        if (!this.operating(h,0) && (m=="tundra_mammoth" || m=="war_mammoth")) m="";
        if ((!flight || !this.operating(h,1) || role=="eagle_rider" && !mounts) && (role=="eagle_rider" || role=="eagle_beast")) { role="axe_hurler"; m=""; }
    }
    if (k=="orc_mirefang" && (!this.operating(h,0) || !flight || !mounts && role!="dragon_beast" && role!="dragon_whelp"))
    {
        if (role=="sky_raider" || role=="wyvern_rider" || role=="dragon_beast" || role=="dragon_whelp") role="warrior";
        m="";
    }
    if (k=="orc_skullsplitter" && role=="feral_boar_reaver")
    {
        if (!mounts || !this.operating(h,1) || m=="") { role="bone_flayer"; m=""; }
        else m=u.Champion ? "ironmane_boar" : "war_boar";
    }
    if (k=="orc_bloodfang" && !this.operating(h,0)) m="";
    if (k=="undead")
    {
        if (!this.operating(h,2)) m="";
        if (!flight && (role=="undead_bat" || role=="gargoyle")) role="honor_guard";
        if (role=="spirit_elite") role="ghost";
    }
    local armor=m in this.Barding ? this.Barding[m] : "";
    if (m=="war_mammoth") armor="mammoth_iron_spiked_barding";
    if (m=="tundra_mammoth") armor="mammoth_hide_war_harness";
    if (m=="nightmare") armor="blackstone_imperial_barding";
    if (role=="feral_boar_reaver" && m!="") armor="bone_spike_boar_saddle";
    if (m=="ironmane_boar" && role!="feral_boar_reaver") armor="ironmane_boar_armor";
    if (m=="wyvern_tamed") armor="crude_wyvern_barding";
    local template=boss ? this.BossFallback[role] : this.Troop[k][role];
    local origin=::Const.World.Spawn.Troops[template];
    local power=boss ? this.BossData[role].Power : origin.Strength, price=boss ? this.FrontierLeaders[role][2] : ("Cost" in origin ? origin.Cost : power);
    if (role=="chosen" && m=="tundra_mammoth") { power=84;price=80; }
    if (role=="wolf_marauder" && m!="") { power=52; price=50; }
    if (role=="lord" && m!="") { power=96; price=92; }
    if (!boss && role=="centurion" && m!="") power=this.mountedPrice(power,role,m,u.Champion);
    local ret={ Role=role,Template=template,Special=boss ? role : "",Champion=u.Champion,Boss=boss,Mount=m,Armor=armor,
        Bloodline=m!="" && (boss || (u.Champion && u.Bloodline)),Penalty=0,UnitUID=u.UID,SourceHubUID=h.UID,Origin=h.Original,Kind=k,Strength=power,Cost=price };
    if (role=="skeleton_boss") ret.Script <- "scripts/entity/tactical/enemies/skeleton_boss";
    return ret;
};
