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

    // Body + self weight (`bw`) and SizeClass (`sz`; `baseReach >= 9` grants giant net immunity).
    local szVal = 5;
    try { szVal = PF.getSizeValue(rawActor).tointeger(); } catch (eSz) { szVal = 5; }
    local bwVal = szVal;
    try { bwVal = PF.getBodyPlusSelfWeight(rawActor).tointeger(); } catch (eBw) { bwVal = szVal; }
    out.bw <- ::Math.max(1, bwVal);
    out.sz <- ::Math.max(1, szVal);

    // Flight / mount fatigue current & max (including `sanctum_gryphon` +10 and `nether_bone_wyvern` +12),
    // plus unbaked `FatigueRecoveryRate` for solo flyers so hover subtraction is never double-applied.
    local famID = "";
    try { famID = PF.getFlyerFamilyID(rawActor); } catch (eFam) { famID = ""; }

    local diveMult = 1.15;
    local groundMult = 0.70;
    if (solo)
    {
        out.ffat <- ::Math.max(0, rawActor.getFatigue().tointeger());
        out.ffmax <- ::Math.max(1, rawActor.getFatigueMax().tointeger());
        try {
            local rawRec = rawActor.getBaseProperties().FatigueRecoveryRate.tointeger();
            out.frec <- ::Math.max(0, rawRec);
        } catch (eRec) {}
        local soloSpec = null;
        try { soloSpec = PF.detectSoloFlyerSpec(rawActor); } catch (eSS) { soloSpec = null; }
        if (soloSpec != null && "Spec" in soloSpec && soloSpec.Spec != null)
        {
            if ("DiveRamMult" in soloSpec.Spec)
                diveMult = soloSpec.Spec.DiveRamMult;
            if ("GroundedRamMult" in soloSpec.Spec)
                groundMult = soloSpec.Spec.GroundedRamMult;
        }
        else if (famID != "")
        {
            try {
                diveMult = PF.getRamMult(famID, "dive");
                groundMult = PF.getRamMult(famID, "grounded");
            } catch (eRM0) {}
        }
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
            if (famID != "")
            {
                try {
                    diveMult = PF.getRamMult(famID, "dive");
                    groundMult = PF.getRamMult(famID, "grounded");
                } catch (eRM1) {}
            }
            // T4 heavy wing barding (`-1` airborne/dive charge range when armor durability > 0).
            try {
                local armDef = PM.getArmorDef(mState);
                if (armDef != null && mState.Record != null && mState.Record.ArmorVal > 0)
                {
                    local isHeavyB = ("Class" in armDef && armDef.Class == "heavy")
                        || ("ChargeRange" in armDef && armDef.ChargeRange < 0);
                    if (isHeavyB)
                        out.hBard <- true;
                }
            } catch (eHB) {}
        }
    }
    out.dvm <- diveMult;
    out.grm <- groundMult;

    // Rider head-stunned aloft (`rsa = true`).
    local rsa = false;
    try { rsa = _skills.hasSkill(PF.RiderStunnedAloftID); }
    catch (eRsa) { rsa = _skills.hasSkill("effects.pale_rider_stunned_aloft"); }
    if (rsa)
        out.rsa <- true;

    // Gargoyle obsidian plate (`-20%` crash fall damage), Eagle Mark, Wing Buffet, Vulture Scavenge, and Spit.
    if (_skills.hasSkill("racial.pale_gargoyle_obsidian_plate") || _skills.hasSkill("perk.pale_gargoyle_obsidian_plate"))
        out.obsP <- true;
    if (isMarked)
        out.eMark <- true;
    if (mTgt >= 0)
        out.mTgt <- mTgt;
    if (_skills.hasSkill("actives.pale_eagle_mark"))
        out.canEMark <- true;
    if (_skills.hasSkill("actives.pale_wing_buffet_takeoff") || (st != null && "WingBuffet" in st && st.WingBuffet))
        out.canWBuf <- true;
    local scavSk = _skills.getSkillByID("actives.pale_vulture_scavenge");
    if (scavSk != null)
    {
        out.canScav <- true;
        local remScav = ::Math.max(0, 2 - scavUses);
        try { remScav = ::Math.max(0, scavSk.getUsesLeft().tointeger()); } catch (eScL) {}
        out.scavL <- remScav;
    }
    if (_skills.hasSkill("actives.pale_vulture_spit") || _skills.hasSkill("actives.pale_wyvern_breath") || _skills.hasSkill("actives.pale_mount_spit"))
        out.spitV <- true;

    return ",\"fl\":{" + this.jsonFields(out) + "}";
};
