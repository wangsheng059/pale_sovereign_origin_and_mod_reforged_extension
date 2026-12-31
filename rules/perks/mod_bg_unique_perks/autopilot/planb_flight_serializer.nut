// Plan B JSON serializer and capability-fallback helpers for V4.0 flying riders and solo flyers (§7.6).
// Keys are parsed by `FlightState::from_json` (tools/headless_bb_rs/src/state/flight.rs) and `live.rs`.
local A = ::BGP.Autopilot;
local F = A.Frontline;

// Safely query whether any unit is currently airborne on the tactical map.
F.anyAirborneOnField <- function()
{
    local rt = ::getroottable();
    if (!("PaleSovereign" in rt) || !("Flight" in ::PaleSovereign))
        return false;
    local anyAloft = false;
    try { anyAloft = (::PaleSovereign.Flight.anyAirborne() == true); }
    catch (e) { anyAloft = false; }
    return anyAloft;
};

// True when Plan B server is online WITHOUT `flight1` capability AND at least one unit is airborne (§7.6, §7.7.2 #11).
F.isAirborneFallbackActive <- function()
{
    if ("PaleSovereign" in ::getroottable())
    {
        local s = ::PaleSovereign, hub = "FH" in s ? s.FH : null;
        if (hub != null && "Active" in hub && hub.Active != null && hub.Active.PlanA) return true;
        if (hub!=null && hub.Enabled && hub.D!=null && hub.D.Encounter!=null && hub.D.Encounter.ThreeWay) return true;
        if (this.Rollout.ServerOnline && !this.PlanB.HasFaction1 && "Entities" in ::Tactical && ::Tactical.Entities != null)
        {
            foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
            {
                if (a == null || ::MSU.isNull(a) || !a.isAlive() || !a.isPlacedOnMap()) continue;
                local m = s.Mounts.getState(a);
                if (m != null && m.Riding && (m.Record.Champ || m.Mount.ID == "giant_spider" || m.Mount.ID == "undead_giant_spider")) return true;
                if (a.getFlags().get("FH_Special") == true) return true;
                foreach (sk in a.getSkills().m.Skills)
                    if (!sk.isGarbage() && sk.getID().find("trait.pale_soul_") == 0) return true;
            }
        }
    }
    return this.Rollout.ServerOnline && !this.PlanB.HasFlight1 && this.anyAirborneOnField();
};

// Safely query whether a specific actor is currently airborne.
F.isAirborneUnit <- function( _actor )
{
    if (_actor == null)
        return false;
    local rt = ::getroottable();
    if (!("PaleSovereign" in rt) || !("Flight" in ::PaleSovereign))
        return false;
    local aloft = false;
    try { aloft = (::PaleSovereign.Flight.isAirborne(_actor) == true); }
    catch (e) { aloft = false; }
    return aloft;
};

// V4.1 Rule 2: True when `_actor` is immune to `throw_net` / `bag:throw_net` / `pale_mount_web` / `perk.rf_kingfisher`
// due to giant size (`Reach >= 9` solo flyer / monster OR rider mounted on a `Size >= 9` giant flying mount in BOTH stances).
F.isPlanBGiantNetImmune <- function( _actor )
{
    if (_actor == null)
        return false;
    local rawActor = _actor;
    try {
        if (rawActor instanceof ::WeakTableRef)
            rawActor = rawActor.get();
    } catch (eW) {}
    if (rawActor == null)
        return false;

    try {
        if (rawActor.getBaseProperties().Reach >= 9)
            return true;
    } catch (eR) {}

    local rt = ::getroottable();
    if (!("PaleSovereign" in rt) || ::PaleSovereign == null)
        return false;

    if ("Flight" in ::PaleSovereign)
    {
        local PF = ::PaleSovereign.Flight;
        try {
            if (PF.isGiantNetImmune(rawActor) == true)
                return true;
        } catch (eGI) {}
        try {
            if (PF.isSoloFlyer(rawActor) == true && PF.getSizeValue(rawActor).tointeger() >= 9)
                return true;
        } catch (eSF) {}
    }

    if ("Mounts" in ::PaleSovereign)
    {
        local PM = ::PaleSovereign.Mounts;
        local mState = null;
        try {
            if (PM.isMounted(rawActor))
                mState = PM.getState(rawActor);
        } catch (eMS) { mState = null; }
        if (mState != null && mState.Riding && mState.Mount != null)
        {
            local mid = "";
            local fid = "";
            try { mid = mState.Mount.ID; } catch (eMID) { mid = ""; }
            try { if (mState.Family != null) fid = mState.Family.ID; } catch (eFID) { fid = ""; }
            if (this.getPlanBMountSizeValue(mid, fid) >= 9)
                return true;
        }
    }
    return false;
};

// Spec Addendum 3 (#139): Per-race `F.getRiderSelfWeight(_actor)` (`0 / 3 / 4 / 5 / 6`) with strict 6-tier priority ladder.
F.getPlanBRiderSelfWeight <- function( _actor )
{
    if (_actor == null)
        return 4;
    local rawActor = _actor;
    try {
        if (rawActor instanceof ::WeakTableRef)
            rawActor = rawActor.get();
    } catch (eW) {}
    if (rawActor == null)
        return 4;

    local rt = ::getroottable();
    if ("PaleSovereign" in rt && ::PaleSovereign != null && "Flight" in ::PaleSovereign)
    {
        try {
            local rsw = ::PaleSovereign.Flight.getRiderSelfWeight(rawActor);
            if (rsw != null)
                return ::Math.max(0, rsw.tointeger());
        } catch (eRSW) {}
    }

    local sks = null;
    local fls = null;
    local cls = "";
    try { sks = rawActor.getSkills(); } catch (eSk) { sks = null; }
    try { fls = rawActor.getFlags(); } catch (eFl) { fls = null; }
    try { if (rawActor.ClassName != null) cls = rawActor.ClassName.tolower(); } catch (eCl) { cls = ""; }

    local branch = "";
    try {
        local bg = rawActor.getBackground();
        if (bg != null && bg.m.PaleBranch != null)
            branch = bg.m.PaleBranch;
    } catch (eBg) {}
    if (branch == "" && fls != null)
    {
        try { if (fls.has("PaleFinalBranch")) branch = fls.get("PaleFinalBranch"); } catch (eB1) {}
        if (branch == null || branch == "")
        {
            try { if (fls.has("PaleMiddleBranch")) branch = fls.get("PaleMiddleBranch"); } catch (eB2) {}
        }
        if (branch == null) branch = "";
    }
    local paleUnit = "";
    local sbKind = "";
    local udKind = "";
    if (fls != null)
    {
        try { if (fls.has("PaleUnit")) paleUnit = "" + fls.get("PaleUnit"); } catch (ePU) {}
        try { if (fls.has("PaleSoulbound")) sbKind = "" + fls.get("PaleSoulbound"); } catch (eSB) {}
        try { if (fls.has("PaleUndeadKind")) udKind = "" + fls.get("PaleUndeadKind"); } catch (eUK) {}
    }

    // 1. Pure Spectral = 0
    if ("PaleSovereign" in rt && ::PaleSovereign != null && "Mounts" in ::PaleSovereign)
    {
        try { if (::PaleSovereign.Mounts.isGhostRider(rawActor) == true) return 0; } catch (eGR) {}
    }
    if (sks != null && (sks.hasSkill("racial.pale_ghost") || sks.hasSkill("racial.ghost") || sks.hasSkill("effects.pale_spectral_ride")))
        return 0;
    if (fls != null && (fls.has("ghost") || fls.has("PaleGhost")))
        return 0;

    // 2. Colossal Zombie & Flesh Golem = 6
    if (branch == "corpse_colossus" || paleUnit == "corpse_colossus")
        return 6;
    if ((sks != null && sks.hasSkill("racial.flesh_golem")) || (fls != null && fls.has("flesh_golem")) || cls.find("flesh_golem") != null)
        return 6;

    // 3. Orc, Zombie Orc, Northern Draugr & Heavy Bloated Zombie = 5
    if (fls != null && (fls.has("orc") || fls.has("rf_draugr")))
        return 5;
    if (sks != null && (sks.hasSkill("racial.rf_orc") || sks.hasSkill("racial.orc_shaman") || sks.hasSkill("racial.rf_draugr")))
        return 5;
    if (sbKind == "barrow" || branch == "bloated_corpse" || branch == "bloated_zombie" || branch == "dread_corpse_lord"
        || paleUnit == "bloated_zombie" || paleUnit == "bloated_corpse" || paleUnit == "dread_corpse_lord")
        return 5;

    // 4. Goblin (incl. Undead Goblin) = 3
    if (fls != null && fls.has("goblin"))
        return 3;
    if (sks != null && (sks.hasSkill("racial.goblin") || sks.hasSkill("racial.rf_goblin")
        || sks.hasSkill("racial.goblin_ambusher") || sks.hasSkill("racial.goblin_shaman")
        || sks.hasSkill("racial.rf_goblin_wolfrider")))
        return 3;

    // 5. Pure Skeleton, Mummy & Lich King (incl. Ascended Lich King Mentor) = 3
    if (sks != null && (sks.hasSkill("racial.skeleton") || sks.hasSkill("racial.mummy") || sks.hasSkill("effects.pale_lich_ward")))
        return 3;
    if (fls != null && (fls.has("skeleton") || fls.has("isChampionMummy") || fls.has("mummy") || fls.has("pale_lich")))
        return 3;
    if (cls.find("mummy") != null || cls.find("pale_lich") != null)
        return 3;
    if (sbKind == "legion" || sbKind == "hex" || udKind == "skeleton" || udKind == "skeleton_archer")
        return 3;
    if ("PaleSovereign" in rt && ::PaleSovereign != null)
    {
        try {
            if (::PaleSovereign.isChief(rawActor) && ::PaleSovereign.isAscended())
                return 3;
        } catch (eAsc) {}
        try {
            if (branch != "" && ("TierBranches" in ::PaleSovereign) && (branch in ::PaleSovereign.TierBranches))
            {
                local tb = ::PaleSovereign.TierBranches[branch];
                if (tb != null && ("Skeleton" in tb) && tb.Skeleton == true)
                    return 3;
            }
        } catch (eTB) {}
    }

    // 6. Human, Regular Flesh Zombie, Vampire & Default = 4 (3rd-party fallback `clamp(Reach + 2, 3, 6)`)
    if (sbKind == "knight" || sbKind == "blood" || udKind == "zombie")
        return 4;
    if (sks != null && sks.hasSkill("racial.vampire"))
        return 4;
    if (fls != null && (fls.has("human") || fls.has("vampire") || fls.has("zombie") || fls.has("PalePermanentUndead")))
        return 4;
    local isPl = false;
    try { isPl = ::isKindOf(rawActor, "player"); } catch (ePl) { isPl = false; }
    if (isPl)
        return 4;
    try {
        local bReach = rawActor.getBaseProperties().Reach.tointeger();
        return ::Math.max(3, ::Math.min(6, bReach + 2));
    } catch (eBr) {}
    return 4;
};

// Export per-flyer `"fl":{...}` JSON block (returns `""` on non-flight units so non-flight JSON stays byte-identical).
F.serializeFlightJson <- function( _actor, _skills, _properties )
{
    local rt = ::getroottable();
    if (!("PaleSovereign" in rt) || !("Flight" in ::PaleSovereign))
        return "";
    local rawActor = _actor;
    try {
        if (rawActor instanceof ::WeakTableRef)
            rawActor = rawActor.get();
    } catch (eW) {}
    if (rawActor == null)
        return "";

    local PF = ::PaleSovereign.Flight;
    local isMarked = false;
    try { isMarked = _skills.hasSkill(PF.EagleMarkedID); }
    catch (eMk) { isMarked = _skills.hasSkill("effects.pale_eagle_marked"); }

    local flyer = false;
    try { flyer = (PF.isFlyer(rawActor) == true); }
    catch (eFl) { flyer = false; }

    if (!flyer)
    {
        if (isMarked)
            return ",\"fl\":{\"markOnly\":1,\"eMark\":1}";
        return "";
    }

    local out = {};
    local solo = false;
    try { solo = (PF.isSoloFlyer(rawActor) == true); } catch (eS) { solo = false; }
    local air = false;
    try { air = (PF.isAirborne(rawActor) == true); } catch (eA) { air = false; }
    local wng = false;
    try { wng = (PF.hasWingInjury(rawActor) == true); } catch (eWg) { wng = false; }

    out.air <- air;
    if (solo)
        out.solo <- true;
    out.wng <- wng;

    local st = null;
    try { st = PF.getState(rawActor); } catch (eSt) { st = null; }

    local tkoRound = -1;
    local stlUntil = 0;
    local lastUpk = 0;
    local flTurns = 0;
    local noMel = 0;
    local mTgt = -1;
    local scavUses = 0;
    if (st != null)
    {
        if ("TakeOffRound" in st && st.TakeOffRound != null)
            tkoRound = st.TakeOffRound.tointeger();
        if ("StanceCooldownUntil" in st && st.StanceCooldownUntil != null)
            stlUntil = ::Math.max(0, st.StanceCooldownUntil.tointeger());
        if ("LastUpkeepRound" in st && st.LastUpkeepRound != null && st.LastUpkeepRound >= 0)
            lastUpk = st.LastUpkeepRound.tointeger();
        if ("ForcedLandingTurns" in st && st.ForcedLandingTurns != null && st.ForcedLandingTurns > 0)
            flTurns = st.ForcedLandingTurns.tointeger();
        if ("NoMeleeTurns" in st && st.NoMeleeTurns != null && st.NoMeleeTurns > 0)
            noMel = st.NoMeleeTurns.tointeger();
        if ("MarkedTargetID" in st && st.MarkedTargetID != null)
            mTgt = st.MarkedTargetID.tointeger();
        if ("ScavengeUses" in st && st.ScavengeUses != null && st.ScavengeUses > 0)
            scavUses = st.ScavengeUses.tointeger();
    }
    if (flTurns <= 0)
    {
        try {
            local flEff = _skills.getSkillByID(PF.ForcedLandingID);
            if (flEff != null && !flEff.isGarbage())
            {
                local remT = flEff.m.TurnsLeft;
                if (remT != null && remT > 0)
                    flTurns = remT.tointeger();
            }
        } catch (eFLE) {}
    }

    out.tko <- tkoRound;
    out.stl <- stlUntil;
    if (lastUpk > 0)
        out.lup <- lastUpk;
    if (flTurns > 0)
        out.fl <- flTurns;
    if (noMel > 0)
        out.noMel <- noMel;

    // Hover & takeoff fatigue costs (V4.0 §2.3 & §2.4 formulas via single source of truth).
    local hovCost = 0;
    try { hovCost = PF.getHoverFatigue(rawActor).tointeger(); } catch (eHov) { hovCost = 0; }
    out.hov <- ::Math.max(0, hovCost);

    local tkoCost = solo ? 14 : 12;
    try { tkoCost = PF.getTakeOffFatigue(rawActor).tointeger(); } catch (eTko) {}
    out.tkoFat <- ::Math.max(0, tkoCost);

    // V4.1 Rule 1 & 2 + Spec Addendum 2: Base hover weight `W` (`bw`, excluding +5 wing injury and -3 bat night discount;
    // `Full = 24 + W * 2`, `Half = 12 + W` for BOTH solo flyers and flying riders) and SizeClass (`sz`; Raptor = 7, Vulture = 5).
    local szVal = -1;
    try { szVal = PF.getSizeValue(rawActor).tointeger(); } catch (eSz) { szVal = -1; }
    if (szVal <= 0)
    {
        szVal = 5;
        if (!solo && "Mounts" in ::PaleSovereign)
        {
            try {
                local msSz = ::PaleSovereign.Mounts.getState(rawActor);
                if (msSz != null && msSz.Mount != null)
                    szVal = this.getPlanBMountSizeValue(msSz.Mount.ID, msSz.Family != null ? msSz.Family.ID : "");
            } catch (eSzM) {}
        }
    }
    local rswVal = solo ? 0 : this.getPlanBRiderSelfWeight(rawActor);
    local bwVal = -1;
    try { bwVal = PF.getBaseHoverWeight(rawActor).tointeger(); } catch (eBHW) { bwVal = -1; }
    if (bwVal < 0)
    {
        if (solo)
        {
            bwVal = szVal;
            try { bwVal = PF.getBodyPlusSelfWeight(rawActor).tointeger(); } catch (eBw) { bwVal = szVal; }
        }
        else
        {
            local loadW = 0;
            local saddleW = 0;
            if ("Mounts" in ::PaleSovereign)
            {
                local PM0 = ::PaleSovereign.Mounts;
                try { loadW = PM0.getLoadWeight(rawActor).tointeger(); } catch (eLW) { loadW = 0; }
                try {
                    local ms0 = PM0.getState(rawActor);
                    if (ms0 != null && ms0.Record != null && ms0.Record.ArmorVal > 0 && ms0.Record.Armor != null && ms0.Record.Armor != "")
                        saddleW = PF.getSaddleWeight(ms0.Record.Armor).tointeger();
                } catch (eSW) { saddleW = 0; }
            }
            bwVal = szVal + rswVal + ::Math.floor((loadW + saddleW) * 0.15).tointeger();
        }
    }
    out.bw <- ::Math.max(1, bwVal);
    out.sz <- ::Math.max(1, szVal);
    if (!solo)
        out.rsw <- ::Math.max(0, rswVal);
    if (this.isPlanBGiantNetImmune(rawActor))
        out.netImm <- true;

    // Flight / mount fatigue current & max (including `sanctum_gryphon` +10 and `nether_bone_wyvern` +12),
    // plus unbaked `FatigueRecoveryRate` for solo flyers so hover subtraction is never double-applied.
    local famID = "";
    try { famID = PF.getFlyerFamilyID(rawActor); } catch (eFam) { famID = ""; }

    local diveMult = 1.20;
    local groundMult = 0.65;
    if (solo)
    {
        out.ffat <- ::Math.max(0, rawActor.getFatigue().tointeger());
        out.ffmax <- ::Math.max(1, rawActor.getFatigueMax().tointeger());
        try {
            local rawRec = rawActor.getBaseProperties().FatigueRecoveryRate.tointeger();
            out.frec <- ::Math.max(0, rawRec);
        } catch (eRec) {}
        diveMult = PF.diveImpactPct(famID,PF.getSizeValue(rawActor)) * 0.01;
    }
    else if ("Mounts" in ::PaleSovereign)
    {
        local PM = ::PaleSovereign.Mounts;
        local mState = null;
        try { mState = PM.getState(rawActor); } catch (eMS) { mState = null; }
        if (mState != null)
        {
            out.ffat <- ::Math.max(0, mState.MountFat.tointeger());
            out.ffmax <- ::Math.max(1, mState.MountFatMax.tointeger());
            if (famID == "" && mState.Family != null)
                famID = mState.Family.ID;
            local mountID = (mState.Mount != null && mState.Mount.ID != null) ? mState.Mount.ID : "";
            local ramKey = mountID != "" ? mountID : famID;
            if (ramKey != "")
            {
                try {
                    diveMult = PF.getRamMult(ramKey, "dive");
                    groundMult = PF.getRamMult(ramKey, "grounded");
                } catch (eRM1) {}
            }
            // Charge range uses the armor definition, including damaged barding.
            local rec = mState.Record, traits = PM.Traits;
            out.wingPct <- traits.wingPct(rec);
            out.angleMod <- traits.sumStat(rec, "Angle");
            out.fallPct <- 100 + traits.sumStat(rec, "Fall");
            if (traits.hasTrait(rec, "pegasus_cloud_step"))
                groundMult = 0.72;
            try {
                local armDef = PM.getArmorDef(mState);
                if (armDef != null && mState.Record != null)
                {
                    local isHeavyB = ("Class" in armDef && PM.ArmorClasses[armDef.Class].ChargeRange < 0)
                        || ("ChargeRange" in armDef && armDef.ChargeRange < 0);
                    if (isHeavyB)
                        out.hBard <- true;
                }
            } catch (eHB) {}
        }
    }
    if (famID == "giant_bat") out.gbat <- true;
    out.dvm <- diveMult;
    out.grm <- groundMult;

    // Rider head-stunned aloft (`rsa = true`).
    local rsa = false;
    try { rsa = _skills.hasSkill(PF.RiderStunnedAloftID); }
    catch (eRsa) { rsa = _skills.hasSkill("effects.pale_rider_stunned_aloft"); }
    if (rsa)
        out.rsa <- true;

    // Gargoyle obsidian plate (`-20%` crash fall damage), Eagle Mark, Wing Buffet, Vulture Scavenge, and Spit.
    local hasObsP = _skills.hasSkill("racial.pale_gargoyle_obsidian_plate") || _skills.hasSkill("perk.pale_gargoyle_obsidian_plate");
    if (!hasObsP)
    {
        try { hasObsP = (PF.hasObsidianFallPlate(rawActor) == true); } catch (eObs0) {}
    }
    if (!hasObsP)
    {
        try {
            local bodyIt = rawActor.getItems().getItemAtSlot(::Const.ItemSlot.Body);
            if (bodyIt != null)
            {
                local upg0 = null;
                try { upg0 = bodyIt.getUpgrade(); } catch (eU0) { upg0 = null; }
                if (upg0 != null && upg0.getID() == "armor_upgrade.gargoyle_obsidian_plate")
                    hasObsP = true;
                if (!hasObsP)
                {
                    for (local ui = 0; ui < 6; ++ui)
                    {
                        local upgI = bodyIt.getUpgrade(ui);
                        if (upgI != null && upgI.getID() == "armor_upgrade.gargoyle_obsidian_plate")
                        {
                            hasObsP = true;
                            break;
                        }
                    }
                }
            }
        } catch (eObs1) {}
    }
    if (hasObsP)
        out.obsP <- true;
    if (isMarked)
        out.eMark <- true;
    if (mTgt >= 0)
        out.mTgt <- mTgt;
    if (_skills.hasSkill("actives.pale_eagle_mark"))
        out.canEMark <- true;
    local wbSk = _skills.getSkillByID("actives.pale_wing_buffet_takeoff");
    if (wbSk != null || (st != null && "WingBuffet" in st && st.WingBuffet))
    {
        out.canWBuf <- true;
        local wbCd = 0;
        if (wbSk != null)
        {
            try { wbCd = ::Math.max(0, wbSk.getCooldownLeft().tointeger()); } catch (eWbCd) { wbCd = 0; }
        }
        if (wbCd > 0)
            out.wBufCd <- wbCd;
    }
    local scavSk = _skills.getSkillByID("actives.pale_vulture_scavenge");
    if (scavSk != null)
    {
        out.canScav <- true;
        local remScav = ::Math.max(0, 2 - scavUses);
        try { remScav = ::Math.max(0, scavSk.getUsesLeft().tointeger()); } catch (eScL) {}
        out.scavL <- remScav;
    }
    local bdbSk = _skills.getSkillByID("actives.pale_mount_bone_dragon_breath");
    if (bdbSk != null)
    {
        local bdbHidden = false;
        try { bdbHidden = (bdbSk.isHidden() == true); } catch (eBdbH) { bdbHidden = false; }
        if (!bdbHidden)
        {
            out.bdb <- true;
            local bdbCd = 0;
            try { bdbCd = ::Math.max(0, bdbSk.m.CooldownLeft.tointeger()); } catch (eBdbCd) { bdbCd = 0; }
            if (bdbCd > 0)
                out.bdbCd <- bdbCd;
        }
    }
    if (!("bdb" in out) && (_skills.hasSkill("actives.pale_vulture_spit") || _skills.hasSkill("actives.pale_wyvern_breath")
        || _skills.hasSkill("actives.pale_mount_spit") || _skills.hasSkill("actives.pale_mount_wyvern_spit")
        || _skills.hasSkill("actives.pale_mount_vulture_ember")))
        out.spitV <- true;
    foreach (key in ["pale_wyvern_spit","pale_mount_wyvern_spit","pale_vulture_ember","pale_mount_vulture_ember","pale_mount_bat_shriek"])
    {
        local skill=_skills.getSkillByID("actives."+key);
        if (skill==null || skill.isHidden()) continue;
        try { if (skill.m.CooldownLeft>0) out.spitCd <- skill.m.CooldownLeft; } catch (e) {}
    }

    return ",\"fl\":{" + this.jsonFields(out) + "}";
};
