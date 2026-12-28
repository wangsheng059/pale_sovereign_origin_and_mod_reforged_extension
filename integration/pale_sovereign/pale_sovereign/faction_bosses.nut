local S = ::PaleSovereign, F = S.FH;
F.Kits <- {
    goblin_king_boss = { Face = 0, Gear = ["helmets/fh_thorn_crown", "armor/fh_silk_coat"], Values = [140, 6, 150, 10], Skills = ["racial/rf_goblin_racial", "perks/perk_nimble", "perks/perk_dodge", "perks/perk_relentless", "perks/perk_crippling_strikes", "perks/perk_mastery_polearm", "perks/perk_rf_long_reach", "perks/perk_rf_skirmisher", "perks/perk_rf_angler", "actives/pale_court_mist", "perks/perk_pale_mounted_combat", "perks/perk_footwork", "perks/perk_overwhelm", "perks/perk_rf_exploit_opening", "perks/perk_rf_cheap_trick", "perks/perk_rf_finesse"] },
    goblin_arch_shaman_boss = { Face = 1, Gear = ["helmets/fh_bat_crown", "armor/fh_cave_robe"], Values = [95, 4, 100, 6], Skills = ["racial/rf_goblin_racial", "perks/perk_nimble", "perks/perk_dodge", "perks/perk_anticipation", "perks/perk_rf_skirmisher", "actives/pale_bat_tide", "racial/goblin_shaman_racial", "actives/insects_skill", "actives/root_skill", "perks/perk_pale_mounted_combat", "perks/perk_footwork", "perks/perk_relentless", "perks/perk_rf_ghostlike", "perks/perk_nine_lives", "perks/perk_fortified_mind"] },
    goblin_marshal_boss = { Face = 2, Gear = ["helmets/fh_wolf_helm", "armor/fh_wolf_mail"], Values = [130, 6, 145, 10], Skills = ["racial/rf_goblin_racial", "perks/perk_nimble", "perks/perk_quick_hands", "perks/perk_rf_marksmanship", "perks/perk_mastery_crossbow", "perks/perk_crippling_strikes", "perks/perk_rf_hip_shooter", "actives/goblin_whip", "racial/goblin_ambusher_racial", "perks/perk_pale_mounted_combat", "perks/perk_pale_mounted_archery", "perks/perk_rf_command", "perks/perk_dodge", "perks/perk_footwork", "perks/perk_relentless", "perks/perk_bullseye", "perks/perk_rf_iron_sights"] },
    noble_citadel_marshal_boss = { Face = 3, Gear = ["helmets/noble_gryphon_helm", "armor/fh_marshal_mail"], Values = [300, 17, 290, 32], Skills = ["perks/perk_battle_forged", "perks/perk_steel_brow", "perks/perk_rf_man_of_steel", "perks/perk_rf_battle_fervor", "perks/perk_rf_exude_confidence", "perks/perk_rf_pattern_recognition", "perks/perk_killing_frenzy", "perks/perk_shield_expert", "perks/perk_rf_command", "perks/perk_pale_mounted_combat", "perks/perk_pale_wheel_about", "perks/perk_pale_iron_hooves", "perks/perk_pale_trample", "perks/perk_rally_the_troops", "perks/perk_inspiring_presence", "perks/perk_rf_hold_steady", "perks/perk_rf_onslaught", "perks/perk_rf_bulwark", "perks/perk_rf_rebuke", "perks/perk_hold_out", "perks/perk_rf_decisive"] },
    noble_aerie_commander_boss = { Face = 4, Gear = ["helmets/noble_pegasus_winged_helm", "armor/fh_winged_plate"], Values = [215, 11, 210, 24], Skills = ["perks/perk_rf_poise", "perks/perk_rf_finesse", "perks/perk_rf_battle_fervor", "perks/perk_steel_brow", "perks/perk_rf_en_garde", "perks/perk_rf_pattern_recognition", "perks/perk_rf_tempo", "perks/perk_rf_the_rush_of_battle", "perks/perk_pale_mounted_combat", "perks/perk_pale_wheel_about", "perks/perk_pale_iron_hooves", "perks/perk_pale_trample", "perks/perk_killing_frenzy", "perks/perk_hold_out", "perks/perk_rf_line_breaker", "perks/perk_rf_vigorous_assault", "perks/perk_rf_man_of_steel", "perks/perk_rf_decisive"] },
    southern_vizier_general_boss = { Face = 5, Gear = ["helmets/oriental/turban_helmet", "armor/oriental/padded_mail_and_lamellar_hauberk"], Values = [290, 20, 290, 36], Skills = ["perks/perk_battle_forged", "perks/perk_brawny", "perks/perk_rotation", "perks/perk_rf_battle_fervor", "perks/perk_rf_exude_confidence", "perks/perk_inspiring_presence", "perks/perk_rally_the_troops", "perks/perk_mastery_sword", "perks/perk_shield_expert", "perks/perk_pale_mounted_combat", "perks/perk_pale_wheel_about", "perks/perk_pale_iron_hooves", "perks/perk_pale_trample", "perks/perk_steel_brow", "perks/perk_hold_out", "perks/perk_rf_command", "perks/perk_rf_hold_steady", "perks/perk_rf_bulwark", "perks/perk_rf_rebuke", "perks/perk_rf_onslaught", "perks/perk_killing_frenzy"] },
    southern_golden_eagle_captain_boss = { Face = 6, Gear = ["helmets/oriental/southern_helmet_with_coif", "armor/oriental/mail_and_lamellar_plating"], Values = [200, 12, 135, 15], Skills = ["perks/perk_nimble", "perks/perk_dodge", "perks/perk_anticipation", "perks/perk_rf_marksmanship", "perks/perk_mastery_bow", "perks/perk_quick_hands", "perks/perk_crippling_strikes", "perks/perk_relentless", "perks/perk_pale_mounted_combat", "perks/perk_pale_mounted_archery", "perks/perk_pale_wheel_about", "perks/perk_pale_iron_hooves", "perks/perk_bullseye", "perks/perk_rf_target_practice", "perks/perk_rf_iron_sights", "perks/perk_rf_through_the_ranks", "perks/perk_head_hunter", "perks/perk_footwork", "perks/perk_overwhelm"] },
    southern_eagle_archer = { Face = 7, Gear = ["helmets/oriental/southern_head_wrap", "armor/fh_eagle_coat"], Values = [65, 5, 125, 12], Skills = ["perks/perk_nimble", "perks/perk_anticipation", "perks/perk_mastery_bow", "perks/perk_rf_marksmanship", "perks/perk_pale_mounted_combat", "perks/perk_pale_mounted_archery", "perks/perk_quick_hands", "perks/perk_dodge", "perks/perk_rf_hip_shooter", "perks/perk_overwhelm"] },
    goblin_infantry_sapper = { Face = 8, Gear = ["helmets/fh_goblin_cap", "armor/fh_sapper_coat"], Values = [75, 4, 80, 7], Skills = ["racial/rf_goblin_racial", "perks/perk_dodge", "perks/perk_nimble", "perks/perk_fast_adaption", "perks/perk_pathfinder", "perks/perk_rf_skirmisher", "perks/perk_rf_dismantle"] }
};

F.face <- function( a, id )
{
    local key = "bust_fh_face_" + id;
    if (a.hasSprite("head") && ::doesBrushExist(key))
    {
        a.getSprite("head").setBrush(key);
        a.getSprite("head").Color = ::createColor("#ffffff");
        foreach (slot in ["hair","beard","beard_top","hair_back"])
            if (a.hasSprite(slot)) a.getSprite(slot).Visible = false;
        if (a.hasSprite("injury"))
        {
            local spr = a.getSprite("injury");
            spr.setBrush(key + "_injured");
            spr.Visible = a.getHitpoints() * 2 <= a.getHitpointsMax();
        }
    }
};
F.initUnit <- function( a, id )
{
    local kit = this.Kits[id], i = kit.Face, boss = id in this.BossData;
    local b = a.getBaseProperties();
    b.FatigueRecoveryRate = 15;
    b.MoraleEffectMult = 1.0;
    b.FatigueEffectMult = 1.0;
    b.Vision = i == 6 || i == 7 || i == 2 ? 8 : 7;
    if (i <= 2 || i == 8)
    {
        a.getFlags().set("goblin",true);
        b.IsAffectedByNight = false;
        if (a.hasSprite("head")) a.getSprite("head").setBrush("bust_goblin_01_head_01");
    }
    if (boss)
    {
        this.applyStats(a,this.BossData[id].Stats);
        a.m.IsMiniboss = true;
        a.m.IsGeneratingKillName = false;
        a.getFlags().set("PaleLegendaryChampion",true);
        a.getFlags().set("PaleNoResurrection",true);
        a.getFlags().set("FH_Boss",true);
        a.getFlags().set("FH_Unique",id);
        a.getSprite("miniboss").setBrush(i <= 2 ? "bust_miniboss_greenskins" : "bust_miniboss");
    }
    else this.applyStats(a,i == 7 ? [78,105,68,125,61,78,12,21,9] : [55,95,50,123,60,52,12,16,9]);
    this.face(a,i);
    foreach (path in kit.Skills) this.giveSkill(a,path);
    if(i==0) S.applyBriefEffect(a,"fh_king_bane");
    if(i==4) S.applyBriefEffect(a,"fh_aerie_dive");
    if(i==6) S.applyBriefEffect(a,"fh_eagle_snipe");
    if(i==3 || i==5)
    {
        local order=::new("scripts/skills/actives/pale_fh_order");
        order.configure(i==3);
        a.getSkills().add(order);
    }
    if (i==0 || i==1 || i==3 || i==5) this.addBehavior(a);
    a.getSkills().update();
    a.setHitpoints(a.getHitpointsMax());
};
F.equipUnit <- function( a, id )
{
    local kit = this.Kits[id], i = kit.Face, boss = id in this.BossData;
    local weapon = boss ? "weapons/legendary/pale_fh_" + this.BossData[id].Weapon : null;
    foreach (slot,path in kit.Gear)
    {
        local it = this.give(a,path,false,boss);
        it.m.Condition = it.m.ConditionMax = kit.Values[slot*2];
        it.m.StaminaModifier = -kit.Values[slot*2 + 1];
    }
    switch (i)
    {
        case 0:
            this.give(a,weapon);
            this.give(a,"weapons/dagger",true);
            this.give(a,"tools/reinforced_throwing_net",true);
            break;
        case 1: this.give(a,weapon); break;
        case 2:
            this.give(a,weapon);
            this.give(a,"ammo/large_quiver_of_bolts");
            this.give(a,"weapons/greenskins/goblin_falchion",true);
            break;
        case 3:
            this.give(a,"weapons/named/named_pale_heavy_lance");
            this.give(a,"shields/faction_kite_shield");
            this.give(a,weapon,true);
            break;
        case 4:
            this.give(a,weapon);
            this.give(a,"shields/kite_shield");
            this.give(a,"weapons/noble_sword",true);
            break;
        case 5:
            this.give(a,weapon);
            this.give(a,"shields/oriental/metal_round_shield");
            break;
        case 6:
        case 7:
            this.give(a, i == 6 ? weapon : "weapons/oriental/composite_bow",false,boss);
            this.give(a,"ammo/large_quiver_of_arrows",false,boss);
            this.give(a,"weapons/oriental/qatal_dagger",true,boss);
            break;
        case 8: this.give(a,"weapons/pickaxe",false,false); break;
    }
    this.face(a,i);
    a.getSkills().update();
};
F.switchBossWeapon <- function( a, close )
{
    if (a == null || ::MSU.isNull(a) || a.getFlags().get("FH_Boss") != true) return false;
    local id = a.getFlags().get("FH_Unique");
    if (id == null || !(id in this.Kits)) return false;
    local i = this.Kits[id].Face, items = a.getItems(), slots = ::Const.ItemSlot;
    if ([0,2,3,4,6].find(i) == null) return false;
    local main = items.getItemAtSlot(slots.Mainhand), off = items.getItemAtSlot(slots.Offhand);
    local alt = null, aux = null;
    foreach (it in items.getAllItems())
    {
        if (it == null || ::MSU.isNull(it) || it.getCurrentSlotType() != slots.Bag) continue;
        if (it.getSlotType() == slots.Mainhand) alt = it;
        if (it.getSlotType() == slots.Offhand) aux = it;
    }
    if (alt == null) return false;
    local hasCore = main != null && main.getID().find("weapon.pale_fh_") == 0;
    if (hasCore == (i == 3 ? close : !close)) return false;
    local freeShield = alt.getBlockedSlotType() == slots.Offhand && off != null;
    if (!items.removeFromBag(alt)) return false;
    if (freeShield) items.unequip(off);
    if (main != null) items.unequip(main);
    if (!items.equip(alt))
    {
        if (main != null) items.equip(main);
        if (freeShield) items.equip(off);
        items.addToBag(alt);
        return false;
    }
    if (main != null) items.addToBag(main);
    if (freeShield) items.addToBag(off);
    else if (aux != null && alt.getBlockedSlotType() != slots.Offhand && items.getItemAtSlot(slots.Offhand) == null)
    {
        items.removeFromBag(aux);
        if (!items.equip(aux)) items.addToBag(aux);
    }
    a.getSkills().update();
    return true;
};
