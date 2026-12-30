// Only the new creature classes use these right-facing layers. Keep the
// engine's sockets, corpse mechanics, blood, loot and faction state intact.
local S=::PaleSovereign, F=S.FH, M=S.Mounts;
F.AnimalSkins <- {
    wild_tundra_mammoth=["wild_tundra_mammoth","wild_undead_mammoth",true,false],
    barbarian_tundra_mammoth=["barbarian_tundra_mammoth","barbarian_undead_mammoth",true,false],
    wild_rock_unhold=["granite_unhold","granite_unhold_undead",false,false],
    orc_rock_unhold=["granite_unhold","granite_unhold_undead",false,true],
    orc_bog_unhold=["mire_unhold","mire_unhold_undead",false,true]
};
F.frontierRaised <- function(a)
{
    local id=a.ClassName, f=a.getFlags();
    return f.has("bgp_necro_minion") || f.get("FH_Raised")==true || id.find("bgp_undead_")==0 || id.find("bgp_pet_")==0;
};
F.frontPart <- function(a,id,brush,flip,show=true)
{
    if (!a.hasSprite(id)) return null;
    local layer=a.getSprite(id);
    if (brush==null || brush=="") {layer.Visible=false;return layer;}
    if (!layer.HasBrush || layer.getBrush().Name!=brush) layer.setBrush(brush);
    layer.setHorizontalFlipping(flip);
    layer.Color=::createColor("#ffffff");
    layer.Saturation=1.0;
    layer.setBrightness(1.0);
    layer.Visible=show;
    return layer;
};
F.paintBeast <- function(a,crackOverride=null)
{
    if (a==null || ::MSU.isNull(a) || !a.hasSprite("head") || !a.hasSprite("body")) return false;
    local f=a.getFlags(), species=f.get("FH_Species");
    if (typeof species!="string" || !(species in this.AnimalSkins)) return false;
    local line=this.AnimalSkins[species], mammoth=line[2], raised=this.frontierRaised(a);
    local part=::Const.BodyPart.Body, armor=a.getArmor(part), capacity=a.getArmorMax(part);
    local chained=line[3] && armor>0, close=armor*2<=capacity;
    local skin=line[raised?1:0], key="fh_unit_"+skin+(chained?"_bound":"");
    local flip=!a.isAlliedWithPlayer(), hurt=a.getHitpointsPct()<=0.5;
    local split=line[0]=="granite_unhold" && (armor<=0 || a.getArmor(::Const.BodyPart.Head)<=0 ||
        (crackOverride==null?a.getSkills().hasSkill("effects.fh_rock_fracture"):crackOverride));
    // The head and body are a matched pair. The native death handler derives
    // its decal names from these two brushes, including decapitation.
    foreach (id,tag in {body="",head="_head",injury="_injured"})
    {
        local layer=this.frontPart(a,id,key+tag,flip,id!="injury" || hurt);
        if (layer!=null) layer.Scale=1.0;
    }
    local chains=chained?"fh_unit_"+line[0]+(close?"_worn":"_chains"):"";
    local coat=this.frontPart(a,"armor",chains,flip);
    if (coat!=null) coat.Scale=1.0;
    local mark=split?"fh_unit_granite_unhold_fractured"+(chained?(close?"_worn":"_chains"):""):"";
    if (mammoth && hurt) mark=key+"_injured_face";
    local shell=this.frontPart(a,"helmet",mark,flip);
    if (shell!=null) shell.Scale=1.0;
    if (a.hasSprite("socket"))
    {
        local socket=a.getSprite("socket");
        if (!raised && !a.isAlliedWithPlayer())
        {
            local baseName=species=="barbarian_tundra_mammoth"?"bust_base_wildmen_01":line[3]?"bust_base_orcs":"bust_base_beasts";
            if (!socket.HasBrush || socket.getBrush().Name!=baseName) socket.setBrush(baseName);
        }
        socket.Scale=mammoth?1.32:1.10;
        a.setSpriteOffset("socket",::createVec(0,mammoth?4:1));
    }
    a.setDirty(true);
    return true;
};
foreach (name,_ in F.AnimalSkins)
{
    S.Mod.hook("scripts/entity/tactical/enemies/"+name,function(q)
    {
        q.onFactionChanged = @(__original) function()
        {
            local r=__original();F.paintBeast(this);return r;
        }
        q.onAppearanceChanged = @(__original) function(_appearance,_setDirty=true)
        {
            local r=__original(_appearance,_setDirty);F.paintBeast(this);return r;
        }
        q.onUpdateInjuryLayer = @(__original) function()
        {
            local r=__original();F.paintBeast(this);return r;
        }
        q.onDeath = @(__original) function(_killer,_skill,_tile,_fatalityType)
        {
            local title=this.getName();
            F.paintBeast(this);
            local r=__original(_killer,_skill,_tile,_fatalityType);
            if (_tile!=null && _tile.Properties.has("Corpse"))
            {
                local corpse=_tile.Properties.get("Corpse");
                if (corpse!=null) corpse.CorpseName=title;
            }
            return r;
        }
    });
}

// V4.6 Frontier people portraits, risen undead variants, Ascended Conqueror P1/P2,
// clan warpaint/pauldron overlays, clan shields/wrecks, Ironscar arms and orientation icons.
// Value layout: [leftNative, canRise, baseSocket].
F.PeopleSkins <- {
    orc_scar_snatcher = [true, true, "bust_base_orcs"],
    orc_bone_flayer = [true, true, "bust_base_orcs"],
    orc_bone_flayer_axe = [true, true, "bust_base_orcs"],
    orc_bone_flayer_shield = [true, true, "bust_base_orcs"],
    orc_ironscar_ravager = [true, true, "bust_base_orcs"],
    orc_feral_boar_reaver = [true, true, "bust_base_orcs"],
    orc_crimson_chanter = [true, true, "bust_base_orcs"],
    orc_bloodfang_boss = [true, false, "bust_base_orcs"],
    orc_mirefang_boss = [true, false, "bust_base_orcs"],
    orc_skullsplitter_boss = [true, false, "bust_base_orcs"],
    wildman_skald = [false, true, "bust_base_wildmen_01"],
    barbarian_firstborn = [false, true, "bust_base_wildmen_01"],
    barbarian_wolf_marauder = [false, true, "bust_base_wildmen_01"],
    barbarian_frost_eagle_rider = [false, true, "bust_base_wildmen_01"],
    barbarian_khan_boss = [false, false, "bust_base_wildmen_01"],
    skeleton_boss = [false, false, "bust_base_undead"],
    skeleton_boss_eternal = [false, false, "bust_base_undead"]
};
F.ClanMarkTribes <- {
    orc_bloodfang = "bloodfang",
    orc_mirefang = "mirefang"
};
F.ClanShieldTribes <- {
    orc_bloodfang = "bloodfang",
    orc_mirefang = "mirefang",
    orc_skullsplitter = "skullsplitter"
};
F.ScarSpecies <- {
    orc_scar_snatcher = true,
    orc_bone_flayer = true,
    orc_ironscar_ravager = true,
    orc_feral_boar_reaver = true,
    orc_crimson_chanter = true,
    orc_skullsplitter_boss = true
};
// All Ironscar weapon icons are right-hand native (pointing upper-right) and
// match the original vanilla weapon scripts equipped by Skullsplitter actors.
F.ScarWeaponIcons <- {
    orc_axe = "icon_fh_hook_axe",
    orc_cleaver = "icon_fh_bone_cleaver",
    skull_hammer = "icon_fh_bone_maul",
    longaxe = "icon_fh_hook_poleaxe",
    heavy_rusty_axe = "icon_fh_hook_poleaxe",
    goblin_staff = "icon_fh_ritual_staff"
};
F.BossOrientationRoles <- {
    barbarian_khan_boss = "fh_barbarian_khan_boss_orientation",
    orc_bloodfang_boss = "fh_orc_bloodfang_boss_orientation",
    orc_mirefang_boss = "fh_orc_mirefang_boss_orientation",
    orc_skullsplitter_boss = "fh_orc_skullsplitter_boss_orientation",
    skeleton_boss = "fh_skeleton_boss_orientation"
};
F.PersonHideLayers <- [
    "armor", "helmet", "helmet_damage", "surcoat",
    "armor_upgrade_back", "armor_upgrade_front",
    "rf_cape", "rf_surcoat_adornment", "rf_helmet_adornment",
    "hair", "beard", "beard_top", "tattoo_body", "tattoo_head",
    "face", "body_blood", "body_blood_always", "head_blood",
    "body_rage", "dirt", "quiver", "shaft"
];

// Keep Const.EntityIcon aligned for all Frontier people species at load time.
if ("FrontierSpecies" in F && "EntityType" in ::Const && "EntityIcon" in ::Const)
{
    foreach (key, v in F.FrontierSpecies)
    {
        if ((key in F.PeopleSkins) && (v[0] in ::Const.EntityType))
        {
            local tid = ::Const.EntityType[v[0]];
            if (tid >= 0 && tid < ::Const.EntityIcon.len())
                ::Const.EntityIcon[tid] = "fh_" + key + "_orientation";
        }
    }
}

F.slotItem <- function(bag, slot)
{
    if (bag == null || ::MSU.isNull(bag)) return null;
    local it = bag.getItemAtSlot(slot);
    if (it == null || typeof it == "integer" || ::MSU.isNull(it)) return null;
    return it;
};

F.personRaised <- function(a)
{
    local id = a.ClassName;
    return this.frontierRaised(a) || id.find("zombie") == 0 || id.find("rf_zombie_") == 0;
};

F.personStem <- function(a)
{
    if (a == null || ::MSU.isNull(a)) return null;
    local isPl = false;
    try { isPl = ::isKindOf(a, "player"); } catch (ePl) { isPl = false; }
    if (isPl) return null;
    local f = a.getFlags(), species = f.get("FH_Species");
    if (typeof species != "string") return null;
    if (species == "skeleton_boss")
    {
        // Strict boundary: unascended vanilla Conqueror never receives Frontier art.
        if (f.get("FH_AscendedEmperor") != true) return null;
        return f.getAsInt("FH_EmperorPhase") == 2 ? "skeleton_boss_eternal" : "skeleton_boss";
    }
    if (!(species in this.PeopleSkins)) return null;
    if (species == "orc_bone_flayer")
    {
        local kit = "";
        local bag = a.getItems();
        if (bag != null)
        {
            local main = this.slotItem(bag, ::Const.ItemSlot.Mainhand);
            local off = this.slotItem(bag, ::Const.ItemSlot.Offhand);
            if (off != null && off.isItemType(::Const.Items.ItemType.Shield)) kit = "shield";
            else if (main != null && main.isItemType(::Const.Items.ItemType.TwoHanded)) kit = "axe";
            else if (off != null && off.isItemType(::Const.Items.ItemType.MeleeWeapon)) kit = "dual";
        }
        if (kit == "")
        {
            local saved = f.get("FH_ScarKit");
            if (typeof saved == "string") kit = saved;
        }
        if (kit == "axe") return "orc_bone_flayer_axe";
        if (kit == "shield") return "orc_bone_flayer_shield";
        return "orc_bone_flayer";
    }
    return species;
};

F.personKey <- function(a)
{
    local stem = this.personStem(a);
    if (stem == null) return null;
    local spec = this.PeopleSkins[stem];
    local risen = spec[1] && this.personRaised(a);
    return "fh_unit_" + stem + (risen ? "_risen" : "");
};

F.personOrientation <- function(a)
{
    local stem = this.personStem(a);
    if (stem == null) return null;
    local icon = "fh_" + stem + "_orientation";
    return ::doesBrushExist(icon) ? icon : null;
};

F.clanOf <- function(a)
{
    if (a == null || ::MSU.isNull(a)) return null;
    local f = a.getFlags(), species = f.get("FH_Species");
    if (typeof species == "string" && (species in this.AnimalSkins)) return null;
    local tribe = f.get("FH_Tribe");
    if (typeof tribe == "string" && (tribe in this.ClanShieldTribes))
        return this.ClanShieldTribes[tribe];
    if (typeof species == "string")
    {
        if (species in this.ScarSpecies) return "skullsplitter";
        if (species == "orc_bloodfang_boss") return "bloodfang";
        if (species == "orc_mirefang_boss") return "mirefang";
    }
    return null;
};

F.applyClanShieldProps <- function(shield, clan)
{
    if (shield == null || ::MSU.isNull(shield) || typeof clan != "string") return false;
    local sp = "shield_fh_" + clan;
    local spDmg = sp + "_damaged";
    local wreck = "fh_" + clan + "_wreck";
    if (!::doesBrushExist(sp) || !::doesBrushExist(spDmg) || !::doesBrushExist(wreck)) return false;
    shield.m.Sprite = sp;
    shield.m.SpriteDamaged = spDmg;
    shield.m.ShieldDecal = wreck;
    shield.getFlags().set("FH_ClanShield", clan);
    return true;
};

// Synchronize three-tribe shields/wrecks and Skullsplitter handheld weapons directly
// against actual equipped slots without altering vanilla small-tribe items.
F.syncClanGear <- function(a)
{
    if (a == null || ::MSU.isNull(a)) return false;
    local bag = a.getItems();
    if (bag == null) return false;
    local f = a.getFlags(), species = f.get("FH_Species");
    local clan = this.clanOf(a);
    local kit = f.get("FH_ScarKit");
    local isScar = typeof species == "string" && (species in this.ScarSpecies)
        || f.get("FH_Tribe") == "orc_skullsplitter" && (kit == "dual" || kit == "dual_axe");
    if (clan == null && !isScar) return false;

    local app = bag.getAppearance();
    local flipRight = !a.isAlliedWithPlayer();
    local touched = false;

    // Offhand: clan shield (intact/damaged/wreck) or bone flayer second cleaver.
    local off = this.slotItem(bag, ::Const.ItemSlot.Offhand);
    if (clan != null && off != null && off.isItemType(::Const.Items.ItemType.Shield))
    {
        if (!off.isItemType(::Const.Items.ItemType.Named) && !off.isItemType(::Const.Items.ItemType.Legendary))
        {
            if (this.applyClanShieldProps(off, clan))
            {
                local intact = off.getCondition() * 2 > off.getConditionMax();
                local active = intact ? off.m.Sprite : off.m.SpriteDamaged;
                app.Shield = active;
                this.frontPart(a, "shield_icon", active, flipRight, off.getCondition() > 0);
                touched = true;
            }
        }
    }
    else if (isScar)
    {
        if (off != null && off.isItemType(::Const.Items.ItemType.MeleeWeapon) && (off.isWeaponType(::Const.Items.WeaponType.Cleaver) || off.isWeaponType(::Const.Items.WeaponType.Axe)))
        {
            local icon = off.isWeaponType(::Const.Items.WeaponType.Axe) ? off.m.ArmamentIcon : "icon_fh_second_cleaver";
            if (::doesBrushExist(icon))
            {
                app.Shield = icon;
                this.frontPart(a, "shield_icon", icon, flipRight, true);
                touched = true;
            }
        }
        else if (off == null && a.hasSprite("shield_icon"))
        {
            local shSp = a.getSprite("shield_icon");
            if (shSp.HasBrush && (shSp.getBrush().Name.find("icon_fh_") == 0 || shSp.getBrush().Name.find("shield_fh_") == 0))
            {
                shSp.Visible = false;
                if (app.Shield.find("icon_fh_") == 0 || app.Shield.find("shield_fh_") == 0)
                    app.Shield = "";
                touched = true;
            }
        }
    }

    // Mainhand: Skullsplitter ironscar handheld weapon icons (right-hand native).
    if (isScar)
    {
        local main = this.slotItem(bag, ::Const.ItemSlot.Mainhand);
        if (main != null && !main.isItemType(::Const.Items.ItemType.Named) && !main.isItemType(::Const.Items.ItemType.Legendary))
        {
            local cls = main.ClassName;
            if (cls in this.ScarWeaponIcons)
            {
                local wBrush = this.ScarWeaponIcons[cls];
                if (::doesBrushExist(wBrush))
                {
                    // Update actor appearance and sprite without mutating droppable vanilla items,
                    // keeping player-looted weapons consistent across save/load.
                    app.Weapon = wBrush;
                    this.frontPart(a, "arms_icon", wBrush, flipRight, true);
                    touched = true;
                }
            }
        }
        else if (main == null && a.hasSprite("arms_icon"))
        {
            local arSp = a.getSprite("arms_icon");
            if (arSp.HasBrush && arSp.getBrush().Name.find("icon_fh_") == 0)
            {
                arSp.Visible = false;
                if (app.Weapon.find("icon_fh_") == 0) app.Weapon = "";
                touched = true;
            }
        }
    }
    return touched;
};

// Apply Bloodfang/Mirefang warpaint & shoulder plates to regular major-tribe orcs only.
// Vanilla small-tribe orcs carry no FH_Tribe flag and exit untouched.
F.paintClanOrc <- function(a)
{
    if (a == null || ::MSU.isNull(a)) return false;
    if (this.personStem(a) != null) return false;
    local f = a.getFlags(), species = f.get("FH_Species");
    if (typeof species == "string" && (species in this.AnimalSkins)) return false;

    local tribe = f.get("FH_Tribe");
    local markClan = typeof tribe == "string" && (tribe in this.ClanMarkTribes) ? this.ClanMarkTribes[tribe] : null;
    local marked = false;
    if (markClan != null && a.hasSprite("armor_upgrade_front"))
    {
        local bodyItem = this.slotItem(a.getItems(), ::Const.ItemSlot.Body);
        local suffix = "_paint";
        if (bodyItem != null && bodyItem.getCondition() > 0)
            suffix = bodyItem.getCondition() * 2 > bodyItem.getConditionMax() ? "_plate" : "_worn";
        local brush = "fh_clan_" + markClan + suffix;
        if (::doesBrushExist(brush))
        {
            local layer = this.frontPart(a, "armor_upgrade_front", brush, a.isAlliedWithPlayer(), true);
            if (layer != null) layer.Scale = 1.0;
            if (suffix == "_paint" && a.hasSprite("tattoo_body"))
                a.getSprite("tattoo_body").Visible = false;
            marked = true;
        }
    }
    else if (a.hasSprite("armor_upgrade_front"))
    {
        local sp = a.getSprite("armor_upgrade_front");
        if (sp.HasBrush && sp.getBrush().Name.find("fh_clan_") == 0)
            sp.Visible = false;
    }

    local gear = this.syncClanGear(a);
    if (marked || gear)
    {
        a.setDirty(true);
        return true;
    }
    return false;
};

F.paintPerson <- function(a)
{
    if (a == null || ::MSU.isNull(a) || !a.hasSprite("head") || !a.hasSprite("body")) return false;
    local stem = this.personStem(a);
    if (stem == null) return this.paintClanOrc(a);

    local spec = this.PeopleSkins[stem];
    local raised = spec[1] && this.personRaised(a);
    local key = "fh_unit_" + stem + (raised ? "_risen" : "");
    if (!::doesBrushExist(key) || !::doesBrushExist(key + "_head")) return false;

    local ally = a.isAlliedWithPlayer();
    local flip = spec[0] ? ally : !ally;
    local hurt = a.getHitpointsPct() <= 0.5;

    foreach (slot in this.PersonHideLayers)
        if (a.hasSprite(slot)) a.getSprite(slot).Visible = false;

    local bodyLayer = this.frontPart(a, "body", key, flip, true);
    if (bodyLayer != null) bodyLayer.Scale = 1.0;
    local headLayer = this.frontPart(a, "head", key + "_head", flip, true);
    if (headLayer != null) headLayer.Scale = 1.0;

    local injBodyBrush = ::doesBrushExist(key + "_injured") ? (key + "_injured") : "";
    foreach (injSlot in ["injury_body", "body_injury"])
    {
        local l = this.frontPart(a, injSlot, injBodyBrush, flip, hurt && injBodyBrush != "");
        if (l != null) l.Scale = 1.0;
    }
    local injHeadBrush = ::doesBrushExist(key + "_head_injured") ? (key + "_head_injured") : "";
    local headInj = this.frontPart(a, "injury", injHeadBrush, flip, hurt && injHeadBrush != "");
    if (headInj != null) headInj.Scale = 1.0;

    if (a.hasSprite("socket"))
    {
        local socket = a.getSprite("socket");
        if (!ally)
        {
            local socketBrush = raised ? "bust_base_undead" : spec[2];
            if (!socket.HasBrush || socket.getBrush().Name != socketBrush) socket.setBrush(socketBrush);
        }
    }

    local bag = a.getItems();
    if (bag != null)
    {
        local app = bag.getAppearance();
        app.Body = key;
        app.Corpse = key + "_dead";
        app.CorpseArmor = key + "_kit_dead";
        app.HelmetCorpse = "";
        app.CorpseArmorUpgradeBack = "";
        app.CorpseArmorUpgradeFront = "";
        app.HideCorpseHead = false;
    }

    this.syncClanGear(a);
    a.setDirty(true);
    return true;
};

// Spawn disjoint corpse torso (_dead + _kit_dead), head / decapitation bloodpool,
// and arrow/javelin/guts decals for full-portrait Frontier people (living or risen).
// Caller invokes this.actor.onDeath(...) when this returns true.
F.spawnPersonCorpse <- function(a, _killer, _skill, _tile, _fatalityType)
{
    local key = this.personKey(a);
    if (key == null || !::doesBrushExist(key + "_dead")) return false;

    local flip = ::Math.rand(1, 100) < 50;
    local title = a.getName();
    local f = a.getFlags();
    local raised = this.personRaised(a);
    local headless = false;
    try { headless = a.m.IsHeadless == true; } catch (eH) { headless = false; }

    this.paintPerson(a);
    a.m.IsCorpseFlipped = flip;

    if (_tile != null)
    {
        local decalScale = 0.9;
        local bloodType = ::Const.BloodType.Red;
        try { bloodType = a.m.BloodType; } catch (eB) {}
        if (bloodType != ::Const.BloodType.Bones && bloodType != ::Const.BloodType.None)
            a.spawnBloodPool(_tile, 1);

        local d = _tile.spawnDetail(key + "_dead", ::Const.Tactical.DetailFlag.Corpse, flip);
        d.Color = ::createColor("#ffffff");
        d.Saturation = 1.0;
        d.Scale = decalScale;
        d.setBrightness(0.95);

        if (::doesBrushExist(key + "_kit_dead"))
        {
            local k = _tile.spawnDetail(key + "_kit_dead", ::Const.Tactical.DetailFlag.Corpse, flip);
            k.Color = ::createColor("#ffffff");
            k.Saturation = 1.0;
            k.Scale = decalScale;
            k.setBrightness(0.95);
        }

        if (_fatalityType != ::Const.FatalityType.Decapitated && !headless)
        {
            if (::doesBrushExist(key + "_head_dead"))
            {
                local h = _tile.spawnDetail(key + "_head_dead", ::Const.Tactical.DetailFlag.Corpse, flip);
                h.Color = ::createColor("#ffffff");
                h.Saturation = 1.0;
                h.Scale = decalScale;
                h.setBrightness(0.95);
            }
        }
        else if (_fatalityType == ::Const.FatalityType.Decapitated && !headless)
        {
            local headTile = a.isPlacedOnMap() ? a.getTile() : _tile;
            if (headTile != null && ::doesBrushExist(key + "_head_dead"))
            {
                local poolBrush = ::doesBrushExist(key + "_head_dead_bloodpool") ? (key + "_head_dead_bloodpool") : "";
                local decap = ::Tactical.spawnHeadEffect(headTile, [key + "_head_dead"], ::createVec(0, 0), -90.0, poolBrush);
                if (decap != null && decap.len() > 0 && decap[0] != null)
                {
                    decap[0].Color = ::createColor("#ffffff");
                    decap[0].Saturation = 1.0;
                    decap[0].Scale = decalScale;
                    decap[0].setBrightness(0.95);
                }
            }
        }

        if (_fatalityType == ::Const.FatalityType.Disemboweled && ::doesBrushExist(key + "_kit_dead_guts"))
        {
            local g = _tile.spawnDetail(key + "_kit_dead_guts", ::Const.Tactical.DetailFlag.Corpse, flip);
            g.Scale = decalScale;
        }
        else if (_skill != null && _skill.getProjectileType() == ::Const.ProjectileType.Arrow && ::doesBrushExist(key + "_kit_dead_arrows"))
        {
            local ar = _tile.spawnDetail(key + "_kit_dead_arrows", ::Const.Tactical.DetailFlag.Corpse, flip);
            ar.Scale = decalScale;
        }
        else if (_skill != null && _skill.getProjectileType() == ::Const.ProjectileType.Javelin && ::doesBrushExist(key + "_kit_dead_javelin"))
        {
            local jv = _tile.spawnDetail(key + "_kit_dead_javelin", ::Const.Tactical.DetailFlag.Corpse, flip);
            jv.Scale = decalScale;
        }

        a.spawnTerrainDropdownEffect(_tile);
        if (raised)
        {
            try { a.spawnFlies(_tile); } catch (eFl) {}
        }
    }

    local bag = a.getItems();
    if (bag != null)
    {
        local dropped = false;
        try
        {
            local deathLoot = bag.getDroppableLoot(_killer);
            local tileLoot = a.getLootForTile(_killer, deathLoot);
            a.dropLoot(_tile, tileLoot, !flip);
            dropped = true;
        }
        catch (eLoot) { dropped = false; }
        if (!dropped) bag.dropAll(_tile, _killer, flip);
    }

    local corpse = a.generateCorpse(_tile, _fatalityType, _killer);
    if (corpse != null)
    {
        corpse.CorpseName = title;
        if (f.has("FH_Species")) corpse.FH_Species <- f.get("FH_Species");
        if (f.has("FH_ScarKit")) corpse.FH_ScarKit <- f.get("FH_ScarKit");
        if (f.has("FH_Tribe")) corpse.FH_Tribe <- f.get("FH_Tribe");
        if (_tile == null)
            ::Tactical.Entities.addUnplacedCorpse(corpse);
        else
        {
            _tile.Properties.set("Corpse", corpse);
            ::Tactical.Entities.addCorpse(_tile);
        }
    }
    return true;
};

F.restoreCorpseFlags <- function(a, info)
{
    if (a == null || ::MSU.isNull(a) || info == null) return false;
    local f = a.getFlags(), found = false;
    local src = ("BGP_Necro" in info) && info.BGP_Necro != null ? info.BGP_Necro : null;
    foreach (k in ["FH_Species", "FH_ScarKit", "FH_Tribe"])
    {
        local val = null;
        if (k in info && info[k] != null && info[k] != "") val = info[k];
        else if (src != null && k in src && src[k] != null && src[k] != "") val = src[k];
        if (val != null)
        {
            f.set(k, val);
            found = true;
        }
    }
    local sp = f.get("FH_Species");
    if (typeof sp == "string" && (sp in this.PeopleSkins))
    {
        f.set("FH_Raised", true);
        if (sp.find("orc_") == 0) { f.set("orc", true); f.set("greenskin", true); }
        found = true;
    }
    return found;
};

// Base vanilla orc classes cover all 8 orc portrait subclasses, 5 bgp_undead_orc_*
// subclasses, and regular Bloodfang/Mirefang orcs without double-hooking children.
foreach (orcCls in ["orc_young", "orc_berserker", "orc_warrior", "orc_warlord"])
{
    S.Mod.hook("scripts/entity/tactical/enemies/" + orcCls, function(q)
    {
        q.addDefaultStatusSprites = @(__original) function()
        {
            // Insert clan mark layer above body/armor/helmet and below arms/shield/status.
            if (!this.hasSprite("armor_upgrade_front"))
            {
                local mark = this.addSprite("armor_upgrade_front");
                mark.Visible = false;
            }
            return __original();
        }
        q.onFactionChanged = @(__original) function()
        {
            local r = __original();
            F.paintPerson(this);
            return r;
        }
        q.onAppearanceChanged = @(__original) function(_appearance, _setDirty = true)
        {
            local r = __original(_appearance, _setDirty);
            F.paintPerson(this);
            return r;
        }
        q.onUpdateInjuryLayer = @(__original) function()
        {
            local r = __original();
            F.paintPerson(this);
            return r;
        }
        q.onDeath = @(__original) function(_killer, _skill, _tile, _fatalityType)
        {
            if (F.spawnPersonCorpse(this, _killer, _skill, _tile, _fatalityType))
                return this.actor.onDeath(_killer, _skill, _tile, _fatalityType);
            return __original(_killer, _skill, _tile, _fatalityType);
        }
        q.getOverlayImage = @(__original) function()
        {
            local icon = F.personOrientation(this);
            return icon != null ? icon : __original();
        }
    });
}

// Standalone custom orc classes (inherit actor directly) receive clan warpaint/plates/shields
// when belonging to Bloodfang or Mirefang.
foreach (orcCustom in ["orc_shaman", "orc_sky_raider", "orc_wyvern_rider"])
{
    S.Mod.hook("scripts/entity/tactical/enemies/" + orcCustom, function(q)
    {
        q.addDefaultStatusSprites = @(__original) function()
        {
            if (!this.hasSprite("armor_upgrade_front"))
            {
                local mark = this.addSprite("armor_upgrade_front");
                mark.Visible = false;
            }
            return __original();
        }
        q.onFactionChanged = @(__original) function()
        {
            local r = __original();
            F.paintClanOrc(this);
            return r;
        }
        q.onAppearanceChanged = @(__original) function(_appearance, _setDirty = true)
        {
            local r = __original(_appearance, _setDirty);
            F.paintClanOrc(this);
            return r;
        }
        q.onUpdateInjuryLayer = @(__original) function()
        {
            local r = __original();
            F.paintClanOrc(this);
            return r;
        }
    });
}

// Mirror mod_hsc human.onDeath capture & trial kill registration before dropLoot/actor.onDeath
// whenever a Frontier human class takes the custom corpse path instead of human.onDeath.
F.notifyHumanDeath <- function(a, _killer, _fatalityType)
{
    if (!("HumanSlaveCapture" in ::getroottable()) || ::HumanSlaveCapture == null) return;
    local H = ::HumanSlaveCapture;
    if ("Trial" in H && H.Trial != null && H.Trial.Active && a.getFlags().has("HSC_PitVictim")
        && _killer != null && !::MSU.isNull(_killer) && _killer.isAlliedWithPlayer() && ("FrontKills" in H.Trial))
        ++H.Trial.FrontKills;
    if (_fatalityType != ::Const.FatalityType.Unconscious && ("onActorDeath" in H))
    {
        try { H.onActorDeath(a, _killer); }
        catch (err) { ::logError("[HSC] Death registration: " + err); }
    }
};

// Dedicated Frontier Northern human classes (keeps unrelated vanilla humans & guest envoy untouched).
foreach (humanPath in [
    "scripts/entity/tactical/enemies/wildman_skald",
    "scripts/entity/tactical/enemies/barbarian_firstborn",
    "scripts/entity/tactical/humans/barbarian_wolf_marauder",
    "scripts/entity/tactical/enemies/barbarian_frost_eagle_rider",
    "scripts/entity/tactical/enemies/barbarian_khan_boss"
])
{
    S.Mod.hook(humanPath, function(q)
    {
        q.onFactionChanged = @(__original) function()
        {
            local r = __original();
            F.paintPerson(this);
            return r;
        }
        q.onAppearanceChanged = @(__original) function(_appearance, _setDirty = true)
        {
            local r = __original(_appearance, _setDirty);
            F.paintPerson(this);
            return r;
        }
        q.onUpdateInjuryLayer = @(__original) function()
        {
            local r = __original();
            F.paintPerson(this);
            return r;
        }
        q.onDeath = @(__original) function(_killer, _skill, _tile, _fatalityType)
        {
            local key = F.personKey(this);
            if (key != null && ::doesBrushExist(key + "_dead"))
            {
                F.notifyHumanDeath(this, _killer, _fatalityType);
                if (F.spawnPersonCorpse(this, _killer, _skill, _tile, _fatalityType))
                    return this.actor.onDeath(_killer, _skill, _tile, _fatalityType);
            }
            return __original(_killer, _skill, _tile, _fatalityType);
        }
        q.getOverlayImage = @(__original) function()
        {
            local icon = F.personOrientation(this);
            return icon != null ? icon : __original();
        }
    });
}

// Ascended Black Stone Conqueror (strictly gated on FH_AscendedEmperor; vanilla skeleton_boss untouched).
S.Mod.hook("scripts/entity/tactical/enemies/skeleton_boss", function(q)
{
    q.onFactionChanged = @(__original) function()
    {
        local r = __original();
        if (this.getFlags().get("FH_AscendedEmperor") == true) F.paintPerson(this);
        return r;
    }
    q.onAppearanceChanged = @(__original) function(_appearance, _setDirty = true)
    {
        local r = __original(_appearance, _setDirty);
        if (this.getFlags().get("FH_AscendedEmperor") == true) F.paintPerson(this);
        return r;
    }
    q.onUpdateInjuryLayer = @(__original) function()
    {
        local r = __original();
        if (this.getFlags().get("FH_AscendedEmperor") == true) F.paintPerson(this);
        return r;
    }
    q.onSkillsUpdated = @(__original) function()
    {
        local r = __original();
        if (this.getFlags().get("FH_AscendedEmperor") == true) F.paintPerson(this);
        return r;
    }
    q.onDeath = @(__original) function(_killer, _skill, _tile, _fatalityType)
    {
        if (this.getFlags().get("FH_AscendedEmperor") == true && F.spawnPersonCorpse(this, _killer, _skill, _tile, _fatalityType))
            return this.actor.onDeath(_killer, _skill, _tile, _fatalityType);
        return __original(_killer, _skill, _tile, _fatalityType);
    }
    q.getOverlayImage = @(__original) function()
    {
        if (this.getFlags().get("FH_AscendedEmperor") == true)
        {
            local icon = F.personOrientation(this);
            if (icon != null) return icon;
        }
        return __original();
    }
});

// Risen hosts for both player necromancy and enemy necromancer resurrection.
foreach (risenCls in ["zombie", "rf_zombie_orc"])
{
    S.Mod.hook("scripts/entity/tactical/enemies/" + risenCls, function(q)
    {
        q.onResurrected = @(__original) function(_info)
        {
            local tagged = F.restoreCorpseFlags(this, _info);
            local r = __original(_info);
            if (tagged || F.personStem(this) != null || F.clanOf(this) != null)
                F.paintPerson(this);
            return r;
        }
        q.onFactionChanged = @(__original) function()
        {
            local r = __original();
            if (F.personStem(this) != null || F.clanOf(this) != null) F.paintPerson(this);
            return r;
        }
        q.onAppearanceChanged = @(__original) function(_appearance, _setDirty = true)
        {
            local r = __original(_appearance, _setDirty);
            if (F.personStem(this) != null || F.clanOf(this) != null) F.paintPerson(this);
            return r;
        }
        q.onUpdateInjuryLayer = @(__original) function()
        {
            local r = __original();
            if (F.personStem(this) != null || F.clanOf(this) != null) F.paintPerson(this);
            return r;
        }
        q.onDeath = @(__original) function(_killer, _skill, _tile, _fatalityType)
        {
            if (F.spawnPersonCorpse(this, _killer, _skill, _tile, _fatalityType))
                return this.actor.onDeath(_killer, _skill, _tile, _fatalityType);
            return __original(_killer, _skill, _tile, _fatalityType);
        }
        q.getOverlayImage = @(__original) function()
        {
            local icon = F.personOrientation(this);
            return icon != null ? icon : __original();
        }
    });
}

// Preserve clan shield visuals across save/load if looted by the player.
S.Mod.hook("scripts/items/shields/shield", function(q)
{
    q.onDeserialize = @(__original) function(_in)
    {
        local r = __original(_in);
        local clan = this.getFlags().get("FH_ClanShield");
        if (typeof clan == "string" && clan != "")
            F.applyClanShieldProps(this, clan);
        return r;
    }
});

// Show custom boss & bone-flayer kit orientation icons in world tooltips for Frontier hubs/parties only.
S.Mod.hook("scripts/entity/world/world_entity", function(q)
{
    q.getTroopComposition = @(__original) function()
    {
        local ret = __original();
        if (ret == null) return ret;
        local troops = null;
        try { troops = this.m.Troops; } catch (eTr) { troops = null; }
        if (troops == null || troops.len() == 0) return ret;

        local byName = {};
        local bossByID = {};
        local nonBossID = {};
        local flayerKit = null;
        local flayerMixed = false;

        foreach (t in troops)
        {
            if (t == null || typeof t != "table") continue;
            local hasProfile = ("FH_Profile" in t) && t.FH_Profile != null && ("Role" in t.FH_Profile);
            local tid = ("ID" in t) && typeof t.ID == "integer" ? t.ID : -1;
            if (!hasProfile)
            {
                if (tid >= 0) nonBossID[tid] <- true;
                continue;
            }
            local d = t.FH_Profile;
            local role = d.Role;
            if (role in F.BossOrientationRoles)
            {
                local icon = F.BossOrientationRoles[role];
                if (role == "skeleton_boss")
                {
                    local u = ("SourceHubUID" in d) && ("UnitUID" in d) && ("findUnit" in F) ? F.findUnit(d.SourceHubUID, d.UnitUID) : null;
                    if (u != null && ("EmperorPhase" in u) && u.EmperorPhase == 2)
                        icon = "fh_skeleton_boss_eternal_orientation";
                }
                local path = "ui/orientation/" + icon + ".png";
                if ("Name" in t && typeof t.Name == "string" && t.Name != "")
                    byName[t.Name] <- path;
                if ("BossData" in F && role in F.BossData && F.BossData[role].Name != "")
                    byName[F.BossData[role].Name] <- path;
                if (tid >= 0) bossByID[tid] <- path;
            }
            else
            {
                if (tid >= 0) nonBossID[tid] <- true;
                if (role == "bone_flayer")
                {
                    local u = ("SourceHubUID" in d) && ("UnitUID" in d) && ("findUnit" in F) ? F.findUnit(d.SourceHubUID, d.UnitUID) : null;
                    local kit = u != null && ("ScarKit" in u) ? u.ScarKit : "dual";
                    if (kit == "axe" || kit == "shield")
                    {
                        local kPath = "ui/orientation/fh_orc_bone_flayer_" + kit + "_orientation.png";
                        if ("Name" in t && typeof t.Name == "string" && t.Name != "")
                            byName[t.Name] <- kPath;
                        if (flayerKit == null) flayerKit = kPath;
                        else if (flayerKit != kPath) flayerMixed = true;
                    }
                    else
                    {
                        if (flayerKit == null) flayerKit = "dual";
                        else if (flayerKit != "dual") flayerMixed = true;
                    }
                }
            }
        }

        local byFallbackIcon = {};
        foreach (tid, path in bossByID)
        {
            if (!(tid in nonBossID) && tid < ::Const.EntityIcon.len())
                byFallbackIcon["ui/orientation/" + ::Const.EntityIcon[tid] + ".png"] <- path;
        }
        if (byName.len() == 0 && byFallbackIcon.len() == 0 && (flayerKit == null || flayerKit == "dual" || flayerMixed))
            return ret;

        local flayerIcon = ("OrcBoneFlayer" in ::Const.EntityType && ::Const.EntityType.OrcBoneFlayer < ::Const.EntityIcon.len())
            ? ("ui/orientation/" + ::Const.EntityIcon[::Const.EntityType.OrcBoneFlayer] + ".png") : "";

        foreach (row in ret)
        {
            if (row == null || typeof row != "table" || !("text" in row) || typeof row.text != "string")
                continue;
            if (row.text in byName)
                row.icon = byName[row.text];
            else if ("icon" in row && typeof row.icon == "string")
            {
                if (row.icon in byFallbackIcon)
                    row.icon = byFallbackIcon[row.icon];
                else if (flayerKit != null && flayerKit != "dual" && !flayerMixed && flayerIcon != "" && row.icon == flayerIcon)
                    row.icon = flayerKit;
            }
        }
        return ret;
    }
});

// Keep visual state synchronized across Conqueror Phase 2 transition, raised regular
// major-tribe orcs (where inheritFrontier exits early on non-FrontierSpecies), and bound art.
if ("checkEmperor" in F && typeof F.checkEmperor == "function")
{
    local origCheckEmperor = F.checkEmperor;
    F.checkEmperor = function(a)
    {
        local r = origCheckEmperor.call(this, a);
        this.paintPerson(a);
        return r;
    };
}
if ("inheritFrontier" in F && typeof F.inheritFrontier == "function")
{
    local origInheritFrontier = F.inheritFrontier;
    F.inheritFrontier = function(a, info)
    {
        local r = origInheritFrontier.call(this, a, info);
        if (this.personStem(a) == null && this.clanOf(a) != null)
            this.paintClanOrc(a);
        return r;
    };
}
if ("BGP" in ::getroottable() && ::BGP != null && "Necro" in ::BGP && ::BGP.Necro != null && "applyBoundArt" in ::BGP.Necro)
{
    local origBoundArt = ::BGP.Necro.applyBoundArt;
    ::BGP.Necro.applyBoundArt = function(_actor, _rollVariant = false)
    {
        local r = origBoundArt.call(this, _actor, _rollVariant);
        if (F.personStem(_actor) != null || F.clanOf(_actor) != null)
            F.paintPerson(_actor);
        return r;
    };
}
if ("HumanSlaveCapture" in ::getroottable() && ::HumanSlaveCapture != null && "captureAppearance" in ::HumanSlaveCapture)
{
    local origCaptureAppearance = ::HumanSlaveCapture.captureAppearance;
    ::HumanSlaveCapture.captureAppearance = function(_actor)
    {
        // Do not copy full-portrait Frontier enemy brushes onto dynamically armored player recruits.
        if (F.personStem(_actor) != null) return {};
        return origCaptureAppearance.call(this, _actor);
    };
}
