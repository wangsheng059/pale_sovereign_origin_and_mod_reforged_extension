// Plan B JSON serializers for tactical board map, tail metadata, and public live state snapshots.
local A = ::BGP.Autopilot;
local F = A.Frontline;

F.serializeBoardMapAndTailJson <- function( _b )
{
    local _actor = _b.actor, _modeMacro = _b.modeMacro, _reqID = _b.reqID;
    local actorParts = _b.actorParts, visIds = _b.visIds;
    local mapW = _b.mapW, mapH = _b.mapH, minX = _b.minX, maxX = _b.maxX, minY = _b.minY, maxY = _b.maxY;
    local curRound = _b.curRound, isNight = _b.isNight, oathVal = _b.oathVal;
    local isCamp = ("isCamp" in _b) ? _b.isCamp : false;
    local isAmbush = ("isAmbush" in _b) ? _b.isAmbush : false;
    local freeSkel = _b.freeSkel, freeZomb = _b.freeZomb, cPool = _b.cPool, csRem = _b.csRem, csFree = _b.csFree;
    local canSChainB = _b.canSChainB, sChainThrB = _b.sChainThrB, canSBindB = _b.canSBindB;
    local sbUsedB = _b.sbUsedB, soulMarkIdB = _b.soulMarkIdB, lichDep = _b.lichDep;
    local rootID = _b.rootID, rootUid = _b.rootUid;
    // Sparse non-flat / obstacle / bush tiles + strictly-visible corpses inside active combat bounding box.
    // Detect majority rough terrain (e.g. Snow/Sand/Forest where DefaultMovementAPCost[Type] >= 3) into `defBad`
    // so full-map snow battles stay compact while preserving exact 3-AP movement costs for every non-Pathfinder tile.
    local tileParts = [];
    local corpseParts = [];
    local fireParts = [], mistParts = [], infectedParts = [], frontParts = [];
    local barrowParts = [];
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
            local ft=this.frontierTileJson(_actor,tl,px,py,curRound);
            if (ft!="") frontParts.push(ft);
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
                    // Reforged's draugr shamans raise one draugr from each barrow; its tooltip shows which are empty.
                    try
                    {
                        if (tl.IsVisibleForPlayer && ::isKindOf(tl.getEntity(), "rf_barrows") && !tl.getEntity().isSpent())
                            barrowParts.push("[" + px + "," + py + "]");
                    }
                    catch (eBarrow) {}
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
                if (cpObj != null && typeof cpObj == "table" && !(("BGP_Consumed" in cpObj) && cpObj.BGP_Consumed) && !::BGP.Necro.isUnconsciousCorpse(cpObj))
                {
                    local isRaisable = true;
                    try { if ("IsResurrectable" in cpObj) isRaisable = cpObj.IsResurrectable; } catch (eCR) {}
                    local isGuardC = (("BGP_Guard" in cpObj) || ::BGP.Necro.isGuardCorpse(cpObj));
                    local isPaleSoulC = 0;
                    try { if (("PaleSoul" in cpObj) && cpObj.PaleSoul) isPaleSoulC = 1; } catch (ePSl) {}
                    local isSanctC = (!isGuardC && isPaleSoulC == 0) ? 1 : 0;
                    local isPendingSR = (!isGuardC && ::BGP.Necro.isPendingResurrection(cpObj));
                    local sealed = ::BGP.Necro.blocksResurrection(cpObj);
                    // A vanilla necromancer does not use the observer's oath or raise plan.
                    local nativeRaise = -1;
                    try { nativeRaise = (!sealed && !isGuardC && cpObj.IsResurrectable) ? 1 : 0; } catch (eNative) {}
                    local rPlan = null;
                    try { rPlan = ::BGP.Necro.getRaisePlan(_actor, cpObj); } catch (eRPlan0) {}
                    if (isRaisable || isPendingSR || isGuardC || rPlan != null || sealed || isSanctC != 0)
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
                        corpseParts.push("[" + px + "," + py + "," + cHp + "," + cArm + "," + isG + "," + isPS + "," + isSB + "," + cHeadArm + "," + cBodyArm + "," + cHeadMax + "," + cBodyMax + "," + isSR + "," + has2H + "," + oppU + "," + cSide + "," + queuedShots + "," + canRaiseC + "," + raiseModeC + "," + raiseHpMaxC + "," + raiseApMaxC + "," + cShMdef + "," + cShRdef + "," + cShCond + "," + cWepDMin + "," + cWepDMax + "," + cWepAp + "," + cWepMaxR + "," + cWepFlags + "," + cStamPen + "," + spawnKindC + "," + isPaleSoulC + "," + isSanctC + "," + nativeRaise + "]");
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
    local frontJson="", fh=::PaleSovereign.FH;
    foreach (i,p in frontParts) frontJson+=(i?",":"")+p;
    local fullHouse=fh.Active!=null && (fh.activeCount()>=54 || !fh.optionalSeat(2));
    local mistJson = "", infectedJson = "";
    foreach (i, p in mistParts) mistJson += (i > 0 ? "," : "") + p;
    foreach (i, p in infectedParts) infectedJson += (i > 0 ? "," : "") + p;
    local barrowJson = "";
    foreach (i, p in barrowParts) barrowJson += (i > 0 ? "," : "") + p;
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
    // Offline snapshots run inside the local Plan A client with no server state.
    if (!("PlanBRegimeIdx" in st)) st.PlanBRegimeIdx <- 0;
    if (!("PlanBSquadRound" in st))
    {
        st.PlanBSquadRound <- -1;
        st.PlanBSquadFocusID <- -1;
        st.PlanBSquadLineAnchor <- 0;
    }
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
    local contact = false;
    try {
        if ("PaleSovereign" in ::getroottable() && ::PaleSovereign.Battle != null)
            contact = ::PaleSovereign.Battle.CompanyContact;
    } catch (eContact) {}
    // Those who can leave a lost battle do so once few of this number are left.
    local enemiesAtStart = 0;
    try {
        foreach (i, n in ::Tactical.Entities.getAllInstancesMax())
            if (i >= ::Const.Faction.Player + 2 && n > 0 && !::World.FactionManager.isAlliedWithPlayer(i)) enemiesAtStart += n.tointeger();
    } catch (eStart) {}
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
        + ",\"coCt\":" + (contact ? "true" : "false")
        + ",\"eMax\":" + enemiesAtStart
        + ",\"oath\":" + oathVal
        + ",\"g82Living\":" + (this.FeatureSwitches.G82LivingTactics ? "true" : "false")
        + ",\"freeSkel\":" + freeSkel
        + ",\"freeZomb\":" + freeZomb
        + ",\"cPool\":" + cPool
        + ",\"extraSummons\":" + _b.extraSummons
        + ",\"smartMentor\":" + (::Autopilot.conf("bgpSmartFrontline") ? "true" : "false")
        + ",\"autoEquippedNet\":" + (::Autopilot.conf("bgpSmartFrontline") && (::Autopilot.conf("nets") || ::Autopilot.conf("bgpAutoEquippedNet")) ? "true" : "false")
        + ",\"csRem\":" + csRem
        + (csFree ? ",\"csFree\":true" : "")
        + ",\"canSChain\":" + (canSChainB ? "true" : "false")
        + ",\"autoChain\":" + (::Autopilot.conf("paleAutoChain") ? "true" : "false")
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
        + this.serializeCavalryRoundJson()
        + (frontParts.len()?",\"frontTiles\":["+frontJson+"]":"")
        + (fullHouse?",\"frontLimit\":1":"")
        + (mistParts.len() ? ",\"miasmaTiles\":[" + mistJson + "]" : "")
        + (infectedParts.len() ? ",\"infectedTiles\":[" + infectedJson + "]" : "")
        + ",\"barrows\":[" + barrowJson + "]"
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
    local csFree = false;
    local canSChainB = true;
    local sChainThrB = 100;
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
            csFree = ::PaleSovereign.hasFreeAnatomistCorpseShot();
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
    local graveKnight = null;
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
            if (graveKnight == null)
                graveKnight = u0.getSkills().getSkillByID("effects.pale_necropolis_ride");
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
            actorParts.push(this.serializeSnapshotActor(actorCtx,graveKnight));
        }
    }

    if (actorParts.len() <= 1 || rootUid < 0)
        return null;

    local extraSummons = 0;
    if ("PaleSovereign" in ::getroottable() && ::PaleSovereign.isActive() && ::PaleSovereign.Battle != null
        && ::Autopilot.conf("paleAutoExtraSummon"))
    {
        local battle = ::PaleSovereign.Battle;
        local spent = "ExtraSummons" in battle ? battle.ExtraSummons : 0;
        extraSummons = ::Math.max(0, ::PaleSovereign.extraSummonCap() - spent);
    }
    // The actual oath can differ from the skills a character currently knows.
    if ("PaleSovereign" in ::getroottable() && ::PaleSovereign.isActive())
        oathVal = ::PaleSovereign.oath();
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
        extraSummons = extraSummons,
        freeSkel = freeSkel,
        freeZomb = freeZomb,
        cPool = cPool,
        csFree = csFree,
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

// V4.1 Rule 3: Safely read remaining `effects.pale_ghost_ward` charges across all origins (`0` when absent).
// Never uses `"m" in` or `"Charges" in` on delegated BB skill tables.
F.readPlanBGhostWardCharges <- function( _actor, _skills )
{
    local gWard = 0;
    local rt = ::getroottable();
    if ("PaleSovereign" in rt && ::PaleSovereign != null && "Flight" in ::PaleSovereign)
    {
        try { gWard = ::PaleSovereign.Flight.getGhostWardCharges(_actor).tointeger(); }
        catch (ePFW) { gWard = 0; }
    }
    if (_skills != null)
    {
        local wSk = null;
        try { wSk = _skills.getSkillByID("effects.pale_ghost_ward"); } catch (eWS) { wSk = null; }
        if (wSk != null && !wSk.isGarbage())
        {
            local skCh = -1;
            try { skCh = wSk.getCharges().tointeger(); } catch (eWC0) { skCh = -1; }
            if (skCh < 0)
            {
                try { skCh = wSk.m.Charges.tointeger(); } catch (eWC1) { skCh = -1; }
            }
            if (skCh > gWard)
                gWard = skCh;
        }
        try {
            if (_skills.hasSkill("effects.pale_guard_shield") && gWard < 1)
                gWard = 1;
        } catch (eGS) {}
    }
    return ::Math.max(0, gWard);
};

// V4.1 Rule 2: Export Reforged `perk.rf_kingfisher` state (`hasKingF`, `kfSpent`) for Plan B Rust parity.
F.serializeGhostWardAndKingfisherJson <- function( _actor, _skills, _properties )
{
    if (_skills == null)
        return "";
    local kfSk = null;
    try { kfSk = _skills.getSkillByID("perk.rf_kingfisher"); } catch (eKF0) { kfSk = null; }
    if (kfSk == null || kfSk.isGarbage())
        return "";
    local kfSpent = false;
    try { kfSpent = (kfSk.m.IsSpent == true); } catch (eKF1) { kfSpent = false; }
    return ",\"hasKingF\":true" + (kfSpent ? ",\"kfSpent\":true" : "");
};

// Share the live actor projection with the isolated full-roster audit.
F.serializeSnapshotActor <- function(actorCtx,graveKnight)
{
    local u=actorCtx.u, uSk=actorCtx.uSk, visIds=actorCtx.visIds;
    local s = this.serializeActorCoreJson(actorCtx)
        + this.serializeActorBagJson(actorCtx)
        + this.serializeActorPerksR5Json(actorCtx)
        + this.serializeActorPerksR6Json(actorCtx)
        + this.serializeActorSkillsJson(actorCtx)
        + this.serializeResistancesJson(u, uSk, actorCtx.cp)
        + this.channelSnapshotJson(u, visIds)
        + this.frontierSnapshotJson(u)
        + this.serializeMountJson(u, uSk, actorCtx.cp, graveKnight)
        + this.serializeFlightJson(u, uSk, actorCtx.cp)
        + this.serializeLanceJson(u, actorCtx.cp)
        + this.serializeGhostWardAndKingfisherJson(u, uSk, actorCtx.cp);
    if (s.find("\"gWard\":") == null)
        s += ",\"gWard\":" + this.readPlanBGhostWardCharges(u, uSk);
    s += "}";
    return s;
};
