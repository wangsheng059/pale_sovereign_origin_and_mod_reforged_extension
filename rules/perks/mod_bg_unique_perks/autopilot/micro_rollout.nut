// =================================================================================================
// Gen 61 Dual-Mode Multi-Step / Cross-Turn Rollout Engine (Plan A Built-In + Plan B Coprocessor)
// - Plan A (100% built into zz_local_rules.zip Squirrel, active for all players out-of-the-box):
//   Bellman-clean continuation micro-rollout (gamma = 0.52, Step-0 pure state transition, soft-kill
//   survival discounting, disc < 0.002 cutoff ~10 plies in < 0.6 ms, mean-centered across Top-K).
// - Plan B (Optional local Python/Numba HTTP coprocessor `tools/headless_bb/rollout_server.py` on
//   127.0.0.1:18765 via CoherentUI `rollout_bridge.js`): auto-detected on TacticalScreen show;
//   zero-latency fallback to Plan A whenever offline!
// =================================================================================================
local A = ::BGP.Autopilot;
local F = A.Frontline;

F.Rollout <- {
    Gamma = 0.52,
    ServerOnline = false,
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
        local hasBuff = _actor.isPlayerControlled() && skills.hasSkill("effects.pale_follower_buffs");
        if (hasBuff && S.isGhostFamily(_actor) && S.followerRank("banshee") >= 2) followers = followers | 1;
        if (hasBuff && S.isZombieFamily(_actor))
        {
            if (S.followerRank("embalmer") >= 2) followers = followers | 2;
        }
        if (hasBuff && S.isSkeletonFamily(_actor) && S.followerRank("wight_captain") >= 2) followers = followers | 8;
        if (hasBuff && S.followerRank("blood_steward") >= 2) followers = followers | 16;
        if (followers != 0) state.flwFlags <- followers;
    }
    return state;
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

// Isolated leaf probe for attack skill damage/accuracy/direct-damage modifiers (#70/#88).
// Keeps VM stack frame flat (~26 slots vs 133) and computes exact skill-level `dirPct` without
// turning `pTmp.DamageDirectMult` (1.0) into 100% armor ignore or double-counting Duelist.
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
        local skDelta = isRng
            ? (pTmp.RangedSkill - _cp.RangedSkill).tointeger()
            : (pTmp.MeleeSkill - _cp.MeleeSkill).tointeger();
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
        local aP = ::Math.round(100.0 * pTmp.DamageArmorMult / _baseArmM).tointeger();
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

F.serializeActorCoreJson <- function( _ctx )
{
    local u = _ctx.u, ut = _ctx.ut, tx = _ctx.tx, ty = _ctx.ty, isAlly = _ctx.isAlly;
    local uSk = _ctx.uSk, uFlags = _ctx.uFlags, cp = _ctx.cp;
    local _actor = _ctx.actor, _agent = _ctx.agent, rootID = _ctx.rootID, visIds = _ctx.visIds;
    local mh = u.getMainhandItem();
    local is2H = (mh != null && mh.isItemType(::Const.Items.ItemType.TwoHanded));
    local isRng = u.isArmedWithRangedWeapon();
    local priSk = this.primaryRolloutSkill(u);
    local cascade = priSk != null && priSk.getID() == "actives.cascade";
    local priAP = priSk != null ? priSk.getActionPointCost().tointeger() : (is2H ? 6 : 4);
    if (priAP <= 0) priAP = is2H ? 6 : 4;
    local priMaxR = priSk != null ? ::Math.max(1, priSk.getMaxRange()) : (isRng ? 6 : 1);
    local dMin = 25, dMax = 45;
    try {
        dMin = cp.DamageRegularMin.tointeger();
        dMax = cp.DamageRegularMax.tointeger();
    } catch (eD) {}
    if (dMax <= 1 && mh != null)
    {
        try { dMin = mh.getRegularDamage(); dMax = mh.getRegularDamageMax(); } catch (eD2) {}
    }

    local priFat = priSk != null ? priSk.getFatigueCost().tointeger() : 10;
    local priHitB = 0;
    try { if (priSk != null && "HitChanceBonus" in priSk.m) priHitB = priSk.m.HitChanceBonus.tointeger(); } catch (ePHB) {}
    local armM = 1.0, dirM = 0.30;
    if (mh != null)
    {
        try { armM = mh.m.ArmorDamageMult; } catch (eAM) { try { armM = mh.getArmorDamageMult(); } catch (eAM2) {} }
        try { dirM = mh.m.DirectDamageMult; } catch (eDM) {}
    }
    local s = "{\"id\":" + u.getID()
        + ",\"side\":" + (isAlly ? 0 : 1)
        + ",\"x\":" + tx
        + ",\"y\":" + ty
        + ",\"hp\":" + u.getHitpoints().tointeger()
        + ",\"hpMax\":" + u.getHitpointsMax().tointeger()
        + ",\"bArm\":" + u.getArmor(::Const.BodyPart.Body).tointeger()
        + ",\"bArmMax\":" + u.getArmorMax(::Const.BodyPart.Body).tointeger()
        + ",\"hArm\":" + u.getArmor(::Const.BodyPart.Head).tointeger()
        + ",\"hArmMax\":" + u.getArmorMax(::Const.BodyPart.Head).tointeger()
        + ",\"fat\":" + u.getFatigue().tointeger()
        + ",\"fatMax\":" + u.getFatigueMax().tointeger()
        + ",\"ap\":" + u.getActionPoints().tointeger()
        + ",\"msk\":" + cp.getMeleeSkill().tointeger()
        + ",\"rsk\":" + cp.getRangedSkill().tointeger()
        + ",\"mdef\":" + cp.getMeleeDefense().tointeger()
        + ",\"rdef\":" + cp.getRangedDefense().tointeger()
        + ",\"init\":" + u.getInitiative().tointeger()
        + ",\"dMin\":" + dMin
        + ",\"dMax\":" + dMax
        + ",\"armM\":" + (::Math.round(armM * 100.0) / 100.0)
        + ",\"dirM\":" + (::Math.round(dirM * 100.0) / 100.0)
        + ",\"mor\":" + u.getMoraleState().tointeger()
        + ",\"pAp\":" + priAP
        + ",\"pFat\":" + priFat
        + ",\"pHitB\":" + priHitB
        + ",\"pMaxR\":" + priMaxR;
    local apM = u.getActionPointsMax().tointeger();
    s += ",\"apMax\":" + apM;
    // Gen 88 (U1): Omit `baseApMax` because `cp.ActionPoints` already includes live poison/buff/debuff
    // deltas while `getBaseProperties().ActionPoints` omits equipment/injury modifiers; Rust unbakes dynamic deltas from `apMax`.
    try {
        local brv = cp.getBravery().tointeger();
        s += ",\"brav\":" + brv;
        local vis = cp.getVision().tointeger();
        s += ",\"vis\":" + vis;
        local rch = cp.getReach().tointeger();
        s += ",\"reach\":" + rch;
        local brch = u.getBaseProperties().Reach.tointeger();
        if (brch != 2) s += ",\"bReach\":" + brch;
        local frec = cp.getFatigueRecoveryRate().tointeger();
        s += ",\"fatRec\":" + frec;
        local bfrec = cp.FatigueRecoveryRate.tointeger();
        s += ",\"baseFatRec\":" + bfrec;
    } catch (eBV) {}
    if (mh == null) s += ",\"noWep\":true";
    try { if (u.isDisarmed() || u.getSkills().hasSkill("effects.disarmed")) s += ",\"isDis\":true"; } catch (eDis) {}
    try {
        if (mh != null)
        {
            local amx = mh.getAmmoMax().tointeger();
            if (amx > 0) s += ",\"ammoMax\":" + amx;
        }
    } catch (eAMX) {}
    // Gen 87: Non-default surround bonus (SurroundedBonus * SurroundedBonusMult) & SurroundedDefense
    try {
        local sbMult = 1.0;
        try { sbMult = cp.SurroundedBonusMult; } catch (eSBM) {}
        local sbVal = ::Math.round(cp.SurroundedBonus * sbMult * 100.0) / 100.0;
        if (::Math.abs(sbVal - 5.0) > 0.01) s += ",\"surrB\":" + sbVal;
    } catch (eSB) {}
    try {
        local sdVal = ::Math.round(cp.SurroundedDefense * 100.0) / 100.0;
        if (::Math.abs(sdVal) > 0.01) s += ",\"surrD\":" + sdVal;
    } catch (eSD) {}
    try {
        local hcVal = 25;
        try { hcVal = cp.getHitchance(::Const.BodyPart.Head).tointeger(); } catch (eHC1) { try { hcVal = cp.HitChance[::Const.BodyPart.Head].tointeger(); } catch (eHC2) {} }
        if (hcVal != 25) s += ",\"headC\":" + hcVal;
    } catch (eHC0) {}
    if (u.isWaitActionSpent()) s += ",\"ws\":1";
    if (u.isTurnStarted()) s += ",\"turnStarted\":1";
    if (u.isTurnDone()) s += ",\"turnDone\":1";
    // Gen 87 Pillar 1: Exact turn tiles moved (`tm`) and per-actor terrain movement costs (`mvC`: [fAp,fFat,rAp,rFat,sAp,sFat])
    try {
        local tmVal = 0;
        local vaSkM = uSk.getSkillByID("perk.rf_vigorous_assault");
        if (vaSkM != null)
        {
            try { s += ",\"vaTiles\":" + ::Math.max(0, vaSkM.m.NumTilesMoved.tointeger()); } catch (ignoredVa) {}
            try { if (vaSkM.m.NumTilesMoved > tmVal) tmVal = vaSkM.m.NumTilesMoved.tointeger(); } catch (eTM1) {}
        }
        local spSkM = uSk.getSkillByID("perk.mastery.spear");
        if (spSkM != null)
        {
            try { if (spSkM.m.TilesMoved > tmVal) tmVal = spSkM.m.TilesMoved.tointeger(); } catch (eTM2) {}
        }
        try { if (u.m.TilesMoved > tmVal) tmVal = u.m.TilesMoved.tointeger(); } catch (eTM3) {}
        if (tmVal > 0) s += ",\"tm\":" + tmVal;
    } catch (eTM) {}
    try {
        local apC = u.getActionPointCosts();
        local ftC = u.getFatigueCosts();
        if (apC != null && ftC != null && apC.len() >= 7 && ftC.len() >= 7)
        {
            local fAp = apC[2].tointeger(), fFat = ftC[2].tointeger();
            local rAp = apC[4].tointeger(), rFat = ftC[4].tointeger();
            local sAp = apC[6].tointeger(), sFat = ftC[6].tointeger();
            s += ",\"mvC\":[" + fAp + "," + fFat + "," + rAp + "," + rFat + "," + sAp + "," + sFat + "]";
        }
        // Terrain types sharing AP costs can differ in fatigue (e.g. desert).
        if (apC != null && ftC != null) {
            local tableJson = "";
            for (local i = 0; i < 32 && i < apC.len() && i < ftC.len(); ++i) {
                local pair = "0,0";
                try { pair = "" + apC[i].tointeger() + "," + ftC[i].tointeger(); } catch (ignoredType) {}
                tableJson += (i ? "," : "") + pair;
            }
            s += ",\"mvByType\":[" + tableJson + "]";
        }
        local lFat = 4;
        try { lFat = u.getLevelFatigueCost().tointeger(); } catch (eLF) { lFat = 4; }
        s += ",\"lvlFat\":" + lFat;
    } catch (eMVC) {}
    if (cascade) s += ",\"pCascade\":true";
    local paleCombat = this.capturePaleCombatState(u);
    foreach (key, value in paleCombat)
        s += ",\"" + key + "\":" + value.tointeger();
    try {
        local uFac = u.getFaction().tointeger();
        if (uFac != (isAlly ? 0 : 1)) s += ",\"fac\":" + uFac;
        local uXp = u.getXPValue().tointeger();
        if (uXp != 200) s += ",\"xp\":" + uXp;
    } catch (eFX) {}
    try {
        if (mh != null)
        {
            local wm = 0;
            if (mh.isWeaponType(::Const.Items.WeaponType.Polearm)) wm = wm | 1;
            if (mh.isWeaponType(::Const.Items.WeaponType.Cleaver)) wm = wm | 2;
            if (mh.isWeaponType(::Const.Items.WeaponType.Mace)) wm = wm | 4;
            if (mh.isWeaponType(::Const.Items.WeaponType.Hammer)) wm = wm | 8;
            if (mh.isWeaponType(::Const.Items.WeaponType.Sword)) wm = wm | 16;
            if (mh.isWeaponType(::Const.Items.WeaponType.Spear)) wm = wm | 32;
            if (mh.isWeaponType(::Const.Items.WeaponType.Flail)) wm = wm | 64;
            if (mh.isWeaponType(::Const.Items.WeaponType.Firearm)) wm = wm | 128;
            if (mh.isWeaponType(::Const.Items.WeaponType.Dagger)) wm = wm | 256;
            if (wm != 0) s += ",\"wepM\":" + wm;
            if (mh.isWeaponType(::Const.Items.WeaponType.Axe)) s += ",\"isAxe\":true";
            try {
                local wrm = mh.getRangeMax().tointeger();
                if (wrm > 0) s += ",\"wepRMax\":" + wrm;
            } catch (eWRM) {}
            try {
                local whc = mh.m.ChanceToHitHead.tointeger();
                if (whc != 0) s += ",\"wepHead\":" + whc;
            } catch (eWHC) {}
            try {
                local wda = ::Math.round(mh.m.DirectDamageAdd * 100.0).tointeger();
                if (wda != 0) s += ",\"wepDirAdd\":" + wda;
            } catch (eWDA) {}
            try {
                local wrch = 0;
                try { wrch = mh.getReach().tointeger(); } catch (eWR1) { try { wrch = mh.m.Reach.tointeger(); } catch (eWR2) {} }
                if (wrch > 0) s += ",\"wepReach\":" + wrch;
            } catch (eWRch) {}
        }
    } catch (eWM) {}
    try {
        local rchSk = uSk.getSkillByID("special.rf_reach");
        if (rchSk != null && ("HitEnemies" in rchSk.m) && rchSk.m.HitEnemies.len() > 0)
        {
            local hStr = "";
            foreach (hid in rchSk.m.HitEnemies)
            {
                if (hid in visIds) hStr += (hStr.len() > 0 ? "," : "") + hid;
            }
            if (hStr.len() > 0) s += ",\"hitIds\":[" + hStr + "]";
        }
    } catch (eRH) {}
    try {
        if ("PaleSovereign" in ::getroottable())
        {
            local uScr = ::IO.scriptFilenameByHash(u.ClassNameHash);
            if (::PaleSovereign.soulSpecies(uScr) != 0) s += ",\"isSoulCol\":true";
            if (::PaleSovereign.soulClassOfScript(uScr) != null) s += ",\"isSoulBnd\":true";
        }
    } catch (ePS) {}
    try { if (!u.isPlayerControlled()) s += ",\"nonPC\":true"; } catch (eNPC) {}
    if (is2H) s += ",\"is2H\":true";
    if (isRng)
    {
        s += ",\"isRng\":true";
        try {
            if (mh != null)
            {
                if (mh.isWeaponType(::Const.Items.WeaponType.Crossbow))
                {
                    s += ",\"isXbow\":true";
                    s += ",\"isLoad\":" + (mh.isLoaded() ? "true" : "false");
                }
                else if (mh.isWeaponType(::Const.Items.WeaponType.Firearm) || uSk.hasSkill("actives.fire_handgonne"))
                {
                    s += ",\"isLoad\":" + (mh.isLoaded() ? "true" : "false");
                }
                if (mh.isWeaponType(::Const.Items.WeaponType.Bow)) s += ",\"isBow\":true";
                if (mh.isWeaponType(::Const.Items.WeaponType.Throwing)) s += ",\"isThrow\":true";
                // Serialize real remaining ranged ammo (quiver + bag quivers for Bow/Xbow/Firearm; weapon ammo for Throwing)
                local remAmmo = 10;
                try {
                    if (mh.isWeaponType(::Const.Items.WeaponType.Throwing))
                    {
                        remAmmo = mh.getAmmo().tointeger();
                    }
                    else
                    {
                        local wantAT = -1;
                        if (mh.isWeaponType(::Const.Items.WeaponType.Bow)) wantAT = ::Const.Items.AmmoType.Arrows;
                        else if (mh.isWeaponType(::Const.Items.WeaponType.Crossbow)) wantAT = ::Const.Items.AmmoType.Bolts;
                        else if (mh.isWeaponType(::Const.Items.WeaponType.Firearm)) wantAT = ::Const.Items.AmmoType.Powder;
                        if (wantAT >= 0)
                        {
                            remAmmo = 0;
                            local eqAm = u.getItems().getItemAtSlot(::Const.ItemSlot.Ammo);
                            if (eqAm != null && eqAm.getAmmoType() == wantAT)
                                remAmmo += eqAm.getAmmo().tointeger();
                            foreach (bAm in u.getItems().getAllItemsAtSlot(::Const.ItemSlot.Bag))
                            {
                                if (bAm != null && bAm.isItemType(::Const.Items.ItemType.Ammo) && bAm.getAmmoType() == wantAT)
                                    remAmmo += bAm.getAmmo().tointeger();
                            }
                        }
                    }
                } catch (eAmS) {}
                if (remAmmo < 0) remAmmo = 0;
                if (remAmmo > 60) remAmmo = 60;
                s += ",\"ammo\":" + remAmmo;
            }
        } catch (eWT) {}
    }
    try {
        if (mh != null)
        {
            if (mh.getID().find("fencing_sword") != null || uSk.hasSkill("actives.lunge"))
                s += ",\"isFenc\":true";
            local shDmg = mh.getShieldDamage().tointeger();
            if (shDmg > 0 && shDmg != 24) s += ",\"shDmg\":" + shDmg;
        }
        local ohIt = u.getItems().getItemAtSlot(::Const.ItemSlot.Offhand);
        if (ohIt != null)
        {
            if (ohIt.getID() == "tool.throwing_net" || ohIt.getID() == "tool.reinforced_throwing_net")
                s += ",\"offNet\":true";
            try {
                local ost = ohIt.getStaminaModifier().tointeger();
                s += ",\"offStam\":" + ost;
            } catch (eOSt) {}
        }
        local armWt = 0;
        try {
            local hIt = u.getItems().getItemAtSlot(::Const.ItemSlot.Head);
            if (hIt != null) armWt += ::Math.abs(hIt.getStaminaModifier().tointeger());
        } catch (eAW1) {}
        try {
            local bIt = u.getItems().getItemAtSlot(::Const.ItemSlot.Body);
            if (bIt != null) armWt += ::Math.abs(bIt.getStaminaModifier().tointeger());
        } catch (eAW2) {}
        if (armWt > 0) s += ",\"armWt\":" + armWt;
        local qhSp = uSk.getSkillByID("perk.quick_hands");
        if (qhSp == null) qhSp = uSk.getSkillByID("perk.rf_hybridization");
        if (qhSp != null && qhSp.m.IsSpent) s += ",\"qhs\":1";
    } catch (eFNO) {}
    if (::BGP.hasShield(u))
    {
        s += ",\"hasSh\":true";
        try {
            local shItem = u.getItems().getItemAtSlot(::Const.ItemSlot.Offhand);
            if (shItem != null && shItem.isItemType(::Const.Items.ItemType.Shield))
            {
                local shM = shItem.getMeleeDefense();
                local shR = shItem.getRangedDefense();
                local shC = shItem.getCondition();
                if (shM != 15) s += ",\"shM\":" + shM;
                if (shR != 15) s += ",\"shR\":" + shR;
                if (shC != 32) s += ",\"shC\":" + shC;
            }
        } catch (eSh) {}
    }
    if (uFlags.has("undead")) s += ",\"isUd\":true";
    if (uFlags.has("skeleton") || u.ClassName.find("skeleton") != null) s += ",\"isSkel\":true";
    if (u.ClassName.find("zombie") != null) s += ",\"isZomb\":true";
    if (uFlags.has("pale_lich") || u.ClassName.find("lich") != null) s += ",\"isLich\":true";
    if (uFlags.has("bgp_necro_minion")) s += ",\"isSum\":true";
    if (uFlags.has("beast") || u.ClassName.find("unhold") != null || u.ClassName.find("hyena") != null || u.ClassName.find("spider") != null || u.ClassName.find("direwolf") != null) s += ",\"isBeast\":true";
    try {
        local isFB = false;
        try { isFB = ::BGP.isFriendlyBeast(u); } catch (eFB1) {
            isFB = isAlly && !uFlags.has("undead") && u.getFaction() == ::Const.Faction.PlayerAnimals;
        }
        if (isFB) s += ",\"isFBeast\":true";
    } catch (eFB) {}
    if (uSk.hasSkill("racial.unhold") || u.ClassName.find("unhold") != null) s += ",\"isUnhold\":true";
    if (uSk.hasSkill("actives.web")) s += ",\"canWeb\":true";
    if (uSk.hasSkill("actives.fling_back")) s += ",\"canFling\":true";
    if (uSk.hasSkill("actives.charge")) s += ",\"canChg\":true";
    if (uSk.hasSkill("actives.line_breaker") || uSk.hasSkill("actives.rf_line_breaker") || uSk.hasSkill("actives.rf_swordmaster_push_through")) s += ",\"canLB\":true";
    if (uSk.hasSkill("actives.rf_line_breaker_onslaught")) s += ",\"tempLB\":true";
    if (uSk.hasSkill("actives.warcry"))
    {
        s += ",\"canWC\":true";
        try {
            local wcSk = uSk.getSkillByID("actives.warcry");
            if (wcSk != null && !wcSk.isUsable()) s += ",\"wcUsed\":true";
        } catch (eWC) {}
    }
    try {
        if (mh != null)
        {
            local mhid = mh.getID();
            if ((mhid.find("banner") != null || mhid.find("standard") != null) && mhid.find("pale_battle_standard") == null)
                s += ",\"hasBan\":true";
        }
    } catch (eBn) {}
    try {
        local ipSk = uSk.getSkillByID("perk.inspiring_presence");
        if (ipSk != null)
        {
            local ipForce = false;
            try { if (ipSk.m.IsForceEnabled) ipForce = true; } catch (eIPF) {}
            s += ",\"inspPres\":" + (ipForce ? 2 : 1);
        }
        local ipBuf = uSk.getSkillByID("effects.rf_inspiring_presence_buff");
        if (ipBuf != null)
        {
            local ipAct = false;
            try { if (ipBuf.m.IsInEffect) ipAct = true; } catch (eIPA) {}
            if (ipAct)
            {
                local ipAp = 3;
                try { ipAp = ipBuf.m.BonusActionPoints.tointeger(); } catch (eIPB) {}
                if (ipAp > 0) s += ",\"inspAp\":" + ipAp;
            }
        }
    } catch (eIP) {}
    if (uSk.hasSkill("actives.horrific_scream")) s += ",\"canScream\":true";
    if (uSk.hasSkill("actives.horror")) s += ",\"canHorror\":true";
    if (uSk.hasSkill("actives.miasma")) s += ",\"canMiasma\":true";
    if (uFlags.has("IsPlayerCharacter")) s += ",\"isAvat\":true";
    if (uSk.hasSkill("perk.lone_wolf"))
    {
        s += ",\"hasLW\":true";
        try {
            local lwSk = uSk.getSkillByID("effects.lone_wolf");
            if (lwSk != null) s += ",\"lwAct\":" + (!lwSk.isHidden() ? "true" : "false");
        } catch (eLW) {}
    }
    if (uSk.hasSkill("effects.indomitable")) s += ",\"isInd\":true";
    if (uSk.hasSkill("effects.spearwall")) s += ",\"isSpw\":true";
    // Gen 87: Dynamic terrain.swamp (-25% MSk/MDef/RDef) root sync & terrain immunity tag
    try {
        local hasSwpEff = uSk.hasSkill("terrain.swamp");
        local onSwpTile = (ut.Type == ::Const.Tactical.TerrainType.Swamp
            || ut.Type == ::Const.Tactical.TerrainType.ShallowWater
            || ut.Type == ::Const.Tactical.TerrainType.DeepWater);
        local isSwpImm = false;
        try { if (!u.m.IsAffectedByTerrain) isSwpImm = true; } catch (eSwI1) {}
        if (onSwpTile && !hasSwpEff) isSwpImm = true;
        if (!isSwpImm && (uSk.hasSkill("racial.ghost") || uSk.hasSkill("racial.pale_ghost")
            || u.ClassName == "ghost" || u.ClassName == "rf_banshee"
            || u.ClassName.find("kraken") != null || u.ClassName.find("alp") != null))
            isSwpImm = true;
        if (hasSwpEff) s += ",\"inSwp\":true";
        else if (onSwpTile) s += ",\"inSwp\":false";
        if (isSwpImm) s += ",\"immSwp\":true";
    } catch (eSwp) {}
    try {
        local rageEff = uSk.getSkillByID("effects.berserker_rage");
        if (rageEff != null)
        {
            local rSt = 1;
            if ("m" in rageEff && "RageStacks" in rageEff.m) rSt = ::Math.max(1, rageEff.m.RageStacks.tointeger());
            else if ("m" in rageEff && "Stacks" in rageEff.m) rSt = ::Math.max(1, rageEff.m.Stacks.tointeger());
            s += ",\"rageSt\":" + rSt;
        }
    } catch (eRg) {}
    if (cp.IsImmuneToStun) s += ",\"immStun\":true";
    if (cp.IsImmuneToKnockBackAndGrab) s += ",\"immKB\":true";
    if (cp.IsImmuneToRoot) s += ",\"immRoot\":true";
    if (cp.IsImmuneToDisarm) s += ",\"immDis\":true";
    if (cp.IsImmuneToDaze) s += ",\"immDaze\":true";
    if (cp.IsImmuneToBleeding) s += ",\"immBleed\":true";
    try { if (cp.IsImmuneToPoison) s += ",\"immPois\":true"; } catch (eIPo) {}
    try { if (cp.IsImmuneToHeadshots) s += ",\"immHead\":true"; } catch (eIHd) {}
    try { if (cp.IsImmuneToFire) s += ",\"immFire\":true"; } catch (eIFi) {}
    try { if (cp.IsImmuneToSurrounding) s += ",\"immSurr\":true"; } catch (eISr) {}
    try { if (!cp.IsAffectedByInjuries) s += ",\"immInj\":true"; } catch (eIIn) {}
    try { if (cp.IsResistantToPhysicalStatuses) s += ",\"physStRes\":true"; } catch (ePSR) {}
    if (uFlags.has("lindwurm") || u.ClassName.find("lindwurm") != null) s += ",\"isLind\":true";
    try {
        local nDur = cp.NegativeStatusEffectDuration.tointeger();
        if (nDur != 0) s += ",\"negDur\":" + nDur;
    } catch (eND) {}
    try {
        local isLegImm = !cp.IsAffectedByInjuries
            || (uFlags.has("undead") && u.m.BaseProperties.FatigueEffectMult == 0.0);
        if (!isLegImm)
        {
            try {
                local legInj = ::Const.Injury.ExcludedInjuries.get(::Const.Injury.ExcludedInjuries.Leg);
                isLegImm = (legInj.filter(@(_, _id) u.m.ExcludedInjuries.find(_id) == null).len() == 0);
            } catch (eILg2) {
                isLegImm = (cp.FatigueEffectMult <= 0.0)
                    || uSk.hasSkill("racial.ghost") || uSk.hasSkill("racial.pale_ghost")
                    || u.ClassName == "ghost" || u.ClassName == "rf_banshee"
                    || u.ClassName.find("serpent") != null || u.ClassName.find("lindwurm") != null
                    || u.ClassName.find("schrat") != null || u.ClassName.find("kraken") != null
                    || u.ClassName.find("alp") != null;
            }
        }
        if (isLegImm) s += ",\"immLeg\":true";
    } catch (eILg) {}
    s += ",\"usesFat\":" + (F.planBUsesFatigue(cp) ? "true" : "false");
    if (this.isCasterRole(u)) s += ",\"isChief\":true";
    if (uSk.hasSkill("racial.ghost") || u.ClassName == "ghost" || u.ClassName == "rf_banshee") s += ",\"isGhost\":true";
    if (uSk.hasSkill("racial.champion"))
    {
        s += ",\"isChamp\":true";
        local chSk = uSk.getSkillByID("racial.champion");
        if (chSk != null && ("IsPaleOathChampion" in chSk.m) && chSk.m.IsPaleOathChampion)
            s += ",\"paleOathChamp\":true";
    }
    if (this.isPlanBHvtCasterOrSniper(u)) s += ",\"isCaster\":true";
    if (this.isPlanBHighThreat(u)) s += ",\"isHvt\":true";
    if (uSk.hasSkill("actives.recover")) s += ",\"canRec\":true";
    if (uSk.hasSkill("actives.indomitable")) s += ",\"canInd\":true";
    if (uSk.hasSkill("actives.adrenaline")) s += ",\"canAdr\":true";
    if (uSk.hasSkill("actives.throw_net")) s += ",\"canNet\":true";
    if (uSk.hasSkill("actives.knock_out") || uSk.hasSkill("actives.strike_down")) s += ",\"canStun\":true";
    if (uSk.hasSkill("actives.disarm")) s += ",\"canDis\":true";
    if (uSk.hasSkill("actives.rotation")) s += ",\"canRot\":true";
    if (uSk.hasSkill("actives.footwork")) s += ",\"canFw\":true";
    if (uSk.hasSkill("actives.spearwall")) s += ",\"canSpw\":true";
    if (uSk.hasSkill("actives.shatter") || uSk.hasSkill("actives.swing") || uSk.hasSkill("actives.rf_cleaving_swing") || uSk.hasSkill("actives.split") || uSk.hasSkill("actives.sweep") || uSk.hasSkill("actives.thresh")) s += ",\"canAoe\":true";
    if (uSk.hasSkill("actives.split") || uSk.hasSkill("actives.rf_cleaving_split") || uSk.hasSkill("actives.split_axe") || uSk.hasSkill("actives.ignite_firelance")) s += ",\"canSplit\":true";
    if (uSk.hasSkill("actives.thresh") || uSk.hasSkill("actives.round_swing")) s += ",\"canThresh\":true";
    if (uSk.hasSkill("actives.reap")) s += ",\"canReap\":true";
    if (uSk.hasSkill("actives.rf_swordmaster_charge")) s += ",\"canJug\":true";
    if (uSk.hasSkill("actives.rf_arrow_to_the_knee")) s += ",\"canKnee\":true";
    if (uSk.hasSkill("actives.rf_cover_ally")) s += ",\"canCov\":true";
    local puncture = uSk.getSkillByID("actives.puncture");
    if (puncture != null && !puncture.isHidden())
        s += ",\"canPuncture\":true,\"puAp\":" + puncture.getActionPointCost()
            + ",\"puFat\":" + puncture.getFatigueCost();
    if (uSk.hasSkill("actives.knock_back") || uSk.hasSkill("actives.repel") || uSk.hasSkill("actives.rf_pummel")) s += ",\"canKB\":true";
    if (uSk.hasSkill("actives.repel")) s += ",\"canRepel\":true";
    if (uSk.hasSkill("actives.rf_pummel")) s += ",\"canPummel\":true";
    if (uSk.hasSkill("actives.hook"))
    {
        s += ",\"canHook\":true";
        try {
            local hkSk = uSk.getSkillByID("actives.hook");
            if (hkSk != null)
                s += ",\"hkAp\":" + hkSk.getActionPointCost().tointeger() + ",\"hkFat\":" + hkSk.getFatigueCost().tointeger();
        } catch (eHk) {}
    }
    if (uSk.hasSkill("actives.rf_shield_bash")) s += ",\"canShBash\":true";
    if (uSk.hasSkill("actives.split_shield")) s += ",\"canSplitSh\":true";
    if (uSk.hasSkill("actives.rf_pocket_sand_skill"))
    {
        s += ",\"canSand\":true";
        try {
            local psSk = uSk.getSkillByID("actives.rf_pocket_sand_skill");
            if (psSk != null) s += ",\"sandU\":" + psSk.getRemainingUses().tointeger();
        } catch (ePSd) {}
    }
    if (uSk.hasSkill("actives.throw_dirt")) s += ",\"canDirt\":true";
    if (uSk.hasSkill("actives.rf_passing_step") || uSk.hasSkill("actives.rf_gain_ground") || uSk.hasSkill("actives.rf_move_under_cover")) s += ",\"canPass\":true";
    if (uSk.hasSkill("actives.rf_hold_steady"))
    {
        s += ",\"canHold\":true";
        try {
            local hsSk = uSk.getSkillByID("actives.rf_hold_steady");
            if (hsSk != null && hsSk.m.IsSpent) s += ",\"holdUsed\":true";
        } catch (eHSU) {}
    }
    try {
        local bzSk = uSk.getSkillByID("actives.rf_blitzkrieg");
        if (bzSk != null && bzSk.m.IsSpent) s += ",\"blitzUsed\":true";
    } catch (eBZU) {}
    try {
        local onSk = uSk.getSkillByID("actives.rf_onslaught");
        if (onSk != null && onSk.m.IsSpent) s += ",\"onsUsed\":true";
    } catch (eONU) {}
    try {
        local psSk1 = uSk.getSkillByID("actives.rf_passing_step");
        if (psSk1 != null)
        {
            if (!psSk1.isHidden() && psSk1.isUsable() && psSk1.isAffordable())
                s += ",\"psRdy\":1";
            local psC = 7;
            try {
                psC = (psSk1.m.RequiredWeaponType == ::Const.Items.WeaponType.Sword ? 1 : 0)
                    | (psSk1.m.RequiredDamageType == ::Const.Damage.DamageType.Cutting ? 2 : 0)
                    | ((psSk1.m.RequiredWeaponType != null && psSk1.m.RequireOffhandFree) ? 4 : 0);
            } catch (ePSC) {}
            if (psC != 7) s += ",\"psCfg\":" + psC;
        }
    } catch (ePR1) {}
    try {
        local mcSk1 = uSk.getSkillByID("actives.rf_move_under_cover");
        if (mcSk1 != null && !mcSk1.isHidden() && mcSk1.isUsable() && mcSk1.isAffordable())
            s += ",\"mcRdy\":1";
    } catch (ePR2) {}
    try {
        local ggSk1 = uSk.getSkillByID("actives.rf_gain_ground");
        if (ggSk1 != null && !ggSk1.isHidden() && ggSk1.isUsable())
        {
            local ggList = null;
            try { ggList = ggSk1.m.ValidTiles; } catch (eGG1) {}
            if (ggList == null) { try { ggList = ggSk1.m.Tiles; } catch (eGG2) {} }
            if (ggList != null && ggList.len() > 0)
            {
                local ggBuf = "";
                local ggCnt = 0;
                foreach (ggt in ggList)
                {
                    if (ggt != null && ggt.IsEmpty)
                    {
                        ggBuf += (ggCnt > 0 ? "," : "") + "[" + ggt.SquareCoords.X + "," + ggt.SquareCoords.Y + "]";
                        if (++ggCnt >= 8) break;
                    }
                }
                if (ggCnt > 0) s += ",\"ggTiles\":[" + ggBuf + "]";
            }
        }
    } catch (ePR3) {}
    if (uSk.hasSkill("actives.hex")) s += ",\"canHex\":true";
    if (uSk.hasSkill("actives.charm")) s += ",\"canCharm\":true";
    if (uSk.hasSkill("actives.gruesome_feast")) s += ",\"canFeast\":true";
    if (uSk.hasSkill("actives.swallow_whole")) s += ",\"canSwallow\":true";
    if (uSk.hasSkill("actives.serpent_hook")) s += ",\"canSHook\":true";
    if (uSk.hasSkill("actives.grow_shield")) s += ",\"canGrowSh\":true";
    if (uSk.hasSkill("actives.tail_slam") || uSk.hasSkill("actives.tail_slam_big") || uSk.hasSkill("actives.tail_slam_split") || uSk.hasSkill("actives.tail_slam_zoc")) s += ",\"canTail\":true";
    if (uSk.hasSkill("actives.gruesome_feast") || uSk.hasSkill("actives.swallow_whole") || u.ClassName == "ghoul" || u.ClassName == "ghoul_high")
    {
        local nTier = uSk.hasSkill("actives.swallow_whole") ? 3 : 1;
        try {
            if ("Size" in u.m && u.m.Size != null) nTier = ::Math.max(nTier, ::Math.min(3, u.m.Size.tointeger()));
        } catch (eNT) {}
        s += ",\"nachT\":" + nTier;
    }
    if (uSk.hasSkill("actives.root")) s += ",\"canShRoot\":true";
    if (uSk.hasSkill("actives.insects") || uSk.hasSkill("actives.insect_swarm")) s += ",\"canIns\":true";
    if (uSk.hasSkill("actives.goblin_whip")) s += ",\"canGWhip\":true";
    if (uSk.hasSkill("actives.fire_handgonne")) s += ",\"canHGon\":true";
    if (uSk.hasSkill("actives.fire_mortar")) s += ",\"canMort\":true";
    if (uSk.hasSkill("actives.load_mortar")) s += ",\"canLMort\":true";
    try {
        local pounce = uSk.getSkillByID("actives.pale_rending_pounce");
        if (pounce != null && pounce.m.UsedRound == ::Time.getRound()) s += ",\"pounceSpent\":true";
    } catch (ignoredPounce) {}
    if (uSk.hasSkill("actives.riposte")) s += ",\"canRip\":true";
    try {
        local egSk = uSk.getSkillByID("actives.rf_en_garde_toggle");
        if (egSk != null) {
            try { s += ",\"egReb\":" + (egSk.m.__AdjustRebuke ? "true" : "false"); } catch (ignoredEg) {}
        }
        if (egSk != null && egSk.m.IsOn && egSk.isEnabled())
            s += ",\"hasEnG\":true";
    } catch (eEG) {}
    if (uSk.hasSkill("actives.rally_the_troops")) s += ",\"canRally\":true";
    try {
        local jsSk = uSk.getSkillByID("effects.pale_jade_shell");
        if (jsSk != null && (!("Spent" in jsSk.m) || !jsSk.m.Spent)) s += ",\"hasJShell\":true";
        if (uSk.hasSkill("effects.pale_jade_guard")) s += ",\"hasJGuard\":true";
    } catch (eJS) {}
    if (uSk.hasSkill("actives.spider_bite") || uSk.hasSkill("actives.webknecht_bite")) s += ",\"canPois\":true";
    if (uSk.hasSkill("actives.decapitate")) s += ",\"canDecap\":true";
    if (uSk.hasSkill("actives.rf_take_aim")) s += ",\"canTA\":true";
    if (uSk.hasSkill("actives.aimed_shot")) s += ",\"canAim\":true";
    if (uSk.hasSkill("actives.pale_summon_skeleton"))
    {
        s += ",\"canSumS\":true";
        local remSkAct = 0;
        try {
            local sSkA = uSk.getSkillByID("actives.pale_summon_skeleton");
            if (sSkA != null)
                remSkAct = ::Math.max(0, sSkA.getFreeUses() - sSkA.m.FreeUsed);
        } catch (eFSA) {}
        s += ",\"skFree\":" + remSkAct;
    }
    if (uSk.hasSkill("actives.pale_summon_zombie"))
    {
        s += ",\"canSumZ\":true";
        local remZbAct = 0;
        try {
            local sZbA = uSk.getSkillByID("actives.pale_summon_zombie");
            if (sZbA != null)
                remZbAct = ::Math.max(0, sZbA.getFreeUses() - sZbA.m.FreeUsed);
        } catch (eFZA) {}
        s += ",\"zbFree\":" + remZbAct;
    }
    if (uSk.hasSkill("perk.bgp_necro_summon_mastery")) s += ",\"hasSumM\":true";
    local rSk = uSk.getSkillByID("actives.bgp_necro_raise");
    if (rSk != null && !rSk.isHidden())
    {
        s += ",\"canBgpRaise\":true";
        try {
            s += ",\"rAp\":" + rSk.getActionPointCost().tointeger() + ",\"rFat\":" + rSk.getFatigueCost().tointeger() + ",\"rRng\":" + rSk.getMaxRange().tointeger();
        } catch (eRR) {}
    }
    else
    {
        local rVanSk = uSk.getSkillByID("actives.raise_undead");
        if (rVanSk != null && !rVanSk.isHidden()) s += ",\"canRaise\":true";
    }
    local ceSk0 = uSk.getSkillByID("actives.bgp_corpse_explosion");
    if (ceSk0 != null && !ceSk0.isHidden()) s += ",\"canCE\":true";
    local cuSk0 = uSk.getSkillByID("actives.bgp_necro_curse_of_ages");
    if (cuSk0 != null && !cuSk0.isHidden()) s += ",\"canCurse\":true";
    local weaken = uSk.getSkillByID("actives.pale_weaken");
    if (weaken != null)
    {
        s += ",\"canWeaken\":true,\"wkAp\":" + weaken.getActionPointCost().tointeger()
            + ",\"wkFat\":" + weaken.getFatigueCost().tointeger()
            + ",\"wkRng\":" + weaken.getMaxRange().tointeger();
        if (weaken.m.Scourge) s += ",\"wkAOE\":true";
        if (weaken.m.Used) s += ",\"wkUsed\":true";
    }
    local weakEffect = uSk.getSkillByID("effects.pale_weaken");
    if (weakEffect != null)
        s += ",\"wkTurns\":" + weakEffect.m.Turns + ",\"wkPenalty\":" + weakEffect.m.Penalty;
    local prey = uSk.getSkillByID("effects.pale_prey");
    if (prey != null) s += ",\"preyT\":" + prey.m.Turns;
    if (::Time.getRound() <= 5 && uSk.hasSkill("effects.pale_wight_order")) s += ",\"wightOrder\":true";
    local crusAuraSk = uSk.getSkillByID("effects.pale_crusader_aura_t4");
    if (crusAuraSk != null)
    {
        local crusAuraR = 6;
        try { crusAuraR = ::Math.max(1, ::Math.min(99, crusAuraSk.getEffectiveRadius().tointeger())); } catch (eCrA) {}
        s += ",\"crusAuraR\":" + crusAuraR;
    }
    local isCrusUnit = uSk.hasSkill("racial.pale_crusader_bane_undead");
    if (!isCrusUnit)
    {
        try { if ("PaleSovereign" in ::getroottable()) isCrusUnit = ::PaleSovereign.isCrusaderActor(u); } catch (eCrU) {}
    }
    if (isCrusUnit) s += ",\"isCrus\":true";
    if (uSk.hasSkill("racial.pale_crusader_bane_undead")) s += ",\"crusBane\":true";
    try {
        local bItem = u.getItems().getItemAtSlot(::Const.ItemSlot.Body);
        if (bItem != null && bItem.getID() == "armor.pale_crusader_eternal_plate")
        {
            s += ",\"etPlate\":true";
            if ("LastMitigatedRound" in bItem.m && bItem.m.LastMitigatedRound == ::Time.getRound())
                s += ",\"etPlateUsed\":true";
        }
        local mItem = u.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
        if (uSk.hasSkill("effects.pale_crusader_dawnstar") || (mItem != null && mItem.getID() == "weapon.pale_crusader_dawnstar_sword"))
            s += ",\"dawnstar\":true";
    } catch (eCrItem) {}
    // Emit the actual per-actor status: immunity and previously granted vision matter.
    if (uSk.hasSkill("special.night") && cp.IsAffectedByNight)
    {
        s += ",\"nightAffected\":true";
        try {
            local dayProps = clone cp;
            dayProps.RangedDefense /= 0.7;
            s += ",\"nightDefDelta\":" + (dayProps.getRangedDefense().tointeger() - cp.getRangedDefense().tointeger());
        } catch (eNightDef) {}
    }
    local nvSkill = uSk.getSkillByID("actives.grant_night_vision");
    if (nvSkill != null && nvSkill.m.IsSpent) s += ",\"nvSpent\":true";
    if (u.getID() == rootID && !this.isCasterRole(u))
    {
        // Pass the executor's public assessment, including terrain memory, to the root only.
        try {
            local stepInfo = this.assessBattle(_actor, _agent);
            if (stepInfo != null && stepInfo.HoldingHighGroundDef && !this.isRangedRole(u))
                s += ",\"stepFloor\":" + stepInfo.SquadMinLvl.tointeger();
        } catch (eStepInfo) {}
    }
    local csSk = uSk.getSkillByID("actives.pale_corpse_shot");
    if (csSk != null && !csSk.isHidden())
    {
        s += ",\"canCShot\":true";
        s += ",\"csFat\":" + csSk.getFatigueCost().tointeger();
    }
    local ssSk = uSk.getSkillByID("actives.pale_soul_strike");
    if (ssSk != null && !ssSk.isHidden()) s += ",\"canSStrike\":true";
    local scSk = uSk.getSkillByID("actives.pale_soul_chain");
    if (scSk != null && !scSk.isHidden()) s += ",\"canSChain\":true";
    local sbSk = uSk.getSkillByID("actives.pale_soul_bind");
    if (sbSk != null && !sbSk.isHidden()) s += ",\"canSBind\":true";
    if (uSk.hasSkill("actives.possess_undead"))
    {
        s += ",\"canPoss\":true";
        try {
            local poSk = uSk.getSkillByID("actives.possess_undead");
            if (poSk != null)
                s += ",\"posAp\":" + poSk.getActionPointCost().tointeger() + ",\"posFat\":" + poSk.getFatigueCost().tointeger() + ",\"posRng\":" + poSk.getMaxRange().tointeger();
        } catch (ePo) {}
    }
    if (uSk.hasSkill("actives.bgp_necro_infusion")) s += ",\"canInf\":true";
    if (uSk.hasSkill("actives.bgp_necro_flesh_reforge"))
    {
        s += ",\"canReforge\":true";
        try {
            local rfSk = uSk.getSkillByID("actives.bgp_necro_flesh_reforge");
            if (rfSk != null)
                s += ",\"rfAp\":" + rfSk.getActionPointCost().tointeger() + ",\"rfFat\":" + rfSk.getFatigueCost().tointeger() + ",\"rfRng\":" + rfSk.getMaxRange().tointeger();
        } catch (eRF) {}
    }
    local hasValidUnleash = false;
    try {
        foreach (skP in uSk.m.Skills)
        {
            if (skP == null) continue;
            local pSid = skP.getID();
            if (this.isUnleashPetSkillID(pSid) && this.hasValidUnleashTile(skP, ut))
            {
                hasValidUnleash = true;
                break;
            }
        }
    } catch (eUP) {}
    if (hasValidUnleash)
    {
        s += ",\"canUnlPet\":true";
        if (this.isCasterRole(u))
        {
            local unlLSk = uSk.getSkillByID("actives.unleash_companion");
            if (this.hasValidUnleashTile(unlLSk, ut)) s += ",\"canUnlLich\":true";
        }
        s += this.serializeEquippedPetStats(u, uSk, cp);
    }
    return s;
};

F.serializeActorBagJson <- function( _ctx )
{
    local u = _ctx.u, uSk = _ctx.uSk, cp = _ctx.cp, s = "";
    if (u.ClassName == "ghost" || u.ClassName == "rf_banshee") s += ",\"isGhostCls\":true";
    else if (u.ClassName == "orc_berserker") s += ",\"isBerserker\":true";
    try {
        local bNet = false, bNetLight = false, bWhip = false, bPole = false, bJav = false, bTAxe = false, bDag = false, bHGon = false;
        local bNetCost = null, bDisCost = null;
        local bBombCosts = [null, null, null, null, null, null];
        local uItemsB = u.getItems();
        local curMainS = uItemsB.getItemAtSlot(::Const.ItemSlot.Mainhand);
        local curOffS = uItemsB.getItemAtSlot(::Const.ItemSlot.Offhand);
        local needDropMainS = (curMainS != null && curMainS.getBlockedSlotType() == ::Const.ItemSlot.Offhand);
        local bagCapOkS = (!needDropMainS || curOffS == null || this.emptyBagSlots(uItemsB) > 0);
        local estActApS = this.planBBagActionAP(uSk);
        local hasFreeOffTrS = false;
        try {
            local otS = uSk.getSkillByID("perk.rf_offhand_training");
            if (otS != null && !otS.m.IsSpent) hasFreeOffTrS = true;
        } catch (eOTS) {}
        local fatMultS = 1.0, fatAddS = 0;
        try { fatMultS = cp.FatigueEffectMult.tofloat(); } catch (eFMS) { fatMultS = 1.0; }
        try { fatAddS = cp.FatigueOnSkillUse.tointeger(); } catch (eFAS) { fatAddS = 0; }
        local specThrS = false;
        try { specThrS = (cp.IsSpecializedInThrowing == true); } catch (eSTS) {}
        local usesFatS = this.planBUsesFatigue(cp);
        local function calcBagFinalFat(_baseF, _specMult) {
            if (!usesFatS) return 0;
            local raw = _baseF.tofloat() * _specMult * fatMultS + fatAddS.tofloat();
            local r10 = ::Math.round(raw * 10.0) / 10.0;
            local c = ::Math.ceil(r10).tointeger();
            return c < 0 ? 0 : c;
        }
        local equipBombM = 0;
        local slingBombM = 0;
        local bagBombM = 0;
        local bagBombLightM = 0;
        foreach (bPair in [
            [1, "actives.throw_fire_bomb", "actives.sling_fire_bomb", "actives.rf_sling_fire_bomb"],
            [2, "actives.throw_daze_bomb", "actives.sling_daze_bomb", "actives.rf_sling_daze_bomb"],
            [4, "actives.throw_smoke_bomb", "actives.sling_smoke_bomb", "actives.rf_sling_smoke_bomb"],
            [8, "actives.throw_acid_flask", "actives.sling_acid_flask", "actives.rf_sling_acid_flask"],
            [16, "actives.throw_holy_water", "actives.sling_holy_water", "actives.rf_sling_holy_water"]
        ])
        {
            local bs1 = uSk.getSkillByID(bPair[1]);
            local bs2 = uSk.getSkillByID(bPair[2]);
            local bs3 = uSk.getSkillByID(bPair[3]);
            local hasThrowB = (bs1 != null && !bs1.isHidden() && bs1.isUsable());
            local hasSlingB = ((bs2 != null && !bs2.isHidden() && bs2.isUsable())
                || (bs3 != null && !bs3.isHidden() && bs3.isUsable()));
            if (hasThrowB || hasSlingB)
            {
                equipBombM = equipBombM | bPair[0];
                if (hasSlingB)
                {
                    slingBombM = slingBombM | bPair[0];
                    equipBombM = equipBombM | 32;
                }
            }
        }
        local gcEqSk = uSk.getSkillByID("actives.rf_throw_grave_chill_bomb");
        if (gcEqSk != null && !gcEqSk.isHidden() && gcEqSk.isUsable())
            equipBombM = equipBombM | 128;
        local bagSlotArr = [];
        foreach (bi in u.getItems().getAllItemsAtSlot(::Const.ItemSlot.Bag))
        {
            if (bi == null) continue;
            local bid = bi.getID();
            local biLight = false;
            try { biLight = (bi.getStaminaModifier().tointeger() > -10); } catch (eBiL) {}
            local bSubS = -1;
            if (bid.find("fire_bomb") != null) { bagBombM = bagBombM | 1; if (biLight) bagBombLightM = bagBombLightM | 1; bSubS = 0; }
            else if (bid.find("daze_bomb") != null) { bagBombM = bagBombM | 2; if (biLight) bagBombLightM = bagBombLightM | 2; bSubS = 1; }
            else if (bid.find("smoke_bomb") != null) { bagBombM = bagBombM | 4; if (biLight) bagBombLightM = bagBombLightM | 4; bSubS = 2; }
            else if (bid.find("acid_flask") != null) { bagBombM = bagBombM | 8; if (biLight) bagBombLightM = bagBombLightM | 8; bSubS = 3; }
            else if (bid.find("holy_water") != null) { bagBombM = bagBombM | 16; if (biLight) bagBombLightM = bagBombLightM | 16; bSubS = 4; }
            else if (bid.find("grave_chill_bomb") != null) { bagBombM = bagBombM | 128; if (biLight) bagBombLightM = bagBombLightM | 128; bSubS = 5; }
            if (bSubS >= 0 && bagCapOkS)
            {
                try {
                    local swBS = [];
                    if (needDropMainS) swBS.push(curMainS);
                    if (curOffS != null) swBS.push(curOffS);
                    swBS.push(bi);
                    if (uItemsB.isActionAffordable(swBS))
                    {
                        local swBAp = uItemsB.getActionCost(swBS).tointeger();
                        local skBAp = (hasFreeOffTrS && biLight && !needDropMainS && curOffS == null) ? 0 : estActApS;
                        local skBFat = calcBagFinalFat(20, (bSubS == 5 && specThrS) ? 0.75 : 1.0);
                        local prevBC = bBombCosts[bSubS];
                        if (prevBC == null || (swBAp + skBAp) < (prevBC[0] + prevBC[1])
                            || ((swBAp + skBAp) == (prevBC[0] + prevBC[1]) && skBFat < prevBC[2]))
                        {
                            bBombCosts[bSubS] = [swBAp, skBAp, skBFat];
                        }
                    }
                } catch (eBBC) {}
            }
            local isP = (bid.find("billhook") != null || bid.find("pike") != null || bid.find("pole") != null);
            local isJ = (bid.find("javelin") != null || bid.find("throwing_axe") != null);
            local isD = (bid.find("dagger") != null || bid.find("rondel") != null || bid.find("qatal") != null);
            local isW = (bid.find("whip") != null);
            local isHG = (bid.find("handgonne") != null || bid.find("firelance") != null);
            try { if (!isP && bi.isWeaponType(::Const.Items.WeaponType.Polearm)) isP = true; } catch (eBP1) {}
            try { if (!isJ && bi.isWeaponType(::Const.Items.WeaponType.Throwing)) isJ = true; } catch (eBP2) {}
            try { if (!isD && bi.isWeaponType(::Const.Items.WeaponType.Dagger)) isD = true; } catch (eBP3) {}
            try { if (!isHG && bi.isWeaponType(::Const.Items.WeaponType.Firearm)) isHG = true; } catch (eBP4) {}
            if (bid == "tool.throwing_net" || bid == "tool.reinforced_throwing_net")
            {
                bNet = true;
                if (biLight) bNetLight = true;
                if (bagCapOkS)
                {
                    try {
                        local swNS = [];
                        if (needDropMainS) swNS.push(curMainS);
                        if (curOffS != null) swNS.push(curOffS);
                        swNS.push(bi);
                        if (uItemsB.isActionAffordable(swNS))
                        {
                            local swNAp = uItemsB.getActionCost(swNS).tointeger();
                            local skNAp = (hasFreeOffTrS && biLight && !needDropMainS && curOffS == null) ? 0 : estActApS;
                            local skNFat = calcBagFinalFat(25, specThrS ? 0.75 : 1.0);
                            if (bNetCost == null || (swNAp + skNAp) < (bNetCost[0] + bNetCost[1])
                                || ((swNAp + skNAp) == (bNetCost[0] + bNetCost[1]) && skNFat < bNetCost[2]))
                            {
                                bNetCost = [swNAp, skNAp, skNFat];
                            }
                        }
                    } catch (eBNC) {}
                }
            }
            if (isW)
            {
                bWhip = true;
                try {
                    local needDropOffS = (curOffS != null && bi.getBlockedSlotType() == ::Const.ItemSlot.Offhand);
                    local bagCapWhipOk = (!needDropOffS || curMainS == null || this.emptyBagSlots(uItemsB) > 0);
                    if (bagCapWhipOk)
                    {
                        local swDS = [];
                        if (curMainS != null) swDS.push(curMainS);
                        if (needDropOffS) swDS.push(curOffS);
                        swDS.push(bi);
                        if (uItemsB.isActionAffordable(swDS))
                        {
                            local swWAp = uItemsB.getActionCost(swDS).tointeger();
                            local skWFat = this.planBWhipFatigue(cp, uSk, bi, needDropOffS ? null : curOffS);
                            if (bDisCost == null || (swWAp + estActApS) < (bDisCost[0] + bDisCost[1])
                                || ((swWAp + estActApS) == (bDisCost[0] + bDisCost[1]) && skWFat < bDisCost[2]))
                            {
                                bDisCost = [swWAp, estActApS, skWFat];
                            }
                        }
                    }
                } catch (eBDC) {}
            }
            if (!bPole && isP) bPole = true;
            if (!bJav && isJ) bJav = true;
            if (!bTAxe && bid.find("throwing_axe") != null) bTAxe = true;
            if (!bDag && isD) bDag = true;
            local hgLoaded = false;
            if (isHG)
            {
                try { if (bi.isLoaded()) { bHGon = true; hgLoaded = true; } } catch (eBHL) {}
            }
            // Gen 87 Pillar 1: Capture top-2 real swappable bag weapons (`[kind,ap,fat,rmin,rmax,hitb,dMin,dMax,armPct,dirPct,ammo,bfl]`)
            local bKind = 0;
            if (isHG) bKind = 4;
            else if (isP) bKind = 1;
            else if (isJ) bKind = 2;
            else if (isD) bKind = 3;
            else if (isW) bKind = 5;
            else {
                try { if (bi.isItemType(::Const.Items.ItemType.Weapon)) bKind = 6; } catch (eBW) {}
            }
            if (bKind > 0 && bagSlotArr.len() < 2)
            {
                local bdMin = 30, bdMax = 45, bArmP = 100, bDirP = 30, bAmmo = 0;
                local bIs2H = 0, bIsRng = 0, bAp = 4, bFat = 10, bRMin = 1, bRMax = 1, bHitB = 0;
                try { bdMin = bi.getRegularDamage().tointeger(); } catch (eBD1) { try { bdMin = bi.m.RegularDamage.tointeger(); } catch (eBD1b) {} }
                try { bdMax = bi.getRegularDamageMax().tointeger(); } catch (eBD2) { try { bdMax = bi.m.RegularDamageMax.tointeger(); } catch (eBD2b) {} }
                try { bArmP = ::Math.round(bi.m.ArmorDamageMult * 100.0).tointeger(); } catch (eBA1) { try { bArmP = ::Math.round(bi.getArmorDamageMult() * 100.0).tointeger(); } catch (eBA2) {} }
                try { bDirP = ::Math.round(bi.m.DirectDamageMult * 100.0).tointeger(); } catch (eBDr) {}
                try { bAmmo = bi.getAmmo().tointeger(); } catch (eBAm) {}
                try { if (bi.isItemType(::Const.Items.ItemType.TwoHanded)) bIs2H = 1; } catch (eB2) {}
                try { if (bi.isItemType(::Const.Items.ItemType.RangedWeapon)) bIsRng = 1; } catch (eBR) {}
                if (bKind == 1) { bAp = 5; bFat = 12; bRMin = 1; bRMax = 2; bHitB = 5; bIs2H = 1; }
                else if (bKind == 2) { bAp = 4; bFat = 10; bRMin = 2; bRMax = 4; bIsRng = 1; }
                else if (bKind == 3) { bAp = 4; bFat = 12; bRMin = 1; bRMax = 1; }
                else if (bKind == 4) { bAp = 3; bFat = 4; bRMin = 1; bRMax = 2; bIs2H = 1; bIsRng = 1; }
                else if (bKind == 5) { bAp = 4; bFat = 12; bRMin = 1; bRMax = 3; }
                else if (bIs2H == 1) { bAp = 6; bFat = 15; }
                local bfl = (bIs2H ? 1 : 0) | (bIsRng ? 2 : 0) | (hgLoaded ? 4 : 0) | (bKind == 4 ? 8 : 0);
                bagSlotArr.push("[" + bKind + "," + bAp + "," + bFat + "," + bRMin + "," + bRMax + "," + bHitB + "," + bdMin + "," + bdMax + "," + bArmP + "," + bDirP + "," + bAmmo + "," + bfl + "]");
            }
        }
        local onlyInBagM = bagBombM & (~(equipBombM & 159));
        if (bNet)
        {
            s += ",\"bagNet\":true";
            if (bNetLight) s += ",\"bagNetLight\":true";
            if (bNetCost != null) s += ",\"bagNetC\":[" + bNetCost[0] + "," + bNetCost[1] + "," + bNetCost[2] + "]";
            else s += ",\"bagNetC\":[-2,0,0]";
        }
        if (bWhip)
        {
            s += ",\"bagWhip\":true";
            if (bDisCost != null) s += ",\"bagDisC\":[" + bDisCost[0] + "," + bDisCost[1] + "," + bDisCost[2] + "]";
            else s += ",\"bagDisC\":[-2,0,0]";
            if (u.getID() == _ctx.rootID) {
                local ids = "";
                if (bDisCost != null && !u.isDisarmed() && !uSk.hasSkill("effects.disarmed")
                    && uSk.getSkillByID("actives.disarm") == null
                    && u.getActionPoints() >= bDisCost[0] + bDisCost[1]
                    && (!usesFatS || u.getFatigue() + bDisCost[2] <= u.getFatigueMax()))
                    foreach (target in this.planBDisarmTargets(u.getTile(), cp, _ctx.visActors))
                        ids += (ids.len() ? "," : "") + target.getID();
                s += ",\"bagDisTargets\":[" + ids + "]";
            }
        }
        if (onlyInBagM != 0)
        {
            local bmParts = [];
            local bmBits = [1, 2, 4, 8, 16, 128];
            for (local bsi = 0; bsi < 6; ++bsi)
            {
                if ((onlyInBagM & bmBits[bsi]) != 0 && bBombCosts[bsi] != null)
                {
                    local bc = bBombCosts[bsi];
                    bmParts.push("[" + bsi + "," + bc[0] + "," + bc[1] + "," + bc[2] + "]");
                }
            }
            // Always emit `bagBombCM` whenever `onlyInBagM != 0` (even as `[]`) so Rust distinguishes
            // "currently unswappable bag bomb" from a legacy client omitting quotes.
            local bmBuf = "";
            foreach (bmi, bms in bmParts) bmBuf += (bmi > 0 ? "," : "") + bms;
            s += ",\"bagBombCM\":[" + bmBuf + "]";
        }
        if (bPole) s += ",\"bagPole\":true";
        if (bJav) s += ",\"bagJav\":true";
        if (bTAxe) s += ",\"bagTAxe\":true";
        if (bDag) s += ",\"bagDag\":true";
        if (bHGon) s += ",\"bagHGon\":true";
        local bombM = equipBombM | bagBombM | (onlyInBagM != 0 ? 64 : 0);
        if (bombM != 0) s += ",\"bombs\":" + bombM;
        if (slingBombM != 0) s += ",\"slingBombs\":" + slingBombM;
        if (onlyInBagM != 0) s += ",\"bagBombs\":" + onlyInBagM;
        if (bagBombLightM != 0) s += ",\"bagBombLight\":" + bagBombLightM;
        if (bagSlotArr.len() > 0)
        {
            local bsBuf = "";
            foreach (bi2, bsItem in bagSlotArr) bsBuf += (bi2 > 0 ? "," : "") + bsItem;
            s += ",\"bagSlots\":[" + bsBuf + "]";
        }
    } catch (eBg) {}
    if (uSk.hasSkill("perk.battle_forged")) s += ",\"hasBF\":true";
    if (uSk.hasSkill("perk.nimble"))
    {
        s += ",\"hasNim\":true";
        try {
            local nSk = uSk.getSkillByID("perk.nimble");
            if (nSk != null)
                s += ",\"nimHp\":" + (::Math.round(nSk.getHitpointsDamage() * 1000.0) / 1000.0) + ",\"nimArm\":" + (::Math.round(nSk.getArmorDamage() * 1000.0) / 1000.0);
        } catch (eNim) {}
    }
    return s;
};

F.serializeActorPerksR5Json <- function( _ctx )
{
    local u = _ctx.u, uSk = _ctx.uSk, cp = _ctx.cp, visIds = _ctx.visIds, s = "";
    if (uSk.hasSkill("perk.quick_hands")) s += ",\"hasQH\":true";
    if (uSk.hasSkill("perk.rf_hybridization")) s += ",\"hasHyb\":true";
    try { if (cp.IsSpecializedInCleavers) s += ",\"hasMClv\":true"; } catch (eMClv) {}
    try { if (cp.IsSpecializedInThrowing) s += ",\"hasMThr\":true"; } catch (eMThr) {}
    if (uSk.hasSkill("perk.underdog")) s += ",\"hasUnd\":true";
    if (uSk.hasSkill("perk.rf_poise"))
    {
        s += ",\"hasPoise\":true";
        try {
            local pSk = uSk.getSkillByID("perk.rf_poise");
            if (pSk != null)
                s += ",\"poiHp\":" + (::Math.round(pSk.getHitpointsDamage() * 1000.0) / 1000.0) + ",\"poiArm\":" + (::Math.round(pSk.getArmorDamage() * 1000.0) / 1000.0);
        } catch (ePoi) {}
    }
    if (uSk.hasSkill("perk.rf_vigorous_assault")) s += ",\"hasVA\":true";
    if (uSk.hasSkill("perk.duelist")) s += ",\"hasDuel\":true";
    if (uSk.hasSkill("perk.rf_decisive"))
    {
        s += ",\"hasDec\":true";
        try {
            local decSk = uSk.getSkillByID("perk.rf_decisive");
            if (decSk != null && decSk.m.Stacks > 0)
                s += ",\"decSt\":" + decSk.m.Stacks.tointeger();
        } catch (eDec) {}
    }
    if (uSk.hasSkill("perk.rf_second_wind")) s += ",\"hasSWind\":true";
    if (uSk.hasSkill("perk.berserk"))
    {
        s += ",\"hasBsk\":true";
        try {
            local bsSk = uSk.getSkillByID("perk.berserk");
            if (bsSk != null && bsSk.m.IsSpent) s += ",\"bs\":1";
        } catch (eBskS) {}
    }
    if (uSk.hasSkill("perk.killing_frenzy")) s += ",\"hasKF\":true";
    try {
        local kfEff = uSk.getSkillByID("effects.killing_frenzy");
        if (kfEff != null)
        {
            local kfT = 1;
            try { kfT = ::Math.max(1, kfEff.m.TurnsLeft.tointeger()); } catch (eKFT) {}
            s += ",\"kfT\":" + kfT;
        }
    } catch (eKF) {}
    if (uSk.hasSkill("perk.dodge")) s += ",\"hasDod\":true";
    if (uSk.hasSkill("perk.relentless")) s += ",\"hasRel\":true";
    if (uSk.hasSkill("perk.fearsome")) s += ",\"hasFear\":true";
    if (uSk.hasSkill("perk.rf_menacing")) s += ",\"hasMen\":true";
    if (uSk.hasSkill("perk.bullseye")) s += ",\"hasBull\":true";
    if (uSk.hasSkill("perk.crippling_strikes")) s += ",\"hasCrip\":true";
    if (uSk.hasSkill("perk.coup_de_grace")) s += ",\"hasCdG\":true";
    if (uSk.hasSkill("perk.battle_flow"))
    {
        s += ",\"hasBFlow\":true";
        try {
            local bfSk = uSk.getSkillByID("perk.battle_flow");
            if (bfSk != null && bfSk.m.IsSpent) s += ",\"bfUsed\":true";
        } catch (eBFS) {}
    }
    if (uSk.hasSkill("perk.rf_exude_confidence")) s += ",\"hasExude\":true";
    if (uSk.hasSkill("perk.rf_shield_sergeant")) s += ",\"hasShSgt\":true";
    if (uSk.hasSkill("perk.hold_out")) s += ",\"hasHOut\":true";
    if (uSk.hasSkill("perk.head_hunter"))
    {
        s += ",\"hasHH\":true";
        try {
            local hhSk = uSk.getSkillByID("perk.head_hunter");
            if (hhSk != null && hhSk.m.Stacks > 0) s += ",\"hhSt\":" + hhSk.m.Stacks.tointeger();
        } catch (eHHS) {}
    }
    if (uSk.hasSkill("perk.backstabber")) s += ",\"hasBStab\":true";
    if (uSk.hasSkill("perk.rf_long_reach")) s += ",\"hasLR\":true";
    if (uSk.hasSkill("perk.rf_through_the_ranks")) s += ",\"hasTTR\":true";
    if (uSk.hasSkill("perk.mastery.flail")) s += ",\"hasMFl\":true";
    if (uSk.hasSkill("perk.mastery.spear"))
    {
        s += ",\"hasMSp\":true";
        try {
            local spSk = uSk.getSkillByID("perk.mastery.spear");
            if (spSk != null && spSk.m.IsSpent) s += ",\"spUsed\":true";
        } catch (eSp) {}
    }
    if (uSk.hasSkill("perk.rf_survival_instinct")) s += ",\"hasSI\":true";
    if (uSk.hasSkill("perk.rf_concussive_strikes")) s += ",\"hasConc\":true";
    if (uSk.hasSkill("perk.rf_tempo"))
    {
        s += ",\"hasTmp\":true";
        try {
            local tmpSk = uSk.getSkillByID("perk.rf_tempo");
            if (tmpSk != null)
            {
                try { if (tmpSk.m.Stacks > 0) s += ",\"tmpSt\":" + tmpSk.m.Stacks.tointeger(); } catch (eTm1) {}
                try { if (tmpSk.m.HasCarriedOverInitiative) s += ",\"tmpCarry\":true"; } catch (eTm2) {}
                try { if (tmpSk.m.APBonusThisTurn > 0) s += ",\"tmpApB\":" + tmpSk.m.APBonusThisTurn.tointeger(); } catch (eTm3) {}
                try {
                    local fB = tmpSk.m.FatBonusThisTurn;
                    if (fB < 0.999) s += ",\"tmpFatSt\":" + ::Math.max(0, ::Math.round((1.0 - fB) / 0.05).tointeger());
                } catch (eTm4) {}
            }
        } catch (eTm) {}
    }
    if (uSk.hasSkill("perk.rf_exploit_opening"))
    {
        s += ",\"hasExp\":true";
        try {
            local expSk = uSk.getSkillByID("perk.rf_exploit_opening");
            if (expSk != null)
            {
                local eArr = null;
                try { eArr = expSk.m.Opponents; } catch (eEx1) {}
                if (eArr == null) { try { eArr = expSk.m.Targets; } catch (eEx2) {} }
                if (eArr != null && eArr.len() > 0)
                {
                    local eBuf = "";
                    foreach (eIt in eArr)
                    {
                        local eid = (typeof eIt == "integer") ? eIt : ((eIt != null && !::MSU.isNull(eIt)) ? eIt.getID() : -1);
                        if (typeof eid == "integer" && (eid in visIds))
                            eBuf += (eBuf.len() > 0 ? "," : "") + eid;
                    }
                    if (eBuf.len() > 0) s += ",\"expIds\":[" + eBuf + "]";
                }
            }
        } catch (eExp) {}
    }
    if (uSk.hasSkill("perk.rf_skirmisher")) s += ",\"hasSkr\":true";
    if (uSk.hasSkill("perk.rf_bolster")) s += ",\"hasBls\":true";
    if (uSk.hasSkill("perk.rf_phalanx")) s += ",\"hasPhx\":true";
    if (uSk.hasSkill("perk.rf_rattle"))
    {
        s += ",\"hasRat\":true";
        try {
            local rtSk = uSk.getSkillByID("perk.rf_rattle");
            if (rtSk != null && rtSk.m.RequiredWeaponType == null) s += ",\"ratNoWep\":true";
        } catch (eRatW) {}
    }
    if (uSk.hasSkill("perk.rf_rebuke")) {
        local nativeRebuke = true;
        try { nativeRebuke = uSk.getSkillByID("perk.rf_rebuke").m.IsSerialized != false; } catch (ignoredRebuke) {}
        if (nativeRebuke) s += ",\"hasReb\":true";
    }
    if (uSk.hasSkill("perk.rf_vigilant"))
    {
        s += ",\"hasVig\":true";
        try {
            local vigSk = uSk.getSkillByID("perk.rf_vigilant");
            if (vigSk != null)
            {
                local vb = vigSk.m.CurrBonus.tointeger();
                if (vb > 0) s += ",\"vigAp\":" + vb;
            }
        } catch (eVig) {}
    }
    if (uSk.hasSkill("effects.bgp_frenzy"))
    {
        try {
            local frzEff = uSk.getSkillByID("effects.bgp_frenzy");
            if (frzEff != null)
            {
                try {
                    local frzSt = frzEff.m.Stacks.tointeger();
                    if (frzSt > 0) s += ",\"frzSt\":" + frzSt;
                } catch (eFr0) {}
                try { if (frzEff.m.ApplyNow) s += ",\"frzAp\":2"; } catch (eFr1) {}
                try { if (frzEff.m.PendingAP) s += ",\"frzPendAp\":true"; } catch (eFr2) {}
            }
        } catch (eFrz) {}
    }
    try {
        local uLvl = u.getLevel().tointeger();
        if (uLvl > 1) s += ",\"lvl\":" + uLvl;
    } catch (eLvl) {}
    // The holder's opening tally is fixed. Do not count current weapons after swaps.
    try {
        local fleshOwner = uSk.getSkillByID("perk.bgp_one_flesh");
        if (fleshOwner != null && u.getFaction() == ::Const.Faction.Player)
            s += ",\"cmdOwnerCnt\":" + fleshOwner.getCount().tointeger();
    } catch (eOwnerCnt) {}
    if (uSk.hasSkill("effects.bgp_command_link"))
    {
        try {
            local cmdLk = uSk.getSkillByID("effects.bgp_command_link");
            if (cmdLk != null)
            {
                local cCnt = 0;
                try { cCnt = cmdLk.m.Count.tointeger(); } catch (eCL1) {}
                if (cCnt > 0) s += ",\"cmdCnt\":" + cCnt;
                try { if (cmdLk.m.PainDone) s += ",\"cmdPain\":1"; } catch (eCL2) {}
                try { if (cmdLk.m.SwapSpent) s += ",\"cmdSwapSp\":1"; } catch (eCL3) {}
                try { if (cmdLk.m.ShareUsed) s += ",\"cmdShareU\":1"; } catch (eCL4) {}
            }
            if ("getCultistTier" in ::BGP)
            {
                local cTier = ::BGP.getCultistTier(u).tointeger();
                if (cTier >= 0) s += ",\"cultT\":" + cTier;
            }
        } catch (eCL) {}
    }
    // Gen 88 Round 5.3 (#81): Exact remaining applicable BluntBody (low nibble) / BluntHead (high nibble) injury counts
    try {
        local bbBody = 0, bbHead = 0;
        if (cp.IsAffectedByInjuries)
        {
            local exclInj = null;
            try { exclInj = u.getExcludedInjuries(); } catch (eEx1) { try { exclInj = u.m.ExcludedInjuries; } catch (eEx2) {} }
            foreach (injB in ::Const.Injury.BluntBody)
            {
                if (!uSk.hasSkill(injB.ID) && (exclInj == null || exclInj.find(injB.ID) == null))
                {
                    if (++bbBody >= 15) break;
                }
            }
            foreach (injH in ::Const.Injury.BluntHead)
            {
                if (!uSk.hasSkill(injH.ID) && (exclInj == null || exclInj.find(injH.ID) == null))
                {
                    if (++bbHead >= 15) break;
                }
            }
        }
        s += ",\"bbInj\":" + (bbBody | (bbHead << 4));
    } catch (eBBI) {}
    // Gen 88 Round 6 (#96): Exact remaining applicable CuttingBody (low nibble) / CuttingHead (high nibble) injury counts
    try {
        local cutBody = 0, cutHead = 0;
        if (cp.IsAffectedByInjuries)
        {
            local exclInjC = null;
            try { exclInjC = u.getExcludedInjuries(); } catch (eExC1) { try { exclInjC = u.m.ExcludedInjuries; } catch (eExC2) {} }
            foreach (injCB in ::Const.Injury.CuttingBody)
            {
                if (!uSk.hasSkill(injCB.ID) && (exclInjC == null || exclInjC.find(injCB.ID) == null))
                {
                    if (++cutBody >= 15) break;
                }
            }
            foreach (injCH in ::Const.Injury.CuttingHead)
            {
                if (!uSk.hasSkill(injCH.ID) && (exclInjC == null || exclInjC.find(injCH.ID) == null))
                {
                    if (++cutHead >= 15) break;
                }
            }
        }
        s += ",\"cutInj\":" + (cutBody | (cutHead << 4));
    } catch (eCutI) {}
    if (uSk.hasSkill("perk.rf_unstoppable"))
    {
        s += ",\"hasUnst\":true";
        try {
            local unSk = uSk.getSkillByID("perk.rf_unstoppable");
            if (unSk != null)
            {
                try {
                    local ust = unSk.m.Stacks.tointeger();
                    if (ust > 0) s += ",\"unstSt\":" + ust;
                } catch (eUn1) {}
                try {
                    if (unSk.m.IsGainingStackThisTurn) s += ",\"unstGain\":true";
                } catch (eUn2) {}
            }
        } catch (eUnst) {}
    }
    if (uSk.hasSkill("perk.rf_sweeping_strikes"))
    {
        s += ",\"hasSwp\":true";
        try {
            local swpSk = uSk.getSkillByID("perk.rf_sweeping_strikes");
            if (swpSk != null)
            {
                try { if (swpSk.m.IsInEffect) s += ",\"swpAct\":true"; } catch (eSw1) {}
                try {
                    local sArr = swpSk.m.TargetsAffected;
                    if (sArr != null && sArr.len() > 0)
                    {
                        local sBuf = "";
                        foreach (sIt in sArr)
                        {
                            local sid = (typeof sIt == "integer") ? sIt : ((sIt != null && !::MSU.isNull(sIt)) ? sIt.getID() : -1);
                            if (typeof sid == "integer" && (sid in visIds))
                                sBuf += (sBuf.len() > 0 ? "," : "") + sid;
                        }
                        if (sBuf.len() > 0) s += ",\"swpIds\":[" + sBuf + "]";
                    }
                } catch (eSw2) {}
            }
        } catch (eSwpS) {}
    }
    if (uSk.hasSkill("perk.rf_whirling_death"))
    {
        s += ",\"hasWD\":true";
        try {
            local wdSk = uSk.getSkillByID("perk.rf_whirling_death");
            if (wdSk != null && wdSk.m.Stacks > 0) s += ",\"wdSt\":" + wdSk.m.Stacks.tointeger();
        } catch (eWD) {}
    }
    if (uSk.hasSkill("perk.rf_from_all_sides")) s += ",\"hasFAS\":true";
    try {
        local fasEff = uSk.getSkillByID("effects.rf_from_all_sides");
        if (fasEff != null && fasEff.m.Stacks > 0) s += ",\"fasSt\":" + fasEff.m.Stacks.tointeger();
    } catch (eFAS) {}
    if (uSk.hasSkill("perk.rf_steady_brace"))
    {
        s += ",\"hasSBrc\":true";
        try {
            local sbSk = uSk.getSkillByID("perk.rf_steady_brace");
            if (sbSk != null && !sbSk.m.IsInEffect) s += ",\"sbrcBrk\":true";
        } catch (eSBr) {}
    }
    if (uSk.hasSkill("perk.rf_man_of_steel")) s += ",\"hasMoS\":true";
    if (uSk.hasSkill("perk.rf_follow_up")) s += ",\"hasFUp\":true";
    if (uSk.hasSkill("effects.rf_follow_up"))
    {
        s += ",\"isFUp\":true";
        try {
            local fuEff = uSk.getSkillByID("effects.rf_follow_up");
            if (fuEff != null && fuEff.m.ProcCount > 0) s += ",\"fUpP\":" + fuEff.m.ProcCount.tointeger();
        } catch (eFUp) {}
    }
    if (uSk.hasSkill("perk.rf_angler")) s += ",\"hasAng\":true";
    if (uSk.hasSkill("effects.rf_bearded_blade")) s += ",\"isBBlade\":true";
    if (uSk.hasSkill("effects.rf_take_aim")) s += ",\"isTA\":true";
    if (uSk.hasSkill("effects.rf_rattled")) s += ",\"ratT\":1";
    if (uSk.hasSkill("perk.resilient")) s += ",\"hasRes\":true";
    if (uSk.hasSkill("trait.ailing")) s += ",\"hasAil\":true";
    if (uSk.hasSkill("perk.rf_sanguinary"))
    {
        s += ",\"hasSng\":true";
        try {
            local sngSk = uSk.getSkillByID("perk.rf_sanguinary");
            if (sngSk != null) s += ",\"sngU\":" + ::Math.max(0, sngSk.m.UsesRemaining.tointeger());
        } catch (eSng) {}
    }
    if (uSk.hasSkill("perk.rf_bloodlust"))
    {
        s += ",\"hasBld\":true";
        try {
            local blSk = uSk.getSkillByID("perk.rf_bloodlust");
            if (blSk != null && blSk.m.Stacks > 0) s += ",\"bldSt\":" + blSk.m.Stacks.tointeger();
        } catch (eBld) {}
    }
    // Gen 88 Round 5 (#65-#86, A5): serialize active states & passive perks
    try {
        local bvSk = uSk.getSkillByID("actives.rf_bestial_vigor");
        if (bvSk != null)
        {
            try { if (bvSk.m.IsSpent) s += ",\"bvSpent\":true"; } catch (eBV1) {}
            try { if (bvSk.m.IsBonusActive) s += ",\"bvBonus\":true"; } catch (eBV2) {}
        }
    } catch (eBV0) {}
    try {
        local scEff = uSk.getSkillByID("effects.rf_sanguine_curse");
        if (scEff != null)
        {
            local scT = 2;
            try { scT = ::Math.max(1, scEff.m.TurnsLeft.tointeger()); } catch (eSC1) {}
            s += ",\"sCurseT\":" + scT;
            try {
                if (!u.getFlags().has("undead") || cp.FatigueEffectMult != 0)
                {
                    local preCurseFat = ::Math.max(1, ::Math.floor(cp.Stamina * (cp.StaminaMult / 0.8) + 0.0001).tointeger());
                    s += ",\"sCurseFatMax\":" + preCurseFat;
                }
            } catch (eSC1b) {}
            try {
                local scC = scEff.m.Caster;
                if (scC != null && !::MSU.isNull(scC))
                {
                    local scCid = scC.getID();
                    if (scCid in visIds) s += ",\"sCurseBy\":" + scCid;
                }
            } catch (eSC2) {}
        }
        local scSk = uSk.getSkillByID("actives.rf_sanguine_curse");
        if (scSk != null)
        {
            try {
                local scV = scSk.m.Victim;
                if (scV != null && !::MSU.isNull(scV))
                {
                    local scVid = scV.getID();
                    if (scVid in visIds) s += ",\"sCurseVic\":" + scVid;
                }
            } catch (eSC3) {}
        }
    } catch (eSC0) {}
    try {
        local ggSk = uSk.getSkillByID("perk.bgp_gods_gaze");
        if (ggSk != null)
        {
            s += ",\"hasGG\":true";
            local ggSt = 0;
            try { ggSt = ::Math.max(0, ggSk.m.StunCharges.tointeger()); } catch (eGG1) {}
            if (ggSt > 0) s += ",\"ggStun\":" + ggSt;
        }
    } catch (eGG0) {}
    try {
        local gcEff = uSk.getSkillByID("effects.rf_grave_chill");
        if (gcEff != null)
        {
            local gcT = 2;
            try { gcT = ::Math.max(1, gcEff.m.TurnsLeft.tointeger()); } catch (eGC1) {}
            s += ",\"gChlT\":" + gcT;
        }
    } catch (eGC0) {}
    try {
        local shlEff = uSk.getSkillByID("effects.shellshocked");
        if (shlEff != null)
        {
            local shlT = 3;
            try { shlT = ::Math.max(1, shlEff.m.TurnsLeft.tointeger()); } catch (eSH1) {}
            s += ",\"shlT\":" + shlT;
        }
    } catch (eSH0) {}
    try {
        local tntEff = uSk.getSkillByID("effects.taunted");
        if (tntEff != null)
        {
            local tSrc = null;
            try { tSrc = tntEff.getTauntSource(); } catch (eTN1) {}
            if (tSrc != null && !::MSU.isNull(tSrc))
            {
                s += ",\"isTaunt\":true";
                local tSid = tSrc.getID();
                if (tSid in visIds) s += ",\"tauntBy\":" + tSid;
                try {
                    local tDef = tntEff.getMeleeDefenseModifier().tointeger();
                    if (tDef != 0) s += ",\"tauntDef\":" + ::Math.abs(tDef);
                } catch (eTN2) {}
            }
        }
    } catch (eTN0) {}
    try {
        local duoSk = uSk.getSkillByID("perk.rf_dynamic_duo");
        if (duoSk == null) duoSk = uSk.getSkillByID("effects.rf_dynamic_duo_partner");
        if (duoSk == null)
        {
            try {
                foreach (addSk in uSk.m.SkillsToAdd)
                {
                    if (addSk != null && (addSk.getID() == "perk.rf_dynamic_duo" || addSk.getID() == "effects.rf_dynamic_duo_partner"))
                    {
                        duoSk = addSk;
                        break;
                    }
                }
            } catch (eDDAdd) {}
        }
        if (duoSk != null)
        {
            s += ",\"hasDuo\":true";
            try {
                local dP = null;
                try { dP = duoSk.getPartner(); } catch (eDD1a) {}
                if (dP == null)
                {
                    try {
                        local pSk = duoSk.m.PartnerSkill;
                        if (pSk != null && !::MSU.isNull(pSk) && !::MSU.isNull(pSk.getContainer()))
                            dP = pSk.getContainer().getActor();
                    } catch (eDD1b) {}
                }
                if (dP != null && !::MSU.isNull(dP))
                {
                    local dPid = dP.getID();
                    if (dPid in visIds) s += ",\"duoPid\":" + dPid;
                }
            } catch (eDD1) {}
            try {
                local dAtk = duoSk.m.AttackBonusEnemies;
                if (dAtk != null && dAtk.len() > 0)
                {
                    local daBuf = "";
                    foreach (daIt in dAtk)
                    {
                        local daId = (typeof daIt == "integer") ? daIt : ((daIt != null && !::MSU.isNull(daIt)) ? daIt.getID() : -1);
                        if (typeof daId == "integer" && (daId in visIds)) daBuf += (daBuf.len() > 0 ? "," : "") + daId;
                    }
                    if (daBuf.len() > 0) s += ",\"duoAtkIds\":[" + daBuf + "]";
                }
            } catch (eDD2) {}
            try {
                local dDef = duoSk.m.DefenseBonusEnemies;
                if (dDef != null && dDef.len() > 0)
                {
                    local ddBuf = "";
                    foreach (ddIt in dDef)
                    {
                        local ddId = (typeof ddIt == "integer") ? ddIt : ((ddIt != null && !::MSU.isNull(ddIt)) ? ddIt.getID() : -1);
                        if (typeof ddId == "integer" && (ddId in visIds)) ddBuf += (ddBuf.len() > 0 ? "," : "") + ddId;
                    }
                    if (ddBuf.len() > 0) s += ",\"duoDefIds\":[" + ddBuf + "]";
                }
            } catch (eDD3) {}
        }
        local dShuf = uSk.getSkillByID("actives.rf_dynamic_duo_shuffle");
        if (dShuf != null)
        {
            try { if (dShuf.m.IsSpent) s += ",\"duoSp\":true"; } catch (eDD4) {}
        }
    } catch (eDD0) {}
    local cmbIsActive = false;
    if (uSk.hasSkill("perk.rf_combo"))
    {
        s += ",\"hasCmb\":true";
        try {
            local cmbSk = uSk.getSkillByID("perk.rf_combo");
            if (cmbSk != null && cmbSk.m.IsInEffect) { cmbIsActive = true; s += ",\"cmbAct\":true"; }
        } catch (eCmb) {}
    }
    if (uSk.hasSkill("perk.rf_double_strike"))
    {
        s += ",\"hasDStk\":true";
        try {
            local dsSk = uSk.getSkillByID("perk.rf_double_strike");
            if (dsSk != null && dsSk.m.IsInEffect) s += ",\"dsAct\":true";
        } catch (eDStk) {}
    }
    if (uSk.hasSkill("perk.rf_hip_shooter"))
    {
        s += ",\"hasHip\":true";
        try {
            local hipSk = uSk.getSkillByID("perk.rf_hip_shooter");
            if (hipSk != null && hipSk.m.Count > 0) s += ",\"hipCnt\":" + hipSk.m.Count.tointeger();
        } catch (eHip) {}
    }
    if (uSk.hasSkill("perk.rf_iron_sights")) s += ",\"hasISgt\":true";
    if (uSk.hasSkill("perk.rf_opportunist"))
    {
        s += ",\"hasOpp\":true";
        try {
            local oppSk = uSk.getSkillByID("perk.rf_opportunist");
            if (oppSk != null)
            {
                try { if (oppSk.m.IsPrimed) s += ",\"oppPrm\":true"; } catch (eOp1) {}
                try { s += ",\"oppAtk\":" + ::Math.max(0, oppSk.m.AttacksRemaining.tointeger()); } catch (eOp2) {}
                try { s += ",\"oppTrn\":" + ::Math.max(0, oppSk.m.TurnsRemaining.tointeger()); } catch (eOp3) {}
            }
        } catch (eOp0) {}
    }
    if (uSk.hasSkill("perk.rf_flail_spinner")) s += ",\"hasFlSp\":true";
    if (uSk.hasSkill("perk.rf_dent_armor")) s += ",\"hasDent\":true";
    if (uSk.hasSkill("perk.rf_bear_down")) s += ",\"hasBear\":true";
    if (uSk.hasSkill("perk.rf_bone_breaker"))
    {
        s += ",\"hasBone\":true";
        try {
            local bbSk = uSk.getSkillByID("perk.rf_bone_breaker");
            if (bbSk != null)
            {
                local bbList = null;
                try { bbList = bbSk.m.__TargetsThisTurn; } catch (eBB1) { try { bbList = bbSk.m.TargetsAppliedThisTurn; } catch (eBB2) {} }
                if (bbList != null && bbList.len() > 0)
                {
                    local bbBuf = "";
                    foreach (bbIt in bbList)
                    {
                        local bbId = (typeof bbIt == "integer") ? bbIt : ((bbIt != null && !::MSU.isNull(bbIt)) ? bbIt.getID() : -1);
                        if (typeof bbId == "integer" && (bbId in visIds)) bbBuf += (bbBuf.len() > 0 ? "," : "") + bbId;
                    }
                    if (bbBuf.len() > 0) s += ",\"bbTurnIds\":[" + bbBuf + "]";
                }
            }
        } catch (eBB0) {}
    }
    if (uSk.hasSkill("perk.rf_battle_fervor"))
    {
        s += ",\"hasBFv\":true";
        try {
            local bfvSk = uSk.getSkillByID("perk.rf_battle_fervor");
            if (bfvSk != null)
            {
                try { if (bfvSk.m.Stacks > 0) s += ",\"bfvSt\":" + bfvSk.m.Stacks.tointeger(); } catch (eBF1) {}
                try { if (bfvSk.m.HasAttackedThisTurn) s += ",\"bfvAtk\":true"; } catch (eBF2) {}
            }
        } catch (eBF0) {}
    }
    if (uSk.hasSkill("perk.rf_calculated_strikes")) s += ",\"hasCalc\":true";
    if (uSk.hasSkill("perk.rf_death_dealer")) s += ",\"hasDDeal\":true";
    if (uSk.hasSkill("perk.rf_between_the_ribs")) s += ",\"hasRibs\":true";
    if (uSk.hasSkill("perk.rf_bully")) s += ",\"hasBully\":true";
    _ctx.cmbIsActive = cmbIsActive;
    return s;
};

F.serializeActorPerksR6Json <- function( _ctx )
{
    local u = _ctx.u, uSk = _ctx.uSk, cp = _ctx.cp, ut = _ctx.ut;
    local _actor = _ctx.actor, curRound = _ctx.curRound, visIds = _ctx.visIds, s = "";
    // Gen 88 Round 6 (#89-#97): serialize live perks & dynamic states
    if (uSk.hasSkill("perk.rf_fresh_and_furious"))
    {
        s += ",\"hasFaF\":true";
        try {
            local fafSk = uSk.getSkillByID("perk.rf_fresh_and_furious");
            if (fafSk != null)
            {
                try { if (fafSk.m.IsSpent) s += ",\"fafSp\":1"; } catch (eFaF1) {}
                try { if (fafSk.m.RequiresRecover) s += ",\"fafRec\":1"; } catch (eFaF2) {}
            }
        } catch (eFaF0) {}
    }
    local offTrUnspent = false;
    if (uSk.hasSkill("perk.rf_offhand_training"))
    {
        s += ",\"hasOffTr\":true";
        try {
            local otSk = uSk.getSkillByID("perk.rf_offhand_training");
            if (otSk != null)
            {
                local otSp = false;
                try { otSp = otSk.m.IsSpent; } catch (eOT1) {}
                if (otSp) s += ",\"offTrSp\":1";
                else offTrUnspent = true;
            }
        } catch (eOT0) {}
    }
    if (uSk.hasSkill("effects.rf_trip_artist"))
    {
        s += ",\"hasTrip\":true";
        try {
            local trSk = uSk.getSkillByID("effects.rf_trip_artist");
            if (trSk != null && trSk.m.IsSpent) s += ",\"tripSp\":1";
        } catch (eTr0) {}
    }
    if (uSk.hasSkill("perk.rf_deep_cuts"))
    {
        s += ",\"hasDCut\":true";
        try {
            local dcSk = uSk.getSkillByID("perk.rf_deep_cuts");
            if (dcSk != null)
            {
                local dcTid = dcSk.m.__TargetID;
                if (dcTid != null && typeof dcTid == "integer" && (dcTid in visIds))
                    s += ",\"dCutTgt\":" + dcTid;
            }
        } catch (eDC0) {}
    }
    if (uSk.hasSkill("perk.rf_strength_in_numbers"))
    {
        s += ",\"hasSiN\":true";
        try {
            local sinCnt = ::Tactical.Entities.getAlliedActors(u.getFaction(), ut, 1, true).len();
            s += ",\"sinAdj\":" + sinCnt;
        } catch (eSiN) {}
    }
    if (uSk.hasSkill("perk.rf_retribution"))
    {
        s += ",\"hasRetr\":true";
        try {
            local rtSk2 = uSk.getSkillByID("perk.rf_retribution");
            if (rtSk2 != null && rtSk2.m.Stacks > 0) s += ",\"retrSt\":" + rtSk2.m.Stacks.tointeger();
        } catch (eRetr) {}
    }
    if (uSk.hasSkill("perk.rf_leverage"))
    {
        s += ",\"hasLev\":true";
        try {
            local lvSk = uSk.getSkillByID("perk.rf_leverage");
            if (lvSk != null && lvSk.m.IsForceEnabled) s += ",\"levForce\":true";
        } catch (eLev) {}
    }
    if (uSk.hasSkill("perk.rf_wear_them_down")) s += ",\"hasWtD\":true";
    if (uSk.hasSkill("effects.rf_worn_down")) s += ",\"isWorn\":true";
    if (uSk.hasSkill("perk.rf_mauler"))
    {
        s += ",\"hasMaul\":true";
        try {
            local mlSk = uSk.getSkillByID("perk.rf_mauler");
            if (mlSk != null && mlSk.m.RequiredWeaponType == null) s += ",\"maulAnyW\":true";
        } catch (eMaul) {}
    }
    if (uSk.hasSkill("perk.rf_dismantle"))
    {
        s += ",\"hasDism\":true";
        try {
            local dmSk = uSk.getSkillByID("perk.rf_dismantle");
            if (dmSk != null && dmSk.m.RequiredWeaponType == null) s += ",\"dismAnyW\":true";
        } catch (eDism) {}
    }
    if (uSk.hasSkill("effects.rf_dismantled"))
    {
        try {
            local dmEff = uSk.getSkillByID("effects.rf_dismantled");
            if (dmEff != null)
            {
                local dh = 0, db = 0;
                try { dh = dmEff.m.HeadHitCount.tointeger(); } catch (eDm1) {}
                try { db = dmEff.m.BodyHitCount.tointeger(); } catch (eDm2) {}
                if (dh > 0) s += ",\"dismH\":" + dh;
                if (db > 0) s += ",\"dismB\":" + db;
            }
        } catch (eDmE) {}
    }
    if (uSk.hasSkill("perk.rf_swordmaster_juggernaut")) s += ",\"hasJug\":true";
    if (uSk.hasSkill("perk.bgp_iron_juggernaut"))
    {
        s += ",\"hasIJug\":true";
        try {
            local ijSk = uSk.getSkillByID("perk.bgp_iron_juggernaut");
            if (ijSk != null)
            {
                try {
                    local ijD = ijSk.getChargeDamage().tointeger();
                    if (ijD > 0) s += ",\"ijDmg\":" + ijD;
                } catch (eIJD) {}
                try { if (ijSk.m.IsCharged) s += ",\"ijChg\":true"; } catch (eIJC) {}
            }
        } catch (eIJ) {}
    }
    if (uSk.hasSkill("perk.pale_ud_regenerative")) s += ",\"hasPReg\":true";
    if (uSk.hasSkill("perk.bgp_necro_regeneration")) s += ",\"hasNReg\":true";
    if (uSk.hasSkill("perk.bgp_necro_flesh_of_iron")) s += ",\"hasFoI\":true";
    if (uSk.hasSkill("effects.bgp_necro_minion"))
    {
        s += ",\"isNMin\":true";
        try {
            local minEff = uSk.getSkillByID("effects.bgp_necro_minion");
            if (minEff != null)
            {
                local hasMinReg = false;
                local hasMinAReg = false;
                try { hasMinReg = minEff.m.HasRegen; } catch (eMR0a) {}
                try { hasMinAReg = minEff.m.HasArmorRegen; } catch (eMR0b) {}
                if (hasMinReg)
                {
                    try {
                        local mr = ::BGP.Necro.WillScale.Regen(minEff.getWill()).tointeger();
                        if (mr > 0) s += ",\"minReg\":" + mr;
                    } catch (eMR1) {}
                }
                if (hasMinAReg)
                {
                    try {
                        local mar = ::BGP.Necro.WillScale.IronRegen.tointeger();
                        if (mar > 0) s += ",\"minAReg\":" + mar;
                    } catch (eMR2) {}
                }
                try {
                    local mast = null;
                    try { mast = minEff.getMaster(); } catch (eM1) { try { mast = minEff.m.Master; } catch (eM2) {} }
                    if (mast != null && !::MSU.isNull(mast))
                    {
                        local mid = mast.getID();
                        if (typeof mid == "integer")
                        {
                            s += ",\"masterId\":" + mid;
                            if (mast.isAlive() && mast.getSkills().hasSkill("perk.bgp_necro_fly_swarm"))
                                s += ",\"hasFlyMinion\":true";
                        }
                    }
                } catch (eMF) {}
            }
        } catch (eMin) {}
    }
    if (uSk.hasSkill("perk.pale_ud_soften_blows") || uSk.hasSkill("quirk.soften_blows"))
    {
        s += ",\"hasSoft\":true";
        try {
            local softSk = uSk.getSkillByID("perk.pale_ud_soften_blows");
            if (softSk == null) softSk = uSk.getSkillByID("quirk.soften_blows");
            if (softSk != null && softSk.m.IsUsed) s += ",\"softU\":1";
        } catch (eSoft) {}
    }
    if (uSk.hasSkill("perk.pale_ud_unlife"))
    {
        s += ",\"hasUnl\":true";
        try {
            local ulSk = uSk.getSkillByID("perk.pale_ud_unlife");
            if (ulSk != null && ulSk.m.IsSpent) s += ",\"unlUsed\":true";
        } catch (eUl) {}
    }
    if (uSk.hasSkill("perk.pale_ud_plague")) s += ",\"hasPlg\":true";
    if (uSk.hasSkill("perk.pale_ud_rot_stench")) s += ",\"hasRot\":true";
    if (uSk.hasSkill("perk.pale_ud_soul_siphon")) s += ",\"hasSip\":true";
    if (uSk.hasSkill("perk.bgp_necro_fly_swarm")) s += ",\"hasFly\":true";
    if (uSk.hasSkill("perk.bgp_necro_grandmaster"))
    {
        s += ",\"hasNGM\":true";
        try {
            local ngmSk = uSk.getSkillByID("perk.bgp_necro_grandmaster");
            if (ngmSk != null && ngmSk.m.LastPulseRound == curRound) s += ",\"ngmPulsed\":true";
        } catch (eNGM) {}
    }
    if (uSk.hasSkill("effects.bgp_necro_surge")) s += ",\"hasNSurge\":true";
    if (uSk.hasSkill("perk.pathfinder")) s += ",\"hasPath\":true";
    if (uSk.hasSkill("perk.overwhelm")) s += ",\"hasOvw\":true";
    if (uSk.hasSkill("perk.nine_lives"))
    {
        s += ",\"has9L\":true";
        try {
            local nlSk = uSk.getSkillByID("perk.nine_lives");
            if (nlSk != null && (nlSk.isHidden() || nlSk.m.IsSpent)) s += ",\"nlUsed\":true";
        } catch (e9LU) {}
    }
    if (uSk.hasSkill("effects.nine_lives")) s += ",\"is9LBuff\":true";
    if (uSk.hasSkill("perk.steel_brow")) s += ",\"hasSB\":true";
    if (uSk.hasSkill("perk.bgp_devastating_blow"))
    {
        try {
            local dbSk = uSk.getSkillByID("perk.bgp_devastating_blow");
            if (dbSk != null && dbSk.m.LastUsedRound > 0)
            {
                local cdUntil = dbSk.m.LastUsedRound.tointeger() + dbSk.m.Cooldown.tointeger();
                if (cdUntil >= curRound) s += ",\"devCd\":" + cdUntil;
            }
        } catch (eDBCd) {}
    }
    if (uSk.hasSkill("effects.pale_rot_regen")) s += ",\"isRotReg\":true";
    if (uSk.hasSkill("effects.pale_death_burst"))
    {
        s += ",\"isDBurst\":true";
        try {
            local dbEff = uSk.getSkillByID("effects.pale_death_burst");
            if (dbEff != null && dbEff.m.Used) s += ",\"dbUsed\":true";
        } catch (eDBU) {}
    }
    if (uSk.hasSkill("effects.pale_first_strike")) s += ",\"isFirstS\":true";
    if (uSk.hasSkill("effects.pale_unyielding")) s += ",\"isUny\":true";
    if (uSk.hasSkill("effects.pale_flesh_frenzy")) s += ",\"isFleshF\":true";
    if (uSk.hasSkill("effects.pale_dead_command_status")) s += ",\"isDeadCmd\":true";
    if (uSk.hasSkill("effects.rf_between_the_eyes")) s += ",\"isBtE\":true";
    if (uSk.hasSkill("effects.rf_cheap_trick")) s += ",\"isCT\":true";
    try {
        local ctSk = uSk.getSkillByID("actives.rf_cheap_trick");
        if (ctSk != null && ctSk.m.IsSpent) s += ",\"ctUsed\":true";
    } catch (eCTU) {}
    if (uSk.hasSkill("effects.rf_sprint")) s += ",\"isSpr\":true";
    if (uSk.hasSkill("effects.rf_deep_impact"))
    {
        try {
            local diEff = uSk.getSkillByID("effects.rf_deep_impact");
            local diP = 85;
            if (diEff != null)
            {
                try { diP = ::Math.round(diEff.m.DamageTotalMult * 100.0).tointeger(); } catch (eDI0a) {
                    try { diP = ::Math.round(diEff.m.SkillMult * 100.0).tointeger(); } catch (eDI0b) {
                        try { diP = ::Math.round(diEff.m.DamageMult * 100.0).tointeger(); } catch (eDI1) {
                            try { diP = ::Math.round(diEff.m.Mult * 100.0).tointeger(); } catch (eDI2) {}
                        }
                    }
                }
            }
            s += ",\"diPct\":" + ::Math.max(50, ::Math.min(100, diP));
        } catch (eDI) { s += ",\"isDI\":true"; }
    }
    if (uSk.hasSkill("effects.rf_hooked_shield")) s += ",\"isHookSh\":true";
    try {
        local hkSh = uSk.getSkillByID("actives.rf_hook_shield");
        if (hkSh != null)
        {
            try {
                if (hkSh.m.LastTargetID != null && typeof hkSh.m.LastTargetID == "integer" && (hkSh.m.LastTargetID in visIds))
                    s += ",\"hkLastTgt\":" + hkSh.m.LastTargetID;
            } catch (eHK1) {}
            try {
                if (hkSh.m.IsSpent) s += ",\"hkRefUsed\":true";
            } catch (eHK2a) {
                try { if (hkSh.m.IsAPRefunded || hkSh.m.HasRefundedAP) s += ",\"hkRefUsed\":true"; } catch (eHK2b) {}
            }
        }
    } catch (eHK) {}
    if (uSk.hasSkill("effects.rf_covering_ally") || uSk.hasSkill("effects.rf_cover_ally"))
    {
        s += ",\"isCovAlly\":true";
        try {
            local caEff = uSk.getSkillByID("effects.rf_covering_ally");
            if (caEff == null) caEff = uSk.getSkillByID("effects.rf_cover_ally");
            local caTgt = null;
            if (caEff != null)
            {
                try { caTgt = caEff.m.Ally; } catch (eCA0) { try { caTgt = caEff.m.Target; } catch (eCA1) {} }
            }
            if (caTgt != null && !::MSU.isNull(caTgt))
            {
                local caId = caTgt.getID();
                if (typeof caId == "integer" && (caId in visIds)) s += ",\"covTgt\":" + caId;
            }
        } catch (eCA) {}
    }
    if (uSk.hasSkill("effects.rf_covered_by_ally"))
    {
        s += ",\"isCovBy\":true";
        try {
            local cbEff = uSk.getSkillByID("effects.rf_covered_by_ally");
            local cbProv = null;
            if (cbEff != null)
            {
                try { cbProv = cbEff.m.CoverProvider; } catch (eCB0) {
                    try { cbProv = cbEff.m.Provider; } catch (eCB1) { try { cbProv = cbEff.m.Coverer; } catch (eCB2) {} }
                }
            }
            if (cbProv != null && !::MSU.isNull(cbProv))
            {
                local cbId = cbProv.getID();
                if (typeof cbId == "integer" && (cbId in visIds)) s += ",\"covBy\":" + cbId;
            }
        } catch (eCB) {}
    }
    if (uSk.hasSkill("effects.bgp_feint_guard") || uSk.hasSkill("effects.bgp_guard_stance")) s += ",\"isFGuard\":true";
    if (uSk.hasSkill("effects.bgp_feint_haste"))
    {
        s += ",\"isFHaste\":true";
        try {
            local fhEff = uSk.getSkillByID("effects.bgp_feint_haste");
            if (fhEff != null) s += ",\"fHasteR\":" + fhEff.m.AppliedRound.tointeger();
        } catch (eFH) {}
    }
    if (uSk.hasSkill("effects.rf_onslaught"))
    {
        local onR = 1;
        try {
            local onEff = uSk.getSkillByID("effects.rf_onslaught");
            if (onEff != null) onR = ::Math.max(1, onEff.m.RoundsLeft.tointeger());
        } catch (eOnR) {}
        s += ",\"onsR\":" + onR;
    }
    if (uSk.hasSkill("effects.adrenaline"))
    {
        local adrT = 1;
        try {
            local adEff = uSk.getSkillByID("effects.adrenaline");
            if (adEff != null) adrT = ::Math.max(1, adEff.m.TurnsLeft.tointeger());
        } catch (eAdT) {}
        s += ",\"adrT\":" + adrT;
    }
    if (uSk.hasSkill("effects.hyena_potion") || uSk.hasSkill("effects.rf_hyena_potion") || uSk.hasSkill("effects.hyena_fur_potion")) s += ",\"hasHyenaP\":true";
    if (uSk.hasSkill("trait.bleeder")) s += ",\"hasBleeder\":true";
    if (uSk.hasSkill("perk.rf_status_resistance")) s += ",\"hasStRes\":true";
    if (uSk.hasSkill("effects.net"))
    {
        s += ",\"isNet\":true";
        try {
            local bfSkN = uSk.getSkillByID("actives.break_free");
            if (bfSkN != null && bfSkN.getActionPointCost() >= 6) s += ",\"angNet\":true";
        } catch (eAN) {}
    }
    if (uSk.hasSkill("effects.web")) s += ",\"isWeb\":true";
    if (uSk.hasSkill("effects.rooted") || (cp.IsRooted && !uSk.hasSkill("effects.net") && !uSk.hasSkill("effects.web"))) s += ",\"isRoot\":true";
    if (cp.IsStunned) s += ",\"isStun\":true";
    if (uSk.hasSkill("effects.shieldwall")) s += ",\"isSW\":true";
    if (uSk.hasSkill("effects.riposte")) s += ",\"isRip\":true";
    if (uSk.hasSkill("effects.bgp_graft_bone"))
    {
        s += ",\"gBone\":true";
        try {
            local gbSk = uSk.getSkillByID("effects.bgp_graft_bone");
            if (gbSk != null)
            {
                local gbP = ::Math.max(0, gbSk.m.Pool.tointeger());
                local gbT = gbP > 0 ? gbSk.m.Thorns.tointeger() : 0;
                s += ",\"gBoneP\":" + gbP + ",\"gBoneT\":" + gbT;
            }
        } catch (eGb) {}
    }
    if (uSk.hasSkill("effects.bgp_graft_tendon")) s += ",\"gTend\":true";
    if (uSk.hasSkill("effects.pale_living_bond")) s += ",\"livBond\":true";
    if (this.isCasterRole(u) || uSk.hasSkill("perk.bgp_necro_regeneration") || uSk.hasSkill("perk.bgp_necro_flesh_of_iron"))
    {
        try {
            local wVal = ::BGP.Necro.getWill(u).tointeger();
            if (wVal >= 0) s += ",\"will\":" + wVal;
        } catch (eW) {}
    }
    if (uSk.hasSkill("effects.dazed"))
    {
        local dzT = 1;
        try {
            local dzE = uSk.getSkillByID("effects.dazed");
            if (dzE != null) dzT = ::Math.max(1, dzE.m.TurnsLeft.tointeger());
        } catch (eDz) {}
        s += ",\"dazeT\":" + dzT;
    }
    if (uSk.hasSkill("effects.staggered"))
    {
        local stgT = 1;
        try {
            local stgE = uSk.getSkillByID("effects.staggered");
            if (stgE != null) stgT = ::Math.max(1, stgE.m.TurnsLeft.tointeger());
        } catch (eStg) {}
        s += ",\"stagT\":" + stgT;
    }
    if (uSk.hasSkill("effects.possessed_undead"))
    {
        local posT = 1;
        try {
            local pfx = uSk.getSkillByID("effects.possessed_undead");
            if (pfx != null)
            {
                try { if (pfx.m.BGP_TurnsLeft > 0) posT = pfx.m.BGP_TurnsLeft.tointeger(); } catch (ePt1) {
                    try { if (pfx.m.TurnsLeft > 0) posT = pfx.m.TurnsLeft.tointeger(); } catch (ePt2) {}
                }
                if (pfx.m.BGP_Will != null)
                    s += ",\"posW\":" + pfx.m.BGP_Will.tointeger();
            }
        } catch (ePw) {}
        s += ",\"posT\":" + posT;
    }
    if (uSk.hasSkill("effects.bgp_necro_infusion"))
    {
        local infT = 1;
        try {
            local inE = uSk.getSkillByID("effects.bgp_necro_infusion");
            if (inE != null) infT = ::Math.max(1, inE.m.TurnsLeft.tointeger());
        } catch (eInT) {}
        s += ",\"infT\":" + infT;
    }
    if (uSk.hasSkill("effects.bgp_curse_of_ages"))
    {
        local curT = 1;
        local curD = 10;
        try {
            local cuE = uSk.getSkillByID("effects.bgp_curse_of_ages");
            if (cuE != null)
            {
                try { curT = ::Math.max(1, cuE.m.TurnsLeft.tointeger()); } catch (eCu1) {}
                try { curD = ::Math.max(1, cuE.m.Decay.tointeger()); } catch (eCu2) {}
            }
        } catch (eCu) {}
        s += ",\"curT\":" + curT + ",\"curD\":" + curD;
    }
    if (uSk.hasSkill("effects.rf_arrow_to_the_knee") || uSk.hasSkill("effects.rf_arrow_to_the_knee_debuff"))
    {
        local knT = 1;
        try {
            local knE = uSk.getSkillByID("effects.rf_arrow_to_the_knee");
            if (knE == null) knE = uSk.getSkillByID("effects.rf_arrow_to_the_knee_debuff");
            if (knE != null) knT = ::Math.max(1, knE.m.TurnsLeft.tointeger());
        } catch (eKn) {}
        s += ",\"kneeT\":" + knT;
    }
    if (uSk.hasSkill("effects.bgp_undead_poison"))
    {
        local upT = 1;
        try {
            local upE = uSk.getSkillByID("effects.bgp_undead_poison");
            if (upE != null) upT = ::Math.max(1, upE.m.TurnsLeft.tointeger());
        } catch (eUP) {}
        s += ",\"uPoisT\":" + upT;
    }
    if (uSk.hasSkill("effects.pale_corpse_poison"))
    {
        local cpT = 1;
        try {
            local cpE = uSk.getSkillByID("effects.pale_corpse_poison");
            if (cpE != null) cpT = ::Math.max(1, cpE.m.TurnsLeft.tointeger());
        } catch (eCPo) {}
        s += ",\"cPoisT\":" + cpT;
    }
    if (uSk.hasSkill("racial.goblin_ambusher") || uSk.hasSkill("effects.poison_coat") || uSk.hasSkill("effects.goblin_poison_coat") || uSk.hasSkill("effects.goblin_poison_potion"))
        s += ",\"hasGPois\":true";
    try {
        local scE = uSk.getSkillByID("effects.spider_poison_coat");
        if (scE != null)
        {
            local scL = 1;
            try { scL = scE.m.AttacksLeft.tointeger(); } catch (eSC1) {}
            if (scL > 0) s += ",\"spCoat\":" + scL;
        }
    } catch (eSC) {}
    try {
        local gpT = 0;
        local spT = 0;
        local spSt = 0;
        local spTickN = 0;
        foreach (skP in uSk.m.Skills)
        {
            if (skP == null) continue;
            local pid = skP.getID();
            if (pid == "effects.goblin_poison")
            {
                local tP = 1;
                try { tP = ::Math.max(1, skP.m.TurnsLeft.tointeger()); } catch (eGP1) {}
                if (tP > gpT) gpT = tP;
            }
            else if (pid == "effects.spider_poison")
            {
                local tS = 1;
                try { tS = ::Math.max(1, skP.m.TurnsLeft.tointeger()); } catch (eSP1) {}
                if (tS > spT) spT = tS;
                spSt += 1;
                try {
                    if (skP.m.LastRoundApplied == curRound) spTickN += 1;
                } catch (eSP2) {}
            }
        }
        if (gpT > 0) s += ",\"gPoisT\":" + gpT;
        if (spT > 0)
        {
            s += ",\"sPoisT\":" + spT + ",\"sPoisSt\":" + spSt;
            if (spTickN > 0)
            {
                s += ",\"sPoisTick\":true";
                if (spSt > spTickN) s += ",\"sPoisRemSt\":" + (spSt - spTickN);
            }
        }
    } catch (ePois) {}
    if (uSk.hasSkill("effects.rf_hold_steady"))
    {
        local hsR = 1;
        try {
            local hsE = uSk.getSkillByID("effects.rf_hold_steady");
            if (hsE != null) hsR = ::Math.max(1, hsE.m.RoundsLeft.tointeger());
        } catch (eHSR) {}
        s += ",\"isHoldS\":true,\"hstR\":" + hsR;
    }
    if (uSk.hasSkill("effects.sleeping")) s += ",\"isSleep\":true";
    if (uSk.hasSkill("effects.charmed"))
    {
        s += ",\"isCharm\":true";
        try {
            local chE = uSk.getSkillByID("effects.charmed");
            if (chE != null)
            {
                try { s += ",\"charmT\":" + ::Math.max(1, chE.m.TurnsLeft.tointeger()); } catch (eCh1) {}
                try {
                    local origF = chE.m.OriginalFaction;
                    if (typeof origF == "integer")
                    {
                        local oSide = (origF == ::Const.Faction.Player || origF == ::Const.Faction.PlayerAnimals) ? 0 : 1;
                        if (oSide == 1)
                        {
                            try {
                                if (_actor.isAlliedWith(origF)) oSide = 0;
                            } catch (eCh2b) {
                                try { if (::World.FactionManager.isAlliedWithPlayer(origF)) oSide = 0; } catch (eCh2c) {}
                            }
                        }
                        s += ",\"origSide\":" + oSide;
                    }
                } catch (eCh2) {}
                try {
                    local chM = null;
                    try { chM = chE.m.Master; } catch (eCh3a) { try { chM = chE.m.Caster; } catch (eCh3b) {} }
                    if (chM != null && !::MSU.isNull(chM))
                    {
                        local chId = chM.getID();
                        if (typeof chId == "integer" && (chId in visIds)) s += ",\"charmBy\":" + chId;
                    }
                } catch (eCh3) {}
            }
        } catch (eCh) {}
    }
    if (uSk.hasSkill("effects.rf_commanded")) s += ",\"isCmd\":true";
    if (uSk.hasSkill("effects.rf_dented_armor")) s += ",\"isDent\":true";
    if (uSk.hasSkill("effects.bgp_seal_vanguard")) s += ",\"sealT\":1";
    else if (uSk.hasSkill("effects.bgp_seal_center")) s += ",\"sealT\":2";
    else if (uSk.hasSkill("effects.bgp_seal_shadow")) s += ",\"sealT\":3";
    if (uSk.hasSkill("effects.bgp_vessel")) s += ",\"hasVes\":true";
    try {
        local discSk = uSk.getSkillByID("actives.bgp_discerning");
        if (discSk != null)
        {
            local dRem = -1;
            try { dRem = ::Math.max(0, 3 - discSk.m.Targets.len()); } catch (eD1) {}
            if (dRem < 0)
            {
                try { dRem = discSk.getRemainingUses().tointeger(); } catch (eD2) {}
            }
            if (dRem >= 0) s += ",\"discRem\":" + dRem;
        }
    } catch (eDisc) {}
    try {
        local sbH = uSk.getSkillByID("actives.sb_heal_skill");
        if (sbH != null)
        {
            local hC = sbH.m.Skillcharge.tointeger();
            s += ",\"sbHealC\":" + ::Math.max(0, hC);
        }
    } catch (eSBH) {}
    local smStVal = this.getSwordmasterStance(uSk);
    if (smStVal > 0) s += ",\"smSt\":" + smStVal;
    try {
        local bleedN = 0;
        local bleedTicked = false;
        local bleedNewN = 0;
        foreach (skB in uSk.m.Skills)
        {
            if (skB != null && skB.getID() == "effects.bleeding")
            {
                local stB = 1;
                try { if (skB.m.Stacks > 0) stB = skB.m.Stacks.tointeger(); } catch (eBS1) {}
                bleedN += stB;
                try {
                    if (skB.m.LastRoundApplied == curRound) bleedTicked = true;
                } catch (eBS2a) {
                    try { if (skB.m.HasDealtDamageThisTurn) bleedTicked = true; } catch (eBS2b) {}
                }
                try {
                    if (skB.m.StacksThisTurn > 0)
                        bleedNewN += skB.m.StacksThisTurn.tointeger();
                } catch (eBS3) {}
            }
        }
        if (bleedN > 0) s += ",\"bleedSt\":" + bleedN;
        if (bleedTicked) s += ",\"bleedTurn\":true";
        if (bleedNewN > 0) s += ",\"bleedNew\":" + bleedNewN;
    } catch (eBldSt) {}
    if (uSk.hasSkill("effects.hex_master"))
    {
        try {
            local hm = uSk.getSkillByID("effects.hex_master");
            if (hm != null)
            {
                local slv = null;
                try { slv = hm.m.Slave; } catch (eHx1) {}
                if (slv != null && !::MSU.isNull(slv))
                {
                    local slvActor = null;
                    try { slvActor = slv.getContainer().getActor(); } catch (eHx2) {}
                    if (slvActor != null && !::MSU.isNull(slvActor))
                    {
                        local slvId = slvActor.getID();
                        if (typeof slvId == "integer" && (slvId in visIds))
                            s += ",\"hexTgt\":" + slvId;
                    }
                }
                local hxT = 1;
                try { if (hm.m.TurnsLeft > 0) hxT = hm.m.TurnsLeft.tointeger(); } catch (eHx3) {}
                s += ",\"hexT\":" + hxT;
            }
        } catch (eHx) {}
    }
    // Gen 89 (#125/#126): mod_undead_curse (`UC_IsDeathless`) state & perks serialization
    // Always read directly inside try/catch (never use membership operator on u.m, which returns false for prototype-inherited keys).
    // Serialize live form state, not derived guesses based on gear weight.
    try {
        local aura = uSk.getSkillByID("special.uc_aura_manager");
        if (aura != null) s += ",\"ucDread\":" + (aura.m.IsDreaded ? "true" : "false");
        local flagsUC = u.getFlags();
        if (flagsUC.has("uc.MinionOwner") && (flagsUC.has("uc.Minion") || flagsUC.has("uc.FallenShell")))
            s += ",\"ucOwner\":" + flagsUC.getAsInt("uc.MinionOwner");
    } catch (eOwnerUC) {}
    try {
        if (cp.DamageReceivedMiasmaMult != 1.0) s += ",\"miasmaMult\":" + cp.DamageReceivedMiasmaMult.tofloat();
    } catch (eMiasmaMult) {}
    local ucDL = false;
    try { if (u.m.UC_IsDeathless == true) ucDL = true; } catch (eUCD) {}
    if (ucDL)
    {
        s += ",\"ucDL\":true";
        local ucForm = 0;
        try {
            local uf = u.getFlags();
            if (uf != null && uf.has("uc.Form"))
            {
                local ufVal = uf.get("uc.Form");
                if (ufVal == "uc_form_skeleton_effect") ucForm = 1;
                else if (ufVal == "uc_form_mummy_effect") ucForm = 2;
                else if (ufVal == "uc_form_necrosavant_effect") ucForm = 3;
            }
        } catch (eUCF) {}
        if (ucForm > 0) s += ",\"ucForm\":" + ucForm;
        if (ucForm == 2)
        {
            try {
                local fSk = uSk.getSkillByID("effects.uc_form");
                if (fSk != null && fSk.m.HasAttackedThisTurn) s += ",\"ucAtk\":true";
                if (fSk != null && fSk.m.Shell != null && fSk.m.Shell.len() >= 2)
                    s += ",\"ucSh\":[" + fSk.m.Shell[0].tointeger() + "," + fSk.m.Shell[1].tointeger() + "]";
            } catch (eUCSh) {}
        }
        try {
            local rfbSk = uSk.getSkillByID("effects.uc_rise_from_bones");
            if (rfbSk != null)
            {
                local rfbCh = rfbSk.m.Charges.tointeger();
                if (rfbCh > 0) s += ",\"ucRise\":" + rfbCh;
            }
        } catch (eUCRf) {}
        if (uSk.hasSkill("effects.uc_bone_pile")) s += ",\"ucPile\":true";
        try {
            local shSk = uSk.getSkillByID("perk.uc_soul_harvest");
            if (shSk != null)
            {
                local shCh = shSk.m.Charges.tointeger();
                if (shCh > 0) s += ",\"ucSoul\":" + shCh;
            }
        } catch (eUCSH) {}
        local ucPks = 0;
        if (uSk.hasSkill("perk.uc_necrotic_resonance")) ucPks = ucPks | 1;
        if (uSk.hasSkill("perk.uc_child_of_night")) ucPks = ucPks | 2;
        if (uSk.hasSkill("perk.uc_rot_restraint")) ucPks = ucPks | 4;
        if (uSk.hasSkill("perk.uc_dominion")) ucPks = ucPks | 8;
        if (uSk.hasSkill("perk.uc_grave_cold")) ucPks = ucPks | 16;
        if (uSk.hasSkill("perk.uc_grave_miasma")) ucPks = ucPks | 32;
        if (uSk.hasSkill("perk.uc_horrifying_presence") && ("UndeadCurse" in ::getroottable())
            && ::UndeadCurse.getHelmetVision(u) >= ::UndeadCurse.Const.Perks.DreadMinVision)
            ucPks = ucPks | 64;
        if (uSk.hasSkill("perk.uc_decrepitude")) ucPks = ucPks | 128;
        if (uSk.hasSkill("perk.uc_deferred_death")) ucPks = ucPks | 256;
        if (uSk.hasSkill("perk.uc_soul_harvest")) ucPks = ucPks | 512;
        if (ucPks != 0) s += ",\"ucPks\":" + ucPks;
        if (uSk.hasSkill("effects.uc_consume_life"))
        {
            local ucCLVal = 1;
            try {
                local clSk = uSk.getSkillByID("effects.uc_consume_life");
                if (clSk != null && clSk.m.IsPrimed == true) ucCLVal = 2;
            } catch (eUCCL) {}
            s += ",\"ucCL\":" + ucCLVal;
        }
        if (uSk.hasSkill("effects.uc_funeral_shrouds")) s += ",\"ucFS\":true";
        if (ucForm == 1 && ("UndeadCurse" in ::getroottable()))
        {
            try {
                local curMin = ::UndeadCurse.getMinionsOnField(u).len().tointeger();
                local capMin = ::UndeadCurse.getMinionLimit(u).tointeger();
                s += ",\"ucMin\":[" + curMin + "," + capMin + "]";
            } catch (eUCMin) {}
        }
    }
    if (uSk.hasSkill("effects.uc_on_the_edge")) s += ",\"ucEdge\":true";
    if (uSk.hasSkill("effects.uc_decrepitude")) s += ",\"ucDecr\":true";
    _ctx.offTrUnspent = offTrUnspent;
    return s;
};

F.serializeActorSkillsJson <- function( _ctx )
{
    local u = _ctx.u, uSk = _ctx.uSk, cp = _ctx.cp, ut = _ctx.ut, _actor = _ctx.actor;
    local rootID = _ctx.rootID, mapW = _ctx.mapW, mapH = _ctx.mapH, visActors = _ctx.visActors;
    local cmbIsActive = _ctx.cmbIsActive, offTrUnspent = _ctx.offTrUnspent, s = "";
    // Gen 87 Pillar 1 + Gen 88 A1/#70/#73: Direct runtime `[SkillSlot; 16]` 11-tuple active skill list.
    // Prioritize usable/affordable skills before unusable ones (A1), snapshot/restore mutable fields around
    // `onAnySkillUsed` (#70 rf_vampire_bite HitChanceBonus leak), and emit `cmbMask` when Combo is active (#73).
    try {
        local isRootAct = (u.getID() == rootID);
        local rawActList = uSk.getAllSkillsOfType(::Const.SkillType.Active);
        local actPri = [];
        local actRem = [];
        local actPet = [];
        foreach (ask0 in rawActList)
        {
            if (ask0 == null || ask0.isHidden()) continue;
            local asid0 = ask0.getID();
            if (asid0 == "" || asid0 == "actives.hand_to_hand") continue;
            if (asid0 == "actives.companions_tame" || asid0 == "actives.leash_companion")
                actPet.push(ask0);
            else if (this.isUnleashPetSkillID(asid0))
            {
                if (ask0.isUsable() && ask0.isAffordable() && this.hasValidUnleashTile(ask0, ut))
                    actPri.push(ask0);
                else
                    actPet.push(ask0);
            }
            else if (ask0.isUsable() && ask0.isAffordable())
                actPri.push(ask0);
            else
                actRem.push(ask0);
        }
        local actList = [];
        foreach (a1 in actPri) actList.push(a1);
        foreach (a2 in actRem) actList.push(a2);
        foreach (a3 in actPet) actList.push(a3);
        local baseTotM = ::Math.maxf(0.01, cp.DamageRegularMult * cp.DamageTotalMult);
        local baseAvg = ::Math.maxf(1.0, 0.5 * (cp.DamageRegularMin + cp.DamageRegularMax) * baseTotM);
        local baseArmM = ::Math.maxf(0.01, cp.DamageArmorMult);
        local skBuf = "";
        local skBaseApBuf = "";
        local skWepBuf = "";
        local skFatAddBuf = "";
        local skFatRawBuf = "";
        local hasWornDownAct = uSk.hasSkill("effects.rf_worn_down");
        local actorFatOnSk = 0;
        try { actorFatOnSk = cp.FatigueOnSkillUse.tointeger(); } catch (eAFos) {}
        if (actorFatOnSk != 0) s += ",\"fatOnSk\":" + actorFatOnSk;
        local skCnt = 0;
        local skMax = isRootAct ? 24 : 16;
        local cmbMask = 0;
        local offTrMask = 0;
        local skTgtBuf = "";
        local ohItemSk = null;
        try { ohItemSk = u.getItems().getItemAtSlot(::Const.ItemSlot.Offhand); } catch (eOHSk) {}
        foreach (ask in actList)
        {
            local asid = ask.getID();
            local aap = ask.getActionPointCost().tointeger();
            local afat = ask.getFatigueCost().tointeger();
            local armin = ask.getMinRange().tointeger();
            local armax = ask.getMaxRange().tointeger();
            local baseApVal = -1;
            try { baseApVal = ask.getBaseValue("ActionPointCost").tointeger(); } catch (eBAp) {}
            if (cmbIsActive && skCnt < 24)
            {
                if (baseApVal > 3 || (baseApVal < 0 && aap >= 3 && asid != "actives.footwork" && asid != "actives.rf_sanguine_curse"))
                    cmbMask = cmbMask | (1 << skCnt);
            }
            local swMeta = 0;
            try {
                local sIt = ask.getItem();
                if (sIt != null && !::MSU.isNull(sIt))
                {
                    if (sIt.isItemType(::Const.Items.ItemType.Weapon))
                    {
                        if (sIt.isWeaponType(::Const.Items.WeaponType.Axe)) swMeta = swMeta | 1;
                        if (sIt.isWeaponType(::Const.Items.WeaponType.Cleaver)) swMeta = swMeta | 2;
                    }
                    if (ohItemSk != null && !::MSU.isNull(ohItemSk) && sIt == ohItemSk)
                    {
                        swMeta = swMeta | 4;
                        if (offTrUnspent && aap == 0 && skCnt < 24)
                            offTrMask = offTrMask | (1 << skCnt);
                    }
                }
            } catch (eSWM) {}
            local ahb = 0;
            try { ahb = ask.m.HitChanceBonus.tointeger(); } catch (eAH) {}
            local ignShBit = 0;
            try { if (!ask.m.IsShieldRelevant) ignShBit = 16; } catch (eISh) {}
            local isRawUsable = ask.isUsable();
            local isRawAff = ask.isAffordable();
            swMeta = swMeta | 32 | (isRawUsable ? 8 : 0) | (isRawAff ? 16 : 0);
            local isUsableAff = (isRawUsable && isRawAff);
            if (isUsableAff && this.isUnleashPetSkillID(asid) && !this.hasValidUnleashTile(ask, ut))
                isUsableAff = false;
            local afl = (ask.isAttack() ? 1 : 0) | (ask.isAOE() ? 2 : 0) | (ask.isRanged() ? 4 : 0) | (isUsableAff ? 8 : 0) | ignShBit;
            local dmgPct = 100;
            local armPct = 0;
            local dirPct = 0;
            local admg = 0;
            if (ask.isAttack())
            {
                local atkMod = this.probeAttackSkillMods(ask, asid, cp, ahb, baseAvg, baseTotM, baseArmM);
                ahb = atkMod.ahb;
                dmgPct = atkMod.dmgPct;
                armPct = atkMod.armPct;
                dirPct = atkMod.dirPct;
                admg = atkMod.admg;
            }
            if (isRootAct && (afl & 8) != 0)
            {
                try {
                    local isTgtOk = false;
                    try { isTgtOk = ask.m.IsTargeted; } catch (eIsT) { try { isTgtOk = ask.isTargeted(); } catch (eIsT2) {} }
                    if (isTgtOk || asid == "actives.uc_necrosavant_bite")
                    {
                        local okIds = "";
                        foreach (vu in visActors)
                        {
                            local vt = vu.getTile();
                            if (vt != null && ask.isUsableOn(vt, ut))
                                okIds += (okIds.len() > 0 ? "," : "") + vu.getID();
                        }
                        skTgtBuf += (skTgtBuf.len() > 0 ? "," : "") + "\"" + asid + "\":[" + okIds + "]";
                    }
                } catch (eTOk) {}
            }
            local fatAdjVal = actorFatOnSk;
            local fatMultAdj = 1.0;
            try {
                foreach (cAdj in cp.SkillCostAdjustments)
                {
                    if (cAdj == null) continue;
                    local adjOk = false;
                    try { adjOk = ask.isAdjustmentApplicable(cAdj); } catch (eFA0) {
                        try { adjOk = ("ID" in cAdj) && cAdj.ID == asid; } catch (eFA0b) {}
                    }
                    if (adjOk)
                    {
                        if ("FatigueAdjust" in cAdj) fatAdjVal += cAdj.FatigueAdjust.tointeger();
                        if ("FatigueMultAdjust" in cAdj) fatMultAdj *= cAdj.FatigueMultAdjust;
                    }
                }
            } catch (eFA1) {}
            local rawFatStr = "-1";
            try {
                local rawF = ask.m.FatigueCost * ask.m.FatigueCostMult * cp.FatigueEffectMult * fatMultAdj;
                if (hasWornDownAct && rawF > 0.0)
                    rawF = rawF / 1.1;
                local rawTenK = ::Math.max(0, ::Math.round(rawF * 10000.0).tointeger());
                local rawWhole = (rawTenK / 10000).tointeger();
                local rawFrac = rawTenK - rawWhole * 10000;
                if (rawFrac == 0) rawFatStr = "" + rawWhole;
                else
                {
                    local fStr = "" + rawFrac;
                    while (fStr.len() < 4) fStr = "0" + fStr;
                    while (fStr.len() > 1 && fStr.slice(fStr.len() - 1) == "0") fStr = fStr.slice(0, fStr.len() - 1);
                    rawFatStr = rawWhole + "." + fStr;
                }
            } catch (eFRaw) { rawFatStr = "-1"; }
            skBuf += (skCnt > 0 ? "," : "") + "[\"" + asid + "\"," + aap + "," + afat + "," + armin + "," + armax + "," + ahb + "," + afl + "," + dmgPct + "," + armPct + "," + dirPct + "," + admg + "]";
            skBaseApBuf += (skCnt > 0 ? "," : "") + baseApVal;
            skWepBuf += (skCnt > 0 ? "," : "") + swMeta;
            skFatAddBuf += (skCnt > 0 ? "," : "") + fatAdjVal;
            skFatRawBuf += (skCnt > 0 ? "," : "") + rawFatStr;
            if (++skCnt >= skMax) break;
        }
        if (skCnt > 0)
        {
            s += ",\"skSlots\":[" + skBuf + "]";
            s += ",\"skBaseAp\":[" + skBaseApBuf + "]";
            s += ",\"skWep\":[" + skWepBuf + "]";
            s += ",\"skFatAdd\":[" + skFatAddBuf + "]";
            s += ",\"skFatRaw\":[" + skFatRawBuf + "]";
        }
        else
        {
            // Emit explicit empty array so Rust distinguishes collected-empty from legacy omitted `skSlots`.
            s += ",\"skSlots\":[]";
        }
        if (isRootAct && skTgtBuf.len() > 0) s += ",\"skTgtOk\":{" + skTgtBuf + "}";
        // Round 7: Compact root-only legal tile lists (`skTileOk`) for tile-targeted Necro/Pale spells
        // (enforced strictly at unmutated root state so empty/corpse aim tiles match `isUsableOn` 1:1).
        if (isRootAct)
        {
            local tileOkBuf = "";
            try {
                local tileSids = [
                    "actives.bgp_necro_raise",
                    "actives.raise_undead",
                    "actives.bgp_corpse_explosion",
                    "actives.bgp_necro_curse_of_ages",
                    "actives.pale_soul_bind",
                    "actives.pale_summon_skeleton",
                    "actives.pale_summon_zombie",
                    "actives.uc_blood_flight",
                    "actives.darkflight",
                    "actives.uc_infect_corpse",
                    "actives.uc_raise_dead"
                ];
                try {
                    foreach (askU in rawActList)
                    {
                        if (askU == null) continue;
                        local uSid = askU.getID();
                        if (uSid.find("actives.uc_summon_minion") == 0 && tileSids.find(uSid) == null)
                            tileSids.push(uSid);
                    }
                } catch (eUCSum) {}
                foreach (tsid in tileSids)
                {
                    local tsk = uSk.getSkillByID(tsid);
                    if (tsk == null) continue;
                    local ptsBuf = "";
                    local ptsCnt = 0;
                    if (!tsk.isHidden() && tsk.isUsable() && tsk.isAffordable())
                    {
                        if (tsid == "actives.pale_summon_skeleton" || tsid == "actives.pale_summon_zombie"
                            || tsid == "actives.uc_infect_corpse" || tsid == "actives.uc_raise_dead"
                            || tsid.find("actives.uc_summon_minion") == 0)
                        {
                            for (local ds = 0; ds < 6; ++ds)
                            {
                                if (!ut.hasNextTile(ds)) continue;
                                local nt = ut.getNextTile(ds);
                                if (nt != null && nt.IsVisibleForPlayer && tsk.isUsableOn(nt, ut))
                                {
                                    ptsBuf += (ptsCnt > 0 ? "," : "") + "[" + nt.SquareCoords.X + "," + nt.SquareCoords.Y + "]";
                                    ++ptsCnt;
                                }
                            }
                        }
                        else if (tsid == "actives.uc_blood_flight" || tsid == "actives.darkflight")
                        {
                            local bfR = 6;
                            try { bfR = ::Math.min(10, ::Math.max(1, tsk.getMaxRange().tointeger() + 1)); } catch (eBFR) {}
                            local bfx0 = ::Math.max(0, ut.SquareCoords.X - bfR);
                            local bfx1 = ::Math.min(mapW - 1, ut.SquareCoords.X + bfR);
                            local bfy0 = ::Math.max(0, ut.SquareCoords.Y - bfR);
                            local bfy1 = ::Math.min(mapH - 1, ut.SquareCoords.Y + bfR);
                            for (local bfx = bfx0; bfx <= bfx1; ++bfx)
                            {
                                for (local bfy = bfy0; bfy <= bfy1; ++bfy)
                                {
                                    local btl = ::Tactical.getTileSquare(bfx, bfy);
                                    if (btl == null || !btl.IsVisibleForPlayer || btl.IsOccupiedByActor) continue;
                                    if (tsk.isUsableOn(btl, ut))
                                    {
                                        ptsBuf += (ptsCnt > 0 ? "," : "") + "[" + bfx + "," + bfy + "]";
                                        ++ptsCnt;
                                    }
                                }
                            }
                        }
                        else if (tsid == "actives.bgp_necro_curse_of_ages")
                        {
                            local seenCurse = {};
                            foreach (vuC in visActors)
                            {
                                if (vuC.isAlliedWith(_actor)) continue;
                                local vtC = vuC.getTile();
                                if (vtC == null) continue;
                                local ringC = [vtC];
                                for (local dc = 0; dc < 6; ++dc)
                                    if (vtC.hasNextTile(dc)) ringC.push(vtC.getNextTile(dc));
                                foreach (ctC in ringC)
                                {
                                    if (ctC == null || !ctC.IsVisibleForPlayer || (ctC.ID in seenCurse)) continue;
                                    seenCurse[ctC.ID] <- true;
                                    if (tsk.isUsableOn(ctC, ut))
                                    {
                                        ptsBuf += (ptsCnt > 0 ? "," : "") + "[" + ctC.SquareCoords.X + "," + ctC.SquareCoords.Y + "]";
                                        ++ptsCnt;
                                    }
                                }
                            }
                        }
                        else
                        {
                            // Corpse-targeted skills (`bgp_necro_raise`, `raise_undead`, `bgp_corpse_explosion`, `pale_soul_bind`)
                            for (local cpx = 0; cpx < mapW; ++cpx)
                            {
                                for (local cpy = 0; cpy < mapH; ++cpy)
                                {
                                    local ctl = ::Tactical.getTileSquare(cpx, cpy);
                                    if (ctl == null || !ctl.IsVisibleForPlayer || !ctl.IsCorpseSpawned) continue;
                                    if (tsk.isUsableOn(ctl, ut))
                                    {
                                        ptsBuf += (ptsCnt > 0 ? "," : "") + "[" + cpx + "," + cpy + "]";
                                        ++ptsCnt;
                                    }
                                }
                            }
                        }
                    }
                    tileOkBuf += (tileOkBuf.len() > 0 ? "," : "") + "\"" + tsid + "\":[" + ptsBuf + "]";
                }
            } catch (eTileOk) {}
            if (tileOkBuf.len() > 0) s += ",\"skTileOk\":{" + tileOkBuf + "}";
        }
        if (cmbIsActive && cmbMask != 0) s += ",\"cmbMask\":" + cmbMask;
        if (offTrUnspent && offTrMask != 0) s += ",\"offTrMask\":" + offTrMask;
    } catch (eSkS) {}
    return s;
};

F.serializeBoardMapAndTailJson <- function( _b )
{
    local _actor = _b.actor, _modeMacro = _b.modeMacro, _reqID = _b.reqID;
    local actorParts = _b.actorParts, visIds = _b.visIds;
    local mapW = _b.mapW, mapH = _b.mapH, minX = _b.minX, maxX = _b.maxX, minY = _b.minY, maxY = _b.maxY;
    local curRound = _b.curRound, isNight = _b.isNight, oathVal = _b.oathVal;
    local isCamp = ("isCamp" in _b) ? _b.isCamp : false;
    local isAmbush = ("isAmbush" in _b) ? _b.isAmbush : false;
    local freeSkel = _b.freeSkel, freeZomb = _b.freeZomb, cPool = _b.cPool, csRem = _b.csRem;
    local canSChainB = _b.canSChainB, sChainThrB = _b.sChainThrB, canSBindB = _b.canSBindB;
    local sbUsedB = _b.sbUsedB, soulMarkIdB = _b.soulMarkIdB, lichDep = _b.lichDep;
    local rootID = _b.rootID, rootUid = _b.rootUid;
    // Sparse non-flat / obstacle / bush tiles + strictly-visible corpses inside active combat bounding box.
    // Detect majority rough terrain (e.g. Snow/Sand/Forest where DefaultMovementAPCost[Type] >= 3) into `defBad`
    // so full-map snow battles stay compact while preserving exact 3-AP movement costs for every non-Pathfinder tile.
    local tileParts = [];
    local corpseParts = [];
    local fireParts = [], mistParts = [], infectedParts = [];
    // InfectedCorpses uses engine coordinates; convert to public square coordinates.
    try {
        if ("UndeadCurse" in ::getroottable())
            foreach (c in ::UndeadCurse.InfectedCorpses)
            {
                local itile = ::Tactical.getTile(c.X, c.Y);
                if (itile == null || !itile.IsVisibleForPlayer) continue;
                local owner = (c.OwnerID in visIds) ? c.OwnerID : -1;
                infectedParts.push("[" + itile.SquareCoords.X + "," + itile.SquareCoords.Y + "," + owner + "]");
            }
    } catch (eInfected) {}
    local x0 = ::Math.max(0, minX - 6);
    local x1 = ::Math.min(mapW - 1, maxX + 6);
    local y0 = ::Math.max(0, minY - 5);
    local y1 = ::Math.min(mapH - 1, maxY + 5);
    local defApC = null;
    try { defApC = ::Const.DefaultMovementAPCost; } catch (eDAC) {}
    local nFlat0 = 0;
    local nRough1 = 0;
    for (local px0 = x0; px0 <= x1; ++px0)
    {
        for (local py0 = y0; py0 <= y1; ++py0)
        {
            local tl0 = ::Tactical.getTileSquare(px0, py0);
            if (tl0 == null || !tl0.IsDiscovered) continue;
            local tt0 = tl0.Type;
            if (tt0 == ::Const.Tactical.TerrainType.Swamp
                || tt0 == ::Const.Tactical.TerrainType.ShallowWater
                || tt0 == ::Const.Tactical.TerrainType.DeepWater)
                continue;
            local isR0 = tl0.IsBadTerrain || (defApC != null && tt0 >= 0 && tt0 < defApC.len() && defApC[tt0] >= 3);
            if (isR0) ++nRough1;
            else ++nFlat0;
        }
    }
    local defBad = (nRough1 > nFlat0) ? 1 : 0;
    // Compact x-major rectangle. No undiscovered terrain is transmitted.
    local typeAlphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdef";
    local types = "";
    for (local px = x0; px <= x1; ++px)
    {
        for (local py = y0; py <= y1; ++py)
        {
            local tl = ::Tactical.getTileSquare(px, py);
            if (tl == null || !tl.IsDiscovered) { types += "-"; continue; }
            local ti = tl.Type;
            types += (ti >= 0 && ti < typeAlphabet.len()) ? typeAlphabet.slice(ti, ti + 1) : "-";
            if (tl.IsVisibleForPlayer)
            {
                try {
                    local tEff = tl.Properties.Effect;
                    if (tEff != null && (tEff.Type == "miasma" || tEff.Type == "瘴气"))
                    {
                        local ttl = ::Math.max(1, (tEff.Timeout - curRound).tointeger());
                        local exempt = -1;
                        if (("UC_Restrained" in tEff) && tEff.UC_Restrained) exempt = tEff.UC_Faction;
                        mistParts.push("[" + px + "," + py + "," + ttl + "," + exempt + "]");
                    }
                    if (fireParts.len() < 48 && tEff != null && (tEff.Type == "fire" || tEff.Type == "火焰"))
                    {
                        local fRem = 2;
                        try {
                            local fEnd = ("Timeout" in tEff) ? tEff.Timeout : tEff.Time;
                            fRem = ::Math.max(1, (fEnd - curRound).tointeger());
                        } catch (eFT1) {}
                        fireParts.push("[" + px + "," + py + "," + fRem + "]");
                    }
                } catch (eFT) {}
            }
            if (tileParts.len() < 900)
            {
                local lvl = tl.Level;
                local tType = tl.Type;
                local isRoughT = tl.IsBadTerrain || (defApC != null && tType >= 0 && tType < defApC.len() && defApC[tType] >= 3);
                local bad = (tType == ::Const.Tactical.TerrainType.Swamp
                    || tType == ::Const.Tactical.TerrainType.ShallowWater
                    || tType == ::Const.Tactical.TerrainType.DeepWater) ? 2 : (isRoughT ? 1 : 0);
                local blk = (!tl.IsEmpty && !tl.IsOccupiedByActor) ? 1 : 0;
                local blos = 0;
                if (blk == 1)
                {
                    try
                    {
                        local probed = false;
                        for (local dLos = 0; dLos < 3; ++dLos)
                        {
                            if (tl.hasNextTile(dLos) && tl.hasNextTile(dLos + 3))
                            {
                                local nA = tl.getNextTile(dLos), nB = tl.getNextTile(dLos + 3);
                                if (nA != null && nB != null && nA.Level <= lvl && nB.Level <= lvl && (nA.Level == lvl || nB.Level == lvl))
                                {
                                    probed = true;
                                    if (!nA.hasLineOfSightTo(nB, 4)) { blos = 1; break; }
                                }
                            }
                        }
                        if (!probed && lvl >= 1) blos = 1;
                    }
                    catch (eLos) { if (lvl >= 1) blos = 1; }
                }
                local hide = tl.IsHidingEntity ? 1 : 0;
                if (lvl != 0 || bad != defBad || blk != 0 || blos != 0 || hide != 0)
                    tileParts.push("[" + px + "," + py + "," + lvl + "," + bad + "," + blk + "," + blos + "," + hide + "]");
            }
            // STRICT FoW GUARD: serialize corpses ONLY on tiles currently visible to player!
            // Gen 78 Phase 2 fix: MUST use ::BGP.Necro.getCorpse(tl) (tl.Properties.get("Corpse")) instead of
            // tl.Properties.Corpse, which threw an exception on the first corpse and silently killed Plan B!
            if (corpseParts.len() < 48 && tl.IsVisibleForPlayer && tl.IsCorpseSpawned)
            {
                local cpObj = ::BGP.Necro.getCorpse(tl);
                if (cpObj != null && !(("BGP_Consumed" in cpObj) && cpObj.BGP_Consumed) && !::BGP.Necro.isUnconsciousCorpse(cpObj))
                {
                    local isRaisable = true;
                    try { if ("IsResurrectable" in cpObj) isRaisable = cpObj.IsResurrectable; } catch (eCR) {}
                    local isGuardC = ::BGP.Necro.isGuardCorpse(cpObj);
                    local isPendingSR = (!isGuardC && ::BGP.Necro.isPendingResurrection(cpObj));
                    local isConsecratedC = ::BGP.Necro.isConsecratedCorpse(cpObj);
                    local rPlan = null;
                    try { rPlan = ::BGP.Necro.getRaisePlan(_actor, cpObj); } catch (eRPlan0) {}
                    if (isRaisable || isPendingSR || isGuardC || rPlan != null || isConsecratedC)
                    {
                        local cHp = 95, cArm = 0, cHeadArm = -1, cBodyArm = -1, cHeadMax = -1, cBodyMax = -1, isG = 0, isPS = 0, isSB = 0, isSR = 0, has2H = 0;
                        local cInfo = ::BGP.Necro.getInfo(cpObj);
                        if (cInfo != null)
                        {
                            try { if (cInfo.MaxHP > 0) cHp = cInfo.MaxHP.tointeger(); } catch (eCH) {}
                            try { if (cInfo.Armor > 0) cArm = cInfo.Armor.tointeger(); } catch (eCA) {}
                            try { cHeadArm = cInfo.HeadArmor.tointeger(); cBodyArm = cInfo.BodyArmor.tointeger(); } catch (eSplit) {}
                            try { cHeadMax = cInfo.HeadArmorMax.tointeger(); cBodyMax = cInfo.BodyArmorMax.tointeger(); } catch (eSplitM) {}
                        }
                        if (isGuardC) isG = 1;
                        if (isPendingSR) isSR = 1;
                        try { if (("PaleShot" in cpObj) && cpObj.PaleShot) isPS = 1; } catch (eCP) {}
                        try {
                            if ("PaleSovereign" in ::getroottable()
                                && ::PaleSovereign.soulClassOfCorpse(cpObj) != null
                                && rPlan != null)
                                isSB = 1;
                        } catch (eCSB) {}
                        local cShMdef = 0, cShRdef = 0, cShCond = 0, cWepDMin = 0, cWepDMax = 0, cWepAp = 4, cWepMaxR = 1, cWepFlags = 0, cStamPen = 0;
                        try {
                            local gearList = null;
                            if (("Items" in cpObj) && cpObj.Items != null)
                            {
                                try { gearList = cpObj.Items.getAllItems(); } catch (eGL0) { gearList = null; }
                            }
                            if (gearList == null)
                            {
                                if (("Tile" in cpObj) && cpObj.Tile != null && ("Items" in cpObj.Tile) && cpObj.Tile.Items != null)
                                    gearList = cpObj.Tile.Items;
                                else if ("Items" in tl && tl.Items != null)
                                    gearList = tl.Items;
                            }
                            if (gearList != null)
                            {
                                foreach (gIt in gearList)
                                {
                                    if (gIt == null) continue;
                                    try {
                                        local smG = gIt.getStaminaModifier().tointeger();
                                        if (smG < 0) cStamPen += (-smG);
                                    } catch (eGSm) {}
                                    if (gIt.isItemType(::Const.Items.ItemType.TwoHanded)) has2H = 1;
                                    if (isPS == 0 && gIt.isItemType(::Const.Items.ItemType.Shield))
                                    {
                                        try {
                                            local smd = ::Math.max(0, ::Math.floor(gIt.getMeleeDefense()).tointeger());
                                            local srd = ::Math.max(0, ::Math.floor(gIt.getRangedDefense()).tointeger());
                                            local scon = ::Math.max(0, ::Math.floor(gIt.getCondition()).tointeger());
                                            if (smd > cShMdef) { cShMdef = smd; cShRdef = srd; cShCond = scon; }
                                        } catch (eGSh) {}
                                    }
                                    if (isPS == 0 && gIt.isItemType(::Const.Items.ItemType.MeleeWeapon))
                                    {
                                        try {
                                            local wd0 = ::Math.max(0, ::Math.floor(gIt.m.RegularDamage).tointeger());
                                            local wd1 = ::Math.max(wd0, ::Math.floor(gIt.m.RegularDamageMax).tointeger());
                                            if (wd1 > cWepDMax)
                                            {
                                                cWepDMin = wd0;
                                                cWepDMax = wd1;
                                                local w2h = gIt.isItemType(::Const.Items.ItemType.TwoHanded);
                                                cWepAp = w2h ? 6 : 4;
                                                cWepMaxR = ::Math.max(1, ::Math.min(4, ::Math.floor(gIt.m.RangeMax).tointeger()));
                                                local wf = w2h ? 1 : 0;
                                                try { if (gIt.isWeaponType(::Const.Items.WeaponType.Flail)) wf = wf | 2; } catch (eWF1) {}
                                                try { if (gIt.isWeaponType(::Const.Items.WeaponType.Sword)) wf = wf | 4; } catch (eWF2) {}
                                                try { if (gIt.isWeaponType(::Const.Items.WeaponType.Hammer)) wf = wf | 8; } catch (eWF3) {}
                                                try { if (gIt.isWeaponType(::Const.Items.WeaponType.Mace)) wf = wf | 16; } catch (eWF4) {}
                                                try { if (gIt.isWeaponType(::Const.Items.WeaponType.Cleaver)) wf = wf | 32; } catch (eWF5) {}
                                                try { if (gIt.isWeaponType(::Const.Items.WeaponType.Spear)) wf = wf | 64; } catch (eWF6) {}
                                                try { if (gIt.isWeaponType(::Const.Items.WeaponType.Axe)) wf = wf | 128; } catch (eWF7) {}
                                                if (cWepMaxR >= 2 && w2h) cWepAp = 5;
                                                cWepFlags = wf;
                                            }
                                        } catch (eGW) {}
                                    }
                                }
                            }
                        } catch (eCSR) {}
                        local oppU = 0, cSide = 1;
                        try { if (("WasUsedForOpportunist" in cpObj) || (("RF_IsOpportunistUsed" in cpObj) && cpObj.RF_IsOpportunistUsed)) oppU = 1; } catch (eCOp) {}
                        try {
                            if (("Faction" in cpObj) && ::Tactical.Entities.isAlliedWith(::Const.Faction.Player, cpObj.Faction))
                                cSide = 0;
                        } catch (eCSd) {}
                        local queuedShots = 0;
                        try {
                            if (::PaleSovereign.Battle != null && tl.ID in ::PaleSovereign.Battle.QueuedShots)
                                queuedShots = ::PaleSovereign.Battle.QueuedShots[tl.ID];
                        } catch (eQueuedShots) {}
                        local canRaiseC = 1, raiseModeC = 1, raiseHpMaxC = 0, raiseApMaxC = 0, spawnKindC = 0;
                        try {
                            if (rPlan == null)
                            {
                                canRaiseC = 0;
                                raiseModeC = 0;
                            }
                            else if (isPS != 0)
                            {
                                canRaiseC = 1;
                                raiseModeC = 1;
                                raiseHpMaxC = 100;
                                raiseApMaxC = 6;
                            }
                            else if (("Mode" in rPlan) && rPlan.Mode == "vanilla")
                            {
                                canRaiseC = 1;
                                raiseModeC = 1;
                                raiseHpMaxC = 130;
                                raiseApMaxC = 6;
                                try {
                                    local rSc = ("Script" in rPlan && rPlan.Script != null) ? rPlan.Script : "";
                                    local rTSt = this.getRaiseTemplateStats(rSc);
                                    if (rTSt != null)
                                    {
                                        if (rTSt.hp > 0) raiseHpMaxC = rTSt.hp;
                                        if (rTSt.ap > 0) raiseApMaxC = rTSt.ap;
                                    }
                                } catch (eRZ) {}
                            }
                            else
                            {
                                canRaiseC = 1;
                                raiseModeC = 2;
                                raiseHpMaxC = cHp;
                                raiseApMaxC = 0;
                                try {
                                    local rSc2 = ("Script" in rPlan && rPlan.Script != null) ? rPlan.Script : "";
                                    local rSc2L = rSc2.tolower();
                                    if (rSc2L.find("bgp_undead_warhound") != null) spawnKindC = 2;
                                    else if (rSc2L.find("bgp_undead_wardog") != null) spawnKindC = 1;
                                    local rTSt2 = this.getRaiseTemplateStats(rSc2);
                                    if (rTSt2 != null)
                                    {
                                        if (rTSt2.hp > 0) raiseHpMaxC = rTSt2.hp;
                                        if (rTSt2.ap > 0) raiseApMaxC = rTSt2.ap;
                                    }
                                } catch (eRZ2) {}
                            }
                        } catch (eRPlan) {}
                        corpseParts.push("[" + px + "," + py + "," + cHp + "," + cArm + "," + isG + "," + isPS + "," + isSB + "," + cHeadArm + "," + cBodyArm + "," + cHeadMax + "," + cBodyMax + "," + isSR + "," + has2H + "," + oppU + "," + cSide + "," + queuedShots + "," + canRaiseC + "," + raiseModeC + "," + raiseHpMaxC + "," + raiseApMaxC + "," + cShMdef + "," + cShRdef + "," + cShCond + "," + cWepDMin + "," + cWepDMax + "," + cWepAp + "," + cWepMaxR + "," + cWepFlags + "," + cStamPen + "," + spawnKindC + "]");
                    }
                }
            }
        }
    }

    local actorsJson = "";
    foreach (i, p in actorParts) actorsJson += (i > 0 ? "," : "") + p;
    local tilesJson = "";
    foreach (i, p in tileParts) tilesJson += (i > 0 ? "," : "") + p;
    local corpsesJson = "";
    foreach (i, p in corpseParts) corpsesJson += (i > 0 ? "," : "") + p;
    local mistJson = "", infectedJson = "";
    foreach (i, p in mistParts) mistJson += (i > 0 ? "," : "") + p;
    foreach (i, p in infectedParts) infectedJson += (i > 0 ? "," : "") + p;
    local fireJson = "";
    foreach (i, p in fireParts) fireJson += (i > 0 ? "," : "") + p;

    // Strictly-public remaining turn queue (`tq`) from TurnSequenceBar after `rootID` (filtered by `visIds` -> 0 FoW leak!)
    // Direct field read inside try/catch (never `"CurrentEntities" in bar.m`, which fails on BB prototype delegation!)
    local tqParts = [];
    local tqSeen = {};
    try {
        local bar = ::Tactical.TurnSequenceBar;
        if (bar != null)
        {
            local seq = null;
            try { seq = bar.m.CurrentEntities; } catch (eTQ1) {}
            if (seq == null || seq.len() == 0)
            {
                try { seq = bar.m.AllEntities; } catch (eTQ2) {}
            }
            if (seq != null && seq.len() > 0)
            {
                local foundRoot = false;
                foreach (qe in seq)
                {
                    if (qe == null || ::MSU.isNull(qe) || !qe.isAlive() || qe.isDying() || !qe.isPlacedOnMap())
                        continue;
                    local qid = qe.getID();
                    if (qid == rootID)
                    {
                        foundRoot = true;
                        continue;
                    }
                    if (!foundRoot || qe.isTurnDone())
                        continue;
                    if ((qid in visIds) && !(qid in tqSeen))
                    {
                        tqSeen[qid] <- true;
                        tqParts.push("" + qid);
                    }
                }
                if (!foundRoot)
                {
                    foreach (qe2 in seq)
                    {
                        if (qe2 == null || ::MSU.isNull(qe2) || !qe2.isAlive() || qe2.isDying() || !qe2.isPlacedOnMap() || qe2.isTurnDone())
                            continue;
                        local qid2 = qe2.getID();
                        if (qid2 != rootID && (qid2 in visIds) && !(qid2 in tqSeen))
                        {
                            tqSeen[qid2] <- true;
                            tqParts.push("" + qid2);
                        }
                    }
                }
            }
        }
    } catch (eTQ) {}
    local tqJson = "";
    foreach (i, qp in tqParts) tqJson += (i > 0 ? "," : "") + qp;
    local tqPart = (curRound <= 4);

    local st = this.battleState();
    if (st.PlanBSquadRound != curRound)
    {
        st.PlanBSquadRound = curRound;
        st.PlanBSquadFocusID = -1;
        st.PlanBSquadLineAnchor = 0;
    }
    local liveLegalJson = "";
    if (!_modeMacro && this.PlanB.Audit4Table)
    {
        try {
            local legalArr = this.enumerateLiveLegalActions(_actor);
            local llBuf = "";
            foreach (li, la in legalArr)
            {
                llBuf += (li > 0 ? "," : "") + "{\"skill_id\":\"" + la.skill_id + "\",\"target_id\":" + la.target_id + ",\"tile_x\":" + la.tile_x + ",\"tile_y\":" + la.tile_y + "}";
            }
            liveLegalJson = ",\"liveLegal\":[" + llBuf + "]";
        } catch (eLLJ) {}
    }

    local turnPrevJson = "";
    try {
        local tptArr = this.getPlanBTurnPrevTiles(_actor);
        if (tptArr.len() > 0)
        {
            local tptBuf = "";
            foreach (tiP, ptP in tptArr)
                tptBuf += (tiP > 0 ? "," : "") + "[" + ptP[0] + "," + ptP[1] + "]";
            turnPrevJson = ",\"turnPrevTiles\":[" + tptBuf + "]";
        }
    } catch (eTPT) {}

    local reqBudgetMs = (("WideBudget" in this.PlanB) && this.PlanB.WideBudget) ? 700 : 500;
    local reqCritMs = (("WideBudget" in this.PlanB) && this.PlanB.WideBudget) ? 3400 : 1000;
    local seedVal = ((curRound * 100003) + (rootID * 9176) + (actorParts.len() * 313) + (_modeMacro ? 17 : 7919)) & 0x7FFFFFFF;
    return "{\"req_id\":" + _reqID
        + ",\"protocol_version\":\"gen88.round6.v1\""
        + ",\"mode_macro\":" + (_modeMacro ? "true" : "false")
        + ",\"fallback_regime\":" + st.PlanBRegimeIdx
        + ",\"budget_ms\":" + reqBudgetMs
        + ",\"criticalBudgetMs\":" + reqCritMs
        + ((("WideBudget" in this.PlanB) && this.PlanB.WideBudget) ? ",\"wideBudget\":true" : "")
        + ",\"puct_max_depth\":8"
        + ",\"n_beliefs\":16"
        + (_modeMacro ? ",\"accept_margin\":8.0" : "")
        + ",\"crn_seed\":" + seedVal
        + ",\"squadFocusId\":" + st.PlanBSquadFocusID
        + ",\"squadLine\":" + st.PlanBSquadLineAnchor
        + ",\"w\":" + mapW
        + ",\"h\":" + mapH
        + ",\"round\":" + curRound
        + ",\"night\":" + (isNight ? "true" : "false")
        + ",\"isCamp\":" + (isCamp ? "1" : "0")
        + ",\"isAmbush\":" + (isAmbush ? "1" : "0")
        + ",\"oath\":" + oathVal
        + ",\"g82Living\":" + (this.FeatureSwitches.G82LivingTactics ? "true" : "false")
        + ",\"freeSkel\":" + freeSkel
        + ",\"freeZomb\":" + freeZomb
        + ",\"cPool\":" + cPool
        + ",\"csRem\":" + csRem
        + ",\"canSChain\":" + (canSChainB ? "true" : "false")
        + ",\"sChainThr\":" + sChainThrB
        + ",\"canSBind\":" + (canSBindB ? "true" : "false")
        + ",\"sbUsed\":" + (sbUsedB ? "true" : "false")
        + (soulMarkIdB >= 0 ? (",\"soulMarkId\":" + soulMarkIdB) : "")
        + ",\"lichDep\":" + (lichDep ? "true" : "false")
        + ",\"rootId\":" + rootID
        + ",\"rootUid\":" + rootUid
        + ",\"tq\":[" + tqJson + "]"
        + ",\"tqPart\":" + (tqPart ? "true" : "false")
        + ",\"mvTypes\":[" + x0 + "," + y0 + "," + (y1-y0+1) + ",\"" + types + "\"]"
        + (defBad != 0 ? (",\"defBad\":" + defBad) : "")
        + ",\"tiles\":[" + tilesJson + "]"
        + ",\"fireTiles\":[" + fireJson + "]"
        + (mistParts.len() ? ",\"miasmaTiles\":[" + mistJson + "]" : "")
        + (infectedParts.len() ? ",\"infectedTiles\":[" + infectedJson + "]" : "")
        + ",\"corpses\":[" + corpsesJson + "]"
        + ",\"actors\":[" + actorsJson + "]"
        + turnPrevJson
        + liveLegalJson + "}";
};

F.serializePublicLiveJsonStr <- function( _actor, _agent, _modeMacro, _reqID )
{
    local mapSz = ::Tactical.getMapSize();
    local mapW = mapSz.X;
    local mapH = mapSz.Y;
    local curRound = ::Time.getRound();
    local oathVal = 0;
    local isNight = false;
    local isCamp = false;
    local isAmbush = false;
    try {
        local sp = null;
        if (::Tactical.State != null)
        {
            if ("getStrategicProperties" in ::Tactical.State)
                sp = ::Tactical.State.getStrategicProperties();
            else if ("StrategicProperties" in ::Tactical.State.m)
                sp = ::Tactical.State.m.StrategicProperties;
        }
        if (sp != null)
        {
            if ("IsNight" in sp) isNight = sp.IsNight;
            if ("IsAttackingLocation" in sp && sp.IsAttackingLocation) isCamp = true;
            if ("IsPlayerInitiated" in sp && !sp.IsPlayerInitiated) isAmbush = true;
        }
    } catch (eN) {}
    if (!isNight)
    {
        try { if (_actor.getSkills().hasSkill("special.night")) isNight = true; } catch (eN2) {}
    }

    local actorParts = [];
    local minX = mapW - 1;
    local maxX = 0;
    local minY = mapH - 1;
    local maxY = 0;
    local rootID = _actor.getID();
    local rootUid = -1;
    local freeSkel = 0;
    local freeZomb = 0;
    local lichDep = false;
    local cPool = 0;
    local csRem = 3;
    local canSChainB = true;
    local sChainThrB = 30;
    local canSBindB = true;
    local sbUsedB = false;
    local soulMarkIdB = -1;
    try {
        if ("PaleSovereign" in ::getroottable() && ::PaleSovereign.isActive())
        {
            cPool = ::PaleSovereign.get("Reserve").tointeger();
            local maxCS = ::Autopilot.conf("paleAutoCorpseShot") ? ::Autopilot.conf("paleAutoCorpseShotLimit").tointeger() : 0;
            local usedCS = (::PaleSovereign.Battle != null && "CorpseShots" in ::PaleSovereign.Battle) ? ::PaleSovereign.Battle.CorpseShots.tointeger() : 0;
            csRem = ::Math.max(0, maxCS - usedCS);
            try { canSChainB = ::PaleSovereign.canMarkSoul(); } catch (ePS1) {}
            try { sChainThrB = ::PaleSovereign.markThreshold().tointeger(); } catch (ePS2) {}
            try {
                if (::PaleSovereign.Battle != null)
                {
                    if ("SoulUsed" in ::PaleSovereign.Battle && ::PaleSovereign.Battle.SoulUsed)
                        sbUsedB = true;
                    canSBindB = !sbUsedB && (::PaleSovereign.countItems("misc.pale_chain") > 0);
                    if ("Mark" in ::PaleSovereign.Battle && ::PaleSovereign.Battle.Mark != null && !::MSU.isNull(::PaleSovereign.Battle.Mark))
                    {
                        local mkObj = ::PaleSovereign.Battle.Mark;
                        if (typeof mkObj == "table" && ("Target" in mkObj) && typeof mkObj.Target == "integer")
                            soulMarkIdB = mkObj.Target;
                        else
                        {
                            local mkId = mkObj.getID();
                            if (typeof mkId == "integer") soulMarkIdB = mkId;
                        }
                    }
                }
            } catch (ePS3) {}
        }
    } catch (eCP) {}

    local visIds = {};
    local visActors = [];
    foreach (fi0, fList0 in ::Tactical.Entities.getAllInstances())
    {
        foreach (u0 in fList0)
        {
            if (u0 == null || ::MSU.isNull(u0) || !u0.isAlive() || u0.isDying() || !u0.isPlacedOnMap()) continue;
            local ut0 = u0.getTile();
            if (ut0 == null) continue;
            if (!u0.isAlliedWith(_actor) && (u0.isHiddenToPlayer() || !ut0.IsVisibleForPlayer)) continue;
            visIds[u0.getID()] <- true;
            visActors.push(u0);
        }
    }

    // Scheme A (>64 fail-closed guard): never silently truncate a >64-unit battle or drop the active actor.
    // Returning null hands control directly to full-board local Plan A at zero latency until <=64 visible units remain.
    if (visActors.len() > 64 || !(rootID in visIds))
        return null;

    foreach (fi, fList in ::Tactical.Entities.getAllInstances())
    {
        foreach (u in fList)
        {
            if (u == null || ::MSU.isNull(u) || !u.isAlive() || u.isDying() || !u.isPlacedOnMap())
                continue;
            local ut = u.getTile();
            if (ut == null) continue;
            local isAlly = u.isAlliedWith(_actor);
            // STRICT FoW GUARD: never serialize hidden enemies or tiles not visible to player!
            if (!isAlly && (u.isHiddenToPlayer() || !ut.IsVisibleForPlayer))
                continue;

            local uSk = u.getSkills();
            local uFlags = u.getFlags();
            if (isAlly)
            {
                if (oathVal < 2)
                {
                    if (uSk.hasSkill("actives.bgp_corpse_explosion")) oathVal = 2;
                    else if (oathVal == 0 && uSk.hasSkill("actives.bgp_necro_raise")) oathVal = 1;
                }
                if (uFlags.has("pale_lich") || u.ClassName.find("lich") != null)
                    lichDep = true;
                try {
                    local sSk = uSk.getSkillByID("actives.pale_summon_skeleton");
                    if (sSk != null)
                    {
                        local remS = ::Math.max(0, sSk.getFreeUses() - sSk.m.FreeUsed);
                        if (remS > freeSkel) freeSkel = remS;
                    }
                } catch (eFS) {}
                try {
                    local sZb = uSk.getSkillByID("actives.pale_summon_zombie");
                    if (sZb != null)
                    {
                        local remZ = ::Math.max(0, sZb.getFreeUses() - sZb.m.FreeUsed);
                        if (remZ > freeZomb) freeZomb = remZ;
                    }
                } catch (eFZ) {}
            }

            local idx = actorParts.len();
            if (idx >= 64) return null;
            if (u.getID() == rootID) rootUid = idx;

            local tx = ut.SquareCoords.X;
            local ty = ut.SquareCoords.Y;
            if (tx < minX) minX = tx;
            if (tx > maxX) maxX = tx;
            if (ty < minY) minY = ty;
            if (ty > maxY) maxY = ty;

            local actorCtx = {
                u = u,
                ut = ut,
                tx = tx,
                ty = ty,
                isAlly = isAlly,
                uSk = uSk,
                uFlags = uFlags,
                cp = u.getCurrentProperties(),
                actor = _actor,
                agent = _agent,
                rootID = rootID,
                curRound = curRound,
                mapW = mapW,
                mapH = mapH,
                visIds = visIds,
                visActors = visActors,
                cmbIsActive = false,
                offTrUnspent = false
            };
            local s = this.serializeActorCoreJson(actorCtx)
                + this.serializeActorBagJson(actorCtx)
                + this.serializeActorPerksR5Json(actorCtx)
                + this.serializeActorPerksR6Json(actorCtx)
                + this.serializeActorSkillsJson(actorCtx)
                + "}";
            actorParts.push(s);
        }
    }

    if (actorParts.len() <= 1 || rootUid < 0)
        return null;

    return this.serializeBoardMapAndTailJson({
        actor = _actor,
        modeMacro = _modeMacro,
        reqID = _reqID,
        actorParts = actorParts,
        visIds = visIds,
        mapW = mapW,
        mapH = mapH,
        minX = minX,
        maxX = maxX,
        minY = minY,
        maxY = maxY,
        curRound = curRound,
        isNight = isNight,
        isCamp = isCamp,
        isAmbush = isAmbush,
        oathVal = oathVal,
        freeSkel = freeSkel,
        freeZomb = freeZomb,
        cPool = cPool,
        csRem = csRem,
        canSChainB = canSChainB,
        sChainThrB = sChainThrB,
        canSBindB = canSBindB,
        sbUsedB = sbUsedB,
        soulMarkIdB = soulMarkIdB,
        lichDep = lichDep,
        rootID = rootID,
        rootUid = rootUid
    });
};

// Gen 88 Scheme A helpers: compact visible-enemy fog signature, same-turn Plan B park lock, and vacated-tile anti-bounce tracker.
F.planBVisEnemySig <- function()
{
    local ids = [];
    try {
        foreach (fi, arr in ::Tactical.Entities.getAllInstances())
        {
            if (arr == null || fi == ::Const.Faction.Player || fi == ::Const.Faction.PlayerAnimals) continue;
            foreach (u in arr)
            {
                if (u == null || ::MSU.isNull(u) || !u.isAlive() || u.isDying() || !u.isPlacedOnMap() || u.isNonCombatant()) continue;
                if (u.isAlliedWith(::Const.Faction.Player)) continue;
                local ut = u.getTile();
                if (ut != null && ut.IsVisibleForPlayer)
                    ids.push(u.getID());
            }
        }
    } catch (eVS) {}
    if (ids.len() > 1) ids.sort();
    local buf = "";
    foreach (i, id in ids)
        buf += (i > 0 ? "," : "") + id;
    return buf;
};

F.markPlanBParkedTile <- function( _actor, _tileID )
{
    if (_actor == null || ::MSU.isNull(_actor) || _tileID < 0) return;
    local st = this.battleState();
    if (st == null) return;
    if (!("PlanBParked" in st) || st.PlanBParked == null) st.PlanBParked <- {};
    st.PlanBParked[_actor.getID()] <- {
        Round = ::Time.getRound(),
        Wait = _actor.isWaitActionSpent() ? 1 : 0,
        TileID = _tileID,
        VisSig = this.planBVisEnemySig()
    };
};

F.isPlanBParkedThisTurn <- function( _actor )
{
    if (_actor == null || ::MSU.isNull(_actor) || !_actor.isAlive() || !_actor.isPlacedOnMap()) return false;
    local st = this.battleState();
    if (st == null || !("PlanBParked" in st) || st.PlanBParked == null) return false;
    local aid = _actor.getID();
    if (!(aid in st.PlanBParked)) return false;
    local pk = st.PlanBParked[aid];
    if (pk == null || pk.Round != ::Time.getRound() || pk.Wait != (_actor.isWaitActionSpent() ? 1 : 0))
        return false;
    local mt = _actor.getTile();
    if (mt == null || mt.ID != pk.TileID)
        return false;
    // Fog reveal guard: if any new enemy appeared in vision, release the park lock immediately!
    if (pk.VisSig != this.planBVisEnemySig())
    {
        delete st.PlanBParked[aid];
        return false;
    }
    return true;
};

F.recordPlanBTurnTile <- function( _actor )
{
    if (_actor == null || ::MSU.isNull(_actor) || !_actor.isAlive() || !_actor.isPlacedOnMap()) return;
    local mt = _actor.getTile();
    if (mt == null) return;
    local st = this.battleState();
    if (st == null) return;
    if (!("PlanBTurnTiles" in st) || st.PlanBTurnTiles == null) st.PlanBTurnTiles <- {};
    local aid = _actor.getID();
    local rnd = ::Time.getRound();
    local wBit = _actor.isWaitActionSpent() ? 1 : 0;
    local vSig = this.planBVisEnemySig();
    local curX = mt.SquareCoords.X;
    local curY = mt.SquareCoords.Y;
    if (!(aid in st.PlanBTurnTiles) || st.PlanBTurnTiles[aid] == null
        || st.PlanBTurnTiles[aid].Round != rnd
        || st.PlanBTurnTiles[aid].Wait != wBit
        || st.PlanBTurnTiles[aid].VisSig != vSig)
    {
        st.PlanBTurnTiles[aid] <- {
            Round = rnd,
            Wait = wBit,
            VisSig = vSig,
            CurTileID = mt.ID,
            CurX = curX,
            CurY = curY,
            Prev = []
        };
        return;
    }
    local tr = st.PlanBTurnTiles[aid];
    if (tr.CurTileID != mt.ID)
    {
        local already = false;
        foreach (pt in tr.Prev)
        {
            if (pt[0] == tr.CurX && pt[1] == tr.CurY) { already = true; break; }
        }
        if (!already && tr.Prev.len() < 4)
            tr.Prev.push([tr.CurX, tr.CurY]);
        tr.CurTileID = mt.ID;
        tr.CurX = curX;
        tr.CurY = curY;
    }
};

F.getPlanBTurnPrevTiles <- function( _actor )
{
    if (_actor == null || ::MSU.isNull(_actor) || !_actor.isPlacedOnMap()) return [];
    local st = this.battleState();
    if (st == null || !("PlanBTurnTiles" in st) || st.PlanBTurnTiles == null) return [];
    local aid = _actor.getID();
    if (!(aid in st.PlanBTurnTiles) || st.PlanBTurnTiles[aid] == null) return [];
    local tr = st.PlanBTurnTiles[aid];
    if (tr.Round != ::Time.getRound() || tr.Wait != (_actor.isWaitActionSpent() ? 1 : 0) || tr.VisSig != this.planBVisEnemySig())
        return [];
    return tr.Prev;
};

// Gen 88 Round 5.2 (Table 1): Enumerate all live legal active actions on the current tactical state
// for 4-Table synchronization auditing (`Table 1 Live Legal -> Table 2 Rust Pre-Prune -> Table 3 Rust Post-Prune -> Table 4 Actual Exec`).
// Use the same visible-target predicate with and without audit logging.
F.planBDisarmTargets <- function(myTile, cpBag, visActors)
{
    local targets = [];
    foreach (vu in visActors) {
        if (vu.isAlliedWith(::Const.Faction.Player) || !vu.isAlive() || !vu.isPlacedOnMap()) continue;
        local vt = vu.getTile();
        if (vt == null) continue;
        local d = myTile.getDistanceTo(vt);
        if (d >= 1 && d <= 3 && ::Math.abs(myTile.Level - vt.Level) <= 1
            && !vu.isDisarmed() && !vu.getCurrentProperties().IsImmuneToDisarm
            && !vu.getSkills().hasSkill("effects.disarmed") && vu.getMainhandItem() != null
            && myTile.hasLineOfSightTo(vt, cpBag.getVision()))
            targets.push(vu);
    }
    return targets;
};

// Quote the whip after the planned swap, without equipping it during enumeration.
F.planBWhipFatigue <- function( props, skills, whip, offAfterSwap )
{
    if (!this.planBUsesFatigue(props)) return 0;
    local mult = 1.0, add = 0;
    try { mult = props.FatigueEffectMult.tofloat(); } catch (ignoredMult) {}
    try { add = props.FatigueOnSkillUse.tointeger(); } catch (ignoredAdd) {}
    try { if (props.IsSpecializedInCleavers) mult *= 0.75; } catch (ignoredSpec) {}
    if (offAfterSwap == null && ::Hooks.hasMod("mod_reforged") && skills.hasSkill("special.double_grip"))
    {
        // Reforged resolves hybrid weapon types before applying the grip bonus.
        local wt = ::Const.Items.WeaponType;
        if (whip.isDoubleGrippable() && whip.isWeaponType(wt.Cleaver)
            && !whip.isWeaponType(wt.Axe) && !whip.isWeaponType(wt.Dagger)
            && !whip.isWeaponType(wt.Flail) && !whip.isWeaponType(wt.Hammer)
            && !whip.isWeaponType(wt.Mace) && !whip.isWeaponType(wt.Spear)
            && !whip.isWeaponType(wt.Sword))
            mult *= 0.75;
    }
    return ::Math.max(0, ::Math.ceil(::Math.round((30.0 * mult + add) * 10.0) / 10.0).tointeger());
};

// Reforged stores Combo on the perk, including while it is hidden.
F.planBBagActionAP <- function( _skills )
{
    local combo = _skills.getSkillByID("perk.rf_combo");
    return (combo != null && combo.m.IsInEffect) ? 4 : 5;
}

F.enumerateLiveLegalActions <- function( _entity )
{
    local out = [];
    if (_entity == null || ::MSU.isNull(_entity) || !_entity.isAlive() || _entity.isDying() || !_entity.isPlacedOnMap())
        return out;
    local myTile = _entity.getTile();
    if (myTile == null)
        return out;
    local myPos = myTile.SquareCoords;
    local myID = _entity.getID();
    local mapSize = ::Tactical.getMapSize();
    local mapW = mapSize.X;
    local mapH = mapSize.Y;

    // Collect living player-visible actors once
    local visActors = [];
    try {
        local allInst = ::Tactical.Entities.getAllInstances();
        foreach (facArr in allInst)
        {
            if (facArr == null) continue;
            foreach (vu in facArr)
            {
                if (vu == null || ::MSU.isNull(vu) || !vu.isAlive() || vu.isDying() || !vu.isPlacedOnMap()) continue;
                local vt = vu.getTile();
                if (vt == null) continue;
                if (vu.isAlliedWith(::Const.Faction.Player) || vt.IsVisibleForPlayer)
                    visActors.push(vu);
            }
        }
    } catch (eELA0) {}

    try {
        local sks = _entity.getSkills();
        local allAct = sks.getAllSkillsOfType(::Const.SkillType.Active);
        foreach (ask in allAct)
        {
            if (ask == null || ask.isHidden() || !ask.isUsable() || !ask.isAffordable()) continue;
            local sid = ask.getID();
            local mechTarg = true;
            try { mechTarg = ask.m.IsTargeted; } catch (eMT) { mechTarg = ask.isTargeted(); }
            if (!mechTarg)
            {
                out.push({ skill_id = sid, target_id = myID, tile_x = myPos.X, tile_y = myPos.Y });
                continue;
            }
            local emittedActorTiles = {};
            foreach (vu in visActors)
            {
                local vt = vu.getTile();
                if (vt != null && ask.isUsableOn(vt, myTile))
                {
                    out.push({ skill_id = sid, target_id = vu.getID(), tile_x = vt.SquareCoords.X, tile_y = vt.SquareCoords.Y });
                    emittedActorTiles[vt.ID] <- true;
                }
            }
            local isTileOnly = false;
            try { isTileOnly = (ask.m.IsTargetingActor == false); } catch (eTA) {}
            local scanR = 2;
            try { scanR = ::Math.min(10, ::Math.max(2, ask.getMaxRange() + 1)); } catch (eELAR) {}
            local x0 = ::Math.max(0, myPos.X - scanR);
            local x1 = ::Math.min(mapW - 1, myPos.X + scanR);
            local y0 = ::Math.max(0, myPos.Y - scanR);
            local y1 = ::Math.min(mapH - 1, myPos.Y + scanR);
            for (local px = x0; px <= x1; ++px)
            {
                for (local py = y0; py <= y1; ++py)
                {
                    local tl = ::Tactical.getTileSquare(px, py);
                    if (tl == null || !tl.IsVisibleForPlayer) continue;
                    if (isTileOnly ? (tl.ID in emittedActorTiles) : tl.IsOccupiedByActor) continue;
                    if (ask.isUsableOn(tl, myTile))
                        out.push({ skill_id = sid, target_id = -1, tile_x = px, tile_y = py });
                }
            }
        }
    } catch (eELA1) {}

    // Gen 88 Round 5.3: Enumerate legal two-step `bag:*` actions (`bag:throw_net`, `bag:disarm`, `bag:<bomb>`)
    // when the item is in the bag and not already equipped!
    try {
        local sksBag = _entity.getSkills();
        local itemsBag = _entity.getItems();
        local curMainB = itemsBag.getItemAtSlot(::Const.ItemSlot.Mainhand);
        local curOffB = itemsBag.getItemAtSlot(::Const.ItemSlot.Offhand);
        local needDropMainB = (curMainB != null && curMainB.getBlockedSlotType() == ::Const.ItemSlot.Offhand);
        local cpBag = _entity.getCurrentProperties();
        local curApB = _entity.getActionPoints();
        local curFatB = _entity.getFatigue();
        local fatMaxB = _entity.getFatigueMax();
        local usesFatB = F.planBUsesFatigue(cpBag);
        local estActApB = F.planBBagActionAP(sksBag);
        local hasFreeOffTrB = false;
        try {
            local otB = sksBag.getSkillByID("perk.rf_offhand_training");
            if (otB != null && !otB.m.IsSpent) hasFreeOffTrB = true;
        } catch (eOTB) {}
        local fatMultB = 1.0, fatAddB = 0;
        try { fatMultB = cpBag.FatigueEffectMult.tofloat(); } catch (eFMB) { fatMultB = 1.0; }
        try { fatAddB = cpBag.FatigueOnSkillUse.tointeger(); } catch (eFAB) { fatAddB = 0; }
        local specThrB = false;
        try { specThrB = (cpBag.IsSpecializedInThrowing == true); } catch (eSTB) {}
        local function calcBagLegFat(_baseF, _specMult) {
            if (!usesFatB) return 0;
            local raw = _baseF.tofloat() * _specMult * fatMultB + fatAddB.tofloat();
            local r10 = ::Math.round(raw * 10.0) / 10.0;
            local c = ::Math.ceil(r10).tointeger();
            return c < 0 ? 0 : c;
        }
        local bagItems = itemsBag.getAllItemsAtSlot(::Const.ItemSlot.Bag);
        local bagCapOkB = (!needDropMainB || curOffB == null || this.emptyBagSlots(itemsBag) > 0);
        local seenBagKind = {};
        foreach (bi in bagItems)
        {
            if (bi == null) continue;
            local bid = bi.getID();
            local biLightB = false;
            try { biLightB = (bi.getStaminaModifier().tointeger() > -10); } catch (eBiLB) {}
            local effOffApB = (hasFreeOffTrB && biLightB && !needDropMainB && curOffB == null) ? 0 : estActApB;
            if (bagCapOkB && !("net" in seenBagKind) && (bid == "tool.throwing_net" || bid == "tool.reinforced_throwing_net") && sksBag.getSkillByID("actives.throw_net") == null)
            {
                local swL = [];
                if (needDropMainB) swL.push(curMainB);
                if (curOffB != null) swL.push(curOffB);
                swL.push(bi);
                local netFatB = calcBagLegFat(25, specThrB ? 0.75 : 1.0);
                if (itemsBag.isActionAffordable(swL) && curApB >= itemsBag.getActionCost(swL) + effOffApB && (!usesFatB || curFatB + netFatB <= fatMaxB))
                {
                    seenBagKind["net"] <- true;
                    local maxNetR = sksBag.hasSkill("perk.rf_angler") ? 3 : 2;
                    foreach (vu in visActors)
                    {
                        if (vu.isAlliedWith(::Const.Faction.Player)) continue;
                        local vt = vu.getTile();
                        if (vt == null) continue;
                        local d = myTile.getDistanceTo(vt);
                        local vp = vu.getCurrentProperties();
                        if (d >= 1 && d <= maxNetR && ::Math.abs(myTile.Level - vt.Level) <= 1 && !vp.IsRooted && !vp.IsImmuneToRoot)
                            out.push({ skill_id = "bag:throw_net", target_id = vu.getID(), tile_x = vt.SquareCoords.X, tile_y = vt.SquareCoords.Y });
                    }
                }
            }
            if (!("whip" in seenBagKind) && bid.find("whip") != null && !_entity.isDisarmed() && !sksBag.hasSkill("effects.disarmed") && sksBag.getSkillByID("actives.disarm") == null)
            {
                local needDropOffB = (curOffB != null && bi.getBlockedSlotType() == ::Const.ItemSlot.Offhand);
                local swW = [];
                if (curMainB != null) swW.push(curMainB);
                if (needDropOffB) swW.push(curOffB);
                swW.push(bi);
                local disFatB = F.planBWhipFatigue(cpBag, sksBag, bi, needDropOffB ? null : curOffB);
                if (itemsBag.isActionAffordable(swW) && (curMainB == null || !needDropOffB || this.emptyBagSlots(itemsBag) > 0)
                    && curApB >= itemsBag.getActionCost(swW) + estActApB && (!usesFatB || curFatB + disFatB <= fatMaxB))
                {
                    seenBagKind["whip"] <- true;
                    foreach (vu in this.planBDisarmTargets(myTile, cpBag, visActors)) {
                        local xy = vu.getTile().SquareCoords;
                        out.push({skill_id="bag:disarm", target_id=vu.getID(), tile_x=xy.X, tile_y=xy.Y});
                    }
                }
            }
            foreach (bSpec in [
                [0, "fire_bomb", "actives.throw_fire_bomb"],
                [1, "daze_bomb", "actives.throw_daze_bomb"],
                [2, "smoke_bomb", "actives.throw_smoke_bomb"],
                [3, "acid_flask", "actives.throw_acid_flask"],
                [4, "holy_water", "actives.throw_holy_water"],
                [5, "grave_chill_bomb", "actives.rf_throw_grave_chill_bomb"]
            ])
            {
                local bk = bSpec[1];
                if (!bagCapOkB || (bk in seenBagKind) || bid.find(bk) == null) continue;
                if (sksBag.getSkillByID(bSpec[2]) != null) continue;
                local swB = [];
                if (needDropMainB) swB.push(curMainB);
                if (curOffB != null) swB.push(curOffB);
                swB.push(bi);
                local bFat = calcBagLegFat(20, (bSpec[0] == 5 && specThrB) ? 0.75 : 1.0);
                if (itemsBag.isActionAffordable(swB) && curApB >= itemsBag.getActionCost(swB) + effOffApB && (!usesFatB || curFatB + bFat <= fatMaxB))
                {
                    seenBagKind[bk] <- true;
                    local bx0 = ::Math.max(0, myPos.X - 3);
                    local bx1 = ::Math.min(mapW - 1, myPos.X + 3);
                    local by0 = ::Math.max(0, myPos.Y - 3);
                    local by1 = ::Math.min(mapH - 1, myPos.Y + 3);
                    for (local px = bx0; px <= bx1; ++px)
                    {
                        for (local py = by0; py <= by1; ++py)
                        {
                            local dt = ::Tactical.getTileSquare(px, py);
                            if (dt == null || !dt.IsVisibleForPlayer) continue;
                            local d = myTile.getDistanceTo(dt);
                            if (bSpec[0] == 2 && d == 0)
                            {
                                out.push({ skill_id = "bag:" + bk, target_id = bSpec[0], tile_x = px, tile_y = py });
                                continue;
                            }
                            if (d < 1 || d > 3 || !myTile.hasLineOfSightTo(dt, cpBag.getVision())) continue;
                            if (bSpec[0] == 5 && (dt.Level > myTile.Level || ::Math.abs(myTile.Level - dt.Level) > 3 || !dt.IsOccupiedByActor)) continue;
                            if ((bSpec[0] == 3 || bSpec[0] == 4) && !dt.IsOccupiedByActor) continue;
                            out.push({ skill_id = "bag:" + bk, target_id = bSpec[0], tile_x = px, tile_y = py });
                        }
                    }
                }
            }
        }
    } catch (eELAB) {}

    try {
        if (::Tactical.TurnSequenceBar != null && ::Tactical.TurnSequenceBar.canEntityWait(_entity))
            out.push({ skill_id = "__wait__", target_id = -1, tile_x = myPos.X, tile_y = myPos.Y });
    } catch (eELAW) {}
    out.push({ skill_id = "__end_turn__", target_id = -1, tile_x = myPos.X, tile_y = myPos.Y });
    return out;
};

// Compact state signature for loop-proof 2nd-action re-search (tracks weapons, QH, loaded, buffs, passing-step & seals).
F.planBStateSig <- function( _actor )
{
    local sig = "";
    try {
        local sks = _actor.getSkills();
        local mIt = _actor.getMainhandItem();
        local oIt = _actor.getOffhandItem();
        local qSk = sks.getSkillByID("perk.quick_hands");
        if (qSk == null) qSk = sks.getSkillByID("perk.rf_hybridization");
        local qBit = (qSk != null && qSk.m.IsSpent) ? 1 : 0;
        local ldBit = 1;
        try { if (mIt != null && ("isLoaded" in mIt) && !mIt.isLoaded()) ldBit = 0; } catch (eLdS) {}
        local effBits = 0;
        if (sks.hasSkill("effects.rf_take_aim")) effBits = effBits | 1;
        if (sks.hasSkill("effects.shieldwall")) effBits = effBits | 2;
        if (sks.hasSkill("effects.spearwall")) effBits = effBits | 4;
        if (sks.hasSkill("effects.indomitable")) effBits = effBits | 8;
        if (sks.hasSkill("effects.riposte")) effBits = effBits | 16;
        if (sks.hasSkill("effects.adrenaline")) effBits = effBits | 32;
        if (sks.hasSkill("effects.rf_hold_steady")) effBits = effBits | 64;
        if (sks.hasSkill("effects.rf_between_the_eyes") || sks.hasSkill("effects.rf_cheap_trick")) effBits = effBits | 128;
        if (sks.hasSkill("effects.rf_sprint") || sks.hasSkill("effects.rf_blitzkrieg") || sks.hasSkill("effects.rf_onslaught")) effBits = effBits | 256;
        local smStSig = this.getSwordmasterStance(sks);
        if (smStSig == 1) effBits = effBits | 512;
        else if (smStSig == 2) effBits = effBits | 1024;
        else if (smStSig == 3) effBits = effBits | 2048;
        if (_actor.getCurrentProperties().IsRooted) effBits = effBits | 4096;
        if (sks.hasSkill("effects.rf_dented_armor")) effBits = effBits | 8192;
        if (sks.hasSkill("effects.rf_commanded")) effBits = effBits | 16384;
        if (sks.hasSkill("effects.rf_bearded_blade")) effBits = effBits | 32768;
        if (sks.hasSkill("effects.rf_follow_up")) effBits = effBits | 65536;
        local pRdy = 0;
        foreach (psid in ["actives.rf_passing_step", "actives.rf_gain_ground", "actives.rf_move_under_cover"])
        {
            local psS = sks.getSkillByID(psid);
            if (psS != null && !psS.isHidden() && psS.isUsable() && psS.isAffordable()) { pRdy = 1; break; }
        }
        local sealC = 0;
        foreach (slid in ["actives.bgp_seal_vanguard", "actives.bgp_seal_center", "actives.bgp_seal_shadow"])
        {
            local slS = sks.getSkillByID(slid);
            if (slS != null && !slS.isHidden() && slS.isUsable() && slS.isAffordable()) ++sealC;
        }
        // Gen 88 Round 6 (A7): dynamic perk/effect bits + fatigue so 0-AP state changes never collide on stepKey/rKey.
        local dynBits = 0;
        try { local skC = sks.getSkillByID("perk.rf_combo"); if (skC != null && skC.m.IsInEffect) dynBits = dynBits | 1; } catch (eS1) {}
        try { local skD = sks.getSkillByID("perk.rf_double_strike"); if (skD != null && skD.m.IsInEffect) dynBits = dynBits | 2; } catch (eS2) {}
        try { local skO = sks.getSkillByID("perk.rf_opportunist"); if (skO != null && skO.m.IsPrimed) dynBits = dynBits | 4; } catch (eS3) {}
        try {
            local skF = sks.getSkillByID("perk.rf_fresh_and_furious");
            if (skF != null)
            {
                if (skF.m.IsSpent) dynBits = dynBits | 8;
                if (skF.m.RequiresRecover) dynBits = dynBits | 16;
            }
        } catch (eS4) {}
        try { local skOT = sks.getSkillByID("perk.rf_offhand_training"); if (skOT != null && skOT.m.IsSpent) dynBits = dynBits | 32; } catch (eS5) {}
        try { local skTA = sks.getSkillByID("effects.rf_trip_artist"); if (skTA != null && skTA.m.IsSpent) dynBits = dynBits | 64; } catch (eS6) {}
        try { local skBV = sks.getSkillByID("actives.rf_bestial_vigor"); if (skBV != null && skBV.m.IsSpent) dynBits = dynBits | 128; } catch (eS7) {}
        local dcTgtSig = 0;
        try { local skDC = sks.getSkillByID("perk.rf_deep_cuts"); if (skDC != null && skDC.m.__TargetID != null) dcTgtSig = skDC.m.__TargetID.tointeger(); } catch (eS8) {}
        local retrSig = 0;
        try { local skRt = sks.getSkillByID("perk.rf_retribution"); if (skRt != null && skRt.m.Stacks > 0) retrSig = skRt.m.Stacks.tointeger(); } catch (eS9) {}
        local duoPidSig = 0;
        try {
            local skDu = sks.getSkillByID("perk.rf_dynamic_duo");
            if (skDu == null) skDu = sks.getSkillByID("effects.rf_dynamic_duo_partner");
            if (skDu != null)
            {
                local dpS = null;
                try { dpS = skDu.getPartner(); } catch (eS10a) {}
                if (dpS == null)
                {
                    try {
                        local psS = skDu.m.PartnerSkill;
                        if (psS != null && !::MSU.isNull(psS) && !::MSU.isNull(psS.getContainer()))
                            dpS = psS.getContainer().getActor();
                    } catch (eS10b) {}
                }
                if (dpS != null && !::MSU.isNull(dpS)) duoPidSig = dpS.getID();
            }
        } catch (eS10) {}
        local ggSig = "";
        try {
            local skGG = sks.getSkillByID("perk.bgp_gods_gaze");
            if (skGG != null)
                ggSig = "|" + skGG.m.APStacks + "," + skGG.m.MoveStacks + "," + skGG.m.ShellStacks + "," + skGG.m.StunCharges;
        } catch (eS11) {}
        local fatSig = _actor.getFatigue().tointeger();
        sig = (mIt != null ? mIt.getID() : "") + "|" + (oIt != null ? oIt.getID() : "") + "|" + qBit + "|" + ldBit + "|" + effBits + "|" + pRdy + "|" + sealC + "|" + dynBits + "|" + dcTgtSig + "|" + retrSig + "|" + duoPidSig + "|" + fatSig + ggSig;
    } catch (eES) {}
    return sig;
};

// Strict mapping at both evaluation and use. Inventory summons remain manual.
F.resolvePlanBUC <- function( actor, cmd )
{
    local kind = cmd.Kind;
    local selfCast = kind == "uc_consume_life" || kind == "uc_funeral_shrouds" || kind == "uc_wave_of_terror";
    local bite = kind == "uc_necrosavant_bite";
    local tileCast = kind == "uc_blood_flight" || kind == "uc_infect_corpse" || kind == "uc_raise_dead";
    if (kind == "uc_summon_minion") return { Error = "uc_item_summon_disabled" };
    if (!selfCast && !bite && !tileCast) return { Error = "uc_unknown_action" };
    local sidOk = ("SkillID" in cmd) && (cmd.SkillID == "actives." + kind
        || (kind == "uc_blood_flight" && cmd.SkillID == "actives.darkflight"));
    if (!sidOk) return { Error = "uc_skill_mismatch" };
    local skill = actor.getSkills().getSkillByID(cmd.SkillID);
    if (skill == null || skill.isHidden()) return { Error = "uc_skill_missing" };
    if (kind == "uc_raise_dead" && skill.getFatigueCost() != 0) return { Error = "uc_paid_summon_disabled" };
    if (!skill.isUsable()) return { Error = "uc_skill_unusable" };
    if (!skill.isAffordable()) return { Error = "uc_skill_unaffordable" };
    local origin = actor.getTile(), aim = origin;
    if (bite)
    {
        local target = cmd.TargetExtID >= 0 ? ::Tactical.getEntityByID(cmd.TargetExtID) : null;
        if (target == null || ::MSU.isNull(target) || !target.isAlive() || !target.isPlacedOnMap()
            || target.isAlliedWith(actor)) return { Error = "uc_target_missing" };
        aim = target.getTile();
    }
    else if (tileCast)
    {
        if (cmd.DestX < 0 || cmd.DestY < 0 || !::Tactical.isValidTileSquare(cmd.DestX, cmd.DestY))
            return { Error = "uc_invalid_tile" };
        aim = ::Tactical.getTileSquare(cmd.DestX, cmd.DestY);
    }
    if (!selfCast && (aim == null || !aim.IsVisibleForPlayer || !skill.isUsableOn(aim, origin)))
        return { Error = "uc_target_illegal" };
    return { Error = "", Skill = skill, Tile = aim, SelfCast = selfCast };
};

// Handle both English ("fire"/"miasma") and Chinese zdata_cn ("火焰"/"瘴气") tile effect Type strings.
F.isFireTileEffect <- function( _eff )
{
    return _eff != null && ("Type" in _eff) && (_eff.Type == "fire" || _eff.Type == "火焰");
};

F.isMiasmaTileEffect <- function( _eff )
{
    return _eff != null && ("Type" in _eff) && (_eff.Type == "miasma" || _eff.Type == "瘴气");
};

F.isPurePlanBMoveKind <- function( _ck )
{
    return _ck == "move_cover" || _ck == "move_flank" || _ck == "move_engage"
        || _ck == "move_retreat" || _ck == "move_screen" || _ck == "move_anti_charge"
        || _ck == "move_occupy_corpse";
};

// Only query for emergency low-AP moves if the live navigator can finish a safe path.
F.planBFireExit <- function( actor, origin, target = null )
{
    if (origin == null || origin.Properties == null || !this.isFireTileEffect(origin.Properties.Effect)) return false;
    local p = actor.getCurrentProperties(), ap = actor.getActionPoints();
    if (ap < 1 || p.IsRooted || p.IsStunned) return false;
    try { if (p.IsImmuneToFire) return false; } catch (ignore) {}
    local factions = actor.getAlliedFactions();
    if (origin.getZoneOfControlCountOtherThan(factions) > 0) return false;
    local nav = ::Tactical.getNavigator();
    local settings = this.navSettings(actor, nav);
    local fat = actor.getFatigueMax() - actor.getFatigue();
    local queue = target == null ? [origin] : [target];
    local seen = {};
    seen[origin.ID] <- true;
    for (local i = 0; i < queue.len(); ++i)
    {
        local tile = queue[i];
        if (tile.ID != origin.ID && tile.IsDiscovered && tile.IsEmpty
            && (!this.isFireTileEffect(tile.Properties.Effect) && !this.isMiasmaTileEffect(tile.Properties.Effect))
            && tile.getZoneOfControlCountOtherThan(factions) == 0 && nav.findPath(origin, tile, settings, 0))
        {
            local cost = nav.getCostForPath(actor, settings, ap, fat);
            if (cost.IsComplete && cost.End != null && cost.End.ID == tile.ID) return true;
        }
        if (target != null || (tile.ID != origin.ID && origin.getDistanceTo(tile) >= ::Math.min(3, ap))) continue;
        for (local d = 0; d < 6; ++d)
        {
            if (!tile.hasNextTile(d)) continue;
            local nb = tile.getNextTile(d);
            if (nb.ID in seen) continue;
            seen[nb.ID] <- true;
            queue.push(nb);
        }
    }
    return false;
};

// Decide whether to trigger a live Plan B `/plan_b_decide` query for this actor/step.
// Returns "macro", "atomic", or null (strictly public obs; zero FoW leakage; full-round Phase 3!).
F.shouldQueryPlanB <- function( _actor, _agent )
{
    if (!this.Rollout.ServerOnline) return null;
    if (_actor == null || ::MSU.isNull(_actor) || !_actor.isAlive() || _actor.isDying() || !_actor.isPlacedOnMap()) return null;
    if (_actor.getFaction() != ::Const.Faction.Player) return null;
    if (_actor.getMoraleState() == ::Const.MoraleState.Fleeing || ::Tactical.State.isAutoRetreat()) return null;
    local sks0 = _actor.getSkills();
    local curRound = ::Time.getRound();
    local canSWWait = (!_actor.isWaitActionSpent() && sks0.hasSkill("perk.rf_second_wind")
        && _actor.getActionPoints() < ::Math.min(4, _actor.getActionPointsMax()));
    local has0APPass = false;
    if (!_actor.getCurrentProperties().IsRooted)
    {
        foreach (psid0 in ["actives.rf_passing_step", "actives.rf_gain_ground", "actives.rf_move_under_cover"])
        {
            local ps0 = sks0.getSkillByID(psid0);
            if (ps0 != null && !ps0.isHidden() && ps0.isUsable() && ps0.isAffordable() && ps0.getActionPointCost() <= 0)
            {
                has0APPass = true;
                break;
            }
        }
    }
    local has0APSeal = false;
    if (curRound <= 1)
    {
        foreach (slid0 in ["actives.bgp_seal_vanguard", "actives.bgp_seal_center", "actives.bgp_seal_shadow"])
        {
            local sl0 = sks0.getSkillByID(slid0);
            if (sl0 != null && !sl0.isHidden() && sl0.isUsable() && sl0.isAffordable())
            {
                has0APSeal = true;
                break;
            }
        }
    }
    // A2 + Round 6: Allow low-AP (0-3 AP) Plan B queries whenever ANY usable & affordable active skill fits current AP
    // (0-AP seals/Offhand Training/Bestial Vigor/Dynamic Duo/Opportunist, 1-AP Adrenaline, 2-3 AP follow-ups, etc.)
    local hasLowAPAct = canSWWait || has0APPass || has0APSeal;
    local myTPre = _actor.getTile();
    local fireExit = _actor.getActionPoints() <= 3 && this.planBFireExit(_actor, myTPre);
    if (fireExit) hasLowAPAct = true;
    if (!hasLowAPAct && _actor.getActionPoints() <= 3)
    {
        try {
            local curAP0L = _actor.getActionPoints();
            foreach (askLow in sks0.getAllSkillsOfType(::Const.SkillType.Active))
            {
                if (askLow != null && !askLow.isHidden() && askLow.isUsable() && askLow.isAffordable()
                    && askLow.getActionPointCost() <= curAP0L)
                {
                    local lsid = askLow.getID();
                    if (lsid == "" || lsid == "actives.hand_to_hand" || lsid == "actives.companions_tame"
                        || lsid == "actives.leash_companion" || lsid == "actives.rf_en_garde_toggle") continue;
                    if (this.isUnleashPetSkillID(lsid) && !this.hasValidUnleashTile(askLow, myTPre)) continue;
                    hasLowAPAct = true;
                    break;
                }
            }
        } catch (eLowAP) {}
    }
    if (_actor.getCurrentProperties().IsStunned || (_actor.getActionPoints() < 2 && !hasLowAPAct)) return null;

    local info = this.assessBattle(_actor, _agent);
    local visActive = 0;
    local soleFoe = null;
    local minFoeDist = 99;
    local anyWoundedFoe = false;
    local myT0 = _actor.getTile();
    foreach (foe in info.Enemies)
    {
        if (foe.getMoraleState() != ::Const.MoraleState.Fleeing)
        {
            ++visActive;
            soleFoe = foe;
            if (foe.getHitpointsPct() <= 0.60) anyWoundedFoe = true;
            if (myT0 != null && foe.getTile() != null)
            {
                local df0 = myT0.getDistanceTo(foe.getTile());
                if (df0 < minFoeDist) minFoeDist = df0;
            }
        }
    }
    if (visActive < 1) return null;
    if (!fireExit && visActive == 1 && curRound <= 4 && soleFoe != null && soleFoe.getTile() != null)
    {
        local myZoc0 = myT0 != null ? myT0.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) : 0;
        local minAllyD0 = 99;
        foreach (al0 in info.Brothers)
        {
            if (al0 != null && !::MSU.isNull(al0) && al0.isAlive() && al0.getTile() != null)
            {
                local da0 = al0.getTile().getDistanceTo(soleFoe.getTile());
                if (da0 < minAllyD0) minAllyD0 = da0;
            }
        }
        local fSk0 = soleFoe.getSkills();
        local soleThreat = soleFoe.isArmedWithRangedWeapon()
            || this.isPlanBHighThreat(soleFoe)
            || this.isPlanBHvtCasterOrSniper(soleFoe)
            || fSk0.hasSkill("racial.champion")
            || soleFoe.ClassName == "orc_berserker"
            || fSk0.hasSkill("actives.charge");
        if (myZoc0 == 0 && minAllyD0 > 7 && !soleThreat) return null;
    }

    local st = this.battleState();
    // Never issue a 2nd search while an unconsumed 1st atomic command for this actor is still waiting to execute!
    if (st.PlanBAtomicCmd != null && st.PlanBAtomicCmd.Round == curRound && st.PlanBAtomicCmd.ActorID == _actor.getID())
        return null;
    if (this.PlanB.DoneRound != curRound)
    {
        this.PlanB.DoneRound = curRound;
        this.PlanB.DoneKeys = {};
    }

    // Tier 1 (Gen 78 Phase 1): Macro Team Regime search STRICTLY on R1 and R2 (when R1 had fog) to eliminate OOD thrashing!
    if (!(curRound in st.PlanBMacroRounds))
    {
        if (curRound == 1)
        {
            st.PlanBR1HadUndisc = info.HasUndiscovered;
            return "macro";
        }
        if (curRound == 2 && st.PlanBR1HadUndisc)
            return "macro";
    }

    // Tier 2 (Gen 82): Full-round Multi-Unit Atomic PUCT query + loop-proof 2nd-action re-search!
    local isMentor = this.isCasterRole(_actor);
    local curAP0 = _actor.getActionPoints();
    local curTileID0 = myT0 != null ? myT0.ID : -1;
    local equipSig0 = this.planBStateSig(_actor);
    local segKey = curRound + ":" + _actor.getID() + ":" + (_actor.isWaitActionSpent() ? 1 : 0);
    local allowSegSearch = true;
    if (segKey in st.PlanBAtomicDone)
    {
        local prevSeg = st.PlanBAtomicDone[segKey];
        if (typeof prevSeg != "table")
        {
            allowSegSearch = false;
        }
        else if (curAP0 > prevSeg.AP && !prevSeg.BskUsed)
        {
            allowSegSearch = (curAP0 >= 3 || hasLowAPAct);
        }
        else
        {
            local prevPaid0 = ("PaidCount" in prevSeg) ? prevSeg.PaidCount : prevSeg.Count;
            local apSpent0 = prevSeg.AP - curAP0;
            local progressed0 = (curAP0 < prevSeg.AP) || (curTileID0 != prevSeg.TileID) || (equipSig0 != prevSeg.EquipSig);
            local myZocSeg = myT0 != null ? myT0.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) : 0;
            local has0APQH = false;
            try {
                local qh0 = sks0.getSkillByID("perk.quick_hands");
                if (qh0 == null) qh0 = sks0.getSkillByID("perk.rf_hybridization");
                if (qh0 != null && !qh0.m.IsSpent && !::BGP.hasShield(_actor)) has0APQH = true;
            } catch (eQ0) {}
            local canRng2APStep = (curAP0 >= 2 && myZocSeg == 0 && !_actor.getCurrentProperties().IsRooted
                && this.isRangedRole(_actor) && info.EngagedBrothers >= 1);
            local minAP2nd = 3;
            if (has0APPass || has0APQH || has0APSeal || hasLowAPAct) minAP2nd = 0;
            else if (canSWWait || canRng2APStep || (sks0.hasSkill("actives.rf_take_aim") && !sks0.hasSkill("effects.rf_take_aim"))) minAP2nd = 2;
            local key2nd0 = (curTileID0 != prevSeg.TileID) || (equipSig0 != prevSeg.EquipSig) || has0APPass || has0APSeal || hasLowAPAct || canRng2APStep
                || (_actor.getHitpointsPct() < 0.58) || (myZocSeg >= 1) || (curAP0 >= 3);
            local underCountCap = isMentor
                ? (prevPaid0 < 3 && prevSeg.Count < 4 && (curAP0 >= 3 || hasLowAPAct))
                : (prevPaid0 < 3 && prevSeg.Count < 4);
            if (!underCountCap || curAP0 < minAP2nd || apSpent0 < 0 || apSpent0 > 8 || !progressed0 || !key2nd0)
                allowSegSearch = false;
        }
    }
    if (allowSegSearch)
    {
        local myT = _actor.getTile();
        local myZoc = myT != null ? myT.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) : 0;
        local fatPct = _actor.getFatigue().tofloat() / ::Math.maxf(1.0, _actor.getFatigueMax().tofloat());
        local hpPct = _actor.getHitpointsPct();
        local sks = _actor.getSkills();
        // Never preempt a Bannerman's Rally when any nearby living ally is Breaking/Fleeing!
        if (sks.hasSkill("actives.rally_the_troops") && _actor.getActionPoints() >= 5 && myT != null)
        {
            foreach (alR in info.Brothers)
            {
                if (alR != null && !::MSU.isNull(alR) && alR.isAlive() && !alR.getFlags().has("undead")
                    && alR.getMoraleState() <= ::Const.MoraleState.Breaking
                    && myT.getDistanceTo(alR.getTile()) <= 4)
                    return null;
            }
        }
        local highLev = false;
        if (isMentor)
        {
            // Plan B now directly models both `unleash_companion` (kind=71) and free `mentor_summon` (kind=24)
            // with live `skTileOk`; always evaluate Mentor atomic turns with >=3 AP or low-AP options.
            if (_actor.getActionPoints() >= 3 || hasLowAPAct)
                highLev = true;
        }
        else if (has0APPass || has0APSeal || hasLowAPAct) highLev = true;
        else if (_actor.getCurrentProperties().IsRooted && _actor.getActionPoints() >= 4) highLev = true;
        else if (sks.hasSkill("racial.pale_ghost") && _actor.getActionPoints() >= 4) highLev = true;
        else if (!_actor.isWaitActionSpent() && sks.hasSkill("perk.rf_second_wind")
            && _actor.getActionPoints() < ::Math.min(4, _actor.getActionPointsMax())) highLev = true;
        else if (myZoc >= 2 || (myZoc >= 1 && hpPct < 0.55)) highLev = true;
        else if (fatPct >= 0.55 && _actor.getActionPoints() >= _actor.getActionPointsMax() && sks.hasSkill("actives.recover")) highLev = true;
        else if (sks.hasSkill("actives.rotation") || sks.hasSkill("actives.rf_cover_ally")
            || (myZoc >= 1 && (sks.hasSkill("actives.footwork") || sks.hasSkill("actives.rf_pocket_sand_skill") || sks.hasSkill("actives.throw_dirt"))))
        {
            if (myZoc >= 1) highLev = true;
            else
            {
                foreach (al in info.Brothers)
                {
                    if (al != null && !::MSU.isNull(al) && al.isAlive() && al.getID() != _actor.getID()
                        && myT.getDistanceTo(al.getTile()) == 1
                        && al.getTile().getZoneOfControlCountOtherThan(al.getAlliedFactions()) >= 1
                        && (al.getHitpointsPct() < 0.55 || this.isCasterRole(al)))
                    {
                        highLev = true;
                        break;
                    }
                }
            }
        }
        else if (sks.hasSkill("actives.rf_arrow_to_the_knee") && myZoc == 0 && _actor.getActionPoints() >= 4)
            highLev = true;
        else
        {
            local hasMeleeCC = sks.hasSkill("actives.strike_down")
                || sks.hasSkill("actives.knock_out")
                || sks.hasSkill("actives.knock_back")
                || sks.hasSkill("actives.pale_heavy_stomp")
                || sks.hasSkill("actives.pale_rending_pounce");
            local hasNetCC = sks.hasSkill("actives.throw_net");
            local hasWhipCC = sks.hasSkill("actives.disarm") || sks.hasSkill("actives.hook");
            if (!hasNetCC || !hasWhipCC)
            {
                try {
                    foreach (bi in _actor.getItems().getAllItemsAtSlot(::Const.ItemSlot.Bag))
                    {
                        if (bi == null) continue;
                        local bid = bi.getID();
                        if (bid == "tool.throwing_net" || bid == "tool.reinforced_throwing_net") hasNetCC = true;
                        else if (bid.find("whip") != null) hasWhipCC = true;
                    }
                } catch (eCB) {}
            }
            if (hasMeleeCC && myZoc >= 1 && _actor.getActionPoints() >= 4) highLev = true;
            else if ((hasNetCC || hasWhipCC) && (myZoc >= 1 || curRound >= 2))
            {
                local maxCCD = hasWhipCC ? 3 : 2;
                foreach (foe in info.Enemies)
                {
                    if (foe.getMoraleState() != ::Const.MoraleState.Fleeing && myT.getDistanceTo(foe.getTile()) <= maxCCD)
                    {
                        highLev = true;
                        break;
                    }
                }
            }
            if (!highLev && myZoc >= 1 && sks.hasSkill("actives.rf_shield_bash") && _actor.getActionPoints() >= 4
                && (_actor.getFlags().has("undead") || (_actor.getFatigueMax() - _actor.getFatigue()) >= 45))
            {
                foreach (foe in info.Enemies)
                {
                    if (foe.getMoraleState() != ::Const.MoraleState.Fleeing && myT.getDistanceTo(foe.getTile()) == 1
                        && !foe.getCurrentProperties().IsStunned && !foe.getCurrentProperties().IsImmuneToDaze
                        && (F.isHeavyMeleeThreat(foe) || foe.getSkills().hasSkill("racial.champion")))
                    {
                        highLev = true;
                        break;
                    }
                }
            }
            if (!highLev && myZoc >= 1 && sks.hasSkill("actives.split_shield") && _actor.getActionPoints() >= 4)
            {
                foreach (foe in info.Enemies)
                {
                    if (foe.getMoraleState() != ::Const.MoraleState.Fleeing && myT.getDistanceTo(foe.getTile()) == 1
                        && ::BGP.hasShield(foe) && (foe.getSkills().hasSkill("effects.shieldwall") || foe.getSkills().hasSkill("racial.champion")))
                    {
                        highLev = true;
                        break;
                    }
                }
            }
        }
        // Gen 80 Phase 0 Sim-to-Real alignment: mirror `plan_b_policy.py` `broad_atomic_triggers`
        // (Stance-vs-Attack, Multi-Target Focus-Fire >=2 foes in weapon range, Decapitate / Aimed Shot / Take Aim)
        if (!highLev && myT != null)
        {
            local apNow = _actor.getActionPoints();
            if (myZoc >= 1 && apNow >= 4)
            {
                if ((::BGP.hasShield(_actor) && sks.hasSkill("actives.shieldwall") && !sks.hasSkill("effects.shieldwall"))
                    || (sks.hasSkill("actives.indomitable") && !sks.hasSkill("effects.indomitable") && apNow >= 5)
                    || (sks.hasSkill("actives.adrenaline") && !sks.hasSkill("effects.adrenaline")))
                {
                    highLev = true;
                }
            }
            if (!highLev)
            {
                local mainItem = null;
                local isRng = false;
                local is2H = false;
                local priMaxR = 1;
                try {
                    mainItem = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
                    if (mainItem != null)
                    {
                        isRng = mainItem.isItemType(::Const.Items.ItemType.RangedWeapon);
                        is2H = mainItem.isItemType(::Const.Items.ItemType.TwoHanded);
                        local rm = mainItem.getRangeMax();
                        if (rm > 0) priMaxR = rm;
                        else if (isRng) priMaxR = 6;
                    }
                } catch (eMI) {}
                local priAP = is2H ? 6 : 4;
                local priMinR = isRng ? 2 : 1;
                if (apNow >= priAP && (!isRng || myZoc == 0))
                {
                    local nInRange = 0;
                    foreach (foe in info.Enemies)
                    {
                        if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                        local ft = foe.getTile();
                        if (ft == null) continue;
                        local d = myT.getDistanceTo(ft);
                        local dl = myT.Level - ft.Level;
                        local maxREff = priMaxR + (isRng && dl > 0 ? dl : 0);
                        if (d >= priMinR && d <= maxREff && (isRng || ::Math.abs(dl) <= 1))
                        {
                            ++nInRange;
                            if (nInRange >= 2)
                            {
                                highLev = true;
                                break;
                            }
                        }
                    }
                }
                if (!highLev && sks.hasSkill("actives.decapitate") && myZoc >= 1 && apNow >= priAP)
                {
                    foreach (foe in info.Enemies)
                    {
                        if (foe.getMoraleState() != ::Const.MoraleState.Fleeing && foe.getTile() != null
                            && myT.getDistanceTo(foe.getTile()) == 1 && foe.getHitpointsPct() <= 0.65)
                        {
                            highLev = true;
                            break;
                        }
                    }
                }
                if (!highLev && isRng && myZoc == 0)
                {
                    local unloadedRng = false;
                    try { if (mainItem != null && ("isLoaded" in mainItem) && !mainItem.isLoaded()) unloadedRng = true; } catch (eULR) {}
                    if ((sks.hasSkill("actives.aimed_shot") && apNow >= 7)
                        || (sks.hasSkill("actives.rf_take_aim") && !sks.hasSkill("effects.rf_take_aim") && apNow >= 5)
                        || (sks.hasSkill("effects.rf_take_aim") && apNow >= 3)
                        || (unloadedRng && (sks.hasSkill("actives.reload_bolt") || sks.hasSkill("actives.reload_handgonne")) && apNow >= 4))
                    {
                        highLev = true;
                    }
                }
                if (!highLev && sks.hasSkill("actives.rf_hold_steady") && apNow >= 7)
                {
                    local hsSk = sks.getSkillByID("actives.rf_hold_steady");
                    if (hsSk != null && !hsSk.isHidden() && hsSk.isUsable() && hsSk.isAffordable()) highLev = true;
                }
                if (!highLev && apNow >= 3 && (myZoc >= 1 || minFoeDist <= 2 || (isRng && myZoc == 0)) && this.secondaryRolloutSkill(_actor) != null)
                {
                    highLev = true;
                }
                if (!highLev && curRound <= 2 && myZoc == 0 && apNow >= 3 && sks.hasSkill("actives.release_falcon"))
                {
                    local flcSk = sks.getSkillByID("actives.release_falcon");
                    if (flcSk != null && !flcSk.isHidden() && flcSk.isUsable() && flcSk.isAffordable()) highLev = true;
                }
                if (!highLev && apNow >= 3)
                {
                    foreach (tacId in [
                        "actives.rf_command", "actives.rf_encourage", "actives.bgp_discerning",
                        "actives.rf_blitzkrieg", "actives.rf_onslaught", "actives.bgp_hunting_hour",
                        "actives.rf_hook_shield", "actives.rf_swordmaster_tackle", "actives.rf_line_breaker",
                        "actives.line_breaker", "actives.rf_line_breaker_onslaught", "actives.rf_swordmaster_push_through",
                        "actives.voice_of_davkul", "actives.berserker_mushrooms", "actives.eat_mushrooms",
                        "actives.coat_poison", "actives.coat_spider_poison",
                        "actives.sb_heal_skill", "actives.sb_miracle_skill", "actives.sb_puri_skill",
                        "actives.pale_marrow_paste", "actives.rf_ancestral_summons",
                        "actives.rf_adjust_dented_armor", "actives.rf_adjust_dented_armor_ally"
                    ])
                    {
                        local tSk = sks.getSkillByID(tacId);
                        if (tSk != null && !tSk.isHidden() && tSk.isUsable() && tSk.isAffordable())
                        {
                            highLev = true;
                            break;
                        }
                    }
                    // Cover all pet-unleash skills via `isUnleashPetSkillID` with contact/emergency gating for non-Lich pets.
                    if (!highLev)
                    {
                        local isLichCarrier = false;
                        try {
                            local accU = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
                            if (accU != null && ("PaleSovereign" in ::getroottable()) && ::PaleSovereign.isActive() && ::PaleSovereign.isLich(accU))
                                isLichCarrier = true;
                        } catch (eLU) {}
                        local petWindowOk = isLichCarrier
                            || myZoc >= 1
                            || curRound >= 5
                            || (curRound >= 2 && minFoeDist <= 4 && info != null && ("EngagedBrothers" in info) && info.EngagedBrothers >= 1)
                            || (_actor.getHitpointsPct() <= 0.50 && minFoeDist <= 3);
                        if (!petWindowOk && info != null && ("Brothers" in info) && info.Brothers != null)
                        {
                            // Check if any allied squishy/ranged within 2 hexes is already pinned in enemy ZoC.
                            foreach (alP in info.Brothers)
                            {
                                if (alP == null || ::MSU.isNull(alP) || !alP.isAlive() || alP.getID() == _actor.getID()) continue;
                                local atP = alP.getTile();
                                if (atP == null || myT.getDistanceTo(atP) > 2) continue;
                                if ((alP.isArmedWithRangedWeapon() || this.isCasterRole(alP))
                                    && atP.getZoneOfControlCountOtherThan(alP.getAlliedFactions()) >= 1)
                                {
                                    petWindowOk = true;
                                    break;
                                }
                            }
                        }
                        if (petWindowOk)
                        {
                            local allActPet = sks.getAllSkillsOfType(::Const.SkillType.Active);
                            foreach (pSk in allActPet)
                            {
                                if (pSk == null || pSk.isHidden() || !pSk.isUsable() || !pSk.isAffordable()) continue;
                                if (this.isUnleashPetSkillID(pSk.getID()) && this.hasValidUnleashTile(pSk, myT))
                                {
                                    highLev = true;
                                    break;
                                }
                            }
                        }
                    }
                }
                if (!highLev && apNow >= 5)
                {
                    foreach (bId in [
                        "actives.throw_fire_bomb", "actives.throw_daze_bomb", "actives.throw_smoke_bomb",
                        "actives.throw_acid_flask", "actives.throw_holy_water",
                        "actives.sling_fire_bomb", "actives.sling_daze_bomb", "actives.sling_smoke_bomb",
                        "actives.sling_acid_flask", "actives.sling_holy_water",
                        "actives.rf_sling_fire_bomb", "actives.rf_sling_daze_bomb", "actives.rf_sling_smoke_bomb",
                        "actives.rf_sling_acid_flask", "actives.rf_sling_holy_water"
                    ])
                    {
                        local bSk = sks.getSkillByID(bId);
                        if (bSk != null && !bSk.isHidden() && bSk.isUsable() && bSk.isAffordable()) { highLev = true; break; }
                    }
                    if (!highLev)
                    {
                        try {
                            foreach (biB in _actor.getItems().getAllItemsAtSlot(::Const.ItemSlot.Bag))
                            {
                                if (biB == null) continue;
                                local bidB = biB.getID();
                                if (bidB.find("fire_bomb") != null || bidB.find("daze_bomb") != null || bidB.find("smoke_bomb") != null
                                    || bidB.find("acid_flask") != null || bidB.find("holy_water") != null)
                                {
                                    highLev = true;
                                    break;
                                }
                            }
                        } catch (eBBg) {}
                    }
                }
                if (!highLev && apNow >= 4 && myT != null && (sks.hasSkill("actives.break_ally_free") || sks.hasSkill("actives.wake_ally") || sks.hasSkill("actives.bandage_ally") || sks.hasSkill("actives.rf_adjust_dented_armor_ally")))
                {
                    foreach (alResc in info.Brothers)
                    {
                        if (alResc != null && !::MSU.isNull(alResc) && alResc.isAlive() && alResc.getTile() != null
                            && myT.getDistanceTo(alResc.getTile()) == 1)
                        {
                            local rSks = alResc.getSkills();
                            if (rSks.hasSkill("effects.sleeping") || alResc.getCurrentProperties().IsRooted || rSks.hasSkill("effects.bleeding"))
                            {
                                highLev = true;
                                break;
                            }
                        }
                    }
                }
                if (!highLev && apNow >= 3 && minFoeDist <= 4)
                {
                    if (myZoc >= 1 && (sks.hasSkill("actives.swing") || sks.hasSkill("actives.rf_cleaving_swing") || sks.hasSkill("actives.shatter")
                        || sks.hasSkill("actives.sweep") || sks.hasSkill("actives.split") || sks.hasSkill("actives.rf_cleaving_split")
                        || sks.hasSkill("actives.split_axe") || sks.hasSkill("actives.thresh") || sks.hasSkill("actives.round_swing")
                        || sks.hasSkill("actives.puncture") || sks.hasSkill("actives.riposte")))
                    {
                        highLev = true;
                    }
                    else if (minFoeDist <= 2 && (sks.hasSkill("actives.reap") || sks.hasSkill("actives.riposte")))
                    {
                        highLev = true;
                    }
                    else if (minFoeDist <= 3 && sks.hasSkill("actives.rf_swordmaster_charge") && apNow >= 5)
                    {
                        highLev = true;
                    }
                    else if (myZoc == 0 && sks.hasSkill("actives.fire_handgonne"))
                    {
                        highLev = true;
                    }
                    else if ((myZoc >= 1 || (curRound >= 3 && minFoeDist <= 3)) && (sks.hasSkill("perk.quick_hands") || sks.hasSkill("perk.rf_hybridization")))
                    {
                        try {
                            local qhS = sks.getSkillByID("perk.quick_hands");
                            if (qhS == null) qhS = sks.getSkillByID("perk.rf_hybridization");
                            if (qhS != null && !qhS.m.IsSpent) highLev = true;
                        } catch (eQHT) {}
                    }
                }
                if (!highLev && myZoc == 0 && apNow >= 4 && minFoeDist >= 2 && minFoeDist <= 10)
                {
                    if (curRound <= 5 || (minFoeDist <= 5 && (apNow >= 4 || hpPct < 0.62 || anyWoundedFoe)))
                        highLev = true;
                }
                // Gen 84 Pure Plan B coverage: any actionable brother in weapon or immediate clash range queries Plan B!
                if (!highLev && apNow >= 4 && (myZoc >= 1 || minFoeDist <= 5))
                    highLev = true;
            }
        }
        if (highLev)
            return "atomic";
    }
    return null;
};


// Keep navigation telemetry on the command, including rejections before travel.
F.activeNavAudit <- null;
F.traceNavCost <- function(actor, cmd, cost, skill = null, preview = null)
{
    if (cmd == null || !this.PlanB.Audit4Table) return;
    try {
        local d = ("NavAudit" in cmd) ? cmd.NavAudit : {path = [], climbs = 0};
        cmd.NavAudit <- d;
        local t = actor.getTile();
        d.start_x <- t.SquareCoords.X;
        d.start_y <- t.SquareCoords.Y;
        d.start_level <- t.Level;
        d.ap <- actor.getActionPoints();
        d.fat <- actor.getFatigue();
        d.fat_room <- actor.getFatigueMax() - actor.getFatigue();
        local phase = preview == null ? "travel_" : "preview_";
        d[phase+"tiles"] <- cost.Tiles;
        d[phase+"ap"] <- cost.ActionPointsRequired;
        d[phase+"fat"] <- cost.FatigueRequired;
        if (cost.End != null) {
            d[phase+"x"] <- cost.End.SquareCoords.X;
            d[phase+"y"] <- cost.End.SquareCoords.Y;
        }
        if (preview != null) {
            d.skill_ap <- skill.getActionPointCost();
            d.skill_fat <- skill.getFatigueCost();
            d.after_ap <- preview.AP;
            d.after_fat <- preview.Fat;
            local va = actor.getSkills().getSkillByID("perk.rf_vigorous_assault");
            d.va_tiles <- va == null ? -1 : va.m.NumTilesMoved;
        }
    } catch (ignoreNav) {}
};

F.recordPlanBExecAudit <- function( _pbState, _status, _cmd, _actualSkillId, _actualTargetExtId, _actualTileX, _actualTileY, _reason, _deltas = null )
{
    if (_pbState == null) return;
    local reqId = (_cmd != null && ("ReqID" in _cmd)) ? _cmd.ReqID : -1;
    local actorId = (_cmd != null && ("ActorID" in _cmd)) ? _cmd.ActorID : -1;
    local fromBag = (_cmd != null && ("FromBagStep2" in _cmd) && _cmd.FromBagStep2 == true);
    local reqSid = (_cmd != null && ("OrigSkillID" in _cmd) && _cmd.OrigSkillID != null && _cmd.OrigSkillID != "")
        ? _cmd.OrigSkillID
        : ((_cmd != null && ("SkillID" in _cmd) && _cmd.SkillID != null) ? _cmd.SkillID : "");
    local stepKeyStr = (_cmd != null && ("StepKey" in _cmd) && _cmd.StepKey != null) ? _cmd.StepKey : "";
    local prevStepKeyStr = (_cmd != null && ("PrevStepKey" in _cmd) && _cmd.PrevStepKey != null) ? _cmd.PrevStepKey : "";
    local rec = {
        ReqID = reqId,
        ActorID = actorId,
        Round = ::Time.getRound(),
        Status = _status != null ? _status : "",
        FromBag = fromBag,
        StepKey = stepKeyStr,
        PrevStepKey = prevStepKeyStr,
        ReqKind = (_cmd != null && ("Kind" in _cmd) && _cmd.Kind != null) ? _cmd.Kind : "",
        ReqSkillID = reqSid,
        ReqTargetExtID = (_cmd != null && ("TargetExtID" in _cmd)) ? _cmd.TargetExtID : -1,
        ReqDestX = (_cmd != null && ("DestX" in _cmd)) ? _cmd.DestX : -1,
        ReqDestY = (_cmd != null && ("DestY" in _cmd)) ? _cmd.DestY : -1,
        ActualSkillID = _actualSkillId != null ? _actualSkillId : "",
        ActualTargetExtID = _actualTargetExtId,
        ActualTileX = _actualTileX,
        ActualTileY = _actualTileY,
        Reason = _reason != null ? _reason : ""
    };
    _pbState.PlanBLastExecAudit <- rec;
    if (this.PlanB.Audit4Table)
    {
        local deltaJson = "";
        if (_deltas != null && typeof _deltas == "table")
        {
            foreach (dk in [
                "ap_before", "ap_after", "fat_before", "fat_after", "tile_before", "tile_after", "actor_tile_x", "actor_tile_y", "aim_tile_x", "aim_tile_y", "move_complete",
                "tgt_hp_before", "tgt_hp_after", "tgt_barm_before", "tgt_barm_after",
                "tgt_harm_before", "tgt_harm_after", "tgt_bleed_before", "tgt_bleed_after",
                "tgt_inj_before", "tgt_inj_after"
            ])
            {
                if (dk in _deltas)
                    deltaJson += ",\"" + dk + "\":" + _deltas[dk];
            }
        }
        if (_cmd != null && "NavAudit" in _cmd)
        {
            local nav = _cmd.NavAudit;
            local pathJson = "";
            foreach (i,step in nav.path) pathJson += (i ? "," : "") + step;
            deltaJson += ",\"nav\":{\"path\":[" + pathJson + "]";
            foreach (k,v in nav)
                if (k != "path" && typeof v == "integer") deltaJson += ",\"" + k + "\":" + v;
            deltaJson += "}";
        }
        local audJson = "{\"req_id\":" + rec.ReqID
            + ",\"actor_id\":" + rec.ActorID
            + ",\"round\":" + rec.Round
            + ",\"status\":\"" + rec.Status + "\""
            + ",\"from_bag\":" + (rec.FromBag ? "true" : "false")
            + ",\"step_key\":\"" + rec.StepKey + "\""
            + ",\"prev_step_key\":\"" + rec.PrevStepKey + "\""
            + ",\"req_kind\":\"" + rec.ReqKind + "\""
            + ",\"req_skill_id\":\"" + rec.ReqSkillID + "\""
            + ",\"req_target_ext_id\":" + rec.ReqTargetExtID
            + ",\"req_dest_x\":" + rec.ReqDestX
            + ",\"req_dest_y\":" + rec.ReqDestY
            + ",\"actual_skill_id\":\"" + rec.ActualSkillID + "\""
            + ",\"actual_target_ext_id\":" + rec.ActualTargetExtID
            + ",\"actual_tile_x\":" + rec.ActualTileX
            + ",\"actual_tile_y\":" + rec.ActualTileY
            + ",\"reason\":\"" + rec.Reason + "\""
            + deltaJson + "}";
        ::Time.scheduleEvent(::TimeUnit.Real, 1, function( _payload ) {
            try {
                if (::Tactical.State == null || ::MSU.isNull(::Tactical.State)) return;
                local tscr = ::Tactical.State.m.TacticalScreen;
                if (tscr == null || tscr.m.JSHandle == null) return;
                tscr.m.JSHandle.asyncCall("bgpPlanBAudit", _payload);
            } catch (eAudSend) {}
        }, audJson);
    }
};

// #119: Honest follow-up resource & real Berserk observation formatter (zero guessed `act_ref`).
F.formatPlanBFollowUpDiag <- function( _actor, _cmd, _fuMeta, _reason, _replan )
{
    local isCond = (_cmd != null && ("Conditional" in _cmd) && _cmd.Conditional == true) ? 1 : 0;
    local diag = _reason + "|fu_cond=" + isCond + "|replan=" + (_replan ? 1 : 0);
    try {
        if (_actor != null && !::MSU.isNull(_actor) && _actor.isAlive())
        {
            local apNow = _actor.getActionPoints();
            local fatNow = _actor.getFatigue();
            local expBase = (_cmd != null && ("ExpBaseAp" in _cmd)) ? _cmd.ExpBaseAp : -1;
            local expDef = (_cmd != null && ("ExpApDeficit" in _cmd)) ? _cmd.ExpApDeficit : 0;
            local skAp = (_cmd != null && ("ReqAp" in _cmd)) ? _cmd.ReqAp : -1;
            local skFat = (_cmd != null && ("ReqFat" in _cmd)) ? _cmd.ReqFat : -1;
            local skU = -1, skA = -1;
            if (_cmd != null && ("SkillID" in _cmd) && _cmd.SkillID != "" && _cmd.SkillID.find("bag:") != 0)
            {
                local sObj = _actor.getSkills().getSkillByID(_cmd.SkillID);
                if (sObj != null)
                {
                    skAp = sObj.getActionPointCost();
                    skFat = sObj.getFatigueCost();
                    skU = sObj.isUsable() ? 1 : 0;
                    skA = sObj.isAffordable() ? 1 : 0;
                }
            }
            local obsSrc = (_fuMeta != null) ? _fuMeta : ((_cmd != null && ("Step1Obs" in _cmd)) ? _cmd.Step1Obs : null);
            local s1Kill = (obsSrc != null && ("Step1Killed" in obsSrc)) ? obsSrc.Step1Killed : -1;
            local bskFired = (obsSrc != null && ("BerserkFired" in obsSrc)) ? obsSrc.BerserkFired : -1;
            local preAp = (obsSrc != null && ("Step1PreAp" in obsSrc)) ? obsSrc.Step1PreAp : -1;
            local apDelta = (obsSrc != null && ("Step1ObsApDelta" in obsSrc)) ? obsSrc.Step1ObsApDelta : 0;
            diag += "|fu_obs[s1_kill=" + s1Kill + ",bsk_fired=" + bskFired + ",pre_ap=" + preAp
                + ",act_ap=" + apNow + ",ap_delta=" + apDelta + ",exp_base_ap=" + expBase
                + ",exp_def=" + expDef + ",act_fat=" + fatNow + ",sk_ap=" + skAp
                + ",sk_fat=" + skFat + ",sk_u=" + skU + ",sk_a=" + skA + "]";
        }
    } catch (eFuFmt) {}
    return diag;
};

F.planBVisEnemySigMatches <- function( _beforeSig, _nowSig, _killedId )
{
    if (_beforeSig == _nowSig)
        return true;
    if (_killedId == null || _killedId < 0 || _beforeSig == null || _beforeSig == "")
        return false;
    local kStr = "" + _killedId;
    local parts = split(_beforeSig, ",");
    local filtered = "";
    local removed = false;
    foreach (p in parts)
    {
        if (!removed && p == kStr)
        {
            removed = true;
            continue;
        }
        filtered += (filtered.len() > 0 ? "," : "") + p;
    }
    return removed && filtered == _nowSig;
};

// #119: Re-judge a queued (conditional or unconditional) follow-up strictly against actual post-step1
// live AP, Fatigue, skill usability/affordability, and target state BEFORE promotion or execution.
F.validatePlanBFollowUpLive <- function( _actor, _fu, _myTile )
{
    if (_actor == null || ::MSU.isNull(_actor) || !_actor.isAlive() || !_actor.isPlacedOnMap() || _myTile == null)
        return { Ok = false, Reason = "fu_actor_invalid" };
    if (_fu == null || _fu.Cmd == null)
        return { Ok = false, Reason = "fu_missing_cmd" };
    local cmd = _fu.Cmd;
    local killedIdF = ("Step1KilledID" in _fu) ? _fu.Step1KilledID : -1;
    if (_fu.ActorID != _actor.getID()
        || _fu.Round != ::Time.getRound()
        || _fu.WaitSpent != (_actor.isWaitActionSpent() ? 1 : 0)
        || !this.planBVisEnemySigMatches(_fu.VisEnemySig, this.planBVisEnemySig(), killedIdF)
        || (_fu.ExpectedX >= 0 && (_myTile.SquareCoords.X != _fu.ExpectedX || _myTile.SquareCoords.Y != _fu.ExpectedY)))
    {
        return { Ok = false, Reason = "fu_state_mismatch" };
    }
    local ck = ("Kind" in cmd) ? cmd.Kind : "";
    local apF = _actor.getActionPoints();
    local fatLeft = ::Math.max(0, _actor.getFatigueMax() - _actor.getFatigue());
    local usesFat = this.planBUsesFatigue(_actor.getCurrentProperties());
    local isCond = ("Conditional" in cmd) && cmd.Conditional == true;
    local reqKillRef = ("ReqKillRefund" in cmd) && cmd.ReqKillRefund == true;
    local bskFired = ("BerserkFired" in _fu) ? _fu.BerserkFired : -1;

    local fuTgt = null;
    if (("TargetExtID" in cmd) && cmd.TargetExtID >= 0 && ck != "throw_bomb")
    {
        fuTgt = ::Tactical.getEntityByID(cmd.TargetExtID);
        if (fuTgt == null || ::MSU.isNull(fuTgt) || !fuTgt.isAlive() || fuTgt.isDying() || !fuTgt.isPlacedOnMap())
            return { Ok = false, Reason = "fu_target_gone" };
    }
    local canSWF = (!_actor.isWaitActionSpent() && _actor.getSkills().hasSkill("perk.rf_second_wind")
        && apF < ::Math.min(4, _actor.getActionPointsMax()));
    if (ck == "wait")
    {
        if (_actor.isWaitActionSpent())
            return { Ok = false, Reason = "fu_wait_spent" };
        if (!canSWF && (apF < 2 || !this.canMeaningfullyWait(_actor)))
            return { Ok = false, Reason = "fu_wait_unusable" };
        return { Ok = true, Reason = "" };
    }
    if (ck == "hold_pass")
    {
        local inZocF = _myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0;
        if (inZocF && apF >= 4)
            return { Ok = false, Reason = "fu_hold_pass_in_zoc_high_ap" };
        return { Ok = true, Reason = "" };
    }
    if (apF < 2)
        return { Ok = false, Reason = (isCond && reqKillRef && bskFired == 0) ? "fu_cond_no_kill_refund" : "fu_low_ap" };

    local hasSid = ("SkillID" in cmd) && cmd.SkillID != "" && cmd.SkillID.find("bag:") != 0;
    if (ck == "step_and_attack")
    {
        local saSk = hasSid ? _actor.getSkills().getSkillByID(cmd.SkillID) : null;
        if (saSk == null || saSk.isHidden() || !saSk.isUsable())
            return { Ok = false, Reason = "fu_step_skill_unusable:" + (hasSid ? cmd.SkillID : "") };
        local skAp = saSk.getActionPointCost();
        local skFat = usesFat ? saSk.getFatigueCost() : 0;
        local dTile = (cmd.DestX >= 0 && cmd.DestY >= 0 && ::Tactical.isValidTileSquare(cmd.DestX, cmd.DestY))
            ? ::Tactical.getTileSquare(cmd.DestX, cmd.DestY) : null;
        if (dTile == null || (!dTile.IsEmpty && dTile.ID != _myTile.ID))
            return { Ok = false, Reason = "fu_step_dest_blocked" };
        local mvAp = 0, mvFat = 0;
        if (dTile.ID != _myTile.ID)
        {
            local nav = ::Tactical.getNavigator();
            local set = this.navSettings(_actor, nav);
            if (!nav.findPath(_myTile, dTile, set, 0))
                return { Ok = false, Reason = "fu_step_no_path" };
            local cost = nav.getCostForPath(_actor, set, apF, fatLeft);
            if (!cost.IsComplete || cost.End == null || cost.End.ID != dTile.ID)
                return { Ok = false, Reason = (isCond && reqKillRef && bskFired == 0) ? "fu_cond_no_kill_refund" : "fu_step_unreachable" };
            mvAp = cost.ActionPointsRequired;
            mvFat = usesFat ? cost.FatigueRequired : 0;
        }
        if (apF < mvAp + skAp || (usesFat && fatLeft < mvFat + skFat))
            return { Ok = false, Reason = (isCond && reqKillRef && bskFired == 0) ? "fu_cond_no_kill_refund" : ("fu_step_unaffordable:" + cmd.SkillID) };
        return { Ok = true, Reason = "" };
    }
    if (hasSid)
    {
        local fuSk = _actor.getSkills().getSkillByID(cmd.SkillID);
        if (fuSk == null || fuSk.isHidden() || !fuSk.isUsable())
            return { Ok = false, Reason = "fu_skill_unusable:" + cmd.SkillID };
        local skAp = fuSk.getActionPointCost();
        local skFat = usesFat ? fuSk.getFatigueCost() : 0;
        if (!fuSk.isAffordable() || apF < skAp || (usesFat && fatLeft < skFat))
        {
            local rsn = (isCond && reqKillRef && bskFired == 0) ? "fu_cond_no_kill_refund" : ("fu_skill_unaffordable:" + cmd.SkillID);
            return { Ok = false, Reason = rsn };
        }
        if (fuTgt != null)
        {
            local okOn = false;
            try { okOn = fuSk.isUsableOn(fuTgt.getTile(), _myTile); } catch (eFuOn) { okOn = false; }
            if (!okOn)
                return { Ok = false, Reason = "fu_target_unusable:" + cmd.SkillID };
        }
    }
    else if (("ReqAp" in cmd) && cmd.ReqAp > 0 && apF < cmd.ReqAp)
    {
        return { Ok = false, Reason = (isCond && reqKillRef && bskFired == 0) ? "fu_cond_no_kill_refund" : "fu_req_ap_short" };
    }
    return { Ok = true, Reason = "" };
};

// Gen 88 Round 5.2: Reject unusable Plan B commands cleanly without silent skill/target substitution,
// record structured audit, and trigger at most 1 loop-guarded re-search per (round, actor, AP, tile).
F.handlePlanBCommandRejected <- function( _actor, _agent, _pbState, _cmd, _reason )
{
    local isMat = (_cmd != null && ("BaseMaterialized" in _cmd) && _cmd.BaseMaterialized == true);
    local isFu = (_cmd != null && ("FromFollowUp" in _cmd) && _cmd.FromFollowUp == true);
    if (_pbState != null)
    {
        _pbState.PlanBAtomicCmd = null;
        if (!isFu)
            _pbState.PlanBFollowUp = null;
    }
    if (isFu)
    {
        if (this.Perf.PlanBFollowUpHits > 0)
            --this.Perf.PlanBFollowUpHits;
        ++this.Perf.PlanBFollowUpDrops;
        local fuDiag = this.formatPlanBFollowUpDiag(_actor, _cmd, null, _reason, true);
        this.recordPlanBExecAudit(_pbState, "followup_dropped", _cmd, "", -1, -1, -1, fuDiag);
    }
    else if (isMat)
    {
        // Materialized `base (kind=0)` fell back cleanly to Squirrel Plan A without wasting a retry HTTP roundtrip.
        this.recordPlanBExecAudit(_pbState, "base_delegated", _cmd, "", -1, -1, -1, "mat_fallback:" + _reason);
        return false;
    }
    else
    {
        this.recordPlanBExecAudit(_pbState, "rejected", _cmd, "", -1, -1, -1, _reason);
    }
    if (_actor == null || ::MSU.isNull(_actor) || !_actor.isAlive() || !_actor.isPlacedOnMap())
        return false;
    local myT = _actor.getTile();
    if (myT == null) return false;
    local rKey = ::Time.getRound() + ":" + _actor.getID() + ":" + _actor.getActionPoints() + ":" + myT.ID + ":" + this.planBStateSig(_actor);
    if (!("PlanBRejectRetryKey" in _pbState) || _pbState.PlanBRejectRetryKey != rKey)
    {
        _pbState.PlanBRejectRetryKey <- rKey;
        _pbState.PlanBRejectRetryCount <- 0;
    }
    _pbState.PlanBRejectRetryCount += 1;
    if (_pbState.PlanBRejectRetryCount <= 1 && this.Rollout.ServerOnline && this.PlanB.InFlightKey == "" && _agent != null && !::MSU.isNull(_agent))
    {
        local retryKey = "retry1:" + rKey;
        if (!(retryKey in this.PlanB.DoneKeys))
            return this.requestPlanBDecide(_actor, _agent, false, retryKey);
    }
    return false;
};

F.requestPlanBDecide <- function( _actor, _agent, _modeMacro, _stepKey )
{
    try {
        local ts = ::Tactical.State.m.TacticalScreen;
        if (ts == null || ts.m.JSHandle == null) return false;
        local reqID = ++this.PlanB.NextReqID;
        local jsonStr = this.serializePublicLiveJsonStr(_actor, _agent, _modeMacro, reqID);
        if (jsonStr == null || jsonStr.len() < 16) return false;
        local st = this.battleState();
        local curRound = ::Time.getRound();
        if (_modeMacro)
        {
            st.PlanBMacroRounds[curRound] <- true;
        }
        else
        {
            local curAP1 = _actor.getActionPoints();
            local myT1 = _actor.getTile();
            local curTileID1 = myT1 != null ? myT1.ID : -1;
            local equipSig1 = this.planBStateSig(_actor);
            local segKey = curRound + ":" + _actor.getID() + ":" + (_actor.isWaitActionSpent() ? 1 : 0);
            local nextCnt = 1;
            local nextPaidCnt = 1;
            local bskUsed = false;
            if ((segKey in st.PlanBAtomicDone) && typeof st.PlanBAtomicDone[segKey] == "table")
            {
                local pv = st.PlanBAtomicDone[segKey];
                local pvPaid = ("PaidCount" in pv) ? pv.PaidCount : pv.Count;
                if (curAP1 > pv.AP && !pv.BskUsed)
                {
                    nextCnt = 1;
                    nextPaidCnt = 1;
                    bskUsed = true;
                }
                else
                {
                    nextCnt = pv.Count + 1;
                    nextPaidCnt = (curAP1 < pv.AP) ? (pvPaid + 1) : pvPaid;
                    bskUsed = pv.BskUsed;
                }
            }
            st.PlanBAtomicDone[segKey] <- {
                Count = nextCnt,
                PaidCount = nextPaidCnt,
                AP = curAP1,
                TileID = curTileID1,
                EquipSig = equipSig1,
                BskUsed = bskUsed
            };
        }
        local aidInf = _actor.getID();
        local prevSK = "";
        if (!("PlanBLastStepKeyByActor" in st)) st.PlanBLastStepKeyByActor <- {};
        if (aidInf in st.PlanBLastStepKeyByActor) prevSK = st.PlanBLastStepKeyByActor[aidInf];
        st.PlanBLastStepKeyByActor[aidInf] <- _stepKey;
        local myTInf = _actor.getTile();
        this.PlanB.InFlightKey = _stepKey;
        this.PlanB.InFlightPrevKey = prevSK;
        this.PlanB.InFlightReqID = reqID;
        this.PlanB.InFlightStart = ::Time.getExactTime();
        this.PlanB.InFlightActorID = aidInf;
        this.PlanB.InFlightMacro = _modeMacro;
        this.PlanB.InFlightRound = curRound;
        this.PlanB.InFlightAP = _actor.getActionPoints();
        this.PlanB.InFlightTileID = myTInf != null ? myTInf.ID : -1;
        this.PlanB.InFlightStateSig = this.planBStateSig(_actor);
        ++this.Perf.PlanBCalls;
        // Dispatch via TimeUnit.Real (1 ms) outside onProcessAI/agent.think so CoherentUIGT never
        // re-enters JS synchronously on the AI evaluation stack (prevents native CoherentGT AV).
        local dispatchTag = { reqId = reqID, raw = jsonStr };
        ::Time.scheduleEvent(::TimeUnit.Real, 1, function( _tag ) {
            try {
                if (::BGP.Autopilot.Frontline.PlanB.InFlightReqID != _tag.reqId) return;
                if (::Tactical.State == null || ::MSU.isNull(::Tactical.State)) return;
                local tscr = ::Tactical.State.m.TacticalScreen;
                if (tscr == null || tscr.m.JSHandle == null) return;
                tscr.m.JSHandle.asyncCall("bgpPlanBRequest", _tag);
            } catch (eD) {
                ::BGP.Autopilot.Frontline.PlanB.InFlightKey = "";
            }
        }, dispatchTag);
        return true;
    } catch (e) {
        ::logError("[PlanB] requestPlanBDecide error: " + e);
        this.PlanB.InFlightKey = "";
        return false;
    }
};

F.primaryRolloutSkill <- function( _u )
{
    local best = null;
    local bestAP = 99;
    local bestRank = -1;
    try {
        foreach (sk in _u.getSkills().m.Skills)
        {
            if (sk == null || !sk.m.IsActive || !sk.m.IsAttack || !sk.m.IsWeaponSkill || !sk.m.IsTargeted) continue;
            if (sk.m.IsAOE || sk.isHidden() || !sk.isUsable()) continue;
            local sid = sk.getID();
            if (sid == "actives.knock_back" || sid == "actives.repel" || sid == "actives.hook"
                || sid == "actives.split_shield" || sid == "actives.knock_out" || sid == "actives.strike_down")
                continue;
            local ap = sk.getActionPointCost();
            // Align dual Cleave tie-break with Rust `PRIMARY_MELEE_SSID_ORDER` (`rf_great_cleave` > `rf_heavy_cleave`).
            local rank = 0;
            if (sid == "actives.rf_great_cleave") rank = 2;
            else if (sid == "actives.rf_heavy_cleave") rank = 1;
            if (ap < bestAP || (ap == bestAP && rank > bestRank))
            {
                bestAP = ap;
                bestRank = rank;
                best = sk;
            }
        }
    } catch (e) {}
    return best;
};

// Universal secondary single-target attack skill matcher (1:1 parity with Rust `SSID_SECONDARY_ATTACK` / `kind=10: attack_alt`).
F.secondaryRolloutSkill <- function( _u )
{
    local pri = this.primaryRolloutSkill(_u);
    local priID = pri != null ? pri.getID() : "";
    local skipDedicated = {
        "actives.hand_to_hand": true,
        "actives.decapitate": true,
        "actives.aimed_shot": true,
        "actives.rf_arrow_to_the_knee": true,
        "actives.puncture": true,
        "actives.knock_out": true,
        "actives.strike_down": true,
        "actives.disarm": true,
        "actives.hook": true,
        "actives.throw_net": true,
        "actives.rf_shield_bash": true,
        "actives.split_shield": true,
        "actives.knock_back": true,
        "actives.repel": true,
        "actives.rf_pummel": true,
        "actives.rf_swordmaster_kick": true,
        "actives.rf_hook_shield": true,
        "actives.rf_swordmaster_tackle": true,
        "actives.rf_swordmaster_charge": true,
        "actives.line_breaker": true,
        "actives.rf_line_breaker": true,
        "actives.rf_line_breaker_onslaught": true,
        "actives.rf_swordmaster_push_through": true,
        "actives.rf_pocket_sand_skill": true,
        "actives.throw_dirt": true,
        "actives.fire_handgonne": true,
        "actives.fire_mortar": true,
        "actives.throw_fire_bomb": true,
        "actives.throw_daze_bomb": true,
        "actives.throw_smoke_bomb": true,
        "actives.throw_acid_flask": true,
        "actives.throw_holy_water": true,
        "actives.sling_fire_bomb": true,
        "actives.sling_daze_bomb": true,
        "actives.sling_smoke_bomb": true,
        "actives.sling_acid_flask": true,
        "actives.sling_holy_water": true,
        "actives.rf_sling_fire_bomb": true,
        "actives.rf_sling_daze_bomb": true,
        "actives.rf_sling_smoke_bomb": true,
        "actives.rf_sling_acid_flask": true,
        "actives.rf_sling_holy_water": true,
        "actives.pale_heavy_stomp": true,
        "actives.pale_crusader_holy_smite": true,
        "actives.pale_crusader_mercy": true,
        "actives.pale_corpse_shot": true,
        "actives.pale_soul_strike": true,
        "actives.pale_ghost_touch": true,
        "actives.pale_nether_step": true,
        "actives.pale_horrific_wail": true,
        "actives.pale_banshee_wail": true,
        "actives.bgp_corpse_explosion": true,
        "actives.split_man": true
    };
    // Exact 1:1 order with Rust `parse_live_skill_slots` (first usable non-primary single-target attack in `Active` order wins!)
    try {
        foreach (sk in _u.getSkills().getAllSkillsOfType(::Const.SkillType.Active))
        {
            if (sk == null || sk.isHidden() || !sk.isAttack() || sk.isAOE() || !sk.isTargeted()) continue;
            if (!sk.isUsable() || !sk.isAffordable()) continue;
            local sid = sk.getID();
            if (sid == "" || sid == priID || (sid in skipDedicated)) continue;
            return sk;
        }
    } catch (eSec) {}
    return null;
};

F.evaluateMicroRollout <- function( _root, _candTile, _candTarget, _candSkill, _nRootSwings = 1 )
{
    if (_root == null || ::MSU.isNull(_root) || !_root.isAlive() || _candTile == null)
        return 0.0;
    ++this.Perf.RolloutCalls;

    local gamma = this.Rollout.Gamma;
    local actors = {};
    local simTile = {};
    local simHP = {};
    local simArm = {};
    local simMDef = {};
    local simOvw = {};
    local simDist = {};
    local simNet = {};
    local unactedSet = {};
    local surv = {};
    local valW = {};
    local liveIDs = [];
    local unacted = [];
    local nextRound = [];
    local rootID = _root.getID();

    local isEternalChampRoute = false;
    local corpseBonus = 0.0;
    try {
        foreach (bro in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player))
        {
            if (bro != null && !::MSU.isNull(bro) && bro.isAlive())
            {
                if (bro.getSkills().hasSkill("actives.bgp_corpse_explosion"))
                {
                    corpseBonus = 9.0;
                    break;
                }
                else if (bro.getSkills().hasSkill("actives.bgp_necro_raise"))
                {
                    isEternalChampRoute = true;
                    corpseBonus = 5.5;
                }
            }
        }
    } catch (e) {}

    foreach (fi, fList in ::Tactical.Entities.getAllInstances())
    {
        foreach (u in fList)
        {
            if (u == null || ::MSU.isNull(u) || !u.isAlive() || u.isDying() || !u.isPlacedOnMap())
                continue;
            if (u.getMoraleState() == ::Const.MoraleState.Fleeing)
                continue;
            local isAlly = u.isAlliedWith(_root);
            local ut = (u.getID() == rootID) ? _candTile : u.getTile();
            if (ut == null || _candTile.getDistanceTo(ut) > 10)
                continue;
            if (!isAlly && (u.isHiddenToPlayer() || !ut.IsVisibleForPlayer))
                continue;

            local uid = u.getID();
            local uSkSet = u.getSkills();
            actors[uid] <- u;
            simTile[uid] <- ut;
            simHP[uid] <- ::Math.maxf(1.0, u.getHitpoints().tofloat());
            simArm[uid] <- ::Math.maxf(0.0, u.getArmor(::Const.BodyPart.Body).tofloat());
            local md = 0.0;
            try { md = u.getCurrentProperties().getMeleeDefense().tofloat(); } catch (e) { md = 0.0; }
            simMDef[uid] <- md;
            simOvw[uid] <- uSkSet.hasSkill("effects.overwhelmed") ? 1 : 0;
            simDist[uid] <- uSkSet.hasSkill("effects.distracted");
            simNet[uid] <- uSkSet.hasSkill("effects.net") || u.getCurrentProperties().IsRooted;
            surv[uid] <- 1.0;
            liveIDs.push(uid);

            if (isAlly)
            {
                local isSummon = (u.getFaction() == ::Const.Faction.PlayerAnimals && !::BGP.Champion.isGuard(u));
                local hasShield = ::BGP.hasShield(u);
                local isUndead = u.getFlags().has("undead");
                local isBannerOrCmd = u.ClassName == "standard_bearer" || u.ClassName == "rf_sergeant" || u.ClassName == "rf_marshal"
                    || uSkSet.hasSkill("actives.rally_the_troops") || uSkSet.hasSkill("actives.rf_command") || uSkSet.hasSkill("actives.rf_hold_steady");
                local isAvatar = this.isCasterRole(u) || u.getFlags().has("IsPlayerCharacter");
                if (isAvatar) valW[uid] <- 1.85;
                else if (isBannerOrCmd) valW[uid] <- 1.52;
                else if (this.isRangedRole(u)) valW[uid] <- 1.34;
                else if (::BGP.Champion.isGuard(u)) valW[uid] <- isEternalChampRoute ? 0.85 : 1.12;
                else if (isSummon) valW[uid] <- 0.38;
                else if (!hasShield && !isUndead && (uSkSet.hasSkill("perk.duelist")
                    || (uSkSet.hasSkill("perk.nimble") && uSkSet.hasSkill("perk.dodge"))
                    || u.getHitpointsMax() <= 85 || u.getArmorMax(::Const.BodyPart.Body) <= 115))
                {
                    valW[uid] <- 1.44;
                }
                else if (!hasShield && !isUndead) valW[uid] <- 1.20;
                else valW[uid] <- 1.05;
            }
            else
            {
                valW[uid] <- 0.95 + 0.34 * this.foeOffenseThreat(u);
            }

            local curIni = u.getInitiative();
            if (uid != rootID && !u.isTurnDone() && !u.getCurrentProperties().IsStunned && u.getActionPoints() >= 4)
            {
                unacted.push({ ID = uid, Ini = curIni });
                unactedSet[uid] <- true;
            }
            local fatRec = 15;
            try { fatRec = u.getCurrentProperties().getFatigueRecoveryRate(); } catch (e) { fatRec = 15; }
            nextRound.push({ ID = uid, Ini = curIni + ::Math.min(u.getFatigue(), fatRec) });
        }
    }

    if (liveIDs.len() <= 1)
        return 0.0;

    unacted.sort(@(a, b) b.Ini <=> a.Ini);
    nextRound.sort(@(a, b) b.Ini <=> a.Ini);
    local order = [];
    foreach (it in unacted) { if (order.len() >= 14) break; order.push(it.ID); }
    foreach (it in nextRound) { if (order.len() >= 14) break; order.push(it.ID); }

    local applySoftHitState = function( atk, dfn, expHPRaw, expArmRaw, pHit, nSw, weight, sHP, sArm, sSurv, sOvw, sUnact )
    {
        if (nSw <= 0 || expHPRaw <= 0.5)
            return 0.0;
        local uidD = dfn.getID();
        if (!(uidD in sSurv))
            return 0.0;
        local oldSurv = sSurv[uidD];
        if (oldSurv <= 0.04)
            return 0.0;
        if ((uidD in sUnact) && !atk.isAlliedWith(dfn) && atk.getSkills().hasSkill("perk.overwhelm"))
            sOvw[uidD] = ::Math.min(7, sOvw[uidD] + nSw);
        local hpDealt = ::Math.minf(sHP[uidD] + 12.0, pHit * expHPRaw * nSw);
        local armDealt = ::Math.minf(sArm[uidD], pHit * expArmRaw * nSw);
        sArm[uidD] = ::Math.maxf(0.0, sArm[uidD] - armDealt);
        sHP[uidD] -= hpDealt;

        local killThresh = ::Math.maxf(16.0, expHPRaw * 0.85);
        local newSurv = oldSurv;
        if (sHP[uidD] <= 0.0)
            newSurv = ::Math.maxf(0.0, oldSurv * (1.0 - ::Math.minf(0.92, pHit * 1.05)));
        else if (sHP[uidD] < killThresh)
            newSurv = oldSurv * (1.0 - ::Math.minf(0.85, pHit * (1.0 - sHP[uidD] / killThresh)));
        sSurv[uidD] = newSurv;

        local deltaKill = ::Math.maxf(0.0, oldSurv - newSurv);
        local dfnAlly = dfn.isAlliedWith(_root);
        local cb = (!dfnAlly && dfn.ClassName != "ghost" && dfn.ClassName != "rf_banshee") ? corpseBonus : 0.0;
        local evStep = (hpDealt * 0.55 + armDealt * 0.14 + deltaKill * (26.0 + cb)) * valW[uidD];
        if (dfnAlly && sHP[uidD] <= dfn.getHitpointsMax() * 0.25)
        {
            local isDisp = (dfn.getFaction() == ::Const.Faction.PlayerAnimals && !::BGP.Champion.isGuard(dfn));
            local isEtGuard = (::BGP.Champion.isGuard(dfn) && isEternalChampRoute);
            if (!isDisp && !isEtGuard)
                evStep *= 1.45;
        }
        return atk.isAlliedWith(_root) ? (evStep * weight) : (-evStep * weight);
    };

    // Step 0: Bellman-clean state transition `s -> s'` (`weight = 0.0` so immediate R_0 is never double-counted!)
    if (_candTarget != null && !::MSU.isNull(_candTarget) && (_candTarget.getID() in surv) && _candSkill != null && _nRootSwings > 0)
    {
        local ed0 = this.computeSkillExpectedDamage(_root, _candSkill, _candTarget, _candTile);
        applySoftHitState(_root, _candTarget, ed0.OnHitRawHP, ed0.OnHitArm, ed0.HitF, _nRootSwings, 0.0, simHP, simArm, surv, simOvw, unactedSet);
    }

    local fowAmbushEV = 0.0;
    if (this.FeatureSwitches.FoWLocalRollout && this.FeatureSwitches.FoWParticles)
    {
        local stateF = this.battleState();
        if (stateF.BeliefParticles != null)
        {
            foreach (fp in stateF.BeliefParticles)
            {
                if (fp.IsRanged || fp.Weight < 0.45) continue;
                local dFP = _candTile.getDistanceTo(fp.Tile);
                if (dFP <= fp.Reach + 1)
                {
                    local scrFP = false;
                    for (local dn = 0; dn < 6; ++dn)
                    {
                        if (!_candTile.hasNextTile(dn)) continue;
                        local nbF = _candTile.getNextTile(dn);
                        if (nbF.IsOccupiedByActor)
                        {
                            local occF = nbF.getEntity();
                            if (occF != null && occF.getID() != rootID && occF.isAlive() && occF.isAlliedWith(_root)
                                && (::BGP.hasShield(occF) || occF.getFaction() == ::Const.Faction.PlayerAnimals)
                                && nbF.getDistanceTo(fp.Tile) <= dFP)
                            {
                                scrFP = true;
                                break;
                            }
                        }
                    }
                    if (!scrFP)
                    {
                        local phFP = ::Math.maxf(0.05, ::Math.minf(0.85, (62.0 - simMDef[rootID]) * 0.01));
                        local ehpFP = 22.0 * fp.Threat;
                        local earmFP = ::Math.minf(simArm[rootID], 30.0 * fp.Threat);
                        fowAmbushEV -= (phFP * ehpFP * 0.55 + phFP * earmFP * 0.14) * valW[rootID] * gamma * fp.Weight * 0.65;
                        break;
                    }
                }
            }
        }
    }

    local selfRef = this;
    local allowDual = this.FeatureSwitches.DualTargetRollout && !this.isStepOverBudget65(_root);

    local runContinuation = null;
    runContinuation = function( startIdx, initDisc, sTile, sHP, sArm, sMDef, sSurv, sOvw, sDist, sNet, sUnact, canSplitEnemy, forcedFirstV, forcedFirstD )
    {
        local evAcc = 0.0;
        local disc = initDisc;
        local splitChecked = !canSplitEnemy;
        for (local ordI = startIdx; ordI < order.len(); ++ordI)
        {
            local uidU = order[ordI];
            if (forcedFirstV == null || ordI > startIdx)
                disc *= gamma;
            if (disc < 0.002)
                break;
            local su = sSurv[uidU];
            if (su <= 0.05)
                continue;
            local u = actors[uidU];
            local tu = sTile[uidU];
            local uSk = selfRef.primaryRolloutSkill(u);
            local mhU = u.getMainhandItem();
            local atkAP = uSk != null ? ::Math.max(1, uSk.getActionPointCost()) : ((mhU != null && mhU.isItemType(::Const.Items.ItemType.TwoHanded)) ? 6 : 4);
            local isRng = u.isArmedWithRangedWeapon() && mhU != null;
            local uNetted = sNet[uidU];
            local reachU = 1;
            local maxDU = 2;
            if (isRng)
            {
                local inZocU = false;
                foreach (vid in liveIDs)
                {
                    if (sSurv[vid] <= 0.20) continue;
                    local vu = actors[vid];
                    if (!vu.isAlliedWith(u) && !vu.isArmedWithRangedWeapon() && tu.getDistanceTo(sTile[vid]) == 1)
                    {
                        inZocU = true;
                        break;
                    }
                }
                if (inZocU)
                {
                    if (uidU in sUnact) delete sUnact[uidU];
                    sOvw[uidU] = 0;
                    sDist[uidU] = false;
                    continue;
                }
                reachU = uSk != null ? uSk.getMaxRange() : 6;
                maxDU = reachU + (uNetted ? 0 : 1);
            }
            else
            {
                reachU = uSk != null ? uSk.getMaxRange() : ::Math.max(1, u.getIdealRange());
                local stepB = uNetted ? 0 : ::Math.max(0, (::Math.min(9, u.getActionPointsMax()) - atkAP) / 2);
                maxDU = reachU + ::Math.min(3, stepB);
            }

            local bestV = null;
            local bestDUV = 99;
            local dualW1 = 1.0;
            if (forcedFirstV != null && ordI == startIdx)
            {
                bestV = forcedFirstV;
                bestDUV = forcedFirstD;
            }
            else
            {
                local bestVSc = -9999.0;
                local secV = null;
                local secVSc = -9999.0;
                local secDUV = 99;
                local isEnemyTurn = !u.isAlliedWith(_root);
                local isLocalFoe = isEnemyTurn && (tu.getDistanceTo(_candTile) <= maxDU + 1 || (_candTarget != null && !::MSU.isNull(_candTarget) && u.getID() == _candTarget.getID()));
                local wantSplit = !splitChecked && isLocalFoe;
                if (isLocalFoe) splitChecked = true;

                foreach (vid in liveIDs)
                {
                    if (sSurv[vid] <= 0.06) continue;
                    local v = actors[vid];
                    if (v.isAlliedWith(u)) continue;
                    local dUV = tu.getDistanceTo(sTile[vid]);
                    if (dUV > maxDU || (isRng && dUV < 2)) continue;
                    local hpRatio = sHP[vid] <= 38.0 ? 1.35 : (sHP[vid] <= v.getHitpointsMax() * 0.55 ? 1.15 : 1.0);
                    local netMult = sNet[vid] ? ((vid in sUnact) ? 1.30 : 1.16) : 1.0;
                    local scV = valW[vid] * hpRatio * netMult - ::Math.max(0, dUV - reachU) * 0.22 - sMDef[vid] * 0.008;
                    if (scV > bestVSc)
                    {
                        if (wantSplit && bestV != null) { secV = bestV; secVSc = bestVSc; secDUV = bestDUV; }
                        bestVSc = scV;
                        bestV = v;
                        bestDUV = dUV;
                    }
                    else if (wantSplit && scV > secVSc)
                    {
                        secVSc = scV;
                        secV = v;
                        secDUV = dUV;
                    }
                }

                if (wantSplit && bestV != null && secV != null && bestVSc > 0.05 && secVSc >= bestVSc * 0.80
                    && (bestV.getID() == rootID || secV.getID() == rootID || (_candTarget != null && !::MSU.isNull(_candTarget) && u.getID() == _candTarget.getID()))
                    && !selfRef.isStepOverBudget65(_root))
                {
                    local highRisk = false;
                    local tDual0 = ::Time.getExactTime();
                    local uMSk = 65.0;
                    try { uMSk = (isRng ? u.getCurrentProperties().getRangedSkill() : u.getCurrentProperties().getMeleeSkill()).tofloat(); } catch (eMS) {}
                    local baseRawHP = 22.0 * valW[uidU];
                    foreach (pairV in [{ V = bestV, D = bestDUV }, { V = secV, D = secDUV }])
                    {
                        local cv = pairV.V;
                        local cvID = cv.getID();
                        if (selfRef.isCasterRole(cv) || selfRef.isRangedRole(cv)) { highRisk = true; break; }
                        local phEst = ::Math.maxf(0.05, ::Math.minf(0.95, (uMSk - sMDef[cvID]) * 0.01));
                        local nswC = (pairV.D <= reachU && atkAP <= 4 && u.getActionPointsMax() >= 8) ? 2 : 1;
                        if (phEst * baseRawHP * nswC > ::Math.maxf(12.0, sHP[cvID] * 0.35))
                        {
                            highRisk = true;
                            break;
                        }
                    }
                    if (highRisk)
                    {
                        ++selfRef.Perf.DualTriggers;
                        local s1 = ::Math.maxf(0.05, bestVSc);
                        local s2 = ::Math.maxf(0.05, secVSc);
                        dualW1 = s1 / (s1 + s2);
                        local dualW2 = 1.0 - dualW1;
                        local secID = secV.getID();
                        local ph2 = ::Math.maxf(0.05, ::Math.minf(0.95, (uMSk - sMDef[secID]) * 0.01));
                        if (sOvw[uidU] > 0)
                            ph2 = ::Math.maxf(0.05, ph2 * ::Math.maxf(0.30, 1.0 - 0.10 * sOvw[uidU]));
                        local dmgMult2 = sDist[uidU] ? 0.65 : 1.0;
                        local ehp2 = baseRawHP * dmgMult2 * dualW2;
                        local earm2 = 28.0 * valW[uidU] * dmgMult2 * dualW2;
                        local nsw2 = (secDUV <= reachU && atkAP <= 4 && u.getActionPointsMax() >= 8) ? 2 : 1;
                        evAcc += applySoftHitState(u, secV, ehp2, earm2, ph2, nsw2, su * disc, sHP, sArm, sSurv, sOvw, sUnact);
                    }
                    selfRef.addStepNetElapsed(_root, tDual0, false);
                }
            }

            if (bestV == null && uNetted)
            {
                sNet[uidU] = false;
            }
            else if (bestV != null)
            {
                local vid = bestV.getID();
                local tv = sTile[vid];
                if (!isRng && bestDUV > reachU)
                {
                    for (local dn = 0; dn < 6; ++dn)
                    {
                        if (!tv.hasNextTile(dn)) continue;
                        local nbV = tv.getNextTile(dn);
                        if (nbV.IsEmpty && tu.getDistanceTo(nbV) <= (maxDU - reachU + 1))
                        {
                            sTile[uidU] = nbV;
                            break;
                        }
                    }
                }
                local ehpU = 18.0;
                local earmU = 25.0;
                local phU = 0.55;
                if (uSk != null)
                {
                    try {
                        local edU = selfRef.computeSkillExpectedDamage(u, uSk, bestV, sTile[uidU]);
                        ehpU = edU.OnHitRawHP;
                        earmU = edU.OnHitArm;
                        phU = edU.HitF;
                    } catch (e) {}
                }
                if (sOvw[uidU] > 0)
                    phU = ::Math.maxf(0.05, phU * ::Math.maxf(0.30, 1.0 - 0.10 * sOvw[uidU]));
                if (sDist[uidU])
                {
                    ehpU *= 0.65;
                    earmU *= 0.65;
                }
                local nswU = (bestDUV <= reachU && atkAP <= 4 && u.getActionPointsMax() >= 8) ? 2 : 1;
                evAcc += applySoftHitState(u, bestV, ehpU * dualW1, earmU * dualW1, phU, nswU, su * disc, sHP, sArm, sSurv, sOvw, sUnact);
            }
            if (uidU in sUnact) delete sUnact[uidU];
            sOvw[uidU] = 0;
            sDist[uidU] = false;
        }
        return evAcc;
    };

    local netEV = fowAmbushEV + runContinuation(0, 1.0, simTile, simHP, simArm, simMDef, surv, simOvw, simDist, simNet, unactedSet, allowDual, null, 99);
    return netEV;
};

F.requestCoprocessorRollout <- function( _actor, _cands, _skill )
{
    // Superseded in Gen 77 by `requestPlanBDecide` (flat JSON string -> `/plan_b_decide`).
    // Legacy nested Squirrel-table `asyncCall` disabled to prevent CoherentUI C++ marshaling crashes.
    return;
};

// Top-3 melee & throwing/sling target rollout refinement in `ai_attack_default` (Plan A + optional Plan B Coprocessor).
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_attack_default", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        local done = __original(_entity);
        if (!done || this.m.Score <= 0 || !::Autopilot.conf("bgpSmartFrontline") || F.Rollout.ServerOnline || !::Autopilot.conf("bgpMicroRollout"))
            return done;
        local isChampGuard = ::BGP.Champion.isGuard(_entity);
        if (!::Autopilot.isUnderAIControl(_entity) && !isChampGuard)
            return done;
        if (_entity.getFlags().has("zombie_minion"))
            return done;
        try {
            local sk = this.m.Skill;
            local curTT = this.m.TargetTile;
            if (sk == null || curTT == null || !curTT.IsOccupiedByActor || sk.m.IsAOE)
                return done;
            local isRngSk = sk.isRanged();
            local primSk = isRngSk ? sk : F.cheapestMeleeSkill(_entity);
            if (primSk == null || (!isRngSk && sk.getID() != primSk.getID()))
                return done;
            local myT = _entity.getTile();
            local minR = sk.getMinRange();
            local maxR = sk.getMaxRange() + (isRngSk ? myT.Level : 0);
            local enemies = F.collectEnemies(_entity, this.getAgent());
            local cands = [];
            foreach (foe in enemies)
            {
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                local ft = foe.getTile();
                local d = myT.getDistanceTo(ft);
                if (d < minR || d > maxR) continue;
                local usable = false;
                try { usable = sk.isUsableOn(ft, myT); } catch (e2) { usable = false; }
                if (!usable) continue;
                local tv = (isRngSk && ("scoreRangedTarget" in this))
                    ? this.scoreRangedTarget(_entity, foe, sk)
                    : (this.queryTargetValue(_entity, foe, sk) * (sk.getHitchance(foe) * 0.01));
                if (tv > 0.0)
                    cands.push({ Target = foe, Tile = ft, TV = tv });
            }
            if (cands.len() < 2)
                return done;
            cands.sort(@(a, b) b.TV <=> a.TV);
            local maxK = F.isStepOverBudget65(_entity) ? 2 : 3;
            local top3 = [];
            foreach (c in cands)
            {
                if (top3.len() >= maxK) break;
                if (c.TV >= cands[0].TV * 0.85)
                    top3.push(c);
            }
            if (top3.len() < 2)
                return done;

            // Check if Plan B local coprocessor delivered a fresh deep Monte-Carlo evaluation for this actor & round
            local deliv = F.Rollout.CachedDeliver;
            if (F.Rollout.ServerOnline && deliv != null && deliv.round == ::Time.getRound()
                && deliv.actor_id == _entity.getID() && ("scores" in deliv) && deliv.scores.len() == top3.len())
            {
                local meanS = 0.0;
                foreach (sv in deliv.scores) meanS += sv;
                meanS /= deliv.scores.len().tofloat();
                local bestIdx = 0;
                local bestComb = -99999.0;
                for (local i = 0; i < top3.len(); ++i)
                {
                    local multP = 1.0 + ::Math.maxf(-0.08, ::Math.minf(0.10, (deliv.scores[i] - meanS) * 0.005));
                    local comb = top3[i].TV * multP;
                    if (comb > bestComb) { bestComb = comb; bestIdx = i; }
                }
                this.m.TargetTile = top3[bestIdx].Tile;
                F.Rollout.CachedDeliver = null;
                return done;
            }
            if (F.Rollout.ServerOnline)
                F.requestCoprocessorRollout(_entity, top3, sk);

            // Plan A: Instant in-engine Bellman-clean continuation micro-rollout (gamma = 0.52)
            local skAP = ::Math.max(1, sk.getActionPointCost());
            local nSw = ::Math.min(2, ::Math.max(1, _entity.getActionPoints() / skAP));
            local evs = [];
            local sumEV = 0.0;
            foreach (c in top3)
            {
                local ev = F.evaluateMicroRollout(_entity, myT, c.Target, sk, nSw);
                evs.push(ev);
                sumEV += ev;
            }
            local meanEV = sumEV / top3.len().tofloat();
            local useAsym = F.FeatureSwitches.AsymRiskScore;
            local tauA = ::Math.maxf(4.0, F.FeatureSwitches.AsymTau);
            local bestTile = top3[0].Tile;
            local bestTot = -99999.0;
            for (local i = 0; i < top3.len(); ++i)
            {
                local roDelta = evs[i] - meanEV;
                local tot = top3[i].TV;
                if (useAsym && top3[i].TV > 0.0)
                {
                    local zA = F.tanhApprox(roDelta / tauA);
                    tot = top3[i].TV * ::Math.exp(0.14 * ::Math.maxf(zA, 0.0) + 0.28 * ::Math.minf(zA, 0.0));
                }
                else
                {
                    tot = top3[i].TV * (1.0 + ::Math.maxf(-0.08, ::Math.minf(0.10, roDelta * 0.0055)));
                }
                if (tot > bestTot)
                {
                    bestTot = tot;
                    bestTile = top3[i].Tile;
                }
            }
            this.m.TargetTile = bestTile;
        } catch (e) {}
        return done;
    };
});

// Gen 61 Safety Guard on Reforged `ai_rf_passing_step` (generator -> MUST hook `evaluate()`):
// prevent unshielded player brothers from stepping via Passing Step / Gain Ground into >= 2 enemy ZoC or isolated 0-ally flank pockets!
if (::Hooks.hasMod("mod_reforged"))
{
    ::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_rf_passing_step", function(q) {
        q.evaluate = @(__original) function( _entity ) {
            local done = __original(_entity);
            if (!done || this.m.Score <= 0 || !::Autopilot.conf("bgpSmartFrontline") || !::Autopilot.isUnderAIControl(_entity))
                return done;
            try {
                local dest = this.m.TargetTile;
                local sk = this.m.Skill;
                if (dest != null && sk != null && sk.getID() != "actives.rf_move_under_cover")
                {
                    local skID = sk.getID();
                    local dZoc = dest.getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
                    local myT = _entity.getTile();
                    local curZoc = myT != null ? myT.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) : 0;
                    // Reforged's `ai_rf_passing_step` includes `actives.footwork` (3 AP, 20 Fat) in `PossibleSkills` as an offensive
                    // repositioning tool; block melee brothers from burning 20 Fat on Footwork shuffling around enemies (`dZoc >= 1`
                    // or healthy `curZoc <= 2`), reserving Footwork strictly for genuine emergency disengagement out of ZoC (`dZoc == 0`).
                    if (skID == "actives.footwork" && !F.isRangedRole(_entity) && !F.isCasterRole(_entity))
                    {
                        local emergencyFw = (curZoc >= 1 && dZoc == 0 && (_entity.getHitpointsPct() < 0.50 || (curZoc >= 3 && _entity.getHitpointsPct() < 0.75)));
                        if (!emergencyFw)
                        {
                            this.m.TargetTile = null;
                            this.m.Skill = null;
                            this.m.Score = 0;
                            return done;
                        }
                    }
                    if (!::BGP.hasShield(_entity))
                    {
                        local stepAP = ::Math.max(0, sk.getActionPointCost());
                        local stepFat = ::Math.max(0, sk.getFatigueCost());
                        local apAfter = _entity.getActionPoints() - stepAP;
                        local fatAfter = _entity.getFatigueMax() - (_entity.getFatigue() + stepFat);
                        local primSk = F.cheapestMeleeSkill(_entity);
                        local minAtkAP = primSk != null ? ::Math.max(1, primSk.getActionPointCost()) : 4;
                        local minAtkFat = primSk != null ? ::Math.max(0, primSk.getFatigueCost()) : 10;
                        local primOkDisarm = primSk != null && (!_entity.isDisarmed() || !primSk.m.IsWeaponSkill);
                        local canSwingAfter = primOkDisarm && apAfter >= minAtkAP && fatAfter >= minAtkFat;
                        local info = F.assessBattle(_entity, this.getAgent());
                        local myProf = F.getUnitDynamicProfile(_entity);
                        local exp = F.evaluateTileExposure(_entity, dest, info);
                        local curExp = myT != null ? F.evaluateTileExposure(_entity, myT, info) : exp;
                        local curAtk = curZoc + curExp.Polearms2;
                        local dstAtk = dZoc + exp.Polearms2;
                        local adjRangedFoe = false;
                        local adjHostilesAll = 0;
                        local killableMelee = false;
                        local killableRanged = false;
                        for (local dR = 0; dR < 6; ++dR)
                        {
                            if (!dest.hasNextTile(dR)) continue;
                            local ntR = dest.getNextTile(dR);
                            if (!ntR.IsOccupiedByActor || ::Math.abs(ntR.Level - dest.Level) > 1) continue;
                            local occR = ntR.getEntity();
                            if (occR != null && occR.isAlive() && !occR.isAlliedWith(_entity) && !occR.isNonCombatant()
                                && occR.getMoraleState() != ::Const.MoraleState.Fleeing)
                            {
                                ++adjHostilesAll;
                                local isRngOcc = occR.isArmedWithRangedWeapon();
                                if (isRngOcc)
                                    adjRangedFoe = true;
                                if (canSwingAfter)
                                {
                                    local hcOcc = primSk.getHitchance(occR);
                                    local eqHP = F.estimateHitHPEquivalent(occR, myProf.BestMeleeHitDmg, myProf.BestMeleeDirect, myProf.BestMeleeArmMult);
                                    if (hcOcc >= 55 && occR.getHitpoints() <= eqHP * 0.85)
                                    {
                                        if (isRngOcc) killableRanged = true;
                                        else killableMelee = true;
                                    }
                                }
                            }
                        }
                        local isEscaping = (dZoc < curZoc && dstAtk <= curAtk) || (dstAtk < curAtk && dZoc <= curZoc);
                        local hasBerserk = _entity.getSkills().hasSkill("perk.berserk");
                        local breaksPocketByKill = canSwingAfter && (
                            (killableMelee && (dZoc - 1) <= 1 && ((dstAtk - 1) <= 1 || (dstAtk - 1) <= curAtk || (hasBerserk && (dstAtk - 1) <= 2)))
                            || (killableRanged && (dstAtk <= 1 || (hasBerserk && dstAtk <= 2 && dZoc <= 2)))
                        );
                        // Forbid pointless 0-attack ZoC/polearm shuffling when remaining AP/Fat cannot execute another melee attack,
                        // and forbid unshielded 2H brothers from diving via Passing Step into >=2 enemy attackers or ranged encirclement pockets
                        // unless an immediate follow-up swing can one-shot kill an adjacent enemy and break the encirclement.
                        local noFollowUpDive = !isEscaping && myT != null && !myT.IsBadTerrain && !canSwingAfter
                            && (dZoc >= 1 || dstAtk > curAtk || dstAtk >= 2);
                        local rangedPocketDive = !isEscaping && !breaksPocketByKill && adjRangedFoe
                            && (dstAtk >= 2 || ((dstAtk + exp.ThreatDist2 >= 2 || (dstAtk >= 1 && adjHostilesAll >= 2)) && exp.AdjAllies == 0));
                        local deepZocDive = !isEscaping && !breaksPocketByKill && ((dZoc >= 3) || (dstAtk >= 3 && (dstAtk > curAtk || exp.AdjAllies == 0))
                            || (dZoc >= 2 && (dZoc > curZoc || exp.Polearms2 >= 1 || _entity.getHitpointsPct() < 0.80 || exp.AdjAllies <= 1)));
                        if (noFollowUpDive || rangedPocketDive || deepZocDive)
                        {
                            this.m.TargetTile = null;
                            this.m.Skill = null;
                            this.m.Score = 0;
                        }
                    }
                }
            } catch (e) {}
            return done;
        };
    });
}

// Gen 77 Plan B non-blocking frame-yield gate on `scripts/ai/tactical/agent.think`.
// When Plan B coprocessor is offline (`!F.Rollout.ServerOnline`), exits in 1 boolean check (0.000 ms overhead!).
// When online, fires `/plan_b_decide` via CoherentUI and yields render frames until delivery (hard <= 285ms timeout).
::BGP.HooksMod.hook("scripts/ai/tactical/agent", function(q) {
    q.think = @(__original) function( _evaluateOnly = false ) {
        if (F.Rollout.ServerOnline && ::Autopilot.conf("bgpSmartFrontline"))
        {
            local actor = this.getActor();
            if (actor != null && !::MSU.isNull(actor) && actor.isAlive() && actor.isPlacedOnMap()
                && ::Autopilot.isUnderAIControl(actor)
                && this.m.ActiveBehavior == null
                && (!this.m.IsEvaluating || this.m.NextBehaviorToEvaluate <= -2)
                && !::Tactical.TurnSequenceBar.m.IsLocked && !::Tactical.getNavigator().IsTravelling)
            {
                local myT = actor.getTile();
                if (myT != null)
                {
                    F.recordPlanBTurnTile(actor);
                    local stateSigS = F.planBStateSig(actor);
                    local stepKey = ::Time.getRound() + ":" + actor.getID() + ":" + actor.getActionPoints() + ":" + myT.ID + ":" + (actor.isWaitActionSpent() ? 1 : 0) + ":" + stateSigS;
                    local inFlightMatches = (F.PlanB.InFlightKey == ("macro:" + stepKey)
                        || F.PlanB.InFlightKey == ("atomic:" + stepKey)
                        || (F.PlanB.InFlightKey != "" && F.PlanB.InFlightActorID == actor.getID()
                            && F.PlanB.InFlightRound == ::Time.getRound()
                            && F.PlanB.InFlightAP == actor.getActionPoints()
                            && F.PlanB.InFlightTileID == myT.ID
                            && (F.PlanB.InFlightStateSig == "" || F.PlanB.InFlightStateSig == stateSigS)));
                    local planBTimeoutMs = ("ClientTimeoutMs" in F.PlanB) ? F.PlanB.ClientTimeoutMs : 1500.0;
                    if (inFlightMatches)
                    {
                        local waitMs = (::Time.getExactTime() - F.PlanB.InFlightStart) * 1000.0;
                        if (waitMs < planBTimeoutMs)
                            return;
                        // Safety timeout fallback to Plan A (guarantees <= ClientTimeoutMs HTTP cap & zero deadlock)
                        F.PlanB.DoneKeys[F.PlanB.InFlightKey] <- true;
                        F.PlanB.InFlightKey = "";
                        ++F.Perf.PlanBTimeouts;
                        if (F.Perf.PlanBSamplesMs.len() < 1024)
                            F.Perf.PlanBSamplesMs.push(waitMs);
                        if (waitMs > F.Perf.PlanBMaxMs)
                            F.Perf.PlanBMaxMs = waitMs;
                    }
                    else
                    {
                        if (F.PlanB.InFlightKey != "" && ((::Time.getExactTime() - F.PlanB.InFlightStart) * 1000.0 >= planBTimeoutMs || F.PlanB.InFlightActorID != actor.getID()))
                            F.PlanB.InFlightKey = "";
                        if (F.PlanB.InFlightKey == "")
                        {
                            local stPendPB = F.battleState();
                            local hasPendingCmd = (stPendPB != null && stPendPB.PlanBAtomicCmd != null
                                && stPendPB.PlanBAtomicCmd.ActorID == actor.getID()
                                && stPendPB.PlanBAtomicCmd.Round == ::Time.getRound());
                            // Gen 88 Scheme A + #119: Re-judge queued (conditional or unconditional) PV `follow_up`
                            // strictly against live post-step1 AP, Fatigue, and skill costs; if unaffordable, drop cleanly
                            // and re-select a fresh action (Plan B re-query or Plan A) instead of executing stale commands!
                            if (!hasPendingCmd && stPendPB != null && ("PlanBFollowUp" in stPendPB) && stPendPB.PlanBFollowUp != null)
                            {
                                local fu = stPendPB.PlanBFollowUp;
                                stPendPB.PlanBFollowUp = null;
                                local vRes = F.validatePlanBFollowUpLive(actor, fu, myT);
                                if (vRes.Ok && fu.Cmd != null)
                                {
                                    fu.Cmd.Step1Obs <- {
                                        Step1Killed = ("Step1Killed" in fu) ? fu.Step1Killed : -1,
                                        BerserkFired = ("BerserkFired" in fu) ? fu.BerserkFired : -1,
                                        Step1PreAp = ("Step1PreAp" in fu) ? fu.Step1PreAp : -1,
                                        Step1ObsApDelta = ("Step1ObsApDelta" in fu) ? fu.Step1ObsApDelta : 0
                                    };
                                    stPendPB.PlanBAtomicCmd = fu.Cmd;
                                    hasPendingCmd = true;
                                    ++F.Perf.PlanBFollowUpHits;
                                }
                                else if (fu.ActorID == actor.getID() && fu.Round == ::Time.getRound())
                                {
                                    ++F.Perf.PlanBFollowUpDrops;
                                    if (fu.Cmd != null)
                                    {
                                        local dropDiag = F.formatPlanBFollowUpDiag(actor, fu.Cmd, fu, vRes.Reason, true);
                                        F.recordPlanBExecAudit(stPendPB, "followup_dropped", fu.Cmd, "", -1, -1, -1, dropDiag);
                                    }
                                }
                            }
                            if (!hasPendingCmd)
                            {
                                local qKind = F.shouldQueryPlanB(actor, this);
                                if (qKind != null)
                                {
                                    local typedKey = qKind + ":" + stepKey;
                                    if (!(typedKey in F.PlanB.DoneKeys))
                                    {
                                        if (F.requestPlanBDecide(actor, this, qKind == "macro", typedKey))
                                            return;
                                        F.PlanB.DoneKeys[typedKey] <- true;
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        local thinkRet = __original(_evaluateOnly);
        if (F.PlanB.Audit4Table && !_evaluateOnly)
        {
            try {
                local actorB = this.getActor();
                local stB = F.battleState();
                if (actorB != null && !::MSU.isNull(actorB) && stB != null
                    && ("PlanBPendingBaseAudit" in stB) && stB.PlanBPendingBaseAudit != null
                    && stB.PlanBPendingBaseAudit.ActorID == actorB.getID()
                    && this.m.ActiveBehavior != null)
                {
                    local baseCmd = stB.PlanBPendingBaseAudit;
                    stB.PlanBPendingBaseAudit = null;
                    local ab = this.m.ActiveBehavior;
                    local actSidB = "";
                    try { if (ab.m.Skill != null) actSidB = ab.m.Skill.getID(); } catch (eBA1) {}
                    if (actSidB == "")
                    {
                        try { actSidB = "beh:" + ab.getName(); } catch (eBA2) { actSidB = "base"; }
                    }
                    local actTgtB = -1, actXB = -1, actYB = -1;
                    try {
                        local bt = ab.m.TargetTile;
                        if (bt != null)
                        {
                            actXB = bt.SquareCoords.X;
                            actYB = bt.SquareCoords.Y;
                            if (bt.IsOccupiedByActor)
                            {
                                local be = bt.getEntity();
                                if (be != null && !::MSU.isNull(be)) actTgtB = be.getID();
                            }
                        }
                    } catch (eBA3) {}
                    F.recordPlanBExecAudit(stB, "base_delegated", baseCmd, actSidB, actTgtB, actXB, actYB, "");
                }
            } catch (eBA) {}
        }
        return thinkRet;
    };

    // Round 9b (#110): Prevent BB's weighted-random `pickBehavior()` from rolling BGP_Tactics or any
    // Plan A behavior ahead of an already-validated Plan B atomic command (`IsPlanBAtomic == true`).
    // When Plan B is rejected (`IsPlanBAtomic == false`), other behaviors keep their full Plan A scores.
    q.sortBehaviors = @(__original) function() {
        if (F.Rollout.ServerOnline && ::Autopilot.conf("bgpSmartFrontline"))
        {
            local actorSB = this.getActor();
            if (actorSB != null && !::MSU.isNull(actorSB) && ::Autopilot.isUnderAIControl(actorSB))
            {
                local fl = this.getBehavior(::Const.AI.Behavior.ID.BGP_Frontline);
                if (fl != null && ("IsPlanBAtomic" in fl.m) && fl.m.IsPlanBAtomic && fl.getScore() > 0)
                {
                    foreach (b in this.m.Behaviors)
                    {
                        if (b != fl && b.getScore() > 0)
                            b.m.Score = 0;
                    }
                }
            }
        }
        __original();
    };
});

// Plan B CoherentUI <-> Squirrel bridge on `TacticalScreen` (pure new `<-` slots + probe on show!).
::BGP.HooksMod.hook("scripts/ui/screens/tactical/tactical_screen", function(q) {
    q.show = @(__original) function() {
        __original();
        try {
            if (this.m.JSHandle != null)
                this.m.JSHandle.asyncCall("bgpRolloutProbe", null);
        } catch (eP) {}
    };
    q.bgpRolloutSetStatus <- function( _data ) {
        try {
            F.Rollout.ServerOnline = (_data != null && ("online" in _data) && _data.online == true);
            F.PlanB.Audit4Table = (_data != null && ("audit_4table" in _data) && _data.audit_4table == true);
            F.PlanB.WideBudget = (_data != null && ("wide_budget" in _data) && _data.wide_budget == true);
            if (_data != null && ("client_timeout_ms" in _data) && _data.client_timeout_ms != null && _data.client_timeout_ms.tofloat() >= 1500.0)
                F.PlanB.ClientTimeoutMs = _data.client_timeout_ms.tofloat();
            else
                F.PlanB.ClientTimeoutMs = F.PlanB.WideBudget ? 5000.0 : 1500.0;
        } catch (e) {
            F.Rollout.ServerOnline = false;
            F.PlanB.Audit4Table = false;
            F.PlanB.WideBudget = false;
            F.PlanB.ClientTimeoutMs = 1500.0;
        }
    };
    q.bgpRolloutDeliver <- function( _data ) {
        try {
            if (_data != null && ("ok" in _data) && _data.ok)
                F.Rollout.CachedDeliver = _data;
        } catch (e) {}
    };
    q.bgpPlanBDeliver <- function( _data ) {
        try {
            if (_data == null) return;
            local reqId = ("req_id" in _data) ? _data.req_id : -1;
            local isMac = ("mode_macro" in _data) && _data.mode_macro == true;
            local st = F.battleState();
            // Gen 88 Round 6 (A8): Strictly drop stale async responses BEFORE mutating DoneKeys/Regime/Squad/Cmd!
            if (reqId != F.PlanB.InFlightReqID || F.PlanB.InFlightKey == "")
            {
                ++F.Perf.PlanBStaleDrops;
                local staleCmd0 = {
                    ReqID = reqId,
                    ActorID = ("actor_id" in _data) ? _data.actor_id.tointeger() : F.PlanB.InFlightActorID,
                    Kind = ("action_kind" in _data && _data.action_kind != null) ? _data.action_kind : (isMac ? "macro" : ""),
                    SkillID = ("skill_id" in _data && _data.skill_id != null) ? _data.skill_id : "",
                    TargetExtID = ("target_ext_id" in _data) ? _data.target_ext_id.tointeger() : -1,
                    DestX = ("dest_x" in _data) ? _data.dest_x.tointeger() : -1,
                    DestY = ("dest_y" in _data) ? _data.dest_y.tointeger() : -1,
                    StepKey = F.PlanB.InFlightKey,
                    PrevStepKey = F.PlanB.InFlightPrevKey
                };
                F.recordPlanBExecAudit(st, "stale_dropped", staleCmd0, "", -1, -1, -1, "req_id_mismatch");
                return;
            }
            local rttMs = (::Time.getExactTime() - F.PlanB.InFlightStart) * 1000.0;
            if (rttMs < 0.0) rttMs = 0.0;
            local deliveredKey = F.PlanB.InFlightKey;
            local deliveredPrevKey = F.PlanB.InFlightPrevKey;
            F.PlanB.InFlightKey = "";
            if (F.Perf.PlanBSamplesMs.len() < 1024)
                F.Perf.PlanBSamplesMs.push(rttMs);
            if (rttMs > F.Perf.PlanBMaxMs)
                F.Perf.PlanBMaxMs = rttMs;
            if (!("ok" in _data) || !_data.ok)
            {
                F.PlanB.DoneKeys[deliveredKey] <- true;
                if (("timeout" in _data) && _data.timeout)
                    ++F.Perf.PlanBTimeouts;
                return;
            }
            local staleReason = "";
            if (::Tactical.State == null || ::MSU.isNull(::Tactical.State) || ::Tactical.State.isBattleEnded())
            {
                staleReason = "battle_ended";
            }
            else if (::Time.getRound() != F.PlanB.InFlightRound)
            {
                staleReason = "round_mismatch";
            }
            else if (!isMac)
            {
                local actLive = (::Tactical.TurnSequenceBar != null) ? ::Tactical.TurnSequenceBar.getActiveEntity() : null;
                if (actLive == null || ::MSU.isNull(actLive) || !actLive.isAlive() || !actLive.isPlacedOnMap()
                    || actLive.getID() != F.PlanB.InFlightActorID)
                {
                    staleReason = "actor_mismatch";
                }
                else if (("resolved_root_id" in _data) && _data.resolved_root_id != null && _data.resolved_root_id.tointeger() >= 0
                    && _data.resolved_root_id.tointeger() != F.PlanB.InFlightActorID)
                {
                    staleReason = "resolved_root_mismatch";
                    F.PlanB.DoneKeys[deliveredKey] <- true;
                }
                else if (actLive.getActionPoints() != F.PlanB.InFlightAP)
                {
                    staleReason = "ap_mismatch";
                }
                else
                {
                    local curTL = actLive.getTile();
                    if (curTL == null || curTL.ID != F.PlanB.InFlightTileID)
                        staleReason = "tile_mismatch";
                    else if (F.PlanB.InFlightStateSig != "" && F.planBStateSig(actLive) != F.PlanB.InFlightStateSig)
                        staleReason = "state_sig_mismatch";
                }
            }
            if (staleReason != "")
            {
                ++F.Perf.PlanBStaleDrops;
                local staleCmd = {
                    ReqID = reqId,
                    ActorID = F.PlanB.InFlightActorID,
                    Kind = ("action_kind" in _data && _data.action_kind != null) ? _data.action_kind : (isMac ? "macro" : ""),
                    SkillID = ("skill_id" in _data && _data.skill_id != null) ? _data.skill_id : "",
                    TargetExtID = ("target_ext_id" in _data) ? _data.target_ext_id.tointeger() : -1,
                    DestX = ("dest_x" in _data) ? _data.dest_x.tointeger() : -1,
                    DestY = ("dest_y" in _data) ? _data.dest_y.tointeger() : -1,
                    StepKey = deliveredKey,
                    PrevStepKey = deliveredPrevKey
                };
                F.recordPlanBExecAudit(st, "stale_dropped", staleCmd, "", -1, -1, -1, staleReason);
                return;
            }
            F.PlanB.DoneKeys[deliveredKey] <- true;
            ++F.Perf.PlanBHits;
            if (!isMac && ("consensus_top1" in _data) && _data.consensus_top1 == true)
                ++F.Perf.PlanBConsensusTop1;
            if (isMac)
            {
                if (("active_regime" in _data) && ("regime_idx" in _data))
                {
                    local newRg = _data.active_regime;
                    local newIdx = _data.regime_idx.tointeger();
                    if (newIdx != st.PlanBRegimeIdx)
                        ++F.Perf.PlanBRegimeSwitches;
                    st.PlanBActiveRegime = newRg;
                    st.PlanBRegimeIdx = newIdx;
                }
            }
            else if (((("override_active" in _data) && _data.override_active == true)
                || (("base_materialized" in _data) && _data.base_materialized == true))
                && ("action_kind" in _data))
            {
                local actKind = _data.action_kind;
                local isOvCmd = ("override_active" in _data) && _data.override_active == true;
                local isMatCmd = !isOvCmd && ("base_materialized" in _data) && _data.base_materialized == true;
                local parkAfter = ("park_after_move" in _data) && _data.park_after_move == true;
                local dRound = ("round" in _data) ? _data.round.tointeger() : ::Time.getRound();
                local dActorId = ("actor_id" in _data) ? _data.actor_id.tointeger() : F.PlanB.InFlightActorID;
                if (st.PlanBSquadRound != dRound)
                {
                    st.PlanBSquadRound = dRound;
                    st.PlanBSquadFocusID = -1;
                    st.PlanBSquadLineAnchor = 0;
                }
                if (("focus_target_id" in _data) && _data.focus_target_id.tointeger() >= 0)
                    st.PlanBSquadFocusID = _data.focus_target_id.tointeger();
                if (("line_anchor" in _data) && _data.line_anchor.tointeger() != 0)
                    st.PlanBSquadLineAnchor = _data.line_anchor.tointeger();
                if (actKind != "base")
                {
                    local fuTbl = null;
                    if (("fu_has" in _data) && _data.fu_has == true && ("fu_kind" in _data) && _data.fu_kind != "" && _data.fu_kind != "base")
                    {
                        fuTbl = {
                            ReqID = reqId,
                            ActorID = dActorId,
                            Round = dRound,
                            Kind = _data.fu_kind,
                            SkillID = ("fu_skill_id" in _data && _data.fu_skill_id != null) ? _data.fu_skill_id : "",
                            TargetExtID = ("fu_target_ext_id" in _data) ? _data.fu_target_ext_id.tointeger() : -1,
                            DestX = ("fu_dest_x" in _data) ? _data.fu_dest_x.tointeger() : -1,
                            DestY = ("fu_dest_y" in _data) ? _data.fu_dest_y.tointeger() : -1,
                            Gap = ("gap" in _data) ? _data.gap.tofloat() : 0.0,
                            BaseMaterialized = isMatCmd,
                            ParkAfterMove = ("fu_park" in _data) && _data.fu_park == true,
                            FromFollowUp = true,
                            Conditional = ("fu_conditional" in _data) && _data.fu_conditional == true,
                            ReqKillRefund = ("fu_req_kill_refund" in _data) && _data.fu_req_kill_refund == true,
                            ExpBaseAp = ("fu_exp_base_ap" in _data) ? _data.fu_exp_base_ap.tointeger() : -1,
                            ExpApDeficit = ("fu_exp_ap_deficit" in _data) ? _data.fu_exp_ap_deficit.tointeger() : 0,
                            ReqAp = ("fu_req_ap" in _data) ? _data.fu_req_ap.tointeger() : -1,
                            ReqFat = ("fu_req_fat" in _data) ? _data.fu_req_fat.tointeger() : -1,
                            ProbeBsk = ("fu_probe_bsk" in _data) && _data.fu_probe_bsk == true,
                            StepKey = deliveredKey,
                            PrevStepKey = deliveredPrevKey
                        };
                    }
                    st.PlanBAtomicCmd = {
                        ReqID = reqId,
                        ActorID = dActorId,
                        Round = dRound,
                        Kind = actKind,
                        SkillID = ("skill_id" in _data && _data.skill_id != null) ? _data.skill_id : "",
                        TargetExtID = ("target_ext_id" in _data) ? _data.target_ext_id.tointeger() : -1,
                        DestX = ("dest_x" in _data) ? _data.dest_x.tointeger() : -1,
                        DestY = ("dest_y" in _data) ? _data.dest_y.tointeger() : -1,
                        Gap = ("gap" in _data) ? _data.gap.tofloat() : 0.0,
                        BaseMaterialized = isMatCmd,
                        ParkAfterMove = parkAfter,
                        VisEnemySig = F.planBVisEnemySig(),
                        FollowUp = fuTbl,
                        StepKey = deliveredKey,
                        PrevStepKey = deliveredPrevKey
                    };
                }
                else if (F.PlanB.Audit4Table)
                {
                    st.PlanBPendingBaseAudit <- {
                        ReqID = reqId,
                        ActorID = dActorId,
                        Round = dRound,
                        Kind = "base",
                        SkillID = "",
                        TargetExtID = -1,
                        DestX = -1,
                        DestY = -1,
                        StepKey = deliveredKey,
                        PrevStepKey = deliveredPrevKey
                    };
                }
            }
            else if (!isMac && F.PlanB.Audit4Table)
            {
                local dRoundB = ("round" in _data) ? _data.round.tointeger() : ::Time.getRound();
                local dActorIdB = ("actor_id" in _data) ? _data.actor_id.tointeger() : F.PlanB.InFlightActorID;
                st.PlanBPendingBaseAudit <- {
                    ReqID = reqId,
                    ActorID = dActorIdB,
                    Round = dRoundB,
                    Kind = "base",
                    SkillID = "",
                    TargetExtID = -1,
                    DestX = -1,
                    DestY = -1,
                    StepKey = deliveredKey,
                    PrevStepKey = deliveredPrevKey
                };
            }
        } catch (e) {
            F.PlanB.InFlightKey = "";
        }
    };
});

// Live Autopilot bottom-left real-time computation HUD telemetry (auto-opens on Autopilot ON, auto-hides on OFF/battle end;
// zero overhead during manual play and yields automatically to temporary recording script when active).
F.Hud <- {
    Visible = false,
    LastTurnKey = "",
    BattleTag = "",
    PMax = 0,
    EMax = 0,
    LastReprobeAt = 0.0
};

local function bgpHudEscJson( _val )
{
    if (_val == null) return "";
    local s = "" + _val;
    local out = "";
    for (local i = 0; i < s.len(); ++i)
    {
        local c = s.slice(i, i + 1);
        if (c == "\\") out += "\\\\";
        else if (c == "\"") out += "\\\"";
        else if (c == "\n" || c == "\r" || c == "\t") out += " ";
        else out += c;
    }
    return out;
}

local function bgpHudIsRecordingMode()
{
    try {
        local rt = ::getroottable();
        return ("__BGP_NobleRec" in rt) && rt.__BGP_NobleRec != null
            && ("CombatActive" in rt.__BGP_NobleRec) && rt.__BGP_NobleRec.CombatActive;
    } catch (eRM) {}
    return false;
}

local function bgpHudSpeed()
{
    try {
        local rt = ::getroottable();
        if ("Quicker" in rt && rt.Quicker != null && ("TacticalSpeed" in rt.Quicker))
        {
            local sp = rt.Quicker.TacticalSpeed.tofloat();
            if (sp > 0.1) return sp;
        }
    } catch (eHS) {}
    return 1.0;
}

local function bgpHudPushRaw( _jsonStr )
{
    try {
        if (::Tactical.State != null && ::Tactical.State.m.TacticalScreen != null
            && ::Tactical.State.m.TacticalScreen.m.JSHandle != null)
        {
            ::Tactical.State.m.TacticalScreen.m.JSHandle.asyncCall("bgpHudJson", _jsonStr);
        }
    } catch (eHP) {}
}

local function bgpHudTotalsJson()
{
    local pAlive = 0, eAlive = 0;
    local pHp = 0, pHpMax = 0, pArm = 0, pArmMax = 0;
    local eHp = 0, eHpMax = 0, eArm = 0, eArmMax = 0;
    try {
        foreach (fi, fList in ::Tactical.Entities.getAllInstances())
        {
            if (fList == null || fList.len() == 0) continue;
            local isPlayerSide = (fi == ::Const.Faction.Player || fi == ::Const.Faction.PlayerAnimals);
            foreach (e in fList)
            {
                if (e == null || ::MSU.isNull(e) || !e.isAlive() || e.isDying() || !e.isPlacedOnMap()) continue;
                if (e.isNonCombatant()) continue;
                if (isPlayerSide || e.isAlliedWith(::Const.Faction.Player))
                {
                    ++pAlive;
                    pHp += ::Math.max(0, e.getHitpoints());
                    pHpMax += ::Math.max(1, e.getHitpointsMax());
                    pArm += ::Math.max(0, e.getArmor(::Const.BodyPart.Head) + e.getArmor(::Const.BodyPart.Body));
                    pArmMax += ::Math.max(0, e.getArmorMax(::Const.BodyPart.Head) + e.getArmorMax(::Const.BodyPart.Body));
                }
                else
                {
                    if (e.isHiddenToPlayer()) continue;
                    local et = e.getTile();
                    if (et != null && !et.IsVisibleForPlayer) continue;
                    ++eAlive;
                    eHp += ::Math.max(0, e.getHitpoints());
                    eHpMax += ::Math.max(1, e.getHitpointsMax());
                    eArm += ::Math.max(0, e.getArmor(::Const.BodyPart.Head) + e.getArmor(::Const.BodyPart.Body));
                    eArmMax += ::Math.max(0, e.getArmorMax(::Const.BodyPart.Head) + e.getArmorMax(::Const.BodyPart.Body));
                }
            }
        }
    } catch (eHT) {}
    if (pAlive > F.Hud.PMax) F.Hud.PMax = pAlive;
    if (eAlive > F.Hud.EMax) F.Hud.EMax = eAlive;
    return "\"pAlive\":" + pAlive + ",\"pMax\":" + F.Hud.PMax
        + ",\"eAlive\":" + eAlive + ",\"eMax\":" + F.Hud.EMax
        + ",\"pHp\":" + pHp + ",\"pHpMax\":" + ::Math.max(1, pHpMax)
        + ",\"pArm\":" + pArm + ",\"pArmMax\":" + ::Math.max(1, pArmMax)
        + ",\"eHp\":" + eHp + ",\"eHpMax\":" + ::Math.max(1, eHpMax)
        + ",\"eArm\":" + eArm + ",\"eArmMax\":" + ::Math.max(1, eArmMax);
}

::BGP.HooksMod.hook("scripts/states/tactical_state", function(q) {
    q.onUpdate = @(__original) function() {
        __original();
        if (bgpHudIsRecordingMode()) return;
        local bar = ::Tactical.TurnSequenceBar;
        local wantVis = false;
        if (!this.isInLoadingScreen() && !this.isBattleEnded() && bar != null && ("IsOnAI" in bar.m) && bar.m.IsOnAI)
        {
            local cfgOn = true;
            try { cfgOn = ::Autopilot.conf("bgpShowPlanBHud"); } catch (eHC) { cfgOn = true; }
            if (cfgOn) wantVis = true;
        }
        local bTag = bar != null ? ("" + bar) : "";
        local newBattle = (bTag != "" && F.Hud.BattleTag != bTag);
        if (newBattle)
        {
            F.Hud.BattleTag = bTag;
            F.Hud.PMax = 0;
            F.Hud.EMax = 0;
            F.Hud.LastTurnKey = "";
        }
        if (wantVis != F.Hud.Visible)
        {
            F.Hud.Visible = wantVis;
            F.Hud.LastTurnKey = "";
            if (wantVis)
            {
                if (!F.Rollout.ServerOnline && this.m.TacticalScreen != null && this.m.TacticalScreen.m.JSHandle != null)
                {
                    try { this.m.TacticalScreen.m.JSHandle.asyncCall("bgpRolloutProbe", null); } catch (eHPb) {}
                }
                local active = bar.getActiveEntity();
                local aid = -1, side = 0, apNow = 0, zoc = 0, aname = "";
                if (active != null && !::MSU.isNull(active) && active.isAlive() && active.isPlacedOnMap())
                {
                    aid = active.getID();
                    aname = bgpHudEscJson(active.getName());
                    side = active.isAlliedWith(::Const.Faction.Player) ? 0 : 1;
                    apNow = active.getActionPoints();
                    local mt0 = active.getTile();
                    if (mt0 != null) zoc = mt0.getZoneOfControlCountOtherThan(active.getAlliedFactions());
                }
                bgpHudPushRaw("{\"hudMethod\":\"bgpHudAutopilotState\",\"visible\":true,\"reset\":" + (newBattle ? "true" : "false")
                    + ",\"online\":" + (F.Rollout.ServerOnline ? "true" : "false")
                    + ",\"speed\":" + bgpHudSpeed()
                    + ",\"round\":" + ::Math.max(1, ::Time.getRound())
                    + ",\"activeId\":" + aid + ",\"aname\":\"" + aname + "\",\"side\":" + side
                    + ",\"ap\":" + apNow + ",\"zoc\":" + zoc + "," + bgpHudTotalsJson() + "}");
            }
            else
            {
                bgpHudPushRaw("{\"hudMethod\":\"bgpHudAutopilotState\",\"visible\":false,\"reset\":" + (this.isBattleEnded() ? "true" : "false") + "}");
            }
            return;
        }
        if (!F.Hud.Visible || bar == null) return;
        if (!F.Rollout.ServerOnline && this.m.TacticalScreen != null && this.m.TacticalScreen.m.JSHandle != null)
        {
            local nowProbe = ::Time.getExactTime();
            if (nowProbe - F.Hud.LastReprobeAt >= 6.0)
            {
                F.Hud.LastReprobeAt = nowProbe;
                try { this.m.TacticalScreen.m.JSHandle.asyncCall("bgpRolloutProbe", null); } catch (eHPb2) {}
            }
        }
        local active = bar.getActiveEntity();
        if (active == null || ::MSU.isNull(active) || !active.isAlive() || !active.isPlacedOnMap()) return;
        local rNow = ::Math.max(1, ::Time.getRound());
        local apNow = active.getActionPoints();
        local mt = active.getTile();
        local tx = mt != null ? mt.SquareCoords.X : -1;
        local ty = mt != null ? mt.SquareCoords.Y : -1;
        local tKey = rNow + ":" + active.getID() + ":" + apNow + ":" + tx + ":" + ty + ":" + (F.Rollout.ServerOnline ? 1 : 0);
        if (tKey != F.Hud.LastTurnKey)
        {
            F.Hud.LastTurnKey = tKey;
            local side = active.isAlliedWith(::Const.Faction.Player) ? 0 : 1;
            local zoc = mt != null ? mt.getZoneOfControlCountOtherThan(active.getAlliedFactions()) : 0;
            bgpHudPushRaw("{\"hudMethod\":\"bgpHudTurn\",\"round\":" + rNow
                + ",\"online\":" + (F.Rollout.ServerOnline ? "true" : "false")
                + ",\"speed\":" + bgpHudSpeed()
                + ",\"activeId\":" + active.getID()
                + ",\"aname\":\"" + bgpHudEscJson(active.getName()) + "\""
                + ",\"side\":" + side + ",\"ap\":" + apNow + ",\"zoc\":" + zoc
                + ",\"pCalls\":" + F.Perf.PlanBCalls
                + ",\"pOverrides\":" + F.Perf.PlanBAtomicOverrides
                + ",\"pFallbacks\":" + F.Perf.PlanBAtomicFallbacks
                + "," + bgpHudTotalsJson() + "}");
        }
    };
});

::BGP.HooksMod.hook("scripts/skills/skill", function(q) {
    q.use = @(__original) function( _targetTile, _forFree = false ) {
        if (!F.Hud.Visible || bgpHudIsRecordingMode())
            return __original(_targetTile, _forFree);
        local actor = null, sid = "", sname = "", side = -1, aid = -1, aname = "", tid = -1, tname = "";
        try {
            sid = this.getID();
            sname = this.getName();
            local c = this.getContainer();
            if (c != null && !::MSU.isNull(c)) actor = c.getActor();
            if (actor != null && !::MSU.isNull(actor) && actor.isPlacedOnMap())
            {
                aid = actor.getID();
                aname = actor.getName();
                side = actor.isAlliedWith(::Const.Faction.Player) ? 0 : 1;
                if (_targetTile != null && _targetTile.IsOccupiedByActor)
                {
                    local te = _targetTile.getEntity();
                    if (te != null && !::MSU.isNull(te) && te.getID() != aid)
                    {
                        tid = te.getID();
                        tname = te.getName();
                    }
                }
            }
        } catch (eHS0) { actor = null; }
        local ret = __original(_targetTile, _forFree);
        if (ret && actor != null && F.Hud.Visible && !bgpHudIsRecordingMode())
        {
            bgpHudPushRaw("{\"hudMethod\":\"bgpHudAction\",\"round\":" + ::Math.max(1, ::Time.getRound())
                + ",\"side\":" + side + ",\"aid\":" + aid
                + ",\"aname\":\"" + bgpHudEscJson(aname) + "\""
                + ",\"tid\":" + tid + ",\"tname\":\"" + bgpHudEscJson(tname) + "\""
                + ",\"sid\":\"" + bgpHudEscJson(sid) + "\""
                + ",\"sname\":\"" + bgpHudEscJson(sname) + "\"}");
        }
        return ret;
    };
});

::BGP.HooksMod.hook("scripts/entity/tactical/actor", function(q) {
    // Record actual AP/fatigue around each engine step, including allied pass-through.
    q.onMovementStep = @(__original) function(tile, levelDifference) {
        local cmd = F.activeNavAudit;
        if (cmd == null) return __original(tile, levelDifference);
        local track = false, ap = 0, fat = 0;
        try {
            if (cmd.ActorID == this.getID() && cmd.Round == ::Time.getRound()) {
                ap = this.getActionPoints();
                fat = this.getFatigue();
                track = true;
            }
        } catch (ignoredBefore) {}
        local ok = __original(tile, levelDifference);
        if (track) {
            try {
                local d = cmd.NavAudit;
                d.path.push("[" + tile.SquareCoords.X + "," + tile.SquareCoords.Y + "," + tile.Level + "," + tile.Type + "," + levelDifference + "," + ap + "," + this.getActionPoints() + "," + fat + "," + this.getFatigue() + "," + (ok ? 1 : 0) + "]");
                d.climbs += ::Math.abs(levelDifference);
            } catch (ignoredStep) {}
        }
        return ok;
    };
    q.onDamageReceived = @(__original) function( _attacker, _skill, _hitInfo ) {
        if (!F.Hud.Visible || bgpHudIsRecordingMode())
            return __original(_attacker, _skill, _hitInfo);
        local preHP = this.getHitpoints();
        local preArm = this.getArmor(::Const.BodyPart.Head) + this.getArmor(::Const.BodyPart.Body);
        local ret = __original(_attacker, _skill, _hitInfo);
        try {
            local killed = (!this.isAlive() || this.isDying()) ? 1 : 0;
            local postArm = this.getArmor(::Const.BodyPart.Head) + this.getArmor(::Const.BodyPart.Body);
            if (killed == 1 || preHP != this.getHitpoints() || preArm != postArm)
            {
                local aid = -1, aname = "";
                if (_attacker != null && !::MSU.isNull(_attacker))
                {
                    aid = _attacker.getID();
                    aname = _attacker.getName();
                }
                bgpHudPushRaw("{\"hudMethod\":\"bgpHudDmg\",\"round\":" + ::Math.max(1, ::Time.getRound())
                    + ",\"aid\":" + aid + ",\"aname\":\"" + bgpHudEscJson(aname) + "\""
                    + ",\"vid\":" + this.getID() + ",\"vname\":\"" + bgpHudEscJson(this.getName()) + "\""
                    + ",\"killed\":" + killed + "," + bgpHudTotalsJson() + "}");
            }
        } catch (eHD) {}
        return ret;
    };
});
