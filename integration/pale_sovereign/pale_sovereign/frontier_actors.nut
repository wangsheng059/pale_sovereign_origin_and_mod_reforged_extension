// Species profiles share one data source between Reforged, the campaign and tactical generation.
local S=::PaleSovereign,F=S.FH,FC=S.FlightContent;
F.FrontierSpecies <- {
    wild_tundra_mammoth=["WildTundraMammoth","野生冻原猛犸","Beasts",64,62,190,480,[400,155,82,45,68,0,4,-15,9],22,1.0,[80,110,0],"tundra_mammoth"],
    barbarian_tundra_mammoth=["BarbarianTundraMammoth","战装冻原猛犸","Barbarians",64,64,240,480,[400,155,82,45,68,0,4,-15,9],22,1.0,[80,110,0],"tundra_mammoth"],
    wild_rock_unhold=["WildRockUnhold","野生岩石巨魔","Beasts",66,64,195,500,[400,145,85,50,72,0,8,-10,9],22,1.0,[140,180,0],"rock_unhold"],
    orc_rock_unhold=["OrcRockUnhold","铁链岩石巨魔","Orcs",70,68,240,530,[400,145,85,50,72,0,8,-10,9],22,1.0,[160,210,0],"rock_unhold"],
    orc_bog_unhold=["OrcBogUnhold","锁链沼泽巨魔","Orcs",62,60,200,440,[450,135,80,60,70,0,8,-10,9],22,1.0,[35,50,0],"bog_unhold"],
    orc_scar_snatcher=["OrcScarSnatcher","赤疤掠袭崽","Orcs",24,22,0,210,[115,175,68,122,66,58,10,8,9],24,1.10,[0,30,2],"orc_scarhide"],
    orc_bone_flayer=["OrcBoneFlayer","赤疤剥皮手","Orcs",36,34,135,310,[155,195,78,118,74,45,14,8,9],26,1.15,[50,65,7],"orc_flayer"],
    orc_ironscar_ravager=["OrcIronscarRavager","铁疤狂暴巨兵","Orcs",50,48,200,430,[215,235,92,115,80,0,12,5,9],30,1.25,[0,0,0],"orc_ironscar_berserk"],
    orc_feral_boar_reaver=["OrcFeralBoarReaver","赤疤狂猪掠骑","Orcs",58,56,220,450,[165,205,85,116,78,64,14,10,9],28,1.15,[60,80,9],"orc_feral_reaver"],
    orc_crimson_chanter=["OrcCrimsonChanter","赤疤血骨巫祝","Orcs",46,44,210,340,[130,180,82,108,62,68,10,12,9],25,1.0,[45,60,6],"orc_blood_totem"],
    wildman_skald=["WildmanSkald","北地战歌者","Barbarians",28,26,140,260,[85,115,80,105,70,55,10,12,9],18,1.0,[55,80,12],"barbarian_song"],
    barbarian_wolf_marauder=["BarbarianWolfMarauder","恐狼掠夺者","Barbarians",34,32,155,300,[100,125,68,114,76,61,13,13,9],18,1.0,[90,110,18],"barbarian_pack"],
    barbarian_firstborn=["BarbarianFirstborn","野蛮人先裔","Barbarians",44,42,210,420,[135,145,88,105,87,55,19,14,9],20,1.0,[180,210,35],"barbarian_ancestor"],
    barbarian_frost_eagle_rider=["BarbarianFrostEagleRider","寒岭鹰骑手","Barbarians",56,52,260,400,[120,145,78,112,73,72,12,14,9],18,1.0,[75,95,14],"barbarian_diver"]
};
F.FrontierGear <- {
    barbarian_khan_boss=[280,260,26,"khan"],orc_bloodfang_boss=[340,380,65,"orc_bloodfang_lord"],
    orc_mirefang_boss=[175,205,29,"orc_mirefang_lord"],orc_skullsplitter_boss=[90,105,12,"orc_scarhide_lord"],
    skeleton_boss=[360,400,0,"conqueror_imperium"]
};
F.LeaderXP <- {barbarian_khan_boss=1150,orc_bloodfang_boss=1250,orc_mirefang_boss=1200,orc_skullsplitter_boss=1200,skeleton_boss=1500};
F.frontierDef <- function(id)
{
    if (id in this.FrontierSpecies) return this.FrontierSpecies[id];
    if (!(id in this.FrontierLeaders)) return null;
    local x=this.FrontierLeaders[id], gear=this.FrontierGear[id];
    return [x[3],x[0],id=="barbarian_khan_boss"?"Barbarians":id=="skeleton_boss"?"Undead":"Orcs",x[1],x[2],0,this.LeaderXP[id],x[6],x[7],x[8],gear,gear[3]];
};
local troops=::Const.World.Spawn.Troops;
foreach (key,v in F.FrontierSpecies)
{
    local beast=v[11]=="tundra_mammoth" || v[11]=="rock_unhold" || v[11]=="bog_unhold", orc=v[2]=="Orcs";
    local ts=v[7], figure=orc?"figure_orc_04":v[2]=="Barbarians"?"figure_barbarian_01":"figure_unhold_01";
    local path="scripts/entity/tactical/"+(key=="barbarian_wolf_marauder"?"humans/":"enemies/")+key;
    FC.registerEntity(v[0],v[1],v[1],"fh_"+key+"_orientation",::Const.FactionType[v[2]],
        { Unit={ID="Unit.FH."+v[0],Troop=v[0],Figure=figure},Strength=v[3],Cost=v[4],StartingResourceMin=v[5],Row=key=="orc_crimson_chanter" || key=="wildman_skald"?2:1,
          Script=path,Variant=1,NameList=null,TitleList=null },
        { XP=v[6],ActionPoints=ts[8],Hitpoints=ts[0],Stamina=ts[1],Bravery=ts[2],Initiative=ts[3],MeleeSkill=ts[4],RangedSkill=ts[5],
          MeleeDefense=ts[6],RangedDefense=ts[7],FatigueRecoveryRate=v[8],Armor=[0,0],FatigueEffectMult=1.0,MoraleEffectMult=1.0 },v[2]=="Beasts");
}
F.frontAlias <- function(key,source,path=null,power=null,price=null)
{
    local table=::Const.World.Spawn.Troops;
    if (key in table) return;
    if (!(source in table)) { ::logWarning("[Frontier] missing "+key+" base "+source);return; }
    local candidate=clone table[source];
    if (path!=null) candidate.Script <- "scripts/entity/tactical/"+path;
    if (power!=null) candidate.Strength <- power;
    if (price!=null) candidate.Cost <- price;
    table[key] <- candidate;
};
F.frontAlias("FH_BarbarianLord","BarbarianChosen",null,55,52);
F.frontAlias("FH_AxeHurler","BarbarianMarauder","enemies/rr_barbarian_axe_hurler");
F.frontAlias("FH_Ironbreaker","BarbarianChampion","enemies/rr_barbarian_ironbreaker");
F.frontAlias("FH_FrostUnhold","BarbarianUnhold","enemies/unhold_frost_armored");
F.frontAlias("FH_CharredElite","SkeletonHeavy","enemies/rf_skeleton_heavy_elite");
F.frontAlias("RF_Banshee","Ghost","enemies/rf_banshee");
F.frontAlias("RF_DraugrShaman","Necromancer","enemies/rf_draugr_shaman");
F.frontAlias("BPGargoyle","SkeletonHeavy","enemies/bp_gargoyle");
F.frontAlias("VampiricBat","Vampire","enemies/vampiric_bat");
F.frontAlias("Warhound","BarbarianThrall","enemies/warhound");
// Enemy-only passives. Keep native moves separate from combat training so raising
// and releasing a coffin cannot copy a leader or champion loadout.
F.Training <- {
    // The first column is regular training. The second is added to random champions.
    wild_tundra_mammoth=["steel_brow rf_poise rf_the_rush_of_battle rf_feral_rage rf_battle_fervor rf_death_dealer rf_pattern_recognition fortified_mind","rf_survival_instinct"],
    barbarian_tundra_mammoth=["steel_brow rf_poise rf_the_rush_of_battle rf_feral_rage rf_battle_fervor fearsome rf_death_dealer rf_pattern_recognition fortified_mind","rf_survival_instinct"],
    wild_rock_unhold=["rf_poise steel_brow rf_dent_armor rf_battle_fervor rf_double_strike rf_death_dealer rf_feral_rage","rf_the_rush_of_battle"],
    orc_rock_unhold=["rf_poise steel_brow rf_dent_armor rf_battle_fervor rf_double_strike fearsome rf_death_dealer rf_feral_rage","rf_the_rush_of_battle"],
    orc_bog_unhold=["steel_brow rf_poise rf_survival_instinct rf_feral_rage rf_battle_fervor rf_death_dealer fortified_mind","rf_the_rush_of_battle"],
    wildman_skald=["nimble shield_expert dodge","rf_the_rush_of_battle"],
    barbarian_wolf_marauder=["dodge backstabber rf_the_rush_of_battle rf_poise rf_exploit_opening","overwhelm"],
    barbarian_firstborn=["hold_out steel_brow rf_the_rush_of_battle rf_battle_fervor rf_savage_strength rf_exploit_opening rf_fresh_and_furious","killing_frenzy"],
    barbarian_frost_eagle_rider=["nimble overwhelm rf_skirmisher","rf_the_rush_of_battle"],
    orc_scar_snatcher=["fast_adaption backstabber rf_survival_instinct","rf_the_rush_of_battle"],
    orc_bone_flayer=["backstabber coup_de_grace rf_the_rush_of_battle rf_survival_instinct rf_poise rf_double_strike dodge rf_feral_rage","steel_brow killing_frenzy"],
    orc_ironscar_ravager=["steel_brow killing_frenzy rf_the_rush_of_battle rf_poise rf_feral_rage rf_battle_fervor rf_fresh_and_furious dodge","rf_pattern_recognition"],
    orc_feral_boar_reaver=["mastery_axe hold_out steel_brow crippling_strikes rf_the_rush_of_battle rf_vigorous_assault rf_poise rf_battle_fervor rf_leverage dodge rf_fresh_and_furious rf_exploit_opening fortified_mind","fearsome rf_survival_instinct"],
    orc_crimson_chanter=["anticipation hold_out steel_brow rf_survival_instinct rf_the_rush_of_battle rf_poise dodge","rf_vigilant"],
    // Fixed leaders already have a boss template. Do not stack the random champion column.
    barbarian_khan_boss=["hold_out steel_brow rf_battle_fervor rf_the_rush_of_battle rf_pattern_recognition",""],
    orc_bloodfang_boss=["battle_forged steel_brow rf_battle_fervor rf_the_rush_of_battle killing_frenzy rf_man_of_steel rf_pattern_recognition",""],
    orc_mirefang_boss=["rf_poise anticipation rf_survival_instinct rf_the_rush_of_battle rf_battle_fervor rf_pattern_recognition dodge",""],
    orc_skullsplitter_boss=["steel_brow berserk battle_flow rf_survival_instinct rf_the_rush_of_battle crippling_strikes rf_poise rf_battle_fervor rf_feral_rage killing_frenzy rf_exploit_opening dodge rf_fresh_and_furious fortified_mind",""],
    skeleton_boss=["killing_frenzy rf_pattern_recognition rf_vigilant rf_decisive",""],
    // Earlier elite riders and flyers already have extensive role-specific kits.
    wild_giant_spider=["rf_the_rush_of_battle","relentless"],
    orc_shaman=["dodge rf_the_rush_of_battle","rf_vigilant"],
    orc_sky_raider=["rf_skirmisher","rf_the_rush_of_battle"],
    orc_wyvern_rider=["rf_the_rush_of_battle","rf_pattern_recognition"],
    goblin_sky_hunter=["","rf_the_rush_of_battle"],
    goblin_bat_rider=["","overwhelm"],
    noble_pegasus_scout=["","rf_the_rush_of_battle"],
    noble_pegasus_knight=["","rf_the_rush_of_battle"],
    noble_gryphon_knight=["","rf_the_rush_of_battle"],
    southern_eagle_archer=["rf_skirmisher","rf_the_rush_of_battle"],
    goblin_infantry_sapper=["anticipation","rf_the_rush_of_battle"],
    goblin_arch_shaman_boss=["rf_the_rush_of_battle rf_vigilant",""],
    goblin_marshal_boss=["rf_the_rush_of_battle",""],
    goblin_king_boss=["rf_the_rush_of_battle",""],
    noble_citadel_marshal_boss=["rf_the_rush_of_battle",""],
    noble_aerie_commander_boss=["rf_survival_instinct",""],
    southern_vizier_general_boss=["rf_the_rush_of_battle",""],
    southern_golden_eagle_captain_boss=["rf_the_rush_of_battle",""]
};
F.trainEnemy <- function(a)
{
    if (a==null || ::MSU.isNull(a) || !a.isAlive() || a.isDying()) return;
    local key=a.ClassName;
    if (!(key in this.Training) || a.isPlayerControlled() || a.getFaction()==::Const.Faction.Player
        || a.getFaction()==::Const.Faction.PlayerAnimals || a.getFlags().has("bgp_necro_minion")) return;
    local flags=a.getFlags();
    if (flags.has("FH_Raised") || (key=="skeleton_boss" && !flags.has("FH_AscendedEmperor"))) return;
    local row=this.Training[key], champion=a.m.IsMiniboss && !flags.has("FH_Boss");
    local grade=champion?2:1;
    if (flags.getAsInt("FH_TrainingGrade")>=grade) return;
    for (local i=0; i<grade; ++i)
    {
        if (row[i]=="") continue;
        foreach (perk in ::split(row[i]," "))
            this.giveSkill(a,"perks/perk_"+perk);
    }
    flags.set("FH_TrainingGrade",grade);
    a.getSkills().update();
};

// Some campaign encounters create the champion before equipment, others after spawning.
foreach (key, row in F.Training)
{
    local path=key=="barbarian_wolf_marauder"?"humans/":"enemies/";
    S.Mod.hook("scripts/entity/tactical/"+path+key,function(q)
    {
        q.onSpawned = @(__original) function()
        {
            local result=__original();
            F.trainEnemy(this);
            return result;
        };
    });
}

F.frontAttributes <- function(a,id)
{
    local d=this.frontierDef(id), f=a.getFlags();
    if (d==null || f.get("FH_ProfileApplied")==true) return;
    f.set("FH_ProfileApplied",true);
    f.set("FH_Species",id);
    local b=a.getBaseProperties(), kit=d[10], boss=id in this.FrontierLeaders, r=d[11], beast=r=="tundra_mammoth" || r=="rock_unhold" || r=="bog_unhold";
    a.m.Name=d[1];
    a.m.XP=d[6];
    if (!boss) a.m.Type=::Const.EntityType[d[0]];
    this.applyStats(a,d[7]);
    b.FatigueRecoveryRate=d[8];
    b.DamageTotalMult=d[9];
    if (d[2]=="Orcs") { f.set("orc",true);f.set("greenskin",true); }
    if (d[2]=="Barbarians") f.set("barbarian",true);
    if (boss)
    {
        foreach (k in ["FH_Boss","FH_NoCapture","PaleNoResurrection","PaleLegendaryChampion"]) f.set(k,true);
        f.set("FH_Unique",id);
        a.m.IsMiniboss=true;
        a.m.IsGeneratingKillName=false;
        if (a.hasSprite("miniboss")) a.getSprite("miniboss").setBrush(d[2]=="Orcs"?"bust_miniboss_greenskins":"bust_miniboss");
        if (id=="skeleton_boss") f.set("FH_AscendedEmperor",true);
    }
    if (beast)
    {
        foreach (s in ["racial.unhold","racial.unhold_bog","racial.unhold_frost","effects.unhold_berserker","effects.unhold_regeneration","actives.throw_boulder"]) a.getSkills().removeByID(s);
        if (r!="bog_unhold") foreach (s in ["actives.unhold_swing","actives.unhold_fling","actives.unhold_charge","actives.unhold_throw"]) a.getSkills().removeByID(s);
        b.Armor[::Const.BodyPart.Head]=b.ArmorMax[::Const.BodyPart.Head]=kit[0];
        b.Armor[::Const.BodyPart.Body]=b.ArmorMax[::Const.BodyPart.Body]=kit[1];
        b.IsImmuneToKnockBackAndGrab=true;
        f.set("PaleEntityMass",185);f.set("FH_Size",9);
    }
    if (d[2]=="Orcs" && !beast) a.getSkills().removeByID("perk.nimble");
    this.giveSkill(a,"racial/fh_"+r);
    this.addFrontierActions(a,r);
    if (r=="barbarian_diver") foreach (p in ["perk_quick_hands","perk_mastery_throwing","perk_pale_mounted_combat","perk_pale_mounted_archery"]) this.giveSkill(a,"perks/"+p);
    if (id=="barbarian_khan_boss" || id=="orc_feral_boar_reaver" || boss) this.giveSkill(a,"perks/perk_pale_mounted_combat");
    a.getSkills().update();
    a.setHitpoints(a.getHitpointsMax());
    if (beast) this.paintBeast(a);
    else if ("paintPerson" in this) this.paintPerson(a);
};
F.kitArmor <- function(a,path,hp,fatigue,label,boss)
{
    if (hp==0) return null;
    local full="scripts/items/"+path, prev=this.MakingKit, it=null, failure=null;
    this.MakingKit=full;
    try { it=::new(full); }
    catch (e) { failure=e; }
    this.MakingKit=prev;
    if (failure!=null) throw failure;
    // Synthetic unit armor must stay unbaked under BBFusion (Affixes=true) and never drop as loot.
    it.m.PaleNoFusion <- true;
    if (boss) this.makeUnique(it);
    it.m.ConditionMax=hp;it.m.Condition=hp;
    it.m.StaminaModifier=-fatigue;
    it.getFlags().set("FH_BaseFatigue",-fatigue);
    it.m.Name=label;
    it.m.IsDroppedAsLoot=false;
    a.getItems().equip(it);
    return it;
};
// Use the campaign's real secondary weapon slot and follow-up perk, including duplicate-skill handling.
F.ScarTier <- {scar_snatcher=1, bone_flayer=2, crimson_chanter=2, ironscar_ravager=3,
    feral_boar_reaver=3, orc_skullsplitter_boss=3, warlord=3};
F.scarLoadout <- function(role, roll)
{
    if (role=="bone_flayer") return ["dual","dual_axe","shield","dual","dual_axe","axe"][roll%6];
    return ["dual","dual_axe","original","original"][roll%4];
};
F.clearScarTraining <- function(a)
{
    if (!("FH_ScarTraining" in a.m)) return;
    foreach (key in a.m.FH_ScarTraining) a.getSkills().removeByID(key);
    delete a.m.FH_ScarTraining;
};
F.scarPair <- function(a,role,kit)
{
    local axe=kit=="dual_axe", tier=this.ScarTier[role], skills=a.getSkills();
    local perks=["bp_aug_two_weapon_fighter","bp_aug_florentine_stance",axe?"rf_dismantle":"rf_sanguinary"];
    if (tier>=2) perks.push(axe?"mastery_axe":"mastery_cleaver");
    if (tier>=3) perks.push(axe?"rf_dismemberment":"rf_mauler");
    a.m.FH_ScarTraining <- [];
    foreach (name in perks)
    {
        local p=::new("scripts/skills/perks/perk_"+name);
        if (skills.hasSkill(p.getID())) continue;
        skills.add(p);
        a.m.FH_ScarTraining.push(p.getID());
    }
    local path="weapons/greenskins/"+(axe?"orc_axe":"orc_cleaver");
    a.getFlags().set("FH_ScarKit",kit);
    this.give(a,path,false,false);
    local second=this.give(a,path,false,false);
    second.m.IsDroppedAsLoot=false;
    skills.update();
};

F.frontEquipment <- function(a,id,variant="")
{
    local d=this.frontierDef(id);
    if (d==null || d[11]=="tundra_mammoth" || d[11]=="rock_unhold" || d[11]=="bog_unhold") return;
    local boss=id in this.FrontierLeaders, gear=d[10], orc=d[2]=="Orcs", bag=a.getItems(), slots=::Const.ItemSlot;
    if (a.getFlags().get("FH_KitDone")==true && (variant=="" || a.getFlags().get("FH_ScarKit")==variant)) return;
    if (id=="orc_bone_flayer" && variant=="") variant="dual";
    foreach (slot in [slots.Offhand,slots.Mainhand,slots.Body,slots.Head])
    {
        local obj=bag.getItemAtSlot(slot);
        if (obj!=null && typeof obj!="integer") bag.unequip(obj);
    }
    this.clearScarTraining(a);
    a.getFlags().set("FH_KitDone",true);
    if (id=="skeleton_boss")
    {
        this.give(a,"armor/legendary/emperors_armor",false,true);
        this.give(a,"helmets/legendary/pale_conqueror_crown",false,true);
    }
    else
    {
        local head=orc?"helmets/greenskins/orc_berserker_helmet":"helmets/barbarians/bear_headpiece";
        local body=orc?"armor/greenskins/orc_berserker_medium_armor":"armor/barbarians/thick_furs_armor";
        if (id=="orc_bloodfang_boss" || id=="orc_mirefang_boss") {head="helmets/greenskins/orc_warrior_light_helmet";body="armor/greenskins/orc_warrior_light_armor";}
        if (id=="barbarian_khan_boss" || id=="barbarian_firstborn") {head="helmets/barbarians/heavy_horned_plate_helmet";body="armor/barbarians/thick_plated_barbarian_armor";}
        local weight=gear[0]==0?0:gear[2]/3;
        this.kitArmor(a,head,gear[0],weight,orc?"部落战盔":"霜鬃战盔",boss);
        this.kitArmor(a,body,gear[1],gear[2]-weight,orc?"部落战甲":"霜鬃战甲",boss);
    }
    local role=id=="orc_skullsplitter_boss"?id:id.slice(0,4)=="orc_"?id.slice(4):"";
    if (role in this.ScarTier && (variant=="dual" || variant=="dual_axe")) this.scarPair(a,role,variant);
    else if (boss) this.give(a,"weapons/legendary/pale_fh_"+this.BossData[id].Weapon,false,true);
    else if (id=="barbarian_frost_eagle_rider")
    {
        this.give(a,"weapons/barbarians/heavy_throwing_axe",false,false);
        this.give(a,"weapons/barbarians/crude_axe",true,false);
    }
    else if (id=="barbarian_firstborn") this.give(a,"weapons/barbarians/heavy_rusty_axe",false,false);
    else if (id=="wildman_skald")
    {
        this.give(a,"weapons/barbarians/crude_axe",false,false);
        this.give(a,"shields/wooden_shield",false,false);
    }
    else if (!orc) this.give(a,"weapons/barbarians/crude_axe",false,false);
    else if (id=="orc_ironscar_ravager") this.give(a,"weapons/barbarians/skull_hammer",false,false);
    else if (id=="orc_feral_boar_reaver") this.give(a,"weapons/longaxe",false,false);
    else if (id=="orc_crimson_chanter") this.give(a,"weapons/greenskins/goblin_staff",false,false);
    else if (id=="orc_bone_flayer")
    {
        a.getFlags().set("FH_ScarKit",variant);
        this.give(a,variant=="axe"?"weapons/barbarians/heavy_rusty_axe":"weapons/greenskins/orc_cleaver",false,false);
        if (variant=="shield") this.give(a,"shields/wooden_shield",false,false);
    }
    else this.give(a,"weapons/greenskins/orc_axe",false,false);
    a.getSkills().update();
    if ("paintPerson" in this) this.paintPerson(a);
};
F.applyFrontierActor <- function(a,d,u)
{
    local flags=a.getFlags();
    flags.set("FH_Mother",d.Origin);
    if ("UID" in u) flags.set("FH_OriginUID",u.UID);
    flags.set("FH_OriginRole",d.Role);
    if (this.isTribe(d.Kind)) flags.set("FH_Tribe",d.Kind);
    if ("FrontTitle" in u)
    {
        a.m.Name=u.FrontTitle;
        flags.set("FH_NewWarlord",true);
    }
    if ("Friendly" in d) { if ("paintPerson" in this) this.paintPerson(a); return; }
    if (d.Boss)
    {
        this.frontAttributes(a,d.Role);
        this.frontEquipment(a,d.Role,"ScarKit" in u?u.ScarKit:"");
        this.trainEnemy(a);
        if (d.Role=="skeleton_boss")
        {
            flags.set("FH_EmperorPhase","EmperorPhase" in u?u.EmperorPhase:1);
            flags.set("FH_EmperorWakes","EmperorWakes" in u?u.EmperorWakes:0);
            flags.set("FH_EmperorMounted",d.Mount!="");
        }
    }
    else if (d.Role=="lord") {flags.set("FH_BarbarianLord",true);a.m.XP=d.Mount!=""?780:625;}
    else if (d.Role=="wolf_marauder") a.m.XP=d.Mount!=""?375:300;
    if ((d.Role=="barbarian_khan_boss" || d.Role=="lord" || d.Role=="chosen") && d.Mount!="" && d.Mount.find("mammoth")!=null)
    {
        if (!a.getSkills().hasSkill("actives.adrenaline")) this.giveSkill(a,"perks/perk_adrenaline");
        a.getFlags().set("FH_KinActions",true);
        this.addBehavior(a);
    }
    if (d.Kind=="orc_skullsplitter" && d.Role in this.ScarTier && "ScarKit" in u && u.ScarKit!="original" && !d.Boss)
    {
        if (d.Role=="warlord")
        {
            foreach (slot in [::Const.ItemSlot.Offhand,::Const.ItemSlot.Mainhand])
            {
                local it=this.slotItem(a.getItems(),slot);
                if (it!=null) a.getItems().unequip(it);
            }
            this.clearScarTraining(a);
            this.scarPair(a,d.Role,u.ScarKit);
        }
        else this.frontEquipment(a,"orc_"+d.Role,u.ScarKit);
    }
    if ("paintPerson" in this) this.paintPerson(a);
};

// Keep the original gear script list intact. Other consumers use it to compute
// load, weapon mastery and the soul forge's swap preview.
F.Heritage <- ["FH_Tribe","FH_OriginUID","FH_ScarKit","FH_Species","FH_Mother","FH_OriginRole"];
F.restoreFrontierHide <- function(a,id)
{
    if (!(id in this.FrontierSpecies)) return;
    local d=this.FrontierSpecies[id], r=d[11], b=a.getBaseProperties();
    if (r!="rock_unhold" && r!="bog_unhold" && r!="tundra_mammoth") return;
    local p=::Const.BodyPart;
    b.Armor[p.Head]=b.ArmorMax[p.Head]=d[10][0];
    b.Armor[p.Body]=b.ArmorMax[p.Body]=d[10][1];
    b.IsImmuneToKnockBackAndGrab=true;
    a.getFlags().set("PaleEntityMass",185);
    a.getFlags().set("FH_Size",9);
    a.getFlags().set("FH_Species",id);
    this.giveSkill(a,"racial/fh_"+r);
    this.addFrontierActions(a,r);
    a.getSkills().update();
    this.paintBeast(a);
};
F.inheritFrontier <- function(a,info)
{
    if (a==null || ::MSU.isNull(a) || info==null) return;
    foreach (k in this.Heritage) if (k in info && info[k]!=null && info[k]!="") a.getFlags().set(k,info[k]);
    local id=a.getFlags().get("FH_Species");
    if (id==null || !(id in this.FrontierSpecies)) return;
    a.getFlags().set("FH_NoSoul",true);
    if ("FH_Raised" in info && info.FH_Raised.tostring()=="1") a.getFlags().set("FH_Raised",true);
    local d=this.FrontierSpecies[id];
    this.restoreFrontierHide(a,id);
    if (d[2]=="Orcs") { a.getFlags().set("orc",true);a.getFlags().set("greenskin",true); }
    this.giveSkill(a,"racial/fh_"+d[11]);
    this.addFrontierActions(a,d[11]);
    a.getSkills().update();
    if ("paintPerson" in this) this.paintPerson(a);
};
F.petAmmo <- function(a,meta,save)
{
    local seen={};
    foreach (it in a.getItems().getAllItems())
    {
        if (::MSU.isNull(it)) continue;
        local amount=null, capacity=0;
        try {capacity=it.m.AmmoMax;amount=it.m.Ammo;} catch (e) {}
        if (capacity==null || capacity<=0 || amount==null) continue;
        local tag=it.ClassName;
        if (!(tag in seen)) seen[tag] <- 0;
        local key="fh_ammo_"+tag+"_"+seen[tag]++;
        if (save) meta[key] <- amount.tostring();
        else if (key in meta)
        {
            local n=::Math.max(0,::Math.min(capacity,meta[key].tointeger()));
            try { it.setAmmo(n); } catch (e) { it.m.Ammo=n; }
        }
    }
};
F.saveFrontierPet <- function(item,a)
{
    if (::MSU.isNull(item) || ::MSU.isNull(a)) return;
    local pet=S.Mounts.Pets, meta=pet.getPetMeta(item);
    if (a.getFlags().has("bgp_necro_minion") || a.ClassName.find("bgp_undead_")==0) meta.FH_Raised <- "1";
    foreach (k in this.Heritage) if (a.getFlags().has(k)) meta[k] <- a.getFlags().get(k).tostring();
    this.petAmmo(a,meta,true);
    pet.setPetMeta(item,meta);
};
F.loadFrontierPet <- function(a)
{
    if (::MSU.isNull(a) || ::MSU.isNull(a.m.Item)) return;
    local meta=S.Mounts.Pets.getPetMeta(a.m.Item);
    this.inheritFrontier(a,meta);
    this.petAmmo(a,meta,false);
};
