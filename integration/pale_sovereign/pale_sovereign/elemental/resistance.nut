local E = ::Elemental;
E.zero <- @() [0,0,0,0,0,0,0,0];
E.valid <- @(a) a != null && !::MSU.isNull(a);
E.has <- function(a,id) { return this.valid(a) && a.getSkills().hasSkill(id); };
E.skillID <- function(sk) { return this.valid(sk) ? sk.getID() : ""; };
E.equipped <- function(a,slot)
{
    if (!this.valid(a)) return null;
    local it = a.getItems().getItemAtSlot(slot);
    return this.valid(it) ? it : null;
};
E.keyOf <- function(a)
{
    if (!this.valid(a)) return "";
    local key = a.ClassName, flags = a.getFlags();
    if (flags.has("FH_Species") && flags.get("FH_Species") in this.Innate && !flags.has("FH_AscendedEmperor")) return flags.get("FH_Species");
    if (flags.has("FH_AscendedEmperor") && flags.get("FH_AscendedEmperor")) return "fh_ascended_emperor";
    if (flags.has("uc.Form") && a.getSkills().hasSkill("effects.uc_form"))
    {
        local form = flags.get("uc.Form");
        if (form == "uc_form_skeleton_effect") return "uc_skeleton";
        if (form == "uc_form_mummy_effect") return "uc_mummy";
        if (form == "uc_form_necrosavant_effect") return "uc_vampire";
    }
    if (key == "player" || a.isPlayerControlled())
    {
        local bg = null;
        try { bg = a.getBackground(); } catch (e) {}
        if (this.valid(bg))
        {
            local name = bg.ClassName;
            if (name.len() > 11 && name.slice(-11) == "_background") name = name.slice(0,-11);
            if (name in this.Innate) return name;
            local id = bg.getID();
            if (id.find("background.") == 0 && id.slice(11) in this.Innate) return id.slice(11);
        }
    }
    if (key in this.Riders) key = this.Riders[key];
    if (key.find("bgp_undead_") == 0 || key.find("bgp_pet_") == 0)
    {
        local parent = key.slice(key.find("bgp_pet_") == 0 ? 8 : 11);
        if (parent in this.Innate && (parent.find("orc_")==0 && (parent.find("unhold")!=null || parent.find("scar")!=null || parent=="orc_bone_flayer" || parent=="orc_crimson_chanter" || parent=="orc_feral_boar_reaver"))) return parent;
        if (parent.find("orc_") == 0)
        {
            if (parent == "orc_warlord") return "rf_zombie_orc_warlord";
            return "rf_zombie_orc_young";
        }
        if (parent.find("goblin_") == 0) return "zombie";
        if (parent == "bp_direwolf_champion") parent = "direwolf";
        if (parent == "bp_mummy_champion") return "uc_mummy";
        key = parent;
    }
    if (key == "lindwurm_tail")
    {
        try { if (this.valid(a.m.Body)) return this.keyOf(a.m.Body); } catch(e) {}
    }
    if (key == "sand_golem" || key == "sand_golem_low" || key == "ifrit")
    {
        local size = 1;
        try { size = a.getSize(); } catch (e) { try { size = a.m.Size; } catch (e2) {} }
        if (size == 3) return "sand_golem_high";
        if (size == 2) return "sand_golem_medium";
    }
    foreach (boss in ["lindwurm","ghoul","spider","serpent","direwolf","mummy"])
        if (flags.has("BP_" + boss + "_champion") || a.getSkills().hasSkill("racial.bp_" + boss + "_champion"))
            return "bp_" + boss + "_champion";
    if (key in this.Innate) return key;
    if (key != "nightmare" && key != "lich_mirror_image" && this.has(a,"racial.ghost")) return "ghost";
    return key;
};
E.isReanimated <- function(a)
{
    local cn = a.ClassName;
    return cn.find("bgp_pet_") == 0 || cn.find("bgp_undead_") == 0;
};
E.livingBeasts <- ["alp","direwolf","direwolf_high","ghoul","ghoul_medium","ghoul_high","hyena","hyena_high",
    "schrat","serpent","spider","unhold","unhold_bog","unhold_armored","unhold_frost","unhold_frost_armored",
    "wardog","warhound","wolf","wild_gryphon","wild_eagle","frost_eagle","wild_wyvern","wild_wyvern_young","wild_giant_spider",
    "wild_rock_unhold","orc_rock_unhold","orc_bog_unhold","wild_tundra_mammoth","barbarian_tundra_mammoth","bp_ash_vulture"];
E.innate <- function(key,raised=false)
{
    local vals = key in this.Innate ? clone this.Innate[key] : this.zero();
    if (raised && this.livingBeasts.find(key) != null)
    {
        if (key != "bp_ash_vulture" && key != "wild_rock_unhold" && key != "orc_rock_unhold") vals[2] = ::Math.min(-20,vals[2]);
        vals[6] = -25; vals[7] = ::Math.max(20,vals[7]);
    }
    return vals;
};
// Only the eight permanent spectral backgrounds may exceed the ordinary physical cap.
// A ward, a ghost racial skill or a spectral mount never qualifies its owner.
E.PermanentGhosts <- ["pale_ghost","pale_wailing_wraith","pale_soul_reaver","pale_frost_shade",
    "pale_mourning_banshee","pale_nether_reaper","pale_void_walker","pale_spectral_knight"];
E.ScarBodies <- ["orc_scar_snatcher","orc_bone_flayer","orc_ironscar_ravager","orc_feral_boar_reaver","orc_crimson_chanter"];
E.physicalCap <- function(key)
{
    if (this.PermanentGhosts.find(key)!=null) return 60;
    return 50;
};
E.newSheet <- function(key,vals)
{
    return { Key=key, Base=clone vals, Raw=clone vals, Values=clone vals, Immune=array(8,false), Sources=[], Break=0, Cap=this.physicalCap(key), NativeFire=null };
};
E.add <- function(sheet,src,col,v)
{
    if (!v) return;
    sheet.Sources.push({Name=src, Col=col, Value=v});
    if (col == 1) for (local i=2; i<8; ++i) sheet.Raw[i] += v;
    sheet.Raw[col] += v;
};
E.finalize <- function(s)
{
    s.Values[0] = ::Math.max(0,::Math.min(s.Cap,s.Raw[0]) - s.Break);
    for (local i=1; i<8; ++i) s.Values[i] = ::Math.max(-50,::Math.min(60,s.Raw[i]));
    return s;
};
E.percent <- function(s,col,pierce=0,ground=false)
{
    if (!col) return ::Math.max(0,s.Values[0]-pierce);
    local lo = -50, hi = 60, n = s.Raw[col]-::Math.min(::Math.max(0,s.Raw[1]),pierce);
    if (ground && col == 2 && s.NativeFire != null)
    {
        n += s.NativeFire - s.Base[2];
        lo = ::Math.min(lo,s.NativeFire); hi = ::Math.max(hi,s.NativeFire);
    }
    return ::Math.max(lo,::Math.min(hi,n));
};
E.armorRows <- {
    ["armor_upgrade.ash_vulture_cloak"]=[2,35], ["armor_upgrade.frost_eagle_cloak"]=[3,35],
    ["armor_upgrade.wyvern_scales"]=[5,30], ["armor_upgrade.gryphon_mantle"]=[4,20],
    ["armor_upgrade.mammoth_fur"]=[3,30], ["armor_upgrade.rock_shell_plate"]=[0,8],
    ["armor_upgrade.lindwurm_scales"]=[5,25], ["armor_upgrade.lindwurm_scales_upgrade"]=[5,25],
    ["shield.wyvern_scale_shield"]=[5,20], ["shield.wyvern_scales_shield"]=[5,20],
    ["shield.craftable_lindwurm"]=[5,25], ["shield.named_lindwurm"]=[5,35],
    ["armor.body.lindwurm_armor"]=[5,40], ["armor.head.ijirok_helmet"]=[3,20], ["armor.body.ijirok_armor"]=[3,30],
    ["armor.body.emperors_armor"]=[7,25], ["armor.pale_ancient_obelisk_plate"]=[0,10]
};
// Material is explicit. Weight, attachments, shields and a rider's armor never identify the mount.
E.MetalBodies <- {};
foreach (id in ::split("coat_of_plates coat_of_scales decayed_coat_of_plates decayed_coat_of_scales heavy_lamellar_armor lamellar_harness pillaged_heavy_lamellar_armor scale_armor ancient_breastplate ancient_plated_mail_hauberk ancient_plated_scale_hauberk ancient_plate_harness ancient_scale_harness heavy_iron_armor thick_plated_barbarian_armor orc_warlord_armor orc_warrior_heavy_armor orc_warrior_light_armor orc_warrior_medium_armor emperors_armor brown_coat_of_plates_armor golden_scale_armor green_coat_of_plates_armor named_bronze_armor named_golden_lamellar_armor named_plated_fur_armor heraldic_armor fh_marshal_mail fh_winged_plate pale_crusader_cardinal_plate pale_crusader_exemplar_plate pale_crusader_paladin_plate pale_ancient_obelisk_plate pale_crusader_eternal_plate named_pale_crusader_cardinal_plate named_pale_crusader_exemplar_plate named_pale_crusader_paladin_plate named_pale_fh_scale_buried_king named_pale_fh_scale_black_thread named_pale_fh_scale_fallen_realm"," "))
    E.MetalBodies[id] <- true;
E.MetalSaddles <- ::split("knight_barding blessed_barding nether_iron_barding ironmane_boar_armor nether_gold_serpent_armor gryphon_plate_barding blessed_gryphon_barding nether_gryphon_barding nether_wyvern_barding mammoth_iron_spiked_barding blackstone_imperial_barding"," ");
E.metalArmor <- function(it)
{
    return this.valid(it) && it.getCondition()>0 && (it.ClassName in this.MetalBodies || ::BBFusion.field(it,"FHHeavyMetal",false));
};
E.consecration <- function(it)
{
    if (!this.valid(it) || !::PaleSovereign.isConsecratedItem(it)) return null;
    local id=it.getID(), type=::Const.Items.ItemType;
    if (id=="armor.pale_crusader_monk_robe" || id=="helmet.pale_crusader_monk_hood") return null;
    local body=it.getSlotType()==::Const.ItemSlot.Body, shield=it.isItemType(type.Shield);
    if (!body && it.getSlotType()!=::Const.ItemSlot.Head && !shield) return null;
    local tier=it.isItemType(type.Legendary)?2:it.isItemType(type.Named)?1:0;
    local holy=(body?10:5)+5*tier;
    return [holy,holy+(shield?5:0),tier==2 && !shield?(body?5:3):0];
};
E.equipment <- function(a,s)
{
    local S = ::PaleSovereign, sl = ::Const.ItemSlot, cursed=0, phys=0, necro=0, nativeFire=0;
    foreach (slot in [sl.Head,sl.Body,sl.Mainhand,sl.Offhand])
    {
        local it = this.equipped(a,slot);
        if (it == null) continue;
        local id = it.getID(), name = it.getName();
        if (slot == sl.Body)
        {
            if (this.metalArmor(it)) this.add(s,"金属重甲",4,-15);
            local up = ::BBFusion.upgrade(it);
            if (this.valid(up))
            {
                local uid = up.getID();
                if (uid in this.armorRows) { local row = this.armorRows[uid]; this.add(s,up.getName(),row[0],row[1]); }
                if (this.has(a,"items.firearms_resistance"))
                    nativeFire=uid=="armor_upgrade.ph_named_serpent_skin"?35:uid=="armor_upgrade.serpent_skin"?30:0;
            }
        }
        if (slot == sl.Offhand && ::BBFusion.field(it,"ConditionMax") > 0 && it.getCondition() <= 0) continue;
        if (id in this.armorRows) { local row = this.armorRows[id]; this.add(s,name,row[0],row[1]); }
        if (id == "shield.flamewing_wyvern_shield") s.Immune[2] = true;
        if (id == "armor.body.emperors_armor") this.add(s,name,6,-10);
        if (id=="armor.pale_ancient_obelisk_plate") {this.add(s,name,3,25);this.add(s,name,7,25);}
        if (id=="armor.named_pale_fh_scale_buried_king" || id=="armor.named_pale_fh_scale_black_thread" || id=="armor.named_pale_fh_scale_fallen_realm")
        {
            this.add(s,name,7,15);
            this.add(s,name,3,10);
        }
        if (S.isDesecratedItem(it)) ++cursed;
        else
        {
            local blessing=this.consecration(it);
            if (blessing!=null)
            {
                this.add(s,name,6,blessing[0]);
                necro+=blessing[1];
                this.add(s,name,1,blessing[2]);
            }
        }
        local st = ::BBFusion.field(it,"BBF",null);
        if (st==null || st.Kind=="weapon") continue;
        foreach (i,k in this.Keys)
        {
            local bonus = ::BBFusion.value(st.Stats, "RES_"+k.toupper());
            if (i==0) phys+=bonus;
            else this.add(s,name,i,bonus);
        }
    }
    this.add(s,"铁壁词条",0,::Math.min(6,phys));
    this.add(s,"祝圣防具",7,::Math.min(25,necro));
    this.add(s,"堕圣重铸",6,-::Math.min(25,cursed*10));
    this.add(s,"防火附件",2,nativeFire);
};
E.nearMaster <- function(a)
{
    if (!this.valid(a)) return false;
    if (this.has(a,"perk.bgp_necro_mastery")) return true;
    if (!::Tactical.isActive() || !a.isPlacedOnMap() || !::PaleSovereign.isUndeadTarget(a)) return false;
    foreach (u in ::Tactical.Entities.getAllInstancesAsArray())
        if (this.valid(u) && u.isAlive() && u.isPlacedOnMap() && u.isAlliedWith(a) && u.getTile().getDistanceTo(a.getTile())<=3
            && this.has(u,"perk.bgp_necro_mastery")) return true;
    return false;
};
E.followerResistance <- function(a,s)
{
    if (!("PaleSovereign" in ::getroottable()) || ::PaleSovereign == null || !::PaleSovereign.isActive())
        return;
    local S = ::PaleSovereign;
    local inRoster = false;
    try
    {
        if (::isKindOf(a, "player"))
        {
            if (a.isPlayerControlled()) inRoster = true;
            else if ("World" in ::getroottable() && ::World != null && ::World.getPlayerRoster() != null)
                inRoster = ::World.getPlayerRoster().getAll().find(a) != null;
        }
    }
    catch (e) { inRoster = false; }
    if (!inRoster)
        return;
    local emb = S.followerLevel("embalmer");
    if (emb >= 1 && S.isZombieFamily(a))
    {
        this.add(s, "防腐师", 2, 15);
        if (emb >= 5)
            this.add(s, "防腐师", 0, 10);
    }
    if (S.followerLevel("blood_steward") >= 2)
        this.add(s, "血宴管家", 6, 10);
    if (S.followerLevel("banshee") >= 1 && S.isGhostFamily(a))
        this.add(s, "女妖", 1, 10);
};
E.sheet <- function(a)
{
    local key=this.keyOf(a), on=this.enabled(), sk=a.getSkills();
    local s=this.newSheet(key,this.innate(key,this.isReanimated(a)));
    if (!on) s.Cap=50;
    if (key in this.Immunity) s.Immune[this.Immunity[key]]=true;
    if (key != "bp_ash_vulture")
    {
        try { if (a.getCurrentProperties().IsImmuneToFire) s.Immune[2]=true; } catch(e) {}
    }
    local embalmed=sk.getSkillByID("effects.pale_embalm_rite");
    if (this.valid(embalmed) && embalmed.hasRite("fumigate")) {s.Immune[2]=true;s.Immune[5]=true;}
    if (!on)
    {
        s.Raw=this.zero();
        if (s.Base[0]==50) s.Raw[0]=50;
        return this.finalize(s);
    }
    if (key=="schrat") s.NativeFire=-100;
    else if (key.find("rf_draugr_")==0 && key!="rf_draugr_frost_raven") s.NativeFire=-50;
    else if (key=="serpent") s.NativeFire=34;
    else if (key.find("sand_golem")==0 || key.find("ifrit")==0) s.NativeFire=90;
    else if (sk.hasSkill("racial.skeleton")) s.NativeFire=75;
    if (sk.hasSkill("effects.pale_shackle") && ::PaleSovereign.isUndead(a)) this.add(s,"缚魂镣铐",1,20);
    if (sk.hasSkill("effects.pale_gargoyle_petrified")) this.add(s,"石化",0,20);
    if (sk.hasSkill("effects.fh_rock_fracture")) this.add(s,"岩壳震裂",0,-15);
    foreach (x in [["perk.elem_empower",1,12],["perk.fortified_mind",1,8],["perk.hold_out",1,5],["perk.steadfast",1,5],
        ["perk.rf_man_of_steel",0,5],["trait.pale_zombie_holy_dread",2,-10],["trait.pale_zombie_holy_dread",6,-10],
        ["trait.pale_ghost_sanctum_burn",6,-10],["trait.pale_sb_soul_burn",6,-8],["trait.pale_zombie_charred_crust",2,20],
        ["effects.rf_warmth_potion",3,40],["effects.warmth_potion",3,40]])
    {
        local perk=sk.getSkillByID(x[0]);
        if (this.valid(perk)) this.add(s,perk.getName(),x[1],x[2]);
    }
    foreach (i,k in this.Schools)
    {
        local id = k.tolower();
        if (sk.hasSkill("trait.elem_affinity_"+id)) this.add(s,"元素亲和",i+2,20);
        if (sk.hasSkill("trait.elem_fear_"+id)) this.add(s,"元素恐惧",i+2,-20);
    }
    if (a.getFlags().has("HSC_WoundWard")) this.add(s,"伤后领悟",1,3);
    if (sk.hasSkill("perk.rf_bulwark") && a.getArmor(::Const.BodyPart.Head)+a.getArmor(::Const.BodyPart.Body)>=300) this.add(s,"堡垒",0,4);
    if (sk.hasSkill("perk.shield_expert") && sk.hasSkill("effects.shieldwall")) this.add(s,"盾牌专家",1,8);
    local veil=sk.getSkillByID("perk.pale_ud_ethereal_veil");
    if (this.valid(veil)) this.add(s,"灵体帷幕",1,veil.m.VeilStacks*3);
    if (this.nearMaster(a)) this.add(s,"亡灵法术精通",1,6);
    if (sk.hasSkill("effects.pale_battle_boons") && ::PaleSovereign.ambitionDone("avenge_sanctum")) this.add(s,"报仇雪恨",6,15);
    this.equipment(a,s);
    if ("statusResistance" in this) this.statusResistance(a,s);
    if ("PaleSovereign" in ::getroottable() && "FH" in ::PaleSovereign && "frontierResistance" in ::PaleSovereign.FH) ::PaleSovereign.FH.frontierResistance(a,s);
    this.followerResistance(a,s);
    return this.finalize(s);
};
E.mountSheet <- function(st)
{
    local key=st.Mount.ID, r=st.Record, m=::PaleSovereign.Mounts;
    local s=this.newSheet(key,key in this.MountRows ? clone this.MountRows[key] : this.zero());
    s.Cap=0;
    if (r.ArmorVal>0 && this.MetalSaddles.find(r.Armor)!=null) this.add(s,"金属重鞍",4,-15);
    if (m.giantShellIntact(st) && s.Base[2]<0) this.add(s,"隔火鞍甲",2,-s.Base[2]);
    this.add(s,"坐骑特性",2,-m.Traits.sumStat(r,"Fire"));
    this.add(s,"雪原厚绒",3,m.Traits.sumStat(r,"IceRes"));
    return this.finalize(s);
};
