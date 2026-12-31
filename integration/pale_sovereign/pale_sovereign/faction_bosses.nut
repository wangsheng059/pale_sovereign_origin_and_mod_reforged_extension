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
            spr.Visible = a.getSprite("head").Visible && a.getHitpoints() * 2 <= a.getHitpointsMax();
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
    if (boss) this.addBehavior(a);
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
    if (boss) foreach (it in a.getItems().getAllItems())
    {
        local slot=it.getSlotType();
        if (slot!=::Const.ItemSlot.Mainhand && slot!=::Const.ItemSlot.Offhand) continue;
        local key=slot==::Const.ItemSlot.Offhand?"FH_Aux":it.getCurrentSlotType()==::Const.ItemSlot.Bag?"FH_Close":"FH_Far";
        a.getFlags().set(key,it.getInstanceID());
    }
    this.face(a,i);
    a.getSkills().update();
};
F.bossSwap <- function(a,close)
{
    if (a==null || ::MSU.isNull(a) || !a.getFlags().has("FH_Boss")) return null;
    local flags=a.getFlags(), inv=a.getItems(), slots=::Const.ItemSlot;
    if (!flags.has("FH_Close")) return null;
    local main=inv.getItemAtSlot(slots.Mainhand), off=inv.getItemAtSlot(slots.Offhand), alt=null, aux=null;
    foreach (it in inv.getAllItems())
    {
        if (it.getCurrentSlotType()!=slots.Bag) continue;
        if (it.getInstanceID()==flags.get(close?"FH_Close":"FH_Far")) alt=it;
        if (flags.has("FH_Aux") && it.getInstanceID()==flags.get("FH_Aux")) aux=it;
    }
    if (alt==null || alt.getCondition()<=0 || main!=null && !main.isAllowedInBag()) return null;
    local drop=alt.getBlockedSlotType()==slots.Offhand && off!=null;
    if (drop && (!off.isAllowedInBag() || main!=null && !inv.hasEmptySlot(slots.Bag))) return null;
    if (off!=null || alt.getBlockedSlotType()==slots.Offhand) aux=null;
    return {Alt=alt, Main=main, Off=drop?off:null, Aux=aux, Cost=[alt,main,drop?off:aux]};
};
F.switchBossWeapon <- function(a,close,pay=false)
{
    local p=this.bossSwap(a,close);
    if (p==null) return false;
    local items=a.getItems(), slots=::Const.ItemSlot;
    if (pay && !items.isActionAffordable(p.Cost)) return false;
    local recover=function(it,slot)
    {
        if (it==null || it.getCurrentSlotType()==slot) return;
        if (it.getCurrentSlotType()==slots.Bag) items.removeFromBag(it);
        else if (it.getCurrentSlotType()!=slots.None) items.unequip(it);
    };
    local ok=false;
    try
    {
        if (!items.removeFromBag(p.Alt)) return false;
        if (p.Off!=null) items.unequip(p.Off);
        if (p.Main!=null) items.unequip(p.Main);
        ok=items.equip(p.Alt) && (p.Main==null || items.addToBag(p.Main)) &&
            (p.Off==null || items.addToBag(p.Off)) &&
            (p.Aux==null || items.removeFromBag(p.Aux) && items.equip(p.Aux));
    }
    catch(e) { ok=false; }
    if (!ok)
    {
        recover(p.Alt,slots.Bag); recover(p.Aux,slots.Bag);
        recover(p.Main,slots.Mainhand); recover(p.Off,slots.Offhand);
        foreach (it in [p.Main,p.Off]) if (it!=null && it.getCurrentSlotType()==slots.None) items.equip(it);
        foreach (it in [p.Alt,p.Aux]) if (it!=null && it.getCurrentSlotType()==slots.None) items.addToBag(it);
    }
    else if (pay) items.payForAction(p.Cost);
    a.getSkills().update();
    return ok;
};
F.planBossSwap <- function(a,opponents)
{
    local flags=a.getFlags();
    if (!flags.has("FH_Close") || flags.get("FH_SwapRound")==::Time.getRound()) return null;
    local id=flags.get("FH_Unique");
    if (!(id in this.Kits)) return null;
    local i=this.Kits[id].Face, dist=999, contact=0, air=S.Flight.isAirborne(a);
    foreach (r in opponents)
    {
        local e=S.Mounts.AI.unwrap(r.Actor);
        if (!S.Mounts.AI.isEntityValid(e) || a.isAlliedWith(e) || !e.isAttackable() ||
            !S.Mounts.AI.isTileVisibleForAI(a,e.getTile())) continue;
        local d=a.getTile().getDistanceTo(e.getTile());
        if (d==1 && air==S.Flight.isAirborne(e)) ++contact;
        dist=::Math.min(dist,d);
    }
    if (dist==999) return null;
    local inv=a.getItems(), ammo=inv.getItemAtSlot(::Const.ItemSlot.Ammo), main=inv.getItemAtSlot(::Const.ItemSlot.Mainhand);
    local shooter=i==2 || i==6, lance=i==3 || i==4;
    local broken=main==null || main.getCondition()<=0;
    local close=contact>0 || lance && !S.Mounts.isMounted(a);
    if (shooter && (ammo==null || ammo.getAmmo()<=0))
    {
        local bow=main;
        if (i==2 && !broken && main.getInstanceID()==flags.get("FH_Close"))
        {
            local back=this.bossSwap(a,false);
            bow=back==null?null:back.Alt;
        }
        // A last loaded bolt can still be fired with an empty quiver.
        local loaded=false;
        if (i==2 && bow!=null) try { loaded=bow.isLoaded(); } catch(ignored) {}
        if (!loaded) close=true;
    }
    if (broken) close=this.bossSwap(a,true)!=null;
    local p=this.bossSwap(a,close);
    if (p==null || !inv.isActionAffordable(p.Cost)) return null;
    local left=a.getActionPoints()-inv.getActionCost(p.Cost);
    // Do not throw away an affordable finishing attack for a swap.
    if (!broken && contact>0 && left<4)
    {
        local strike=S.Mounts.AI.previewSwing(a);
        if (strike!=null && !strike.isHidden() && strike.isAffordable() && strike.isUsable())
            foreach (row in opponents)
            {
                local t=S.Mounts.AI.unwrap(row.Actor);
                if (!S.Mounts.AI.isEntityValid(t) || a.isAlliedWith(t) || t.getHitpoints()>70 ||
                    !S.Mounts.AI.isTileVisibleForAI(a,t.getTile()) || !strike.isUsableOn(t.getTile())) continue;
                if (S.Mounts.AI.getKillChance(a,strike,t)>=0.45) return null;
            }
    }
    if (!close && lance && dist<=2 && !broken && left<5) return null;
    if (!close && !broken && left<3 && dist<=2) return null;
    local score=broken?342:close?(contact>0?288:200):shooter?184:156;
    return {Swap=close,Score=score,Weapon=p.Alt.getInstanceID()};
};
