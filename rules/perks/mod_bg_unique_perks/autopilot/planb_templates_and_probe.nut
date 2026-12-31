// Plan B state tables, raise/pet templates, Pale ghost tactical picker, and safe property-clone attack prober.
local A = ::BGP.Autopilot;
local F = A.Frontline;

F.Rollout <- {
    Gamma = 0.52,
    ServerOnline = false,
    HasFlight1 = false,
    HasFaction1 = false,
    CachedDeliver = null,
    SNHCands = []
};

F.PlanB <- {
    NextReqID = 1,
    InFlightKey = "",
    InFlightPrevKey = "",
    InFlightReqID = 0,
    InFlightStart = 0.0,
    InFlightActorID = -1,
    InFlightMacro = false,
    InFlightRound = -1,
    InFlightAP = -1,
    InFlightTileID = -1,
    InFlightStateSig = "",
    Audit4Table = false,
    WideBudget = false,
    HasFlight1 = false,
    HasFaction1 = false,
    ClientTimeoutMs = 1500.0,
    DoneKeys = {},
    DoneRound = -1
};

F.isUnleashPetSkillID <- function( _sid )
{
    return _sid == "actives.unleash_companion"
        || _sid == "actives.unleash_wardog"
        || _sid == "actives.unleash_armored_wardog"
        || _sid == "actives.unleash_heavy_wardog"
        || _sid == "actives.unleash_heavily_armored_wardog"
        || _sid == "actives.unleash_hound"
        || _sid == "actives.unleash_warhound"
        || _sid == "actives.unleash_armored_warhound"
        || _sid == "actives.unleash_heavy_warhound"
        || _sid == "actives.unleash_heavily_armored_warhound"
        || _sid == "actives.unleash_wolf"
        || _sid == "actives.unleash_warwolf"
        || _sid == "actives.unleash_wolfhound"
        || _sid == "actives.unleash_direwolf"
        || _sid == "actives.unleash_hyena";
};

F.PetGearCache <- {};

F.RaiseTemplateCache <- null;

F.getRaiseTemplateStats <- function( _script )
{
    if (_script == null || _script == "") return null;
    if (this.RaiseTemplateCache == null)
    {
        local cache = {};
        try {
            if ("World" in ::Const && "Spawn" in ::Const.World && "Troops" in ::Const.World.Spawn && "Tactical" in ::Const && "Actor" in ::Const.Tactical)
            {
                foreach (tk, tv in ::Const.World.Spawn.Troops)
                {
                    try {
                        if (tv == null || !("Script" in tv) || tv.Script == null) continue;
                        if (!(tk in ::Const.Tactical.Actor)) continue;
                        local actT = ::Const.Tactical.Actor[tk];
                        if (actT == null) continue;
                        local hpV = 0;
                        local apV = 0;
                        if ("Hitpoints" in actT)
                        {
                            local hRaw = actT.Hitpoints;
                            hpV = (typeof hRaw == "array" && hRaw.len() >= 2) ? ((hRaw[0] + hRaw[1]) / 2).tointeger() : hRaw.tointeger();
                        }
                        if ("ActionPoints" in actT) apV = actT.ActionPoints.tointeger();
                        if (hpV <= 0 && apV <= 0) continue;
                        local sp = tv.Script;
                        local slIdx = -1;
                        for (local p = sp.len() - 1; p >= 0; --p) { if (sp.slice(p, p + 1) == "/") { slIdx = p; break; } }
                        local baseName = (slIdx >= 0) ? sp.slice(slIdx + 1) : sp;
                        if (!(baseName in cache)) cache[baseName] <- { hp = hpV, ap = apV };
                    } catch (eRT0) {}
                }
            }
        } catch (eRTInit) {}
        this.RaiseTemplateCache = cache;
    }
    local slIdx2 = -1;
    for (local p2 = _script.len() - 1; p2 >= 0; --p2) { if (_script.slice(p2, p2 + 1) == "/") { slIdx2 = p2; break; } }
    local bn = (slIdx2 >= 0) ? _script.slice(slIdx2 + 1) : _script;
    if (bn in this.RaiseTemplateCache) return this.RaiseTemplateCache[bn];
    if (bn.len() > 11 && bn.slice(0, 11) == "bgp_undead_")
    {
        local stripped = bn.slice(11);
        if (stripped == "orc_young" || stripped == "orc_warrior" || stripped == "orc_berserker" || stripped == "orc_warlord")
        {
            local rfOrc = "rf_zombie_" + stripped;
            if (rfOrc in this.RaiseTemplateCache) return this.RaiseTemplateCache[rfOrc];
        }
        if (stripped in this.RaiseTemplateCache) return this.RaiseTemplateCache[stripped];
        bn = stripped;
    }
    if (bn == "zombie_knight") return { hp = 180, ap = 7 };
    if (bn == "rf_zombie_hero") return { hp = 230, ap = 7 };
    if (bn == "zombie_betrayer") return { hp = 220, ap = 7 };
    if (bn == "zombie_yeoman") return { hp = 130, ap = 6 };
    if (bn == "zombie_treasure_hunter") return { hp = 125, ap = 6 };
    if (bn == "zombie_nomad") return { hp = 110, ap = 6 };
    if (bn == "zombie") return { hp = 60, ap = 6 };
    if (bn == "wardog") return { hp = 50, ap = 12 };
    if (bn == "warhound") return { hp = 70, ap = 11 };
    return null;
};

F.getPetGearInfo <- function( _script )
{
    if (_script == null || _script == "") return null;
    if (_script in this.PetGearCache) return this.PetGearCache[_script];
    local info = {
        slot = -1,
        armMax = 0,
        dMin = 0,
        dMax = 0,
        maxR = 1,
        is2H = false,
        isRanged = false,
        shMdef = 0,
        stamMod = 0
    };
    try {
        local it = ::new(_script);
        if (it != null)
        {
            try { info.slot = it.getSlotType(); } catch (e0) {}
            try { info.stamMod = it.getStaminaModifier().tointeger(); } catch (eSm) { info.stamMod = 0; }
            try {
                if (info.slot == ::Const.ItemSlot.Head || info.slot == ::Const.ItemSlot.Body)
                    info.armMax = ::Math.max(0, ::Math.floor(it.getArmorMax()).tointeger());
            } catch (e1) {}
            try {
                if (it.isItemType(::Const.Items.ItemType.Shield))
                    info.shMdef = ::Math.max(0, ::Math.floor(it.getMeleeDefense()).tointeger());
            } catch (e2) {}
            try {
                if (it.isItemType(::Const.Items.ItemType.Weapon))
                {
                    info.dMin = ::Math.max(0, ::Math.floor(it.m.RegularDamage).tointeger());
                    info.dMax = ::Math.max(info.dMin, ::Math.floor(it.m.RegularDamageMax).tointeger());
                    info.maxR = ::Math.max(1, ::Math.floor(it.m.RangeMax).tointeger());
                    info.is2H = it.isItemType(::Const.Items.ItemType.TwoHanded);
                    info.isRanged = it.isItemType(::Const.Items.ItemType.RangedWeapon);
                }
            } catch (e3) {}
        }
    } catch (eG) {}
    this.PetGearCache[_script] <- info;
    return info;
};

F.serializeEquippedPetStats <- function( _u, _uSk, _cp )
{
    try {
        local acc = _u.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
        if (acc == null) return "";
        // Skip already-unleashed pets (entity currently alive on map).
        local ent = null;
        try { ent = acc.m.Entity; } catch (eEnt) { ent = null; }
        if (ent != null && !::MSU.isNull(ent)) return "";
        local isUnlFlag = false;
        try { if ("isUnleashed" in acc) isUnlFlag = acc.isUnleashed(); } catch (eUnl) {}
        if (isUnlFlag) return "";

        local accId = "";
        try { accId = acc.getID(); } catch (eId) { accId = ""; }
        local petType = "";
        local petScript = "";
        local hasAC = false;
        local accType = null;
        try { if ("getType" in acc) accType = acc.getType(); } catch (eT) { accType = null; }
        local attrs = null;
        try { attrs = acc.m.Attributes; } catch (eA) { attrs = null; }
        if (accType != null && attrs != null && typeof attrs == "table") hasAC = true;

        local hpMax = 50, hp = 50, bArm = 0, hArm = 0, apMax = 12, fatMax = 130, fatRec = 0;
        local msk = 50, rsk = 0, mdef = 20, rdef = 25, init = 130, brav = 40;
        local dMin = 20, dMax = 35, priAp = 3, priFat = 6, maxR = 1, shMdef = 0;
        local pFlags = 0;
        local pFlags2 = 0;
        local rawMDef = 20, rawRDef = 25;
        local wounds = 0;
        try { wounds = ::Math.max(0, ::Math.min(99, acc.m.Wounds.tointeger())); } catch (eW) { wounds = 0; }

        local isNecroPet = false;
        try {
            if (accType != null && ("NecroPet" in ::BGP) && ::BGP.NecroPet.isOwnType(accType))
                isNecroPet = true;
        } catch (eNP) { isNecroPet = false; }

        if (hasAC)
        {
            try { petScript = acc.getScript(); } catch (eSc) { petScript = ""; }
            if (petScript != null && petScript != "")
            {
                local spParts = split(petScript, "/");
                if (spParts.len() > 0) petType = spParts[spParts.len() - 1];
            }
            if (petType == "") petType = accId;
            local ptL = petType.tolower();

            try { hpMax = ::Math.max(1, attrs.Hitpoints.tointeger()); } catch (e1) {}
            try { fatMax = ::Math.max(40, attrs.Stamina.tointeger()); } catch (e2) {}
            try { brav = ::Math.max(10, attrs.Bravery.tointeger()); } catch (e3) {}
            try { init = ::Math.max(10, attrs.Initiative.tointeger()); } catch (e4) {}
            try { msk = ::Math.max(20, attrs.MeleeSkill.tointeger()); } catch (e5) {}
            try { rsk = ::Math.max(0, attrs.RangedSkill.tointeger()); } catch (e6) {}
            try { mdef = attrs.MeleeDefense.tointeger(); } catch (e7) {}
            try { rdef = attrs.RangedDefense.tointeger(); } catch (e8) {}
            rawMDef = mdef;
            rawRDef = rdef;

            // Armor from Companions armor script (e.g. wardog_armor 40/-5, wardog_heavy_armor 70-85/-15).
            local armSc = null;
            try { armSc = acc.getArmorScript(); } catch (eAS) { armSc = null; }
            if (armSc != null && armSc != "")
            {
                local aInfo = this.getPetGearInfo(armSc);
                if (aInfo != null && aInfo.armMax > 0)
                {
                    bArm += aInfo.armMax;
                    if (aInfo.stamMod < 0)
                    {
                        fatMax = ::Math.max(40, fatMax + aInfo.stamMod);
                        init = ::Math.max(10, init + aInfo.stamMod);
                    }
                }
                else if (armSc.find("heavy") != null)
                {
                    bArm += 70;
                    fatMax = ::Math.max(40, fatMax - 15);
                    init = ::Math.max(10, init - 15);
                }
                else
                {
                    bArm += 40;
                    fatMax = ::Math.max(40, fatMax - 5);
                    init = ::Math.max(10, init - 5);
                }
            }

            if (isNecroPet)
            {
                pFlags = pFlags | 1 | 1048576; // PFLAG_UNDEAD | PFLAG_NECRO_MINION
                apMax = 9;
                priAp = 4;
                priFat = 10;
                dMin = 30;
                dMax = 45;
                if (ptL.find("hollenhund") != null)
                {
                    apMax = 12; priAp = 3; priFat = 6; dMin = 28; dMax = 42;
                    pFlags = pFlags | 2 | 16 | 131072 | 512; // SKELETON | BEAST | GHOST | PATHFINDER
                }
                else if (ptL.find("skeleton") != null || ptL.find("mummy") != null)
                {
                    pFlags = pFlags | 2; // SKELETON
                    if (ptL.find("polearm") != null) { priAp = 5; priFat = 12; maxR = 2; dMin = 55; dMax = 75; pFlags = pFlags | 128; }
                    else if (ptL.find("heavy") != null || ptL.find("centurion") != null || ptL.find("legatus") != null || ptL.find("medium_elite") != null)
                    { dMin = 45; dMax = 65; pFlags = pFlags | 2048 | 4096; }
                    else { dMin = 28; dMax = 42; }
                }
                else if (ptL.find("vampire") != null)
                {
                    dMin = 45; dMax = 70;
                    pFlags = pFlags | 65536 | 32768 | 2048 | 512; // VAMPIRE | NINE_LIVES | FEARSOME | PATHFINDER
                }
                else if (ptL.find("flesh_golem") != null)
                {
                    dMin = 50; dMax = 80; priFat = 14;
                    pFlags = pFlags | 4 | 128 | 2048 | 262144; // ZOMBIE | 2H | FEARSOME | IMM_STUN
                }
                else if (ptL.find("zombie") != null || ptL.find("draugr") != null)
                {
                    if (ptL.find("zombie") != null) apMax = 7;
                    brav = 80;
                    pFlags = pFlags | 4 | 2048; // ZOMBIE | FEARSOME
                    if (ptL.find("knight") != null || ptL.find("hero") != null || ptL.find("huskarl") != null || ptL.find("orc") != null)
                    { dMin = 52; dMax = 78; pFlags = pFlags | 128 | 4096; }
                }
                else if (ptL.find("goblin") != null)
                {
                    pFlags = pFlags | 32 | 512; // GOBLIN | PATHFINDER
                    if (ptL.find("ambusher") != null)
                    { dMin = 25; dMax = 45; maxR = 6; pFlags = pFlags | 64; } // RANGED
                    else { dMin = 28; dMax = 42; }
                }
                else if (ptL.find("orc") != null)
                {
                    dMin = 48; dMax = 80; priFat = 12;
                    pFlags = pFlags | 128 | 4096 | 262144; // 2H | BATTLE_FORGED | IMM_STUN
                }
                else if (ptL.find("unhold") != null || ptL.find("schrat") != null)
                {
                    dMin = 45; dMax = 85; priFat = 15;
                    if (ptL.find("unhold") != null) fatRec = 30;
                    if (ptL.find("schrat") != null) { apMax = 7; maxR = 2; fatRec = 25; }
                    pFlags = pFlags | 16 | 128 | 262144 | 524288; // BEAST | 2H | IMM_STUN | IMM_KB
                }
                else if (ptL.find("warhound") != null)
                {
                    apMax = 11; priAp = 5; priFat = 10; dMin = 25; dMax = 40; fatRec = 15;
                    pFlags = pFlags | 16; // BEAST (no unconditional PATHFINDER; quirks scanned below)
                }
                else if (ptL.find("wardog") != null)
                {
                    apMax = 12; priAp = 5; priFat = 10; dMin = 20; dMax = 35; fatRec = 15;
                    pFlags = pFlags | 16; // BEAST (no unconditional PATHFINDER; quirks scanned below)
                }
                else
                {
                    pFlags = pFlags | 16 | 512; // Undead beast
                    if (ptL.find("hyena") != null) { apMax = 14; dMin = 25; dMax = 40; fatRec = 20; }
                    else if (ptL.find("direwolf") != null || ptL.find("wolf") != null) { apMax = 12; dMin = 30; dMax = 50; fatRec = 20; }
                    else if (ptL.find("spider") != null) { apMax = 11; dMin = 20; dMax = 30; bArm = 20; hArm = 20; fatRec = 20; }
                    else if (ptL.find("serpent") != null) { apMax = 9; dMin = 40; dMax = 60; bArm = 40; hArm = 40; }
                    else if (ptL.find("ghoul") != null) { apMax = 9; dMin = 30; dMax = 50; }
                }

                // Read exact recorded `BGP_Gear` weapon / shield / armor stats via cache!
                local gearStr = null;
                try { gearStr = acc.m.BGP_Gear; } catch (eGS) { gearStr = null; }
                if (gearStr != null && gearStr != "")
                {
                    local gHead = 0, gBody = 0, gSh = 0;
                    local noArmSc = (armSc == null || armSc == "");
                    foreach (gEnt in split(gearStr, ";"))
                    {
                        if (gEnt.len() < 3 || gEnt.slice(0, 2) != "S:") continue;
                        local gInfo = this.getPetGearInfo(gEnt.slice(2));
                        if (gInfo == null) continue;
                        if (gInfo.slot == ::Const.ItemSlot.Head && gInfo.armMax > 0)
                        {
                            gHead = gInfo.armMax;
                            if (noArmSc && gInfo.stamMod < 0)
                            {
                                fatMax = ::Math.max(40, fatMax + gInfo.stamMod);
                                init = ::Math.max(10, init + gInfo.stamMod);
                            }
                        }
                        else if (gInfo.slot == ::Const.ItemSlot.Body && gInfo.armMax > 0)
                        {
                            gBody = gInfo.armMax;
                            if (noArmSc && gInfo.stamMod < 0)
                            {
                                fatMax = ::Math.max(40, fatMax + gInfo.stamMod);
                                init = ::Math.max(10, init + gInfo.stamMod);
                            }
                        }
                        else if (gInfo.shMdef > 0) gSh = gInfo.shMdef;
                        else if (gInfo.slot == ::Const.ItemSlot.Mainhand && gInfo.dMax > 0)
                        {
                            dMin = gInfo.dMin;
                            dMax = gInfo.dMax;
                            maxR = gInfo.maxR;
                            if (gInfo.is2H) pFlags = pFlags | 128;
                            if (gInfo.isRanged) pFlags = pFlags | 64;
                        }
                    }
                    if (gHead > 0) hArm = gHead;
                    if (gBody > 0) bArm = gBody;
                    if (gSh > 0) shMdef = gSh;
                }

                // Pale Sovereign Lich King, Marrow Reforge AP, Oath Champion, Swallowed Souls & Jade Shell checks.
                local paleOathChamp = false;
                local soulHeroDmg = false;
                try {
                    if ("PaleSovereign" in ::getroottable())
                    {
                        local PS = ::PaleSovereign;
                        if (PS.isActive() && PS.isLich(acc))
                            pFlags = pFlags | 8 | 2 | 4096 | 16384; // LICH | SKELETON | BF | UNDERDOG
                        if (PS.isActive() && PS.isCoffin(acc))
                        {
                            local marrowCap = ("BreakCost" in PS) ? PS.BreakCost.MarrowLimit : 3;
                            local marrow = ::Math.min(marrowCap, PS.petGet(acc, "Breakthrough"));
                            if (marrow > 0)
                                apMax += marrow;
                            if (PS.petGet(acc, "ChampionRacial") != 0 && ::MSU.isEqual(PS.mainPet(), acc))
                                paleOathChamp = true;
                            // Swallowed soul traits (flat stats applied BEFORE undying_champion / Oath / Colossus mults).
                            if (PS.petGet(acc, "Species.1") != 0)
                                pFlags = pFlags | 268435456; // PFLAG_SHIELD_EXP (Honor Guard)
                            if (PS.petGet(acc, "Species.2") != 0)
                            {
                                msk += 5;
                                soulHeroDmg = true; // Fallen Hero (+5 MSk, x1.10 melee dmg)
                            }
                            if (PS.petGet(acc, "Species.5") != 0)
                            {
                                msk += 5;
                                mdef += 5;
                                brav += 10; // Legion Commander
                            }
                            if (PS.petGet(acc, "Species.9") != 0)
                            {
                                hpMax += 30;
                                pFlags = pFlags | 524288; // PFLAG_IMM_KB (Lindwurm)
                            }
                            if (PS.petGet(acc, "Species.10") != 0)
                                pFlags2 = pFlags2 | 1; // PFLAG2_TROLL_REGEN10 (Unhold 10% turn-start heal)
                            if (PS.petGet(acc, "Species.11") != 0)
                            {
                                hpMax += 15;
                                pFlags2 = pFlags2 | 2; // PFLAG2_SCHRAT_RANGED75 (Schrat +15 HP, x0.75 ranged dmg taken)
                            }
                            if (PS.petGet(acc, "Species.12") != 0)
                            {
                                mdef += 7;
                                rdef += 7; // Alp (+7 MDef / +7 RDef)
                            }
                            if (PS.petGet(acc, "JadeShell") != 0)
                                pFlags2 = pFlags2 | 4; // PFLAG2_JADE_SHELL (Tier-2 Immortal Jade Shell cheat-death)
                        }
                        local shortName = ptL.find("bgp_pet_") == 0 ? ptL.slice(8) : ptL;
                        // V2.9 (f607fc2): Barrow Guard (`skeleton_light`), Medium Skeleton (`skeleton_medium`) and Lich King coffins use fatigue with rec >= 15.
                        if (PS.isLich(acc) || shortName == "skeleton_light" || shortName == "skeleton_medium")
                        {
                            pFlags2 = pFlags2 | 8; // PFLAG2_USES_FATIGUE
                            if (fatRec < 15) fatRec = 15;
                        }
                        if (shortName in PS.EliteRaisedKinds)
                            pFlags = pFlags | 2048; // FEARSOME (Terrifying Visage)
                    }
                } catch (ePS) {}

                // Owner Necromancer minion perks (`necro_ac.nut::applyScaling` & `necro_champion.nut::promotePet`).
                local isOwnerNecro = _uSk.hasSkill("background.bgp_necromancer") || this.isCasterRole(_u);
                if (isOwnerNecro)
                {
                    if (_uSk.hasSkill("perk.bgp_necro_undying_champion"))
                    {
                        hpMax = ::Math.round(hpMax * 1.1).tointeger();
                        fatMax = ::Math.round(fatMax * 1.1).tointeger();
                        brav = ::Math.round(brav * 1.1).tointeger();
                        init = ::Math.round(init * 1.1).tointeger();
                        msk = ::Math.round(msk * 1.1).tointeger();
                        rsk = ::Math.round(rsk * 1.1).tointeger();
                        mdef = ::Math.round(mdef * 1.1).tointeger();
                        rdef = ::Math.round(rdef * 1.1).tointeger();
                    }
                    if (paleOathChamp)
                    {
                        // Determine `highDef` from raw `acc.m.Attributes` BEFORE `undying_champion` (1.1x) & soul flats.
                        local highDef = rawMDef >= 20 || rawRDef >= 20 || (rawMDef >= 15 && rawRDef >= 15);
                        local hpM = highDef ? 1.15 : (1.15 * 1.15);
                        local defM = highDef ? (1.15 * 1.15) : 1.15;
                        hpMax = ::Math.floor(hpMax * hpM).tointeger();
                        fatMax = ::Math.floor(fatMax * 1.50).tointeger();
                        brav = ::Math.floor(brav * 1.50).tointeger();
                        init = ::Math.floor(init * 1.15).tointeger();
                        msk = ::Math.floor(msk * 1.15).tointeger();
                        rsk = ::Math.floor(rsk * 1.15).tointeger();
                        mdef = ::Math.floor(mdef * defM).tointeger();
                        rdef = ::Math.floor(rdef * defM).tointeger();
                        dMin = ::Math.floor(dMin * 1.15).tointeger();
                        dMax = ::Math.floor(dMax * 1.15).tointeger();
                    }
                    if (soulHeroDmg)
                    {
                        dMin = ::Math.floor(dMin * 1.10).tointeger();
                        dMax = ::Math.floor(dMax * 1.10).tointeger();
                    }
                    local willVal = 0;
                    try { willVal = ::BGP.Necro.getWill(_u); } catch (eWl) { willVal = ::Math.max(0, ::Math.floor(_cp.getBravery()).tointeger() - 20); }
                    if (_uSk.hasSkill("perk.bgp_necro_flesh_of_iron"))
                    {
                        local ironB = 20 + ::Math.floor(willVal / 4.0).tointeger();
                        hArm += ironB;
                        bArm += ironB;
                    }
                    if (_uSk.hasSkill("perk.bgp_necro_regeneration")) pFlags = pFlags | 1073741824; // NECRO_REGEN
                    if (_uSk.hasSkill("perk.bgp_necro_blood_sucking")) pFlags = pFlags | 65536; // VAMPIRE
                    if (_uSk.hasSkill("perk.bgp_necro_mind_meld"))
                    {
                        if (_uSk.hasSkill("perk.colossus")) hpMax = ::Math.floor(hpMax * 1.25).tointeger();
                        if (_uSk.hasSkill("perk.steel_brow")) pFlags = pFlags | 1024;
                        if (_uSk.hasSkill("perk.nimble")) pFlags = pFlags | 8192;
                        if (_uSk.hasSkill("perk.underdog")) pFlags = pFlags | 16384;
                        if (_uSk.hasSkill("perk.dodge")) pFlags = pFlags | 536870912;
                        if (_uSk.hasSkill("perk.nine_lives")) pFlags = pFlags | 32768;
                    }
                }
            }
            else
            {
                // Living Companions mod pet (or `companions_rf_hollenhund`).
                if (ptL.find("hollenhund") != null)
                {
                    apMax = 12; priAp = 3; priFat = 6; dMin = 28; dMax = 42;
                    pFlags = pFlags | 1 | 2 | 16 | 131072 | 512; // UNDEAD | SKELETON | BEAST | GHOST | PATHFINDER
                }
                else
                {
                    pFlags = pFlags | 16; // BEAST
                    if (ptL.find("hyena") != null) { apMax = 14; priAp = 4; priFat = 8; fatRec = 20; dMin = 25; dMax = 40; pFlags = pFlags | 512; }
                    else if (ptL.find("direwolf") != null || ptL.find("dreadwolf") != null || ptL.find("ne_ghost") != null) { apMax = 12; priAp = 4; priFat = 6; fatRec = 20; dMin = 30; dMax = 50; bArm = ::Math.max(bArm, 30); hArm = ::Math.max(hArm, 30); pFlags = pFlags | 512; }
                    else if (ptL.find("warwolf") != null) { apMax = 12; priAp = 5; priFat = 10; fatRec = 20; dMin = 30; dMax = 50; }
                    else if (ptL.find("warhound") != null || ptL.find("hound") != null) { apMax = 11; priAp = 5; priFat = 10; dMin = 25; dMax = 40; }
                    else if (ptL.find("spider") != null) { apMax = 11; priAp = 4; priFat = 8; fatRec = 20; dMin = 20; dMax = 30; bArm = ::Math.max(bArm, 20); hArm = 20; pFlags = pFlags | 512; }
                    else if (ptL.find("serpent") != null) { apMax = 9; priAp = 4; priFat = 10; dMin = 40; dMax = 60; bArm = ::Math.max(bArm, 40); hArm = 40; pFlags = pFlags | 512; }
                    else if (ptL.find("ghoul") != null) { apMax = 9; priAp = 4; priFat = 8; dMin = 25; dMax = 40; }
                    else if (ptL.find("lindwurm") != null) { apMax = 7; priAp = 4; priFat = 15; maxR = 2; dMin = 80; dMax = 140; bArm = ::Math.max(bArm, 400); hArm = 200; pFlags = pFlags | 128 | 134217728 | 262144 | 524288; }
                    else if (ptL.find("schrat") != null) { apMax = 7; priAp = 4; priFat = 15; fatRec = 25; maxR = 2; dMin = 60; dMax = 100; pFlags = pFlags | 128 | 262144 | 524288; }
                    else if (ptL.find("unhold") != null)
                    {
                        apMax = 9; priAp = 4; priFat = 15; fatRec = 30; dMin = 40; dMax = 80;
                        pFlags = pFlags | 128 | 67108864 | 262144 | 524288;
                        local uVar = 0;
                        try { uVar = acc.m.Variant.tointeger(); } catch (eUV) { uVar = 0; }
                        if (uVar == 1 || uVar == 5 || ptL.find("frost") != null)
                        {
                            hpMax += 100; init += 10; msk += 5; brav += 20; dMin = 45; dMax = 90;
                            hArm = ::Math.max(hArm, 90);
                            if (ptL.find("armor") != null || uVar == 5) { bArm = ::Math.max(bArm, 190); }
                        }
                    }
                    else { apMax = 12; priAp = 5; priFat = 10; dMin = 20; dMax = 35; }
                }
            }

            // Scan Companions / Undead Pet quirks & level scaling.
            local petLvl = 1;
            try { petLvl = ::Math.max(1, acc.m.Level.tointeger()); } catch (eLv) { petLvl = 1; }
            local quirks = null;
            try { quirks = acc.m.Quirks; } catch (eQ) { quirks = null; }
            if (quirks != null)
            {
                foreach (q in quirks)
                {
                    if (typeof q != "string") continue;
                    if (q.find("perk_colossus") != null) hpMax = ::Math.floor(hpMax * 1.25).tointeger();
                    else if (q.find("weakened_heart") != null) hpMax = ::Math.max(1, ::Math.floor(hpMax * 0.70).tointeger());
                    else if (q.find("bgp_quirk_undying_flesh") != null) pFlags = pFlags | 2097152;
                    else if (q.find("bgp_quirk_unlife") != null) pFlags = pFlags | 4194304;
                    else if (q.find("bgp_quirk_plague") != null) pFlags = pFlags | 8388608;
                    else if (q.find("bgp_quirk_rot_stench") != null) pFlags = pFlags | 16777216;
                    else if (q.find("bgp_quirk_soul_siphon") != null) pFlags = pFlags | 33554432;
                    else if (q.find("companions_good_boy") != null || q.find("bgp_quirk_necro_pact") != null)
                    {
                        local lvB = ::Math.max(0, petLvl - 10);
                        dMin += ::Math.floor(0.5 * lvB).tointeger();
                        dMax += lvB;
                    }
                    else if (q.find("perk_battle_forged") != null) pFlags = pFlags | 4096;
                    else if (q.find("perk_nimble") != null) pFlags = pFlags | 8192;
                    else if (q.find("perk_steel_brow") != null) pFlags = pFlags | 1024;
                    else if (q.find("perk_pathfinder") != null) pFlags = pFlags | 512;
                    else if (q.find("perk_underdog") != null) pFlags = pFlags | 16384;
                    else if (q.find("perk_nine_lives") != null) pFlags = pFlags | 32768;
                    else if (q.find("perk_shield_expert") != null) pFlags = pFlags | 268435456;
                    else if (q.find("perk_dodge") != null) pFlags = pFlags | 536870912;
                }
            }
            try {
                if ("FatigueRecoveryRate" in attrs && attrs.FatigueRecoveryRate.tointeger() > 0)
                    fatRec = attrs.FatigueRecoveryRate.tointeger();
            } catch (eFR) {}
            if ((pFlags2 & 8) != 0 && fatRec < 15)
                fatRec = 15;
            hp = ::Math.max(1, ::Math.floor((100.0 - wounds) / 100.0 * hpMax).tointeger());
        }
        else
        {
            // Vanilla / Reforged Wardog / Warhound / Warwolf / Direwolf / Hyena accessory without Companions mod.
            petType = accId;
            local aL = accId.tolower();
            pFlags = 16; // BEAST
            if (aL.find("warhound") != null || aL.find("hound") != null)
            {
                hpMax = 70; hp = 70; apMax = 11; fatMax = 140; msk = 55; mdef = 20; rdef = 20; init = 110; brav = 50; dMin = 25; dMax = 40; priAp = 5; priFat = 10;
                if (aL.find("heav") != null) { bArm = 70; fatMax = 125; init = 95; }
                else if (aL.find("armor") != null) { bArm = 40; fatMax = 135; init = 105; }
            }
            else if (aL.find("warwolf") != null)
            {
                hpMax = 90; hp = 90; fatMax = 150; fatRec = 20; msk = 65; mdef = 25; rdef = 25; init = 135; brav = 60; dMin = 30; dMax = 50; priAp = 5; priFat = 10;
            }
            else if (aL.find("direwolf") != null || aL.find("wolf") != null)
            {
                hpMax = 130; hp = 130; bArm = 30; hArm = 30; fatMax = 180; fatRec = 20; msk = 60; mdef = 10; rdef = 10; init = 150; brav = 50; dMin = 30; dMax = 50; priAp = 4; priFat = 6; pFlags = pFlags | 512;
            }
            else if (aL.find("hyena") != null)
            {
                hpMax = 120; hp = 120; apMax = 14; fatMax = 180; fatRec = 20; msk = 60; mdef = 10; rdef = 10; init = 90; brav = 50; dMin = 25; dMax = 40; priAp = 4; priFat = 8; pFlags = pFlags | 512;
            }
            else if (aL.find("wardog") != null || aL.find("dog") != null)
            {
                hpMax = 50; hp = 50; fatMax = 130; msk = 50; mdef = 20; rdef = 25; init = 130; brav = 40; dMin = 20; dMax = 35; priAp = 5; priFat = 10;
                if (aL.find("heav") != null) { bArm = 70; fatMax = 115; init = 115; }
                else if (aL.find("armor") != null) { bArm = 40; fatMax = 125; init = 125; }
            }
            else
            {
                return "";
            }
        }

        // Houndmaster / Beastmaster confident morale bonus for living beasts.
        if ((pFlags & 1) == 0 && (_uSk.hasSkill("background.houndmaster") || _uSk.hasSkill("background.beast_hunter")))
            pFlags = pFlags | 256; // PFLAG_CONFIDENT

        // Sanitize `petType` for JSON output.
        local cleanType = "";
        for (local ci = 0; ci < petType.len(); ++ci)
        {
            local ch = petType.slice(ci, ci + 1);
            if ((ch >= "a" && ch <= "z") || (ch >= "A" && ch <= "Z") || (ch >= "0" && ch <= "9") || ch == "_" || ch == "." || ch == "-")
                cleanType += ch;
        }
        local ret = "";
        if (cleanType != "") ret += ",\"petType\":\"" + cleanType + "\"";
        ret += ",\"petStats\":[" + hp + "," + hpMax + "," + bArm + "," + hArm + "," + apMax + "," + fatMax
            + "," + msk + "," + rsk + "," + mdef + "," + rdef + "," + init + "," + brav
            + "," + dMin + "," + dMax + "," + priAp + "," + priFat + "," + maxR + "," + shMdef + "," + pFlags + "," + fatRec
            + (pFlags2 != 0 ? ("," + pFlags2) : "") + "]";
        return ret;
    } catch (ePet) {}
    return "";
};

F.hasValidUnleashTile <- function( _skill, _originTile )
{
    if (_skill == null || _originTile == null) return false;
    try {
        if (_skill.isHidden() || !_skill.isUsable()) return false;
        for (local ni = 0; ni < 6; ++ni)
        {
            if (!_originTile.hasNextTile(ni)) continue;
            local nt = _originTile.getNextTile(ni);
            if (nt != null && nt.IsEmpty && ::Math.abs(nt.Level - _originTile.Level) <= 1 && _skill.isUsableOn(nt, _originTile))
                return true;
        }
    } catch (eUT) {}
    return false;
};

F.capturePlanBExecSnap <- function( _actor, _target )
{
    local snap = {
        ap = -1,
        fat = -1,
        tile_id = -1,
        bsk_spent = -1,
        tgt_alive = -1,
        tgt_hp = -1,
        tgt_barm = -1,
        tgt_harm = -1,
        tgt_bleed = -1,
        tgt_inj = -1
    };
    try {
        if (_actor != null && !::MSU.isNull(_actor) && _actor.isAlive())
        {
            snap.ap = _actor.getActionPoints().tointeger();
            snap.fat = _actor.getFatigue().tointeger();
            local at = _actor.isPlacedOnMap() ? _actor.getTile() : null;
            if (at != null) snap.tile_id = at.ID;
            local ask = _actor.getSkills();
            if (ask != null && ask.hasSkill("perk.berserk"))
            {
                local bsk = ask.getSkillByID("perk.berserk");
                snap.bsk_spent = (bsk != null && bsk.m.IsSpent) ? 1 : 0;
            }
        }
    } catch (eSnA) {}
    try {
        if (_target != null && !::MSU.isNull(_target))
        {
            if (_target.isAlive() && !_target.isDying())
            {
                snap.tgt_alive = 1;
                snap.tgt_hp = _target.getHitpoints().tointeger();
                snap.tgt_barm = _target.getArmor(::Const.BodyPart.Body).tointeger();
                snap.tgt_harm = _target.getArmor(::Const.BodyPart.Head).tointeger();
                local tsk = _target.getSkills();
                local bN = 0, iN = 0;
                foreach (sk in tsk.m.Skills)
                {
                    if (sk == null) continue;
                    if (sk.getID() == "effects.bleeding")
                    {
                        local stB = 1;
                        try { if (sk.m.Stacks > 1) stB = sk.m.Stacks.tointeger(); } catch (eSB1) {}
                        bN += stB;
                    }
                    else if (sk.isType(::Const.SkillType.TemporaryInjury))
                    {
                        ++iN;
                    }
                }
                snap.tgt_bleed = bN;
                snap.tgt_inj = iN;
            }
            else
            {
                snap.tgt_alive = 0;
                snap.tgt_hp = 0;
                snap.tgt_barm = 0;
                snap.tgt_harm = 0;
                snap.tgt_bleed = 0;
                snap.tgt_inj = 0;
            }
        }
    } catch (eSnT) {}
    return snap;
};

F.capturePaleCombatState <- function( _actor )
{
    local skills = _actor.getSkills();
    local state = {};
    local ghost = skills.hasSkill("racial.pale_ghost");
    // A zero remaining ward is not evidence that a unit is no longer a ghost.
    if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign
        && "hasGhostResistance" in ::PaleSovereign.Flight
        && ::PaleSovereign.Flight.hasGhostResistance(_actor, skills)) state.gPhys <- 1;
    // 王座护卫的骨甲和魂障一样，整个挡下一次攻击
    if (skills.hasSkill("effects.pale_guard_shield")) state.gWard <- 1;
    if (ghost)
    {
        state.pGhost <- 1;
        local ward = skills.getSkillByID("effects.pale_ghost_ward");
        state.gWard <- ward == null ? 0 : ward.m.Charges.tointeger();
        local step = skills.getSkillByID("actives.pale_nether_step");
        local banshee = skills.getSkillByID("actives.pale_banshee_wail");
        local weapon = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
        if (step != null && weapon != null && weapon.isItemType(::Const.Items.ItemType.MeleeWeapon))
        {
            state.gStep <- 1;
            state.gStepUsed <- step.m.UsedRound;
        }
        if (banshee != null)
        {
            state.gBanshee <- 1;
            state.gBansheeUsed <- banshee.m.UsedInBattle ? 1 : 0;
            state.gVeilUsed <- banshee.m.VeilUsedRound;
        }
        if (skills.hasSkill("actives.pale_horrific_wail")) state.gWail <- 1;
        local touch = skills.getSkillByID("actives.pale_ghost_touch");
        if (touch != null && !touch.isHidden()) state.gTouch <- 1;
        if (skills.hasSkill("trait.pale_ghost_wailing")) state.gWailing <- 1;

        local phase = skills.getSkillByID("perk.pale_ud_phase_shift");
        if (phase != null)
        {
            state.gPhase <- phase.m.PhaseBuffTurns;
            state.gPhaseUsed <- phase.m.PhaseUsedRound;
        }
        local ether = skills.getSkillByID("perk.pale_ud_ethereal_veil");
        if (ether != null)
        {
            state.gEther <- ether.m.VeilStacks;
            state.gEtherHit <- ether.m.HitSinceLastTurn ? 1 : 0;
        }
        if (skills.hasSkill("perk.pale_ud_ghastly_edge")) state.gEdge <- 1;
        if (skills.hasSkill("perk.pale_ud_soul_fear")) state.gFear <- 1;
        if (skills.hasSkill("perk.pale_ud_soul_rend")) state.gRend <- 1;
        local reform = skills.getSkillByID("perk.pale_ud_ghost_reform");
        if (reform != null) state.gReform <- reform.m.IsSpent ? 2 : 1;
        if (skills.hasSkill("effects.pale_grief_echo")) state.gGrief <- 1;
        if (skills.hasSkill("effects.pale_cold_pierce")) state.gCold <- 1;
        if (skills.hasSkill("effects.pale_void_duality")) state.gVoid <- 1;
        local mist = skills.getSkillByID("effects.pale_mist_ward");
        if (mist != null) state.gMist <- mist.m.LastMistRefreshRound.tointeger();
    }

    local shaken = skills.getSkillByID("effects.pale_wail_shaken");
    if (shaken != null) state.gShaken <- shaken.m.Stacks;
    local chill = skills.getSkillByID("effects.rf_grave_chill");
    if (chill != null) state.gChill <- chill.m.TurnsLeft;
    if (skills.hasSkill("effects.rf_grieving_malaise")) state.gMalaise <- 1;
    local numb = skills.getSkillByID("effects.rf_numbness");
    if (numb != null) state.gNumb <- numb.m.TurnsLeft;

    if ("PaleSovereign" in ::getroottable() && ::PaleSovereign.Battle != null)
    {
        local S = ::PaleSovereign;
        local followers = 0;
        if (_actor.isPlayerControlled() && skills.hasSkill("effects.pale_follower_buffs"))
        {
            if (ghost || S.isGhostFamily(_actor))
            {
                local banshee = S.followerLevel("banshee");
                if (banshee >= 2) followers = followers | 1;
                if (banshee >= 4) followers = followers | 128;
            }
            if (S.isZombieFamily(_actor) && S.followerLevel("embalmer") >= 4) followers = followers | 2;
            if (S.isSkeletonFamily(_actor) && S.followerLevel("wight_captain") >= 3) followers = followers | 8;
            if (S.followerLevel("blood_steward") >= 3 && (S.isUndead(_actor) || S.isSoulbound(_actor))) followers = followers | 16;
        }
        if (this.slipsAlways(_actor)) followers = followers | 64;
        if (followers != 0) state.flwFlags <- followers;
    }
    this.capturePaleSoulState(_actor, skills, state);
    return state;
};

// Skills the engine plays by itself (tools/headless_bb_rs/src/state/talents.rs): skill id -> key.
F.TalentKeys <- {};
foreach (key in ["grave_blade", "bone_break", "chain_slash", "stench_aura", "dead_command", "barrow_dread",
    "bone_piercing_arrow", "fixed_shot", "armor_shattering_bolt", "soulfire_lock"])
    F.TalentKeys["effects.pale_" + key] <- key;
foreach (key in ["hollow_skull", "thick_hide", "frail_bone", "loose_skull", "cracked_ribs", "zombie_charred_crust",
    "zombie_seeping_ichor", "ghost_beacon_mist", "sb_imperial_aegis", "grudge", "ghost_cold_edge", "zombie_iron_sinew",
    "zombie_slaughter_instinct", "skel_armor_breaker", "archer_slit_aim", "archer_hollow_watch", "archer_venom_bodkin",
    "ghost_flaw_gaze", "sb_crimson_aristocrat", "toxic_flesh", "gnawing", "skel_frost_marrow", "ghost_dread_flute",
    "ghost_ice_shroud", "sb_barrow_frostbite", "legion_discipline", "former_comrade", "ghost_storm_rift",
    "sb_chain_resonator", "skel_shield_lock", "skel_duelist_wrist"])
    F.TalentKeys["trait.pale_" + key] <- key;
foreach (key in ["blood_feast", "barrow_lord", "eternal_legion", "hex_domain", "barrow_chant", "blinding_hex", "blood_thirst"])
    F.TalentKeys["perk.pale_sb_" + key] <- key;
foreach (key in ["arena_veteran", "undying_saint", "one_strike", "sword_saint", "armor_breaker", "hunting_fever",
    "pack_leader", "shared_hatred", "crowd_favorite", "graceful_evasion", "blood_sacrifice", "reward_punish", "vanish"])
    F.TalentKeys["perk.bgp_" + key] <- key;
foreach (key in ["through_the_gaps", "king_of_all_weapons", "formidable_approach", "pattern_recognition", "vengeful_spite",
    "feral_rage", "nailed_it", "swift_stabs", "dismemberment", "entrenched", "terrifying_visage", "soul_link", "vanquisher",
    "bulwark", "family_pride", "trip_artist", "decanus", "centurion", "legatus"])
    F.TalentKeys["perk.rf_" + key] <- key;
F.TalentKeys["perk.rf_the_rush_of_battle"] <- "rush_of_battle";
F.TalentKeys["racial.rf_draugr"] <- "draugr";
F.TalentKeys["racial.vampire"] <- "vampire";
F.TalentKeys["effects.rf_frostbound"] <- "frostbound";
F.TalentKeys["effects.rf_warmth_potion"] <- "warmth";
F.TalentKeys["effects.rf_unnerving_presence"] <- "unnerving";
F.TalentKeys["effects.rf_barrow_chant"] <- "shaman_chant";
F.TalentKeys["effects.rf_whimpering_veil"] <- "whimpering_veil";
F.TalentKeys["effects.drums_of_war"] <- "drummed";
F.TalentKeys["trait.brute"] <- "brute";
F.TalentKeys["trait.oath_of_wrath"] <- "oath_wrath";
F.TalentKeys["effects.bgp_necro_hunger"] <- "necro_hunger";
foreach (key in ["righteousness", "fortification", "valor"])
    F.TalentKeys["trait.pale_co_" + key] <- "oath_" + key;
F.TalentKeys["trait.pale_crusader_penitent_resolve"] <- "penitent";
F.TalentKeys["trait.pale_crusader_monk_stoic"] <- "stoic";
F.TalentKeys["effects.pale_crusader_vengeance"] <- "vengeance";
F.TalentKeys["effects.pale_crusader_hq_sanctuary"] <- "sanctuary";
F.TalentKeys["effects.pale_grave_pact"] <- "grave_pact";
F.TalentKeys["effects.bgp_beast_link"] <- "beast";
F.TalentKeys["perk.rf_ghostlike"] <- "ghostlike";
F.TalentKeys["trait.pale_crusader_heretic_bane"] <- "heretic_bane";
F.TalentKeys["effects.pale_lich_ward"] <- "lich_ward";
F.TalentKeys["effects.pale_crusader_seal_inquisitor"] <- "seal_inquisitor";
F.TalentKeys["effects.pale_chain_hold"] <- "chain_hold";
F.TalentKeys["perk.pale_crusader_undying_saint"] <- "crusader_saint";
F.TalentKeys["perk.pale_crusader_reward_punish"] <- "reward_punish";
F.TalentKeys["perk.bp_aug.two_weapon_fighter"] <- "twin";
F.TalentKeys["perk.bp_aug.florentine_stance"] <- "florentine";
F.TalentKeys["perk.bp_aug.monk_training"] <- "monk";
F.TalentKeys["perk.bp_aug.qi_energy"] <- "qi";
F.TalentKeys["perk.bp_aug.spiritual_armor"] <- "spirit";
F.TalentKeys["perk.bp_aug.close_combat_archer"] <- "close_archer";
F.TalentKeys["perk.hr.woe_of_iron"] <- "woe";
F.TalentKeys["actives.ph_champ_venom"] <- "champion_venom";
F.TalentKeys["effects.mummy_miasma_aura"] <- "mummy_miasma";
F.TalentKeys["effects.rf_barrow_chant_debuff"] <- "barrow_chanted";
F.TalentKeys["perk.druid.beast_aura"] <- "druid_aura";
F.TalentKeys["effects.druid_beast_aura"] <- "druid_beast";
F.TalentKeys["effects.direwolf_resolve"] <- "wolf_resolve";

// Weapon types these talents ask for, by name in Const.Items.WeaponType.
F.TalentWeapons <- {
    bone_break = ["Polearm"], bone_piercing_arrow = ["Bow"],
    fixed_shot = ["Crossbow", "Firearm"], armor_shattering_bolt = ["Crossbow", "Firearm"]
};

// isPriorityHeretic of trait.pale_crusader_heretic_bane, but for the indicted, whom the engine keeps itself.
F.isHeretic <- function( _actor, _skills )
{
    if (::PaleSovereign.isChief(_actor) || _actor.getType() == ::Const.EntityType.Necromancer)
        return true;
    foreach (id in ["background.pale_necromancer", "background.bgp_necromancer", "actives.bgp_necro_raise", "actives.bgp_necro_raise_dead", "actives.raise_undead"])
        if (_skills.hasSkill(id))
            return true;
    return false;
};

// Immune to zones of control wherever it stands; perk.rf_ghostlike asks who stands around and effects.bgp_vanish
// lasts for one walk, which the engine does itself.
F.slipsAlways <- function( _actor )
{
    local skills = _actor.getSkills(), vanish = skills.getSkillByID("effects.bgp_vanish");
    return _actor.getCurrentProperties().IsImmuneToZoneOfControl && !skills.hasSkill("perk.rf_ghostlike") && (vanish == null || !vanish.m.HasZOC);
};

// What the packet settles about a talent before the battle goes on: the armor and the weapon stay.
F.talentFits <- function( _key, _skill, _weapon )
{
    if (_key == "ghostlike")
        return _skill.hasValidStaminaModifier();
    if (_key == "monk" || _key == "qi" || _key == "spirit")
        return _skill.isMonkStance();
    if (_key == "twin")
    {
        local other = _skill.getContainer().getActor().getItems().getItemAtSlot(::Const.ItemSlot.Offhand);
        return _weapon != null && other != null && other.isItemType(::Const.Items.ItemType.MeleeWeapon);
    }
    if (_key == "armor_breaker")
    {
        local I = ::Const.Items;
        if (_weapon == null || !_weapon.isItemType(I.ItemType.TwoHanded) || !_weapon.isItemType(I.ItemType.MeleeWeapon))
            return false;
        foreach (type in ["Axe", "Hammer", "Mace", "Sword"])
            if (_weapon.isWeaponType(I.WeaponType[type]))
                return true;
        return false;
    }
    if (!(_key in this.TalentWeapons))
        return true;
    foreach (type in this.TalentWeapons[_key])
        if (_weapon != null && _weapon.isWeaponType(::Const.Items.WeaponType[type]))
            return true;
    return false;
};

// Counters and partners of the talents above.
F.talentStateJson <- function( _key, _skill )
{
    local ids = function( _list )
    {
        local out = "";
        foreach (id in _list) out += (out == "" ? "" : ",") + id;
        return "[" + out + "]";
    };
    switch (_key)
    {
        case "chain_slash": return _skill.m.UsedRound > 0 ? ",\"slashR\":" + _skill.m.UsedRound : "";
        case "blood_feast": return _skill.m.Stacks > 0 ? ",\"feast\":" + _skill.m.Stacks : "";
        case "undying_saint":
        case "crusader_saint": return _skill.m.IsSpent ? ",\"saintU\":1" : "";
        case "vengeance": return ",\"veng\":[" + _skill.m.Stacks + "," + _skill.m.MaxStacks + "]";
        case "ghostlike": return _skill.m.Enemies.len() != 0 ? ",\"gstl\":" + ids(_skill.m.Enemies) : "";
        case "one_strike":
            local met = [];
            foreach (id, _ in _skill.m.Attacked) met.push(id);
            return met.len() != 0 ? ",\"met\":" + ids(met) : "";
        case "grave_pact":
            local champion = _skill.m.Champion;
            return champion != null && !::MSU.isNull(champion) ? ",\"pact\":" + champion.getID() : "";
        case "beast":
            local owner = ::BGP.getPetOwner(_skill.getContainer().getActor());
            return owner != null ? ",\"own\":" + owner.getID() : "";
    }
    return "";
};

// What veterans have built up in this battle (Drive in tools/headless_bb_rs/src/state/talents.rs).
F.driveJson <- function( _skills )
{
    local out = "";
    local add = @(_field, _value) out += (out == "" ? "" : ",") + "\"" + _field + "\":" + _value;
    local rush = _skills.getSkillByID("perk.rf_the_rush_of_battle");
    if (rush != null && rush.getStacks() > 0) add("rush", "[" + rush.m.NewStacks + "," + rush.m.OldStacks + "]");
    foreach (field, id in { spite = "perk.rf_vengeful_spite", dugin = "perk.rf_entrenched", crowd = "perk.bgp_crowd_favorite",
        evade = "perk.bgp_graceful_evasion", sacr = "perk.bgp_blood_sacrifice" })
    {
        local perk = _skills.getSkillByID(id);
        if (perk != null && perk.m.Stacks > 0) add(field, perk.m.Stacks);
    }
    local rage = _skills.getSkillByID("perk.rf_feral_rage");
    if (rage != null && rage.m.RageStacks > 0) add("feral", rage.m.RageStacks);
    local stabs = _skills.getSkillByID("perk.rf_swift_stabs");
    if (stabs != null && stabs.m.IsInEffect) add("stab", 1);
    local vanquisher = _skills.getSkillByID("perk.rf_vanquisher");
    if (vanquisher != null) add("vanq", "[" + (vanquisher.m.IsSpent ? 1 : 0) + "," + (vanquisher.m.IsInEffect ? 1 : 0) + "]");
    // 盾牌专精只在自己排在优雅闪避之前时，才会先收回落空的疲劳
    local graceful = null;
    foreach (i, sk in _skills.m.Skills)
    {
        if (sk.isGarbage()) continue;
        if (sk.getID() == "perk.bgp_graceful_evasion") graceful = i;
        else if (sk.getID() == "perk.shield_expert" && graceful != null) add("evF", 1);
    }
    local rite = _skills.getSkillByID("effects.pale_embalm_rite");
    if (rite != null && rite.m.Infusion > 0) add("riteI", "[" + rite.m.Infusion + "," + rite.getInfusionDamage() + "]");
    if (_skills.hasSkill("effects.pale_crusader_recoil_daze")) add("numb", 1);
    local ward = _skills.getSkillByID("effects.pale_lich_ward");
    if (ward != null && ward.m.UsedRound > 0) add("wardR", ward.m.UsedRound);
    local bane = _skills.getSkillByID("trait.pale_crusader_heretic_bane");
    if (bane != null && bane.m.LastReloadRound > 0) add("rewR", bane.m.LastReloadRound);
    local trip = _skills.getSkillByID("perk.rf_trip_artist");
    if (trip != null && !trip.m.IsSpent) add("trip", 1);
    local vanish = _skills.getSkillByID("effects.bgp_vanish");
    if (vanish != null) add("van", "[" + (vanish.m.HasDefense ? 1 : 0) + "," + (vanish.m.HasZOC ? 1 : 0) + "]");
    // The round after the one they were given in is their last.
    foreach (field, id in { orders = "effects.bgp_iron_orders", hunt = "effects.bgp_hunting_hour" })
    {
        local effect = _skills.getSkillByID(id);
        if (effect != null) add(field, effect.m.AppliedRound + 1);
    }
    local approach = _skills.getSkillByID("perk.rf_formidable_approach");
    if (approach != null && approach.m.Enemies.len() != 0)
    {
        local ids = "";
        foreach (id in approach.m.Enemies) ids += (ids == "" ? "" : ",") + id;
        add("appr", "[" + ids + "]");
    }
    local pattern = _skills.getSkillByID("perk.rf_pattern_recognition");
    if (pattern != null && pattern.m.Opponents.len() != 0)
    {
        local pairs = "";
        foreach (id, count in pattern.m.Opponents) pairs += (pairs == "" ? "" : ",") + "[" + id + "," + count + "]";
        add("patt", "[" + pairs + "]");
    }
    return out == "" ? "" : ",\"drv\":{" + out + "}";
};

F.talentsJson <- function( _actor )
{
    local skills = _actor.getSkills(), keys = "", out = "";
    local weapon = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
    local know = @(_key) keys += (keys == "" ? "" : ",") + "\"" + _key + "\"";
    foreach (sk in skills.m.Skills)
    {
        if (sk.isGarbage() || !(sk.getID() in this.TalentKeys))
            continue;
        local key = this.TalentKeys[sk.getID()];
        if (!this.talentFits(key, sk, weapon))
            continue;
        know(key);
        out += this.talentStateJson(key, sk);
    }
    local helm = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Head);
    if (helm != null && helm.getID() == "helmet.pale_crusader_eternal_helm")
        know("eternal_helm");
    if (_actor.ClassName == "pale_crusader_boss_grandmaster" || _actor.ClassName == "pale_crusader_boss_cardinal")
        know("pillar");
    // 防腐秘仪；烟熏（冷焰、火免）只含已写进面板的部分
    local rite = skills.getSkillByID("effects.pale_embalm_rite");
    if (rite != null)
        foreach (key in ["armor", "poison", "infuse"])
            if (rite.hasRite(key)) know("rite_" + key);
    if (skills.hasSkill("effects.pale_battle_boons") && ::PaleSovereign.isActive() && ::PaleSovereign.ambitionDone("avenge_sanctum"))
        know("sanctum_avenger");
    local inscription = skills.getSkillByID("effects.pale_inscription");
    if (inscription != null)
    {
        foreach (key in ["dread", "resonance", "edge"])
            if (inscription.has(key)) know("insc_" + key);
        out += ",\"insc\":[" + inscription.m.Rage + "," + ::Math.max(0, inscription.m.ResonanceRound) + "]";
    }
    foreach (field, id in { penS = "effects.pale_crusader_penitent_stack", hateS = "effects.bgp_shared_hatred", fevrS = "effects.bgp_hunting_fever" })
    {
        local effect = skills.getSkillByID(id);
        if (effect != null && effect.m.Stacks > 0) out += ",\"" + field + "\":" + effect.m.Stacks;
    }
    out += this.driveJson(skills);
    if (keys != "")
        out += ",\"tal\":[" + keys + "]";
    // The holy frenzy ends with the holder's next turn, the oathtaker's one not before the round after its start.
    local oath = skills.getSkillByID("effects.bgp_undying_frenzy");
    if (oath != null || skills.hasSkill("effects.pale_crusader_undying_frenzy"))
        out += ",\"frenzyR\":" + (oath != null ? oath.m.AppliedRound + 1 : 1);
    local turns = "", any = false;
    foreach (id in ["grave_blade_status", "bone_break_status", "stench_status", "hex_domain", "chant", "daunted"])
    {
        local effect = skills.getSkillByID("effects.pale_" + id);
        turns += (turns == "" ? "" : ",") + (effect == null ? 0 : effect.m.Turns);
        any = any || effect != null;
    }
    return any ? out + ",\"talT\":[" + turns + "]" : out;
};

// Champion soul traits, crusader auras, headless riders and desecrated weapons.
F.capturePaleSoulState <- function( _actor, _skills, _state )
{
    local ids = [];
    foreach (sk in _skills.m.Skills)
    {
        if (sk.isGarbage() || sk.getID().find("trait.pale_soul_") != 0) continue;
        local id = sk.m.Species;
        if (id < 1 || id > 35 || ids.find(id) != null) continue;
        ids.push(id);
        if (id == 4 && sk.m.Intercepted) _state.soulUsed <- 1;
        if (id == 18 && sk.m.FirstHitRound > 0) _state.soulHitR <- sk.m.FirstHitRound;
        if (id == 21 && sk.m.DavkulKills > 0) _state.soulKills <- sk.m.DavkulKills;
        if (id == 32 && sk.m.SwarmTriggeredThisBattle) _state.soulSwarmUsed <- 1;
        if (id == 34 && sk.m.StrideRound == ::Time.getRound())
        {
            _state.soulStride <- sk.m.StrideSteps;
            _state.soulStrideRound <- sk.m.StrideRound;
        }
        if (id == 35 && sk.m.FirstKillAPUsed) _state.soulKillAPUsed <- 1;
    }
    if (ids.len() > 0) { ids.sort(); _state.soulIDs <- ids; }
    foreach (row in [["goblin_court_poison","courtP"],["arch_swarm","courtSwarm"],["soul_totem_curse","soulHex"],["soul_eagle_offbalance","soulTalon"],["court_mist","mistTurns"]])
    {
        local e = _skills.getSkillByID("effects.pale_" + row[0]);
        if (e != null) _state[row[1]] <- e.m.Turns;
    }
    local totem = _skills.getSkillByID("effects.pale_soul_shaman_aura");
    if (totem != null && totem.m.Active) _state.soulTotem <- 1;
    local poison = _skills.getSkillByID("effects.pale_wyvern_poison");
    if (poison != null)
    {
        _state.soulVenom <- poison.m.TurnsLeft;
        _state.soulVenomDmg <- poison.m.Damage;
        try { if (poison.m.LastRoundApplied==::Time.getRound()) _state.venomRound <- ::Time.getRound(); } catch (e) {}
    }
    local bats = _skills.getSkillByID("actives.pale_bat_tide");
    if (bats != null) { _state.batsLeft <- bats.m.Uses; _state.batCD <- bats.m.Cooldown; }
    if (_skills.hasSkillOfType(::Const.SkillType.TemporaryInjury)) _state.soulInjured <- 1;
    if (_skills.hasSkill("effects.pale_eagle_marked")) _state.soulMarked <- 1;
    if (_skills.hasSkill("effects.burning") || _skills.hasSkill("effects.pale_burning") || _skills.hasSkill("effects.on_fire")
        || _actor.isPlacedOnMap() && _actor.getTile().Properties.Effect != null && _actor.getTile().Properties.Effect.Type == "fire") _state.soulBurning <- 1;
    local blind = _skills.getSkillByID("effects.pale_blind");
    if (blind != null) _state.blindT <- blind.m.Turns;
    // The receiver effects are listed even when out of range (0): they switch on as units move.
    local cleric = _skills.getSkillByID("effects.pale_soul_cleric_aura");
    if (cleric != null) _state.clericA <- (cleric.m.Active ? 1 : 0);
    local bansheeAura = _skills.getSkillByID("effects.pale_soul_banshee_aura");
    if (bansheeAura != null) _state.bansheeA <- (bansheeAura.m.Active ? 1 : 0);
    local aura = _skills.getSkillByID("effects.pale_crusader_aura_receiver");
    if (aura != null) _state.crusAuraT <- aura.m.ActiveTier;
    local tier3 = _skills.getSkillByID("effects.pale_crusader_aura_t3");
    if (tier3 != null) _state.crusAura3 <- tier3.m.Radius;
    local rage = _skills.getSkillByID("effects.berserker_rage");
    if (rage != null && rage.m.RageStacks > 0) _state.bersR <- rage.m.RageStacks;
    local siphon = _skills.getSkillByID("perk.pale_ud_soul_siphon");
    if (siphon != null && siphon.m.SoulSiphonRound > 0) _state.siphonR <- siphon.m.SoulSiphonRound;
    if (!("PaleSovereign" in ::getroottable()))
        return;
    if (::PaleSovereign.isHeadlessRider(_actor)) _state.headless <- 1;
    if (this.isHeretic(_actor, _skills)) _state.heret <- 1;
    local weapon = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
    if (weapon != null && ::PaleSovereign.isDesecratedItem(weapon)) _state.desecW <- 1;
    if (weapon != null && ::PaleSovereign.isConsecratedItem(weapon)) _state.consW <- 1;
};

F.pickPaleGhostAction <- function( _actor, _info, _failedSkills = null )
{
    local skills = _actor.getSkills();
    if (!skills.hasSkill("racial.pale_ghost") || skills.isBusy() || _actor.getActionPoints() < 4)
        return null;
    local origin = _actor.getTile();
    local targets = [], livingInRange = 0;
    foreach (foe in _info.Enemies)
    {
        local tile = foe.getTile();
        if (tile == null || foe.isHiddenToPlayer() || !tile.IsVisibleForPlayer)
            continue;
        local distance = origin.getDistanceTo(tile);
        if (distance > 4)
            continue;
        local morale = foe.getMoraleState();
        local fearable = morale != ::Const.MoraleState.Ignore && morale != ::Const.MoraleState.Fleeing
            && !foe.getFlags().has("undead");
        if (fearable) ++livingInRange;
        targets.push({ Actor = foe, Tile = tile, Distance = distance, Fearable = fearable });
    }
    local banshee = skills.getSkillByID("actives.pale_banshee_wail");
    if (livingInRange >= 3 && banshee != null && !banshee.isHidden() && banshee.isUsable() && banshee.isAffordable()
        && (_failedSkills == null || !("actives.pale_banshee_wail" in _failedSkills)))
        return { Skill = banshee, Tile = origin };

    local ward = skills.getSkillByID("effects.pale_ghost_ward");
    local best = null, bestScore = 0, destination = null;
    foreach (skillID in ["actives.pale_nether_step", "actives.pale_horrific_wail", "actives.pale_ghost_touch"])
    {
        if (_failedSkills != null && (skillID in _failedSkills))
            continue;
        local skill = skills.getSkillByID(skillID);
        if (skill == null || skill.isHidden() || !skill.isUsable() || !skill.isAffordable())
            continue;
        foreach (target in targets)
        {
            // Use full isUsableOn() instead of bare onVerifyTarget() so range, elevation, and LOS match onExecute().
            if (!skill.isUsableOn(target.Tile, origin))
                continue;
            local foe = target.Actor;
            local score = 0;
            if (skillID == "actives.pale_nether_step" &&
                (target.Distance == 2 || ward == null || ward.m.Charges == 0 || foe.getHitpoints() <= 25))
                score = 105 + (foe.getHitpoints() <= 25 ? 25 : 0) + (this.isRangedRole(foe) ? 10 : 0);
            else if (skillID == "actives.pale_horrific_wail" && target.Fearable)
            {
                local def = foe.getCurrentProperties().getMeleeDefense();
                if (def >= 15 || foe.getActionPointsMax() > 8)
                    score = 90 + ::Math.max(0, ::Math.min(30, def));
            }
            else if (skillID == "actives.pale_ghost_touch")
                score = 80 + (foe.getHitpoints() <= 25 ? 20 : 0);
            if (score > bestScore)
            {
                best = skill;
                bestScore = score;
                destination = target.Tile;
            }
        }
    }
    return best == null ? null : { Skill = best, Tile = destination };
};

F.isPlanBHighThreat <- function( _u )
{
    if (_u == null || ::MSU.isNull(_u)) return false;
    try {
        if (_u.getSkills().hasSkill("racial.champion")) return true;
        local cn = _u.ClassName;
        if (cn == "necromancer" || cn == "rf_banshee" || cn == "ghost" || cn == "executioner"
            || cn == "desert_devil" || cn == "desert_stalker" || cn == "nomad_leader"
            || cn == "rf_zombie_hero" || cn == "rf_zombie_hero_bodyguard" || cn == "unhold"
            || cn == "knight" || cn == "rf_knight_anointed" || cn == "orc_warlord"
            || cn == "orc_berserker" || cn == "barbarian_champion" || cn == "skeleton_priest"
            || cn == "goblin_shaman" || cn == "goblin_overseer" || cn == "swordmaster"
            || cn == "hedge_knight" || cn == "assassin" || cn == "lindwurm" || cn == "schrat")
            return true;
    } catch (e) {}
    return false;
};

F.isPlanBHvtCasterOrSniper <- function( _u )
{
    if (_u == null || ::MSU.isNull(_u)) return false;
    try {
        local cn = _u.ClassName;
        if (cn == "necromancer" || cn == "rf_banshee" || cn == "ghost" || cn == "skeleton_priest"
            || cn == "goblin_shaman" || cn == "goblin_overseer" || cn == "desert_stalker" || cn == "master_archer")
            return true;
        local sk = _u.getSkills();
        if (sk.hasSkill("actives.raise_undead") || sk.hasSkill("actives.horror")
            || sk.hasSkill("actives.miasma") || sk.hasSkill("actives.insect_swarm")
            || sk.hasSkill("actives.root"))
            return true;
    } catch (e) {}
    return false;
};

F.getSwordmasterStance <- function( _uSk )
{
    if (_uSk == null) return 0;
    try {
        local hs = _uSk.getSkillByID("actives.rf_swordmaster_stance_half_swording");
        if (hs != null && hs.m.IsOn) return 1;
    } catch (eSM1) {}
    try {
        local rg = _uSk.getSkillByID("actives.rf_swordmaster_stance_reverse_grip");
        if (rg != null && rg.m.IsOn) return 2;
    } catch (eSM2) {}
    try {
        local mh = _uSk.getSkillByID("actives.rf_swordmaster_stance_meisterhau");
        if (mh != null && mh.m.IsOn) return 3;
    } catch (eSM3) {}
    if (_uSk.hasSkill("effects.rf_swordmaster_stance_half_swording")) return 1;
    if (_uSk.hasSkill("effects.rf_swordmaster_stance_reverse_grip")) return 2;
    if (_uSk.hasSkill("effects.rf_swordmaster_stance_meisterhau")) return 3;
    return 0;
};

// Terrain prices and fixed slot costs do not reveal the actor's fatigue multiplier.
F.planBUsesFatigue <- function( _properties )
{
    return _properties.FatigueEffectMult > 0.0;
};

// Strictly-public live battle state serializer (1:1 schema with `serialize_public_live_json` & `state.rs::from_live_json`).
// Emits a single flat JSON string to avoid CoherentUI C++ nested-table marshaling crashes!
// ZERO Fog-of-War leakage: skips hidden enemies and undiscovered tiles; strictly public counts only.
// Fix upstream Modular Vanilla / Reforged `CharacterProperties.getClone()` upvalue `this` bug:
// calling `local ret = original_getClone();` without `.call(this)` passes `::getroottable()` as `this`,
// cloning the entire global Squirrel root table in 32-bit C++ heap before throwing on missing `.Armor`.
F.installSafeCharacterPropertiesClone <- function()
{
    if (!("Const" in ::getroottable()) || !("CharacterProperties" in ::Const))
        return;
    ::Const.CharacterProperties.getClone = function()
    {
        local ret = clone this;
        foreach (k, v in this)
        {
            if (typeof v == "array")
                ret[k] = clone v;
        }
        return ret;
    };
};
F.installSafeCharacterPropertiesClone();
if ("BGP" in ::getroottable() && "HooksMod" in ::BGP)
{
    ::BGP.HooksMod.queue(">mod_msu, >mod_modular_vanilla, >mod_reforged", function() {
        ::BGP.Autopilot.Frontline.installSafeCharacterPropertiesClone();
    }, ::Hooks.QueueBucket.VeryLate);
}

// Zero-throw shallow + combat-array clone of CharacterProperties for read-only skill modifier probing.
// Skips morale/callback arrays on the per-skill hot path while preventing in-place mutation of live `_cp`.
F.clonePropsForAttackProbe <- function( _cp )
{
    local ret = clone _cp;
    if ("Armor" in _cp && _cp.Armor != null) ret.Armor = clone _cp.Armor;
    if ("ArmorMax" in _cp && _cp.ArmorMax != null) ret.ArmorMax = clone _cp.ArmorMax;
    if ("ArmorMult" in _cp && _cp.ArmorMult != null) ret.ArmorMult = clone _cp.ArmorMult;
    if ("HitChance" in _cp && _cp.HitChance != null) ret.HitChance = clone _cp.HitChance;
    if ("HitChanceMult" in _cp && _cp.HitChanceMult != null) ret.HitChanceMult = clone _cp.HitChanceMult;
    if ("DamageAgainstMult" in _cp && _cp.DamageAgainstMult != null) ret.DamageAgainstMult = clone _cp.DamageAgainstMult;
    if ("DamageReceivedTypeMult" in _cp && _cp.DamageReceivedTypeMult != null) ret.DamageReceivedTypeMult = clone _cp.DamageReceivedTypeMult;
    return ret;
};

// How distance changes the hit chance of a skill, by its own word: a melee skill of range 2 against an adjacent
// target, a ranged skill per tile beyond its minimum range. -128: could not be asked, the engine falls back.
// A rider is asked as if on foot: in the saddle the engine waives the close-range penalty itself.
F.probeDistance <- function( _ask, _actor, _cp )
{
    if (!_ask.isAttack())
        return 0;
    if (_ask.isRanged())
    {
        try
        {
            local shot = this.clonePropsForAttackProbe(_cp);
            _ask.onAnySkillUsed(_ask, null, shot);
            // Darkness is already part of _cp, and the engine counts it on its own.
            return ::Math.max(-100, ::Math.min(100, ::Math.round((shot.HitChanceAdditionalWithEachTile - _cp.HitChanceAdditionalWithEachTile) * shot.HitChanceWithEachTileMult).tointeger()));
        }
        catch (eShot) {}
        return -128;
    }
    if (_ask.getMaxRange() < 2)
        return 0;
    local tile = _actor.getTile(), next = null;
    for (local i = 0; i < 6 && next == null; ++i)
        if (tile.hasNextTile(i))
            next = tile.getNextTile(i);
    if (next == null)
        return -128;
    local dummy = {
        function getTile() { return next; }
        function getID() { return -1; }
        function isAlive() { return true; }
        function isDying() { return false; }
        function isPlacedOnMap() { return true; }
        function isAlliedWith( _other ) { return false; }
        function isArmedWithShield() { return false; }
        function getCurrentProperties() { return _cp; }
        function getSkills() { return _actor.getSkills(); }
        function getItems() { return _actor.getItems(); }
        function getHitpoints() { return 100; }
        function getHitpointsMax() { return 100; }
        function getArmor( _part ) { return 0; }
    };
    local shown = null, ret = -128, mounts = "PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign ? ::PaleSovereign.Mounts : null;
    try { shown = _ask.m.HitChanceBonus; } catch (eShown) {}
    if (mounts != null)
        mounts.IsAskedOnFoot = true;
    try
    {
        local far = this.clonePropsForAttackProbe(_cp), near = this.clonePropsForAttackProbe(_cp);
        _ask.onAnySkillUsed(_ask, null, far);
        _ask.onAnySkillUsed(_ask, dummy, near);
        ret = ::Math.max(-100, ::Math.min(100, (near.MeleeSkill - far.MeleeSkill).tointeger()));
    }
    catch (eNear) {}
    if (mounts != null)
        mounts.IsAskedOnFoot = false;
    if (shown != null)
        _ask.m.HitChanceBonus = shown;
    return ret;
};

// A bite that adds its damage only as it strikes (actives.wolf_bite of a riderless wolf): [min, max, armor factor].
// null for whoever carries a roll in the properties or a weapon in the hand.
F.naturalRoll <- function( _unit, _cp )
{
    if (_cp.DamageRegularMax > 1 || _unit.getMainhandItem() != null) return null;
    foreach (skill in _unit.getSkills().m.Skills)
    {
        if (skill.isGarbage() || !skill.isActive() || !skill.isAttack() || skill.isRanged() || skill.isHidden()) continue;
        local p = this.clonePropsForAttackProbe(_cp);
        try { skill.onAnySkillUsed(skill, null, p); }
        catch (e) { continue; }
        if (p.DamageRegularMax > 1) return [p.DamageRegularMin, p.DamageRegularMax, p.DamageArmorMult];
    }
    return null;
};

// Isolated leaf probe for attack skill damage/accuracy/direct-damage modifiers (#70/#88).
// Keeps VM stack frame flat (~26 slots vs 133) and computes exact skill-level `dirPct` without
// turning `pTmp.DamageDirectMult` (1.0) into 100% armor ignore or double-counting Duelist.
// Skill that other perks add to certain attacks only: probeAttackSkillMods asks the attack itself.
F.aimingPerks <- function( _actor, _skills )
{
    local weapon = _actor.isDisarmed() ? null : _actor.getMainhandItem();
    return {
        KnockBack = _skills.hasSkill("perk.rf_line_breaker"),
        Fencing = weapon != null && _actor.isPlayerControlled() && weapon.isItemType(::Const.Items.ItemType.RF_Fencing) && _skills.hasSkill("perk.rf_fencer"),
        Bow = weapon != null && weapon.isWeaponType(::Const.Items.WeaponType.Bow) && _skills.hasSkill("perk.rf_target_practice")
    };
};

F.aimingBonus <- function( _perks, _skill )
{
    switch (_skill.getID())
    {
        case "actives.knock_back": return _perks.KnockBack ? 15 : 0;
        case "actives.lunge":
        case "actives.rf_sword_thrust": return _perks.Fencing ? 10 : 0;
    }
    return _perks.Bow && _skill.isRanged() && _skill.m.IsWeaponSkill ? 10 : 0;
};

F.probeAttackSkillMods <- function( _ask, _asid, _cp, _ahb, _baseAvg, _baseTotM, _baseArmM )
{
    local ahb = _ahb;
    local dmgPct = 100;
    local armPct = 0;
    local dirPct = 0;
    local admg = 1;
    local isRng = _ask.isRanged();
    try {
        local adt = _ask.getDamageType();
        if (adt != null)
        {
            if (adt.contains(::Const.Damage.DamageType.Cutting)) admg = admg | 2;
            if (adt.contains(::Const.Damage.DamageType.Blunt)) admg = admg | 4;
            if (adt.contains(::Const.Damage.DamageType.Piercing)) admg = admg | 8;
        }
    } catch (eDT) {}
    // SDMG_KNOWN with no physical bits is the server's existing nonphysical input.
    // Keep weapon type, costs and accuracy metadata independent of the damage source.
    if ((admg & 14) != 0 && "PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign
        && "bypassesGhostResistance" in ::PaleSovereign.Flight)
    {
        local owner = null;
        if (_asid == "actives.gore" || _asid == "actives.rf_gore_zoc_skill" || _asid == "actives.gore_skill")
            try { owner = _ask.getContainer().getActor(); } catch (noOwner) {}
        if (::PaleSovereign.Flight.bypassesGhostResistance(owner, _asid)) admg = 1;
    }
    try { if (!_ask.isUsingHitchance()) admg = admg | 16; } catch (eUH) {}
    try {
        local awep = _ask.getItem();
        if (awep != null && !::MSU.isNull(awep) && awep.isItemType(::Const.Items.ItemType.Weapon))
        {
            admg = admg | 128;
            if (awep.isWeaponType(::Const.Items.WeaponType.Sword)) admg = admg | 32;
            if (awep.isWeaponType(::Const.Items.WeaponType.Hammer)) admg = admg | 64;
        }
    } catch (eAW) {}
    local baseSkDir = 0.0;
    try { baseSkDir = _ask.m.DirectDamageMult; } catch (eBSD) {}
    // #70: Snapshot mutable fields before `onAnySkillUsed` so live skills (e.g. rf_vampire_bite) are NEVER mutated!
    local prevHCB = null; local hasPrevHCB = false;
    local prevAPC = null; local hasPrevAPC = false;
    local prevFC = null; local hasPrevFC = false;
    local prevFCM = null; local hasPrevFCM = false;
    try { prevHCB = _ask.m.HitChanceBonus; hasPrevHCB = true; } catch (eSH1) {}
    try { prevAPC = _ask.m.ActionPointCost; hasPrevAPC = true; } catch (eSH2) {}
    try { prevFC = _ask.m.FatigueCost; hasPrevFC = true; } catch (eSH3) {}
    try { prevFCM = _ask.m.FatigueCostMult; hasPrevFCM = true; } catch (eSH4) {}
    try {
        local pTmp = this.clonePropsForAttackProbe(_cp);
        _ask.onAnySkillUsed(_ask, null, pTmp);
        // A weapon in the other hand strikes with its own numbers, by this perk's word.
        local held = _ask.getItem();
        if (held != null && held.getCurrentSlotType() == ::Const.ItemSlot.Offhand)
        {
            local pair = _ask.getContainer().getSkillByID("perk.bp_aug.two_weapon_fighter");
            if (pair != null) pair.onAnySkillUsed(_ask, null, pTmp);
        }
        local skDelta = isRng
            ? (pTmp.RangedSkill - _cp.RangedSkill).tointeger()
            : (pTmp.MeleeSkill - _cp.MeleeSkill).tointeger();
        // Skills that rewrite HitChanceBonus here (strike) may still show the value of their last, adjacent target, or
        // take from it at every asking (the mancatcher's strike). It is for the tooltip only, the blow has skDelta.
        if (hasPrevHCB && (_ask.m.HitChanceBonus != prevHCB || _ask.m.HitChanceBonus != _ahb))
            ahb = skDelta;
        if (skDelta != 0 && skDelta != ahb)
            ahb = ::Math.max(-50, ::Math.min(50, ahb + skDelta));
        local curTotM = pTmp.DamageRegularMult * pTmp.DamageTotalMult;
        local pDMin = pTmp.DamageRegularMin;
        local pDMax = pTmp.DamageRegularMax;
        // #88: Strip flat +20..+20 bonus on skills where Rust combat explicitly adds `base_roll += 20.0`.
        if (_asid == "actives.rf_great_cleave" || _asid == "actives.overhead_strike" || _asid == "actives.smite")
        {
            pDMin = ::Math.max(1, pDMin - 20);
            pDMax = ::Math.max(1, pDMax - 20);
        }
        local curAvg = 0.5 * (pDMin + pDMax) * curTotM;
        local dP = ::Math.round(100.0 * (curAvg > 0.5 ? (curAvg / _baseAvg) : (curTotM / _baseTotM))).tointeger();
        if (dP > 0 && dP <= 255) dmgPct = dP;
        // The engine puts dmgPct on both kinds of damage; DamageRegularMult (aimed shot) leaves the armor's share alone.
        local regular = pTmp.DamageRegularMult > 0.01 ? _cp.DamageRegularMult / pTmp.DamageRegularMult : 1.0;
        local aP = ::Math.round(100.0 * regular * pTmp.DamageArmorMult / _baseArmM).tointeger();
        if (aP > 0 && aP != 100 && aP <= 255) armPct = aP;
        local baseDirMult = ::Math.maxf(0.01, _cp.DamageDirectMult);
        local baseDirAdd = _cp.DamageDirectAdd + (isRng ? _cp.DamageDirectRangedAdd : _cp.DamageDirectMeleeAdd);
        local curDirAdd = pTmp.DamageDirectAdd + (isRng ? pTmp.DamageDirectRangedAdd : pTmp.DamageDirectMeleeAdd);
        local skDirAddDelta = curDirAdd - baseDirAdd;
        local skDirMultRatio = pTmp.DamageDirectMult / baseDirMult;
        local effSkDir = ::Math.minf(1.0, ::Math.maxf(0.0, (baseSkDir + skDirAddDelta) * skDirMultRatio));
        local drP = ::Math.round(100.0 * effSkDir).tointeger();
        if (drP > 0 && drP <= 255) dirPct = drP;
    } catch (eSkM) {
        local dmFallback = ::Math.round(baseSkDir * 100.0).tointeger();
        if (dmFallback > 0 && dmFallback <= 255) dirPct = dmFallback;
    }
    if (hasPrevHCB) { try { _ask.m.HitChanceBonus = prevHCB; } catch (eRH1) {} }
    if (hasPrevAPC) { try { _ask.m.ActionPointCost = prevAPC; } catch (eRH2) {} }
    if (hasPrevFC) { try { _ask.m.FatigueCost = prevFC; } catch (eRH3) {} }
    if (hasPrevFCM) { try { _ask.m.FatigueCostMult = prevFCM; } catch (eRH4) {} }
    return { ahb = ahb, dmgPct = dmgPct, armPct = armPct, dirPct = dirPct, admg = admg };
};
