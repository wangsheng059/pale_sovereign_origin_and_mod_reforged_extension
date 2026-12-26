// Plan B visibility signatures, anti-bounce/park locks, legality checks, and query gating.
local A = ::BGP.Autopilot;
local F = A.Frontline;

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
F.getPaleFlightSafe <- function()
{
    local rt = ::getroottable();
    if (!("PaleSovereign" in rt) || ::PaleSovereign == null || !("Flight" in ::PaleSovereign))
        return null;
    local pf = ::PaleSovereign.Flight;
    try {
        if (!pf.isEnabled()) return null;
    } catch (ePF) {
        return null;
    }
    return pf;
};

F.planBDisarmTargets <- function(myTile, cpBag, visActors)
{
    local targets = [];
    local pf = this.getPaleFlightSafe();
    local myEnt = (myTile != null && myTile.IsOccupiedByActor) ? myTile.getEntity() : null;
    local myAir = (pf != null && myEnt != null) ? pf.isAirborne(myEnt) : false;
    foreach (vu in visActors) {
        if (vu.isAlliedWith(::Const.Faction.Player) || !vu.isAlive() || !vu.isPlacedOnMap()) continue;
        if (pf != null && pf.isAirborne(vu) != myAir) continue;
        local vt = vu.getTile();
        if (vt == null) continue;
        local d = myTile.getDistanceTo(vt);
        local lvlOk = myAir || ::Math.abs(myTile.Level - vt.Level) <= 1;
        local losOk = myAir || myTile.hasLineOfSightTo(vt, cpBag.getVision());
        if (d >= 1 && d <= 3 && lvlOk
            && !vu.isDisarmed() && !vu.getCurrentProperties().IsImmuneToDisarm
            && !vu.getSkills().hasSkill("effects.disarmed") && vu.getMainhandItem() != null
            && losOk)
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
            local isNetOrWebAct = (sid == "actives.throw_net" || sid == "actives.pale_mount_web" || sid.find("throw_net") != null);
            if (sid != "actives.pale_pass_under")
            {
                foreach (vu in visActors)
                {
                    if (isNetOrWebAct && this.isPlanBGiantNetImmune(vu)) continue;
                    local vt = vu.getTile();
                    if (vt != null && ask.isUsableOn(vt, myTile))
                    {
                        out.push({ skill_id = sid, target_id = vu.getID(), tile_x = vt.SquareCoords.X, tile_y = vt.SquareCoords.Y });
                        emittedActorTiles[vt.ID] <- true;
                    }
                }
            }
            local isTileOnly = false;
            try { isTileOnly = (ask.m.IsTargetingActor == false); } catch (eTA) {}
            if (sid == "actives.pale_pass_under") isTileOnly = false;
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
                    local pfBagN = this.getPaleFlightSafe();
                    local maxNetR = sksBag.hasSkill("perk.rf_angler") ? 3 : 2;
                    foreach (vu in visActors)
                    {
                        if (vu.isAlliedWith(::Const.Faction.Player)) continue;
                        if (this.isPlanBGiantNetImmune(vu)) continue;
                        local vt = vu.getTile();
                        if (vt == null) continue;
                        local d = myTile.getDistanceTo(vt);
                        local vuAirN = pfBagN != null && pfBagN.isAirborne(vu);
                        local maxNetLvl = vuAirN ? 2 : 1;
                        local vp = vu.getCurrentProperties();
                        if (d >= 1 && d <= maxNetR && ::Math.abs(myTile.Level - vt.Level) <= maxNetLvl && !vp.IsRooted && !vp.IsImmuneToRoot)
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
                    local pfBagB = this.getPaleFlightSafe();
                    local myAirB = pfBagB != null && pfBagB.isAirborne(_entity);
                    if (myAirB && (bSpec[0] == 0 || bSpec[0] == 2)) continue;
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
                            local dtEnt = dt.IsOccupiedByActor ? dt.getEntity() : null;
                            local occAirB = pfBagB != null && dtEnt != null && pfBagB.isAirborne(dtEnt);
                            if (occAirB && (bSpec[0] == 0 || bSpec[0] == 2)) continue;
                            local d = myTile.getDistanceTo(dt);
                            if (bSpec[0] == 2 && d == 0)
                            {
                                out.push({ skill_id = "bag:" + bk, target_id = bSpec[0], tile_x = px, tile_y = py });
                                continue;
                            }
                            if (d < 1 || d > 3 || (!myAirB && !occAirB && !myTile.hasLineOfSightTo(dt, cpBag.getVision()))) continue;
                            if (bSpec[0] == 5 && ((!occAirB && dt.Level > myTile.Level) || ::Math.abs(myTile.Level - dt.Level) > 3 || !dt.IsOccupiedByActor)) continue;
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
        local flSig = "";
        try {
            local rtSig = ::getroottable();
            if ("PaleSovereign" in rtSig && "Flight" in ::PaleSovereign && ::PaleSovereign.Flight.isFlyer(_actor))
            {
                local pfSig = ::PaleSovereign.Flight;
                local airBit = pfSig.isAirborne(_actor) ? 1 : 0;
                local wngBit = pfSig.hasWingInjury(_actor) ? 1 : 0;
                local mFatSig = 0;
                if ("Mounts" in ::PaleSovereign && pfSig.isFlyingRider(_actor))
                {
                    local msSig = ::PaleSovereign.Mounts.getState(_actor);
                    if (msSig != null) mFatSig = msSig.MountFat.tointeger();
                }
                flSig = "|fl" + airBit + "," + wngBit + "," + mFatSig;
            }
        } catch (eS12) {}
        sig = (mIt != null ? mIt.getID() : "") + "|" + (oIt != null ? oIt.getID() : "") + "|" + qBit + "|" + ldBit + "|" + effBits + "|" + pRdy + "|" + sealC + "|" + dynBits + "|" + dcTgtSig + "|" + retrSig + "|" + duoPidSig + "|" + fatSig + ggSig + flSig;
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
    if (this.isAirborneFallbackActive()) return null;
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
        local pfSole = this.getPaleFlightSafe();
        local fSk0 = soleFoe.getSkills();
        local soleThreat = soleFoe.isArmedWithRangedWeapon()
            || (pfSole != null && pfSole.isFlyer(soleFoe))
            || this.isPlanBHighThreat(soleFoe)
            || this.isPlanBHvtCasterOrSniper(soleFoe)
            || fSk0.hasSkill("racial.champion")
            || soleFoe.ClassName == "orc_berserker"
            || fSk0.hasSkill("actives.charge")
            || fSk0.hasSkill("actives.pale_flamewing_breath")
            || fSk0.hasSkill("actives.pale_mount_bone_dragon_breath");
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
                        "actives.rf_adjust_dented_armor", "actives.rf_adjust_dented_armor_ally",
                        "actives.pale_pass_under", "actives.pale_mount_bone_dragon_breath",
                        "actives.pale_wing_buffet_takeoff"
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
