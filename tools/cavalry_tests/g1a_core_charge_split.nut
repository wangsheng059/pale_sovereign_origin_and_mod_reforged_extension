// Cavalry Test Group G1A: P1 Core Engine - Charge, Ram, Split, Dismount, Lock, Light/Heavy, Archery, Weight & Saddle Thresholds.
// Covers Section 12 items: #01, #03, #04, #05, #06, #09, #11, #12, #16, #18, #19, #21, #45, #55, #56 (15 items).

local mod = ::Hooks.register("z_tmp_cavalry_test_g1a", "1.0.0", "Cavalry Test Group G1A");

// Hard Redline: explicitly nullify autosave & saveCampaign in every test script.
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});

mod.queue([">mod_msu", ">mod_local_rules", ">mod_modular_vanilla", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest;
    local M = ::PaleSovereign.Mounts;

    // Exercise the native JS first-slot callbacks, real skill costs and resume order.
    local function formationRun(arena, c, mode, done)
    {
        local b = ::Tactical.TurnSequenceBar, ts = ::Tactical.State, F = ::PaleSovereign.Flight, Q = M.Formation;
        local saved = clone b.m.CurrentEntities, all = clone b.m.AllEntities, riders = [], targets = [], observers = [];
        local reserves = [];
        local skip = mode == "skip", ground = mode == "ground" || skip, paused = false;
        local start = ::Tactical.getTileSquare(arena.X + 2, arena.Y + 3), polls = 0, step = 0, d = null;
        local endRun = function()
        {
            Q.clear();
            if (ts.m.SelectedSkillID != null) ts.cancelEntitySkill(riders[0]);
            b.m.CurrentEntities = saved;
            b.m.AllEntities = all;
            b.m.IsLocked = true;
            b.m.JSHandle.call("clear", null);
            b.reloadVisibleEntities();
            local restore = null;
            restore = function(tag) {
                if (b.m.IsLocked) return ::Time.scheduleEvent(::TimeUnit.Real,40,restore,null);
                foreach (u in riders) T.despawnUnit(u);
                foreach (u in targets) T.despawnUnit(u);
                foreach (u in observers) T.despawnUnit(u);
                foreach (u in reserves) T.despawnUnit(u);
                T.waitUntilIdle(done);
            };
            restore(null);
        };
        local poll = null;
        poll = function(tag)
        {
            try
            {
                if (++polls > 260) throw "timeout " + step + " locked=" + b.m.IsLocked + (d == null ? "" : " phase=" + d.Phase + " spent=" + d.Spent.len());
                if (step == 0)
                {
                    for (local i = 0; i < 3; ++i)
                    {
                        local tile = T.traceLine(start,3,i)[i], dst = T.traceLine(tile,1,4)[4];
                        local u = T.spawnUnit("scripts/entity/tactical/player", ::Const.Faction.Player, tile.SquareCoords.X, tile.SquareCoords.Y);
                        riders.push(u);
                        u.setStartValuesEx(["sellsword_background"], false);
                        u.getBaseProperties().Initiative = 155 - i * 40;
                        u.getBaseProperties().Stamina = 150;
                        u.getBaseProperties().ActionPoints = 9;
                        u.m.IsControlledByPlayer = true;
                        T.equipLoadout(u, "scripts/items/weapons/arming_sword", null, null, null);
                        M.attach(u,M.newRecord(ground ? "warhorse" : "royal_pegasus", { SkipTraits = true }));
                        u.onRoundStart();
                        u.setFatigue(0);
                        u.setActionPoints(9);
                        local t = T.spawnUnit("scripts/entity/tactical/humans/peasant", ::Const.Faction.Enemy, dst.SquareCoords.X, dst.SquareCoords.Y);
                        targets.push(t);
                        T.equipLoadout(t,"scripts/items/weapons/wooden_stick",null,null,null);
                        t.getBaseProperties().Hitpoints = 450;
                        t.getSkills().update();
                        t.setHitpoints(450);
                        t.getCurrentProperties().IsImmuneToKnockBackAndGrab = true;
                        if (!ground)
                        {
                            if (mode == "air") M.attach(t,M.newRecord("royal_pegasus", { SkipTraits = true }));
                            foreach (fly in (mode == "air" ? [u,t] : [u]))
                            {
                                F.grantFlightSkills(fly);
                                F.ensureState(fly);
                                F.enterAirborne(fly, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
                            }
                        }
                        T.ensureVisible(u,dst);
                    }
                    if (mode == "ground")
                    {
                        // Extend the opposite wing by three. These actors must never be ordered automatically.
                        for (local i = 1; i <= 3; ++i)
                        {
                            local tile = T.traceLine(start,0,i)[i], dst = T.traceLine(tile,1,4)[4];
                            local extra = T.spawnUnit("scripts/entity/tactical/player", ::Const.Faction.Player, tile.SquareCoords.X, tile.SquareCoords.Y);
                            reserves.push(extra);
                            extra.setStartValuesEx(["sellsword_background"], false);
                            extra.getBaseProperties().Initiative = 60;
                            extra.getBaseProperties().Stamina = 150;
                            extra.m.IsControlledByPlayer = true;
                            T.equipLoadout(extra,"scripts/items/weapons/arming_sword",null,null,null);
                            M.attach(extra,M.newRecord("warhorse", { SkipTraits = true }));
                            extra.onRoundStart();
                            extra.setActionPoints(9);
                            extra.setFatigue(0);
                            targets.push(T.spawnUnit("scripts/entity/tactical/humans/peasant",::Const.Faction.Enemy,dst.SquareCoords.X,dst.SquareCoords.Y));
                            T.ensureVisible(extra,dst);
                        }
                    }
                    // Targets can be staggered and moved to the end of the bar by the weapon phase.
                    foreach (i,side in [::Const.Faction.Enemy,::Const.Faction.Player])
                        observers.push(T.spawnUnit("scripts/entity/tactical/humans/peasant",side,arena.X + 9,arena.Y + i*5));
                    b.m.CurrentEntities = [riders[0],observers[0],riders[1],observers[1],riders[2]];
                    b.m.CurrentEntities.extend(reserves);
                    foreach (a in b.m.CurrentEntities) if (b.m.AllEntities.find(a) == null) b.m.AllEntities.push(a);
                    b.m.IsLocked = true;
                    b.m.JSHandle.call("clear",null);
                    b.reloadVisibleEntities();
                    step = 1;
                }
                else if (!b.m.IsLocked && step == 1)
                {
                    T.revealArena(arena.X+4,arena.Y+3);
                    local lead = riders[0], sk = lead.getSkills().getSkillByID(M.ChargeID);
                    ts.setActionStateBySkill(lead,sk);
                    d = M.Battle.Formation;
                    if (d == null) throw "no formation after skill selection";
                    local act = function(cmd,v = 0) {
                        ts.m.TacticalScreen.onPaleFormation({cmd = cmd, value = v, rev = d.Revision});
                    };
                    act("draft");
                    if (!ground && d.Mode != mode) { act("mode"); d = M.Battle.Formation; }
                    c.eq(d.Mode,ground ? "ground" : mode,"single layer");
                    act("toggle",riders[1].getID());
                    act("go");
                    c.eq(d.Phase,"draft","two riders rejected");
                    act("toggle",riders[2].getID());
                    foreach (i,u in riders)
                    {
                        act("focus",u.getID());
                        act("target",targets[i].getID());
                        act("land",T.traceLine(u.getTile(),1,3)[3].ID);
                    }
                    if (mode == "ground")
                    {
                        local locked = d.Rows[2].Pick;
                        c.eq(d.Rows.len(),6,"six linked riders");
                        foreach (i,extra in reserves)
                        {
                            act("toggle",extra.getID());
                            c.eq(d.Rows.filter(@(n,r) r.Selected).len(),4+i,"four to six riders selected");
                        }
                        foreach (extra in reserves) act("toggle",extra.getID());
                        c.eq(d.Rows.filter(@(n,r) r.Selected).len(),3,"only three riders requested");
                        local mid = M.getState(reserves[0]);
                        mid.ChargeRound = ::Time.getRound();
                        local cut = Q.create(lead,"ground");
                        c.eq(cut.Rows.filter(@(n,r) r.Reachable).len(),3,"cooldown breaks connectivity");
                        mid.ChargeRound = null;
                        act("toggle",riders[1].getID());
                        c.ok(d.Rows[2].Error.find("断开") != null,"an excluded rider cannot bridge the gap");
                        act("toggle",riders[1].getID());
                        act("target",targets[1].getID());
                        act("land",T.traceLine(riders[1].getTile(),1,3)[3].ID);
                        c.ok(d.Rows[2].Pick == locked,"individual edits preserve other routes");
                        local savedRev = d.Revision;
                        act("backup");
                        act("target",targets[2].getID());
                        c.ok(d.Rows[1].Alt != null && d.Rows[1].Pick.Target == targets[1].getID(),"backup does not replace primary");
                        Q.act("go",0,savedRev);
                        c.eq(d.Phase,"draft","stale confirmation rejected");
                        act("erase");
                        c.eq(d.Rows[1].Alt,null,"backup cleared");
                    }
                    if (mode == "air")
                    {
                        local st = F.getState(riders[1]);
                        st.TakeOffRound = F.getRound();
                        local other = Q.create(lead,"dive");
                        foreach (row in other.Rows) if (row.ID == riders[1].getID()) c.ok(!row.Reachable,"takeoff prevents joining a dive");
                        st.TakeOffRound = null;
                    }
                    foreach (u in riders) c.eq(u.getActionPoints(),9,"planning does not charge");
                    act("go");
                    act("go");
                    if (d.Phase != "charging") throw "launch refused " + d.Phase + " " + d.Note;
                    if (skip) targets[1].setFaction(::Const.Faction.Player);
                    step = 2;
                }
                else if (step == 2 && d.Phase == "pause" && skip && !paused)
                {
                    c.ok(d.Rows[0].Pick == null && d.Rows[1].Pick != null,"only the invalid order is released");
                    paused = true;
                    Q.act("focus",d.Rows[0].ID,d.Revision);
                    Q.act("target",targets[2].getID(),d.Revision);
                    c.ok(d.Rows[0].Pick != null,"explicit reassignment preview");
                    Q.act("undo",0,d.Revision);
                    c.eq(d.Rows[0].Pick,null,"undo cancels the draft, never the completed charge");
                    Q.act("rest",0,d.Revision);
                }
                else if (step == 2 && !b.m.IsLocked && M.Battle.Formation == null)
                {
                    c.eq(d.Spent.len(),skip ? 2 : 3,mode + " paid charge count");
                    foreach (extra in reserves)
                        c.ok(!extra.isTurnStarted() && extra.getActionPoints() == 9 && !M.getState(extra).Turn.Charged,"unselected rider not activated");
                    foreach (i,u in riders)
                    {
                        if (skip && i == 1)
                        {
                            c.ok(paused && !u.isTurnStarted() && !M.getState(u).Turn.Charged,"rejected rider never activated");
                            c.eq(b.m.CurrentEntities[3].getID(),u.getID(),"original position between outsiders");
                            c.eq(u.getActionPoints(),9,"unspent original action");
                            continue;
                        }
                        c.eq(b.m.CurrentEntities[skip && i == 2 ? 1 : i].getID(),u.getID(),"resumes in order");
                        c.eq(u.getActionPoints(),ground ? 4 : 3,"one personal AP cost");
                        c.ok(!u.isWaitActionSpent() && u.isTurnStarted(),"no wait and one live turn");
                        c.ok(M.getState(u).Turn.Charged,"cooldown tracked");
                        c.eq(F.isAirborne(u),mode == "air","layer after charge");
                    }
                    c.eq(b.m.CurrentEntities[skip ? 2 : 3].getID(),observers[0].getID(),"outsider order 1");
                    c.eq(b.m.CurrentEntities[4].getID(),observers[1].getID(),"outsider order 2");
                    ::logInfo("[FormationResult] " + mode + " spent=" + d.Spent.len() + " AP=" + riders[0].getActionPoints() + "/" + riders[1].getActionPoints() + "/" + riders[2].getActionPoints());
                    c.note("formation " + mode + " spent=" + d.Spent.len() + " AP=" + riders[0].getActionPoints() + "/" + riders[1].getActionPoints() + "/" + riders[2].getActionPoints());
                    return endRun();
                }
                ::Time.scheduleEvent(::TimeUnit.Real,40,poll,null);
            }
            catch(e) { c.ok(false,mode + " formation " + e); endRun(); }
        };
        poll(null);
    }

    local function testMassExtensions(c)
    {
        local attrs = { Reach = 0, Hitpoints = 79, IsImmuneToKnockBackAndGrab = false };
        local flags = {}, equipped = false, background = null;
        local guest = {
            ClassName = "g1a_unregistered",
            getBaseProperties = @() attrs,
            getCurrentProperties = @() attrs,
            getBackground = @() background,
            getFlags = @() { has = @(key) key in flags, get = @(key) flags[key] },
            getSkills = @() { hasSkill = @(key) key == "trait.g1a_stone" },
            getItems = @() {
                getAllItemsAtSlot = @(slot) equipped && slot == ::Const.ItemSlot.Body ? [{getStaminaModifier = @() -19}] : [],
                getItemAtSlot = @(slot) equipped && slot == ::Const.ItemSlot.Body ? 1 : null
            }
        };
        foreach (row in [[79,false,15],[80,false,30],[149,true,30],[150,true,60],[199,false,30],[200,false,60],
            [349,true,60],[350,true,185],[699,true,185],[700,true,270],[700,false,60]])
        {
            attrs.Hitpoints = row[0];
            attrs.IsImmuneToKnockBackAndGrab = row[1];
            c.eq(M.getEntityMass(guest),row[2],"unknown beast at zero reach HP " + row[0] + " immune " + row[1]);
        }
        foreach (pair in [[1,15],[4,30],[6,60],[9,185],[11,270]])
        {
            attrs.Reach = pair[0];
            c.eq(M.getEntityMass(guest),pair[1],"live beast reach " + pair[0]);
        }
        attrs.Reach = 0;
        flags.spectral <- true;
        c.eq(M.getEntityMass(guest),0,"spectral flag");
        delete flags.spectral;
        equipped = true;
        c.eq(M.getEntityMass(guest),39,"unrecognized armored human at zero reach");
        equipped = false;
        background = { getID = @() "background.g1a_custom" };
        foreach (pair in [[0,20],[1,12],[2,20],[3,35],[4,35],[5,60],[7,60],[8,185],[10,270]])
        {
            attrs.Reach = pair[0];
            c.eq(M.getEntityMass(guest),pair[1],"custom background reach " + pair[0]);
        }
        equipped = true;
        local err = null;
        try
        {
            M.EntityMassOverrides["background.g1a_custom"] <- 42;
            c.eq(M.getEntityMass(guest),61,"registered background plus third-party load, unknown trait ignored");
            M.EntityMassOverrides.g1a_unregistered <- 50;
            c.eq(M.getEntityMass(guest),69,"class before background");
            M.TraitMassBonus["trait.g1a_stone"] <- 4;
            c.eq(M.getEntityMass(guest),73,"external trait");
            flags.PaleBodyMass <- 80;
            c.eq(M.getEntityMass(guest),103,"body flag plus trait and item");
            flags.PaleEntityMass <- 130;
            c.eq(M.getEntityMass(guest),130,"total override wins over all additions");
            flags.PaleEntityMass = 0;
            c.eq(M.getEntityMass(guest),0,"zero total override is explicit");
            flags.PaleEntityMass = "unrecognized";
            flags.PaleBodyMass = 1;
            M.TraitMassBonus["trait.g1a_stone"] = -8;
            c.eq(M.getEntityMass(guest),25,"body floor applies before equipment");
        }
        catch(e) { err = e; }
        if ("background.g1a_custom" in M.EntityMassOverrides) delete M.EntityMassOverrides["background.g1a_custom"];
        if ("g1a_unregistered" in M.EntityMassOverrides) delete M.EntityMassOverrides.g1a_unregistered;
        if ("trait.g1a_stone" in M.TraitMassBonus) delete M.TraitMassBonus["trait.g1a_stone"];
        if (err != null) throw err;
    }

    local function testForgedMass(c)
    {
        local skills = {}, flags = {}, slots = ::Const.ItemSlot;
        local gear = {};
        local wear = function(slot,w) { gear[slot] <- { getStaminaModifier = @() -w }; };
        wear(slots.Head,16); wear(slots.Body,36);
        wear(slots.Mainhand,6); wear(slots.Offhand,7); wear(slots.Bag,3);
        local unit = {
            m = { PaleMountState = null },
            getFlags = @() { has = @(key) key in flags, get = @(key) flags[key] },
            getSkills = @() { hasSkill = @(id) id in skills },
            getItems = @() {
                getAllItemsAtSlot = @(slot) slot in gear ? [gear[slot]] : [],
                getItemAtSlot = @(slot) slot in gear ? gear[slot] : null
            }
        };
        flags.PaleBodyMass <- 20;
        c.eq(M.getWeight(unit),52,"helmet plus body armor");
        c.eq(M.getEntityMass(unit),88,"ordinary heavy footman");
        skills["perk.battle_forged"] <- true;
        c.eq(M.getEntityMass(unit),106,"only worn armor adds 18");
        c.eq(M.getLoadWeight(unit),68,"unchanged actual load");
        foreach (id in ["effects.shieldwall","effects.rf_hold_steady"])
        {
            skills[id] <- true;
            local t = M.collisionTarget({},unit);
            c.eq(t.TargetMass,106,"stance is not part of serialized mass");
            c.eq(t.TargetBracedStance,true,"defensive stance");
            c.eq(M.calcActorCollisionMod(unit,unit),-58,"one stance at 143 effective mass");
        }
        delete skills["effects.shieldwall"]; delete skills["effects.rf_hold_steady"];
        wear(slots.Bag,12);
        foreach (row in [["knight_warhorse",157,175,185],["royal_gryphon",282,300,370]])
        {
            unit.m.PaleMountState = { Riding = true, Mount = { ID = row[0] }, Record = { Armor = "" } };
            delete skills["perk.battle_forged"];
            c.eq(M.getEntityMass(unit),row[1],"base mounted mass " + row[0]);
            skills["perk.battle_forged"] <- true;
            c.eq(M.getEntityMass(unit),row[2],"no mount multiplier " + row[0]);
            c.ok(M.getEntityMass(unit) < row[3],"heavier creature stays heavier");
            c.eq(M.calcActorCollisionMod(unit,unit),-50,"symmetric mounted impact");
            c.eq(M.getEntityMass(unit,null,true),115,"foot mass retains only rider and gear");
            c.eq(M.previewMountedMass(unit,null,row[0],77,12),row[2]+12,"saddle stays at face value");
        }
        unit.m.PaleMountState = null;
        wear(slots.Head,0); wear(slots.Body,2);
        c.eq(M.getEntityMass(unit),47,"two points of armor round down to no bonus");
        wear(slots.Body,10);
        c.eq(M.getEntityMass(unit),58,"ten points of armor add just three");
        flags.PaleEntityMass <- 33;
        c.eq(M.getEntityMass(unit),33,"explicit total beats forged armor");
        delete flags.PaleEntityMass; delete flags.PaleBodyMass;
        flags.spectral <- true;
        c.eq(M.getEntityMass(unit),0,"spectral foot unit keeps zero despite armor");
    }

    // #01: Ram 2/3/4 tile fixed values, tier values, wolf bleed, and 3-round cooldown.
    local function test_01_charge_ram_cooldown( _arena, _next )
    {
        local c = T.newChecker();
        try
        {
            testMassExtensions(c);
            testForgedMass(c);
            // Fixed front-on examples, including heavy and colossal impacts.
            local defenders = [26, 40, 60, 88, 106, 106, 105, 120, 125, 170, 180, 280];
            foreach (sampleRow in [
                [43, 38, [23, 19, 15, 12, 10, 8, 11, 9, 9, 7, 7, 4]],
                [97, 58, [45, 40, 35, 30, 27, 23, 27, 25, 24, 20, 20, 14]],
                [74, 53, [39, 33, 29, 23, 21, 18, 21, 20, 19, 15, 15, 10]],
                [101, 75, [59, 53, 46, 39, 36, 30, 36, 33, 33, 27, 26, 19]],
                [126, 64, [52, 48, 42, 37, 34, 29, 34, 32, 32, 26, 26, 19]],
                [152, 76, [64, 60, 53, 47, 44, 38, 44, 41, 41, 35, 34, 26]],
                [152, 92, [78, 72, 65, 57, 53, 46, 54, 50, 49, 43, 41, 32]],
                [222, 130, [115, 109, 101, 92, 87, 78, 87, 83, 81, 72, 71, 57]],
                [280, 158, [143, 137, 129, 120, 113, 104, 113, 110, 109, 97, 94, 79]],
                [72, 56, [40, 35, 30, 25, 22, 18, 22, 20, 20, 16, 15, 11]],
                [125, 106, [86, 79, 71, 61, 57, 48, 57, 54, 53, 44, 42, 31]]
            ])
            {
                foreach (j,def in defenders)
                {
                    local input = { Braced = false, TargetMass = def, TargetBracedStance = j == 5 };
                    local receipt = M.finishImpact({Distance = sampleRow[1], Tier = 0, Weight = 0, Speed = 0, PincerTier = 0},input,sampleRow[0],100);
                    c.eq(receipt.Total,sampleRow[2][j],"impact matrix " + sampleRow[0] + "/" + j);
                }
            }
            foreach (entry in [["tiny",-2],["strong",2],["huge",5],["fat",4],["pale_tall_frame",4],["pale_maggot_ridden",-3]])
            {
                local one = { function getSkills() { return { hasSkill = @(id) id == "trait." + entry[0] }; } };
                c.eq(M.getTraitMassBonus(one),entry[1],"mass trait " + entry[0]);
            }
            foreach (pair in [[3,15],[4,30],[5,30],[6,60],[7,60],[8,185],[9,185],[10,270],[11,270]])
                c.eq(M.sizeMass(pair[0]),pair[1],"body size " + pair[0]);
            foreach (row in [[152,40,false,0,-21],[152,106,false,0,-42],[152,88,true,0,-44],
                [152,106,true,0,-49],[152,106,true,1,-24],[152,106,true,2,0],[43,280,false,0,-87],
                [152,40,false,2,0],[100,40,false,0,-29],[100,41,false,0,-30],[100,41,false,1,-15],[100,0,true,0,0],[170,170,false,0,-50]])
                c.eq(M.calcMassCollisionMod(row[0],row[1],row[2],row[3]),row[4],"mass ratio " + row[0] + "/" + row[1]);
            local sample = { Family = "horse", Tier = 3, Distance = 4, Turned = false, WheelBonus = false, Startled = false,
                AttackerMass = 152, TargetMass = 106, TargetBracedStance = true, Initiative = 40,
                Hooves = false, Braced = false, PincerTier = 0 };
            c.eq(M.collisionText(10),"","positive mass modifiers have no label");
            c.eq(M.collisionText(0),"","unresisted impact has no label");
            c.eq(M.collisionText(-30),"冲锋抗性−30%","resistance label");
            local lightTarget = clone sample;
            lightTarget.TargetMass = 40;
            lightTarget.TargetBracedStance = false;
            c.eq(M.ram(lightTarget).Total,60,"even a light target resists some impact");
            lightTarget.PincerTier = 2;
            c.eq(M.ram(lightTarget).Total,114,"rear attack preserves only its own bonus");
            c.eq(M.ram(sample).BaseImpact,76,"full base before target");
            c.eq(M.ram(sample).Total,38,"armored defender in shieldwall");
            sample.PincerTier = 1;
            c.eq(M.ram(sample).Total,71,"resistance first then pincer");
            sample.Braced = true;
            c.eq(M.ram(sample).Total,8,"brace removes pincer before mass");
            sample.Braced = false; sample.PincerTier = 0; sample.Hooves = true;
            c.eq(M.ram(sample).Total,46,"iron hooves against armored shieldwall");
            // Verify updated family ram tables, tiers, base fatigue, positive initiative, and uncapped Initiative speed bonus.
            local horse2 = M.ram({ Family = "horse", Tier = 1, Distance = 2, Turned = false, WheelBonus = false, Startled = false, Weight = 0, Hooves = false, Braced = false });
            local horse3 = M.ram({ Family = "horse", Tier = 2, Distance = 3, Turned = false, WheelBonus = false, Startled = false, Weight = 0, Hooves = false, Braced = false });
            local horse4 = M.ram({ Family = "horse", Tier = 4, Distance = 4, Turned = false, WheelBonus = false, Startled = false, Weight = 0, Hooves = false, Braced = false });
            c.eq(horse2.Distance, 6, "horse 2-tile ram=6");
            c.eq(horse2.Tier, 5, "tier1=5");
            c.eq(horse3.Distance, 12, "horse 3-tile ram=12");
            c.eq(horse3.Tier, 10, "tier2=10");
            c.eq(horse4.Distance, 18, "horse 4-tile ram=18");
            c.eq(horse4.Tier, 28, "tier4=28");
            c.eq(M.Tiers[3], 18, "tier3=18");

            local wolf4 = M.ram({ Family = "wolf", Tier = 2, Distance = 4, Turned = false, WheelBonus = false, Startled = false, Weight = 0, Hooves = false, Braced = false });
            local boar3 = M.ram({ Family = "boar", Tier = 3, Distance = 3, Turned = false, WheelBonus = false, Startled = false, Weight = 0, Hooves = false, Braced = false });
            local camel3 = M.ram({ Family = "camel", Tier = 2, Distance = 3, Turned = false, WheelBonus = false, Startled = false, Weight = 0, Hooves = false, Braced = false });
            local hyena4 = M.ram({ Family = "hyena", Tier = 1, Distance = 4, Turned = false, WheelBonus = false, Startled = false, Weight = 0, Hooves = false, Braced = false });
            local hound4 = M.ram({ Family = "hellhound", Tier = 3, Distance = 4, Turned = false, WheelBonus = false, Startled = false, Weight = 0, Hooves = false, Braced = false });
            local spider2 = M.ram({ Family = "spider", Tier = 1, Distance = 2, Turned = false, WheelBonus = false, Startled = false, Weight = 0, Hooves = false, Braced = false });
            c.eq(wolf4.Distance, 12, "wolf 4-tile=12");
            c.eq(boar3.Distance, 22, "boar 3-tile=22");
            c.eq(camel3.Distance, 16, "camel 3-tile=16");
            c.eq(hyena4.Distance, 12, "hyena 4-tile=12");
            c.eq(hound4.Distance, 12, "hellhound 4-tile=12");
            c.eq(spider2.Total, 0, "spider no charge");

            // Speed = floor(max(0, Init - MountFat) * 15% * run / range), uncapped, zeroed when Braced.
            local spd20 = M.ram({ Family = "wolf", Tier = 1, Distance = 4, Turned = false, WheelBonus = false, Startled = false, Weight = 0, Hooves = false, Braced = false, Initiative = 20 });
            local spd29 = M.ram({ Family = "wolf", Tier = 1, Distance = 4, Turned = false, WheelBonus = false, Startled = false, Weight = 0, Hooves = false, Braced = false, Initiative = 29 });
            local spd30 = M.ram({ Family = "wolf", Tier = 1, Distance = 4, Turned = false, WheelBonus = false, Startled = false, Weight = 0, Hooves = false, Braced = false, Initiative = 30 });
            local spd185 = M.ram({ Family = "wolf", Tier = 2, Distance = 4, Turned = false, WheelBonus = false, Startled = false, Weight = 0, Hooves = false, Braced = false, Initiative = 185 });
            local spd250 = M.ram({ Family = "wolf", Tier = 2, Distance = 4, Turned = false, WheelBonus = false, Startled = false, Weight = 0, Hooves = false, Braced = false, Initiative = 250 });
            c.eq(spd20.Speed, 3, "Init 20 full run -> Speed 3");
            c.eq(spd29.Speed, 4, "Init 29 full run -> Speed 4");
            c.eq(spd30.Speed, 4, "Init 30 full run -> Speed 4");
            c.eq(spd185.Speed, 27, "Init 185 full run -> Speed 27 (uncapped)");
            c.eq(spd185.Total, 49, "mass-based impact: spd185.Total = 49");
            c.eq(spd250.Speed, 37, "Init 250 full run -> Speed 37 (no hard cap)");
            local hwk185 = M.ram({ Family = "wolf", MountID = "hellwolf_king", Tier = 4, Distance = 4, Turned = false, WheelBonus = false, Startled = false, Weight = 0, Hooves = false, Braced = false, Initiative = 185 });
            c.eq(hwk185.Total, 12 + 28 + 27, "hellwolf_king (Size 7 x1.00 override) T4 4-tile Init 185 -> 67 (no 0.90 penalty)");

            // Weight and Speed grow with the run: actual tiles / longest charge of this mount and barding.
            local runRam = @(_family, _tier, _dist, _range, _load, _saddle, _hooves, _init, _fat = 0) M.ram({ Family = _family, Tier = _tier, Distance = _dist, Range = _range, Turned = false, WheelBonus = false,
                Startled = false, Weight = _load, SaddleWeight = _saddle, IsHeavy = true, Hooves = _hooves, Braced = false, Initiative = _init, MountFatigue = _fat });
            local kn2 = runRam("horse", 3, 2, 3, 87, 12, true, 25), kn3 = runRam("horse", 3, 3, 3, 87, 12, true, 25), lord = runRam("boar", 3, 3, 3, 103, 12, true, 0);
            c.eq(kn3.Weight, 32, "mass-based impact: kn3.Weight = 32");
            c.eq(kn3.Total, 65, "mass-based impact: kn3.Total = 65");
            c.eq(kn2.Weight, 21, "mass-based impact: kn2.Weight = 21");
            c.eq(kn2.Total, 47, "mass-based impact: kn2.Total = 47");
            c.eq(lord.Total, 77, "mass-based impact: lord.Total = 77");
            c.ok(lord.Total > kn3.Total, "orc warlord rams harder than a knight");
            c.eq(runRam("horse", 3, 4, 4, 50, 6, false, 0).Weight, 12, "mass-based impact: runRam(horse, 3, 4, 4, 50, 6, false, 0).Weight = 12");
            c.eq(runRam("horse", 3, 4, 4, 50, 0, false, 0).Weight, 11, "mass-based impact: runRam(horse, 3, 4, 4, 50, 0, false, 0).Weight = 11");
            c.eq(runRam("wolf", 2, 4, 4, 0, 0, false, 100, 40).Speed, 9, "a tired mount rams slower: (100 - 40) * 15% = 9");

            // Positive Mount Family Base Initiative & Base Mount Charge Fatigue.
            c.eq(M.Families.wolf.Initiative, 40, "wolf base Init +40");
            c.eq(M.Families.hellhound.Initiative, 40, "hellhound base Init +40");
            c.eq(M.Families.hyena.Initiative, 30, "hyena base Init +30");
            c.eq(M.Families.spider.Initiative, 30, "spider base Init +30");
            c.eq(M.Families.horse.Initiative, 30, "horse base Init +30");
            c.eq(M.Families.camel.Initiative, 20, "camel base Init +20");
            c.eq(M.Families.boar.Initiative, 20, "boar base Init +20");
            c.eq(M.Families.wolf.Charge.Fatigue, 25, "wolf base mount charge fatigue=25");
            c.eq(M.Families.hyena.Charge.Fatigue, 25, "hyena base mount charge fatigue=25");
            c.eq(M.Families.hellhound.Charge.Fatigue, 25, "hellhound base mount charge fatigue=25");
            c.eq(M.Families.horse.Charge.Fatigue, 29, "horse base mount charge fatigue=29");
            c.eq(M.Families.camel.Charge.Fatigue, 29, "camel base mount charge fatigue=29");
            c.eq(M.Families.boar.Charge.Fatigue, 33, "boar base mount charge fatigue=33");
            c.eq(M.WolfBleed[1], 8, "wolf bleed T1=8");
            c.eq(M.WolfBleed[2], 10, "wolf bleed T2=10");
            c.eq(M.WolfBleed[3], 13, "wolf bleed T3=13");
            c.eq(M.WolfBleed[4], 16, "wolf bleed T4=16");
            c.eq(M.TrampleDamage[1][0], 15, "trample T1 min=15");
            c.eq(M.TrampleDamage[4][1], 40, "trample T4 max=40");

            // Nightmare 5-tile ExtraRam = 26.
            local nm5 = M.ram({ Family = "horse", Tier = 4, Distance = 5, Turned = false, WheelBonus = false, Startled = false, Weight = 0, Hooves = false, Braced = false, ExtraRam = 26 });
            c.eq(nm5.Distance, 26, "nightmare 5-tile ExtraRam=26");
            c.eq(nm5.Total, 54, "nightmare 5-tile total=26+28=54");

            // Live tactical charge & 3-round cooldown verification.
            local line = T.findStraightLine(_arena, 3);
            c.ok(line != null, "found 3-tile straight charge line");
            if (line == null)
            {
                T.finishCase(1, "test_01_charge_ram_cooldown", c);
                _next();
                return;
            }
            local rider = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, line.Tiles[0].SquareCoords.X, line.Tiles[0].SquareCoords.Y);
            local dummy = T.spawnUnit("scripts/entity/tactical/humans/peasant", ::Const.Faction.Enemy, line.Tiles[3].SquareCoords.X, line.Tiles[3].SquareCoords.Y);
            T.equipLoadout(rider, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            T.equipLoadout(dummy, "scripts/items/weapons/wooden_stick", null, null, null);
            dummy.setHitpoints(1);
            local rec = M.newRecord("dire_mount_wolf", { SkipTraits = true });
            M.attach(rider, rec);
            rider.setActionPoints(9);
            rider.setFatigue(0);
            T.ensureVisible(rider, dummy.getTile());

            local st = M.getState(rider);
            c.eq(M.chargeCooldownLeft(st), 0, "charge ready at battle start");
            local chargeSk = rider.getSkills().getSkillByID(M.ChargeID);
            c.ok(chargeSk != null && chargeSk.isUsable(), "charge skill usable at battle start");

            // 预览（技能方案、界面和 AI 共用）给出的冲撞必须等于实际冲撞：冲速按 max(0, 有效主动 - MountFat) × 15% × 实际格数 / 最远格数计算。
            local slashSk = M.getChargeAttack(rider);
            local expectedRiderFat = M.calcChargeRiderFatigue(slashSk.getFatigueCost(), rider);
            c.eq(expectedRiderFat, 10 + slashSk.getFatigueCost(), "calcChargeRiderFatigue equals 10 + weapon1");
            c.eq(chargeSk.getFatigueCost(), expectedRiderFat, "charge rider fatigue equals 10 + weapon1");
            c.eq(chargeSk.getMountFatigueCost(), 25, "wolf charge mount fatigue equals 25");
            // Speed at 3 of 4 tiles.
            c.eq(M.ram({ Family = "horse", Tier = 2, Distance = 3, Turned = false, WheelBonus = false, Startled = false, Weight = 0, Hooves = false, Braced = false, Initiative = 100, MountFatigue = 0 }).Speed, 11, "Speed with Init=100 MountFat=0, 3 of 4 tiles => 11");
            c.eq(M.ram({ Family = "horse", Tier = 2, Distance = 3, Turned = false, WheelBonus = false, Startled = false, Weight = 0, Hooves = false, Braced = false, Initiative = 100, MountFatigue = 35 }).Speed, 7, "Speed with Init=100 MountFat=35, 3 of 4 tiles => 7");
            c.eq(M.ram({ Family = "horse", Tier = 2, Distance = 3, Turned = false, WheelBonus = false, Startled = false, Weight = 0, Hooves = false, Braced = false, Initiative = 30, MountFatigue = 40 }).Speed, 0, "Speed clamped at 0 when MountFat > Init");

            local shown = chargeSk.getPlan(dummy.getTile()).Ram;
            local rawSpeed = rider.getInitiative().tointeger() * M.RamInitPct * chargeSk.getPlan(dummy.getTile()).Distance / (100 * M.chargeRange(st));
            c.ok(shown.Speed < rawSpeed, "preview Speed deducts rider charge fatigue (" + shown.Speed + " < " + rawSpeed + ")");
            c.eq(rider.getFatigue(), 0, "preview leaves rider fatigue untouched");
            c.eq(st.MountFat, 0, "preview leaves mount fatigue untouched");
            local actual = { Ram = null };
            M.on("charge.ram", function( _ctx )
            {
                if (actual.Ram == null)
                    actual.Ram = _ctx.Charge.Ram;
            });

            local used = chargeSk.use(dummy.getTile());
            c.ok(used, "charge skill executed on visible target");
            T.waitUntilIdle(function()
            {
                try
                {
                    local curR = ::Time.getRound();
                    c.eq(st.ChargeRound, curR, "ChargeRound recorded on use");
                    c.eq(actual.Ram == null ? -1 : actual.Ram.Total, shown.Total, "actual ram equals previewed ram");
                    c.eq(st.MountFat, 25, "wolf charge spent 25 mount fatigue");
                    // Note: dummy HP=1 dies on ram so weapon never swings -> weapon-1 fatigue refunded while base 10 rider charge fatigue stays spent!
                    c.eq(rider.getFatigue(), 10, "ram-kill skips weapon swing, refunds weapon-1 fatigue and keeps base 10 rider charge fatigue");
                    c.eq(M.chargeCooldownLeft(st), 3, "cooldown=3 on charge round even after kill");
                    c.ok(M.getChargeBlock(rider) != null, "charge blocked while on cooldown");
                    // Simulate rounds passing: curR - ChargeRound = 1, 2, 3.
                    st.ChargeRound = curR - 1;
                    c.eq(M.chargeCooldownLeft(st), 2, "cooldown=2 after 1 round");
                    st.ChargeRound = curR - 2;
                    c.eq(M.chargeCooldownLeft(st), 1, "cooldown=1 after 2 rounds");
                    st.ChargeRound = curR - 3;
                    c.eq(M.chargeCooldownLeft(st), 0, "cooldown=0 after 3 rounds");
                    // Mounted Combat reduces charge cooldown by 1 round (every 2 rounds).
                    T.givePerk(rider, "scripts/skills/perks/perk_pale_mounted_combat");
                    c.eq(M.chargeCooldownOf(st, rider), 2, "Mounted Combat reduces ChargeCooldown from 3 to 2");
                    st.ChargeRound = curR;
                    c.eq(M.chargeCooldownLeft(st), 2, "with Mounted Combat: cooldown=2 on charge round");
                    st.ChargeRound = curR - 1;
                    c.eq(M.chargeCooldownLeft(st), 1, "with Mounted Combat: cooldown=1 after 1 round");
                    st.ChargeRound = curR - 2;
                    c.eq(M.chargeCooldownLeft(st), 0, "with Mounted Combat: cooldown=0 after 2 rounds (ready every 2 turns)");
                }
                catch (e2)
                {
                    c.ok(false, "post-charge exception: " + e2);
                }
                T.despawnUnit(rider);
                T.despawnUnit(dummy);
                T.runSeq([
                    function(next) { formationRun(_arena,c,"ground",next); },
                    function(next) { formationRun(_arena,c,"skip",next); },
                    function(next) { formationRun(_arena,c,"air",next); },
                    function(next) { formationRun(_arena,c,"dive",next); }
                ],function() {
                    T.finishCase(1, "test_01_charge_ram_cooldown", c);
                    _next();
                });
            });
            return;
        }
        catch (err)
        {
            c.ok(false, "exception: " + err);
            T.finishCase(1, "test_01_charge_ram_cooldown", c);
            _next();
        }
    };

    // #03: Dismount triggers (Dur==0, <50% pull/knockback, NoDaze/KeepAP, pulled preserves remaining Dur).
    local function test_03_dismount_triggers( _arena, _next )
    {
        T.caseRun(3, "test_03_dismount_triggers", function(c)
        {
            // A: Durability -> 0 on non-NoDaze mount (dire_mount_wolf) causes 2-turn daze + 0 AP + dismounted effect.
            //    Mount uses its own independent fatigue pool (no rider Stamina/FatigueRecoveryRate inflation).
            local a1 = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 1, _arena.Y + 1);
            T.equipLoadout(a1, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            T.setExactArmorWeight(a1, 10);
            local footStam = a1.getFatigueMax();
            local footRec = a1.getCurrentProperties().FatigueRecoveryRate;
            local footInit = a1.getInitiative();
            local rec1 = M.newRecord("dire_mount_wolf", { SkipTraits = true, Dur = 5 });
            M.attach(a1, rec1);
            local st1 = M.getState(a1);
            c.eq(a1.getFatigueMax(), footStam, "mount does NOT inflate rider Stamina (moved to independent MountFat pool)");
            c.eq(a1.getCurrentProperties().FatigueRecoveryRate, footRec, "mount does NOT inflate rider FatigueRecoveryRate");
            local a1LoadW = M.getLoadWeight(a1);
            local a1Sword = a1.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
            local a1SwordPen = a1Sword != null && a1Sword.getStaminaModifier() < 0 ? -a1Sword.getStaminaModifier() : 0;
            c.eq(a1LoadW, 10 + a1SwordPen, "getLoadWeight includes armor (10) + mainhand sword (" + a1SwordPen + ")");
            c.eq(st1.MountFatMax, M.calcMountFatigueMax("dire_mount_wolf", "", a1LoadW, false), "T1 wolf MountFatMax uses total load weight (" + a1LoadW + ")");
            c.eq(st1.MountFatRec, 14, "T1 wolf MountFatRec=14 (+2 recovery buff)");
            c.eq(M.SkillRules["actives.lunge"].Mounted, true, "actives.lunge forbidden while mounted");
            c.eq(a1.getInitiative(), footInit + 40, "wolf mount adds +40 Initiative");

            // Mount fatigue movement isolation: exhausted rider (0 rider fat avail) can still step using mount fat!
            local stepTile = ::Tactical.getTileSquare(_arena.X + 2, _arena.Y + 1);
            a1.setActionPoints(9);
            a1.setFatigue(a1.getFatigueMax());
            local stepFatExpected = M.calcStepMountFatigue(a1, stepTile, 0);
            c.ok(stepFatExpected > 0, "mounted step costs positive mount fatigue (" + stepFatExpected + ")");
            c.eq(stepFatExpected, ::Math.max(1, a1.m.FatigueCosts[stepTile.Type] - 1), "riding saves 1 fatigue per tile");
            foreach (i, cost in a1.getFatigueCosts())
                c.eq(cost, M.calcTerrainMountFatigue(a1, a1.m.FatigueCosts[i]), "path costs match the step cost, terrain " + i);
            local movedExhaustedRider = a1.onMovementStep(stepTile, 0);
            c.eq(movedExhaustedRider, true, "exhausted rider can still move using fresh mount fatigue");
            c.eq(a1.getFatigue(), a1.getFatigueMax(), "mounted movement adds 0 rider fatigue");
            c.eq(st1.MountFat, stepFatExpected, "mounted movement adds exact stepFat to MountFat");
            // Undo restores MountFat without touching rider fatigue.
            a1.onMovementUndo(stepTile, 0);
            c.eq(st1.MountFat, 0, "onMovementUndo refunds MountFat back to 0");
            c.eq(a1.getFatigue(), a1.getFatigueMax(), "onMovementUndo leaves rider fatigue untouched");
            // Live TacticalNavigator budget redirect: exhausted rider + fresh mount => reachable; fresh rider + exhausted mount => unreachable!
            local nav1 = ::Tactical.getNavigator();
            local navSet = nav1.createSettings();
            navSet.ActionPointCosts = a1.getActionPointCosts();
            navSet.FatigueCosts = a1.getFatigueCosts();
            navSet.FatigueCostFactor = 0.0;
            navSet.ActionPointCostPerLevel = a1.getLevelActionPointCost();
            navSet.FatigueCostPerLevel = a1.getLevelFatigueCost();
            navSet.AlliedFactions = a1.getAlliedFactions();
            navSet.Faction = a1.getFaction();
            navSet.AllowZoneOfControlPassing = true;
            if (nav1.findPath(a1.getTile(), stepTile, navSet, 0))
            {
                local costExhRider = nav1.getCostForPath(a1, navSet, 9, 0);
                c.eq(costExhRider.IsComplete, true, "TacticalNavigator allows path for exhausted rider when mount has fatigue");
                st1.MountFat = st1.MountFatMax;
                local costExhMount = nav1.getCostForPath(a1, navSet, 9, 999);
                c.eq(costExhMount.IsComplete, false, "TacticalNavigator blocks path for fresh rider when mount fatigue is exhausted");
                st1.MountFat = 0;
            }
            // Exhausted mount blocks movement & mount skills, while rider melee swing stays usable!
            a1.setFatigue(0);
            st1.MountFat = st1.MountFatMax;
            c.eq(a1.onMovementStep(stepTile, 0), false, "exhausted mount blocks normal movement");
            c.ok(M.getChargeBlock(a1) != null, "exhausted mount blocks charge");
            local slashSk1 = a1.getSkills().getSkillByID("actives.slash");
            c.ok(slashSk1 != null && slashSk1.isUsable(), "rider melee swing remains usable when mount is exhausted");
            // Turn start recovers MountFat by MountFatRec (no breather bonus).
            local beforeRecFat = st1.MountFat;
            M.recoverMountFatigue(a1);
            c.eq(st1.MountFat, beforeRecFat - st1.MountFatRec, "turn start recovers exact MountFatRec");
            // Pathfinder halves mount step fatigue.
            local pfBefore = M.calcStepMountFatigue(a1, stepTile, 0);
            T.givePerk(a1, "scripts/skills/perks/perk_pathfinder");
            a1.getSkills().update();
            local pfAfter = M.calcStepMountFatigue(a1, stepTile, 0);
            c.ok(pfAfter <= pfBefore && pfAfter >= 1, "Pathfinder applies to mount step fatigue (" + pfBefore + " -> " + pfAfter + ")");
            // Recover halves BOTH rider fatigue and mount fatigue simultaneously.
            local recSk = a1.getSkills().getSkillByID("actives.recover");
            if (recSk == null)
            {
                recSk = ::new("scripts/skills/actives/recover_skill");
                a1.getSkills().add(recSk);
            }
            a1.setActionPoints(9);
            a1.setFatigue(40);
            st1.MountFat = 30;
            recSk.m.HasMovedOrUsedSkill = false;
            c.ok(recSk.use(a1.getTile()), "Recover executed while mounted");
            c.eq(a1.getFatigue(), 20, "Recover halves rider fatigue (40 -> 20)");
            c.eq(st1.MountFat, 15, "Recover simultaneously halves mount fatigue (30 -> 15)");
            // Bite & Wheel About cost 0 rider fatigue and deduct MountFat.
            local bite1 = a1.getSkills().getSkillByID("actives.pale_mount_bite");
            c.ok(bite1 != null && bite1.getFatigueCost() == 0 && bite1.getMountFatigueCost() == 10, "bite costs 0 rider fatigue & 10 mount fatigue");
            T.givePerk(a1, "scripts/skills/perks/perk_pale_wheel_about");
            local wheel1 = a1.getSkills().getSkillByID(M.WheelID);
            c.ok(wheel1 != null && wheel1.getFatigueCost() == 0 && wheel1.getMountFatigueCost() == 18, "light wheel_about costs 0 rider fatigue & 18 mount fatigue");

            // Now test dismount triggers cleanly.
            a1.setActionPoints(7);
            a1.setFatigue(0);
            a1.onDamageReceived(null, null, T.makePhysicalHit(40, 0, 1.0, ::Const.BodyPart.Body));
            c.eq(st1.Riding, false, "wolf Dur==0 dismounts rider");
            c.eq(st1.Destroyed, true, "wolf marked Destroyed");
            c.eq(st1.DismountReason, "destroyed", "reason is destroyed");
            c.eq(a1.getActionPoints(), 0, "AP zeroed on normal dismount");
            c.ok(a1.getSkills().hasSkill(M.DismountedID), "dismounted status added");
            local dz1 = a1.getSkills().getSkillByID("effects.dazed");
            c.ok(dz1 != null, "dazed added on non-NoDaze mount");
            if (dz1 != null)
                c.eq(dz1.m.TurnsLeft, 2, "dismount dazed lasts 2 turns");
            // Remove dazed (-25% Stam/Init) and hit fatigue so we verify zero residual mount stat bonuses.
            a1.getSkills().removeByID("effects.dazed");
            a1.setFatigue(0);
            a1.getSkills().update();
            c.eq(a1.getFatigueMax(), footStam, "dismount keeps exact base Stamina");
            c.eq(a1.getCurrentProperties().FatigueRecoveryRate, footRec, "dismount keeps exact base FatigueRecoveryRate");
            c.eq(a1.getInitiative(), footInit, "dismount removes wolf +40 Initiative cleanly");
            T.despawnUnit(a1);

            // A2: Pre-existing 1-turn dazed is refreshed to 2 turns on dismount; T3 undead mount + steep tier growth vs T1 heavy clamp.
            local a1b = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 1, _arena.Y + 2);
            T.equipLoadout(a1b, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/mail_hauberk", null);
            T.setExactArmorWeight(a1b, 20);
            a1b.setFatigue(0);
            a1b.getSkills().update();
            local footStam3 = a1b.getFatigueMax();
            local footRec3 = a1b.getCurrentProperties().FatigueRecoveryRate;
            local footInit3 = a1b.getInitiative();
            M.attach(a1b, M.newRecord("hellfire_destrier", { SkipTraits = true }));
            local st3 = M.getState(a1b);
            c.eq(a1b.getFatigueMax(), footStam3, "T3 mount does NOT inflate rider Stamina");
            c.eq(a1b.getCurrentProperties().FatigueRecoveryRate, footRec3, "T3 mount does NOT inflate rider FatigueRecoveryRate");
            // T3 undead horse uses total load weight (armor 20 + mainhand arming_sword) for MountFatMax.
            local a1bLoadW = M.getLoadWeight(a1b);
            local a1bExpectedMax = M.calcMountFatigueMax("hellfire_destrier", "bone_barding", a1bLoadW, false);
            c.eq(st3.MountFatMax, a1bExpectedMax, "T3 undead hellfire_destrier MountFatMax=" + a1bExpectedMax + " (loadW=" + a1bLoadW + ")");
            c.eq(st3.MountFatRec, 16, "T3 undead hellfire_destrier MountFatRec=16 (horse 13 + T3 2 + undead 1)");
            // Steep tier curve check under unified 50% weight coeff & balanced MountFatMax (horse=78):
            c.eq(M.calcMountFatigueMax("nag", "knight_barding", 90, false), 25, "T1 nag + heavy armor (w90) clamps at floor 25 (unsuited for heavy cav)");
            c.eq(M.calcMountFatigueMax("knight_warhorse", "knight_barding", 55, false), 66, "T3 knight_warhorse + heavy armor (w55) => 66");
            c.eq(M.calcMountFatigueMax("knight_warhorse", "knight_barding", 95, false), 46, "T3 knight_warhorse + heavy armor (w95) => 46");
            c.eq(M.calcMountFatigueMax("nightmare", "nether_iron_barding", 55, false), 90, "T4 undead nightmare + heavy armor (w55) => 90");
            c.eq(M.calcMountFatigueMax("nightmare", "nether_iron_barding", 95, false), 70, "T4 undead nightmare + heavy armor (w95) => 70");
            c.eq(a1b.getInitiative(), footInit3 + 25, "T3 hellfire_destrier (+30 horse -5 factory bone_barding) adds exact +25 Initiative");
            local preDz = ::new("scripts/skills/effects/dazed_effect");
            a1b.getSkills().add(preDz);
            preDz.m.TurnsLeft = 1;
            M.dismount(a1b, "pulled");
            local postDz = a1b.getSkills().getSkillByID("effects.dazed");
            c.ok(postDz != null && postDz.m.TurnsLeft == 2, "pre-existing 1-turn dazed refreshed to 2 turns on dismount");
            T.despawnUnit(a1b);

            // B: Warhorse (NoDaze=true) -> no daze, AP zeroed; Knight Warhorse (NoDaze=true, KeepAP=true) -> keeps AP.
            local a2 = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 1);
            M.attach(a2, M.newRecord("warhorse", { SkipTraits = true, Dur = 20 }));
            a2.setActionPoints(6);
            M.dismount(a2, "destroyed");
            c.ok(!a2.getSkills().hasSkill("effects.dazed"), "warhorse NoDaze avoids daze");
            c.eq(a2.getActionPoints(), 0, "warhorse clears AP");
            T.despawnUnit(a2);

            local a3 = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 3, _arena.Y + 1);
            M.attach(a3, M.newRecord("knight_warhorse", { SkipTraits = true, Dur = 20 }));
            a3.setActionPoints(6);
            M.dismount(a3, "destroyed");
            c.ok(!a3.getSkills().hasSkill("effects.dazed"), "knight_warhorse NoDaze avoids daze");
            c.eq(a3.getActionPoints(), 6, "knight_warhorse KeepAP retains 6 AP");
            T.despawnUnit(a3);

            // C: Pull at >=50% resists (-10 Dur, stays mounted); pull at <50% dismounts & preserves Dur.
            local a4 = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 4, _arena.Y + 1);
            local rec4 = M.newRecord("warhorse", { SkipTraits = true, Dur = 30 }); // 30/59 >= 50%
            M.attach(a4, rec4);
            local tileBefore = a4.getTile().ID;
            local r1 = M.resolvePull(a4);
            c.eq(r1, "resist", ">=50% Dur resists pull");
            c.eq(M.isMounted(a4), true, "still mounted after resist");
            c.eq(rec4.Dur, 20, "resist deducts 10 Dur (30->20)");
            c.eq(a4.getTile().ID, tileBefore, "rider stays on original tile");

            local r2 = M.resolvePull(a4); // 20/59 < 50%
            c.eq(r2, "dismount", "<50% Dur dismounts on pull");
            c.eq(M.isMounted(a4), false, "dismounted after <50% pull");
            c.eq(M.getState(a4).Destroyed, false, "pulled dismount is NOT destroyed");
            c.eq(rec4.Dur, 20, "pulled dismount preserves remaining 20 Dur");
            T.despawnUnit(a4);
        });
        _next();
    };

    // #04: Spearwall repel (boar/hellhound exceptions), ZoC pathing, Hooves pass-1-ZoC, Wheel About no-AoO & charge mutex.
    local function test_04_spearwall_zoc_wheel( _arena, _next )
    {
        local c = T.newChecker();
        try
        {
            // Family static contracts for spearwall & ZoC.
            c.eq(M.Families.boar.Charge.IgnorePushback, true, "boar ignores spearwall pushback");
            c.eq(M.Families.hellhound.Charge.IgnoreSpearwall, true, "hellhound ignores spearwall");
            c.eq(M.Families.hellhound.Charge.IgnoreZoneOfControl, true, "hellhound ignores ZoC");

            local line = T.findStraightLine(_arena, 3);
            c.ok(line != null, "found 3-tile line for ZoC/spearwall");
            if (line == null)
            {
                T.finishCase(4, "test_04_spearwall_zoc_wheel", c);
                _next();
                return;
            }
            // Riders cannot raise a spearwall: the skill is blocked, effects handed out by other skills are dropped, and dismounting restores it.
            local lancer = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, line.Tiles[0].SquareCoords.X, line.Tiles[0].SquareCoords.Y);
            T.equipLoadout(lancer, "scripts/items/weapons/fighting_spear", null, "scripts/items/armor/mail_hauberk", null);
            lancer.setActionPoints(9);
            lancer.setFatigue(0);
            local lancerSkills = lancer.getSkills();
            lancerSkills.update();
            local canWall = @() lancerSkills.getSkillByID("actives.spearwall").isUsable();
            c.eq(canWall(), true, "spearwall usable on foot");
            lancerSkills.add(::new("scripts/skills/effects/spearwall_effect"));
            c.eq(lancerSkills.hasSkill("effects.spearwall"), true, "spearwall raised on foot");
            M.attach(lancer, M.newRecord("warhorse", { SkipTraits = true }));
            c.eq(lancerSkills.hasSkill("effects.spearwall"), false, "mounting cancels a raised spearwall");
            c.eq(canWall(), false, "spearwall blocked while mounted");
            lancerSkills.add(::new("scripts/skills/effects/spearwall_effect"));
            lancerSkills.update();
            c.eq(lancerSkills.hasSkill("effects.spearwall"), false, "spearwall effect from other skills is dropped while mounted");
            c.eq(lancer.getCurrentProperties().IsAttackingOnZoneOfControlEnter, false, "mounted spearman gets no free attack on entry");
            M.detach(lancer);
            lancer.setActionPoints(9);
            lancerSkills.update();
            c.eq(canWall(), true, "spearwall usable again after dismounting");
            T.despawnUnit(lancer);

            local rider = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, line.Tiles[0].SquareCoords.X, line.Tiles[0].SquareCoords.Y);
            local target = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, line.Tiles[3].SquareCoords.X, line.Tiles[3].SquareCoords.Y);
            T.equipLoadout(rider, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            T.equipLoadout(target, "scripts/items/weapons/fighting_spear", null, "scripts/items/armor/mail_hauberk", null);
            M.attach(rider, M.newRecord("warhorse", { SkipTraits = true }));
            T.givePerk(rider, "scripts/skills/perks/perk_pale_wheel_about");
            T.ensureVisible(rider, target.getTile());

            // Place a flanking enemy adjacent to Tiles[1] to create 1 ZoC tile on path.
            local flankTile = null;
            for (local d = 0; d < 6; ++d)
            {
                if (!line.Tiles[1].hasNextTile(d))
                    continue;
                local cand = line.Tiles[1].getNextTile(d);
                if (cand.IsEmpty && cand.getDistanceTo(line.Tiles[0]) > 1 && cand.getDistanceTo(line.Tiles[2]) > 1)
                {
                    flankTile = cand;
                    break;
                }
            }
            local flanker = null;
            if (flankTile != null)
            {
                flanker = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, flankTile.SquareCoords.X, flankTile.SquareCoords.Y);
                T.equipLoadout(flanker, "scripts/items/weapons/arming_sword", null, null, null);
                local plansNoHooves = M.planCharge(rider, target.getTile());
                local straightNoHooves = false;
                foreach (p in plansNoHooves)
                    if (p.Path[0].ID == line.Tiles[1].ID && p.Path[1].ID == line.Tiles[2].ID)
                        straightNoHooves = true;
                c.eq(straightNoHooves, false, "horse without Hooves cannot cross ZoC tile");

                T.givePerk(rider, "scripts/skills/perks/perk_pale_iron_hooves");
                local plansHooves = M.planCharge(rider, target.getTile());
                local straightHooves = false;
                foreach (p in plansHooves)
                    if (p.Path[0].ID == line.Tiles[1].ID && p.Path[1].ID == line.Tiles[2].ID && p.Zones == 1)
                        straightHooves = true;
                c.eq(straightHooves, true, "horse with Hooves can cross 1 ZoC tile");
                T.despawnUnit(flanker);
            }

            // Wheel About mutex with charge and ZoC disengagement.
            local wheel = rider.getSkills().getSkillByID(M.WheelID);
            c.ok(wheel != null, "wheel_about skill granted by perk");
            // Put rider adjacent to target and verify Wheel About escapes out of ZoC without AoO.
            local startTile = line.Tiles[2];
            T.placeAt(rider, startTile.SquareCoords.X, startTile.SquareCoords.Y);
            rider.setActionPoints(9);
            rider.setFatigue(0);
            T.ensureVisible(rider, line.Tiles[0]);
            local hpBefore = rider.getHitpoints();
            c.ok(wheel.isUsable(), "wheel_about usable while engaged (<4 enemies)");
            local wheeled = wheel.use(line.Tiles[0]);
            c.ok(wheeled, "wheel_about executed to tile 2 hexes away outside ZoC");
            T.waitUntilIdle(function()
            {
                try
                {
                    local st = M.getState(rider);
                    c.eq(rider.getHitpoints(), hpBefore, "wheel_about triggers no AoO");
                    c.eq(st.Turn.Wheeled, true, "Turn.Wheeled marked true");
                    c.eq(M.hasWheelBonus(st), true, "wheel bonus active");
                    c.ok(M.getChargeBlock(rider) != null, "charge blocked on same turn after wheel_about");
                    local ramBonus = M.ram(M.ramInput(rider, st, 2, false, false));
                    c.eq(ramBonus.Distance, 12, "wheel bonus upgrades 2-tile horse ram from 6 to 12");
                }
                catch (eW)
                {
                    c.ok(false, "wheel post-check exception: " + eW);
                }
                T.despawnUnit(rider);
                T.despawnUnit(target);
                T.finishCase(4, "test_04_spearwall_zoc_wheel", c);
                _next();
            });
            return;
        }
        catch (err)
        {
            c.ok(false, "exception: " + err);
            T.finishCase(4, "test_04_spearwall_zoc_wheel", c);
            _next();
        }
    };

    // #05: Charge lock blocks rotation/footwork/darkflight & ally swap, does NOT set IsRooted or halve Reach.
    local function test_05_charge_lock_no_root( _arena, _next )
    {
        T.caseRun(5, "test_05_charge_lock_no_root", function(c)
        {
            local rider = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 2);
            local ally = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 3, _arena.Y + 2);
            T.equipLoadout(rider, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            T.equipLoadout(ally, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            M.attach(rider, M.newRecord("warhorse", { SkipTraits = true }));
            local rotR = ::new("scripts/skills/actives/rotation");
            local fwR = ::new("scripts/skills/actives/footwork");
            local dfR = ::new("scripts/skills/actives/darkflight");
            rider.getSkills().add(rotR);
            rider.getSkills().add(fwR);
            rider.getSkills().add(dfR);
            local rotA = ::new("scripts/skills/actives/rotation");
            ally.getSkills().add(rotA);
            rider.getSkills().update();
            ally.getSkills().update();

            local reachBefore = rider.getCurrentProperties().getReach();
            c.ok(M.getSkillBlock(dfR) != null, "darkflight blocked while mounted");
            c.eq(M.getSkillBlock(rotR), null, "rotation allowed before charge lock");

            // Verify cancelled charge movement lock (per user playtest revision):
            // legacy lock effect auto-releases st.Locked=false, never sets IsRooted or MovementAPCostAdditional,
            // preserves full Reach & rotation/footwork, while darkflight stays blocked while mounted and Turn.Charged blocks 2nd charge / wheel.
            T.givePerk(rider, "scripts/skills/perks/perk_pale_wheel_about");
            local st = M.getState(rider);
            st.Locked = true;
            st.Turn.Charged = true;
            rider.getSkills().add(::new("scripts/skills/effects/pale_mounted_charge_lock_effect"));
            rider.getSkills().update();

            local cp = rider.getCurrentProperties();
            c.eq(st.Locked, false, "cancelled charge lock auto-releases st.Locked to false");
            c.eq(cp.IsRooted, false, "post-charge MUST NOT set IsRooted");
            c.eq(cp.getReach(), reachBefore, "post-charge preserves full mounted Reach (not halved)");
            c.eq(cp.MovementAPCostAdditional, 0, "cancelled charge lock adds 0 MovementAPCostAdditional (normal movement allowed)");
            c.eq(M.getSkillBlock(rotR), null, "rotation allowed after charge (lock cancelled)");
            c.eq(M.getSkillBlock(fwR), null, "footwork allowed after charge (lock cancelled)");
            c.ok(M.getSkillBlock(dfR) != null, "darkflight remains blocked while mounted");
            c.ok(M.getChargeBlock(rider) != null, "Turn.Charged still blocks second charge in same turn");
            local wh = rider.getSkills().getSkillByID(M.WheelID);
            c.ok(wh != null && wh.getBlock() != null, "Turn.Charged still blocks same-turn Wheel About");

            T.despawnUnit(rider);
            T.despawnUnit(ally);
        });
        _next();
    };

    // #06: Mentor staff exempt from AP tax; non-weapon attacks do NOT receive mount reach.
    local function test_06_staff_tax_and_nonweapon_reach( _arena, _next )
    {
        T.caseRun(6, "test_06_staff_tax_and_nonweapon_reach", function(c)
        {
            local rider = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 3);
            local target = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 3, _arena.Y + 3);
            T.equipLoadout(rider, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            M.attach(rider, M.newRecord("warhorse", { SkipTraits = true }));
            rider.getSkills().update();

            // Regular weapon skill IS taxed (+1 AP without Mounted Combat).
            local slash = rider.getSkills().getSkillByID("actives.slash");
            c.ok(slash != null, "arming sword grants slash");
            if (slash != null)
            {
                local baseSlashAP = slash.getBaseValue("ActionPointCost");
                c.eq(slash.getActionPointCost(), baseSlashAP + 1, "unperked mainhand slash pays +1 AP mount tax");
            }

            // Equip Pale Staff and check tax exemption.
            local staff = null;
            try { staff = ::new("scripts/items/weapons/pale_staff"); } catch (eS) { staff = null; }
            if (staff != null)
            {
                T.equipLoadout(rider, "scripts/items/weapons/pale_staff", null, "scripts/items/armor/linen_tunic", null);
                local taxed = M.getTaxedSkills(rider, M.getState(rider));
                c.eq(taxed.len(), 0, "pale_staff skills completely exempt from mount AP tax");
                local strike = rider.getSkills().getSkillByID("actives.pale_soul_strike");
                if (strike != null)
                    c.eq(strike.getActionPointCost(), strike.getBaseValue("ActionPointCost"), "pale_soul_strike has 0 mount AP tax");
            }
            else
            {
                c.ok(false, "pale_staff script failed to instantiate");
            }

            // Non-weapon attack (hand_to_hand / IsWeaponSkill=false) must NOT receive mounted reach.
            T.equipLoadout(rider, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            rider.getSkills().update();
            local racial = rider.getSkills().getSkillByID(M.RacialID);
            c.eq(racial.m.AppliedReach, 2, "horse grants +2 AppliedReach on update");
            local nonWeaponSk = ::new("scripts/skills/actives/hand_to_hand");
            rider.getSkills().add(nonWeaponSk);
            local atkDesc = M.describeAttack(nonWeaponSk, rider);
            c.eq(atkDesc.Slot, null, "hand_to_hand has null weapon slot");
            local propsUse = rider.getSkills().buildPropertiesForUse(nonWeaponSk, target);
            local propsBase = rider.getCurrentProperties();
            c.eq(propsUse.Reach, propsBase.Reach - 2, "non-weapon skill subtracts +2 mount reach");

            T.despawnUnit(rider);
            T.despawnUnit(target);
        });
        _next();
    };

    // #09: Serialization roundtrip (bound record, wreck, unknown mount preservation, legacy bro, item streams).
    local function test_09_save_roundtrip_records( _arena, _next )
    {
        T.caseRun(9, "test_09_save_roundtrip_records", function(c)
        {
            // A: Record pack/unpack with armor and damage (must NOT heal on normalize).
            local rec = M.newRecord("knight_warhorse", { SkipTraits = true, Dur = 41, Rides = false, FactoryGiven = true, Source = "craft", CareDay = 12, ArmorCareDay = 11 });
            local arm = M.newArmorRecord("knight_barding", { Val = 73, CareDay = 11, Source = "loot" });
            c.eq(M.putArmor(rec, arm), true, "putArmor knight_barding onto knight_warhorse");
            local packed = M.pack(rec);
            local unpacked = M.unpack(packed);
            c.eq(unpacked.UID, rec.UID, "UID roundtrip exact");
            c.eq(unpacked.Mount, "knight_warhorse", "Mount ID roundtrip exact");
            c.eq(unpacked.Dur, 41, "damaged Dur=41 NOT healed on unpack");
            c.eq(unpacked.DurMax, 95, "DurMax stays 95");
            c.eq(unpacked.Rides, false, "Rides=false roundtrip exact");
            c.eq(unpacked.Armor, "knight_barding", "Armor ID roundtrip exact");
            c.eq(unpacked.ArmorVal, 73, "ArmorVal=73 NOT healed on unpack");
            c.eq(unpacked.FactoryGiven, true, "FactoryGiven=true roundtrip exact");
            c.eq(unpacked.CareDay, 12, "CareDay=12 roundtrip exact");

            // B: Unknown mount ID preserved without crashing, cannot be ridden.
            local unk = M.unpack("V=i1|UID=sm_unk1|Mount=sfuture_dragon|Dur=i50|DurMax=i50|CustomX=skeepme");
            c.ok(unk != null, "unknown mount record unpacks safely");
            c.eq(M.isKnown(unk), false, "isKnown false for unknown mount");
            c.eq(unk.CustomX, "keepme", "unknown future key preserved verbatim");

            // C: Real item onSerialize / onDeserialize via in-memory stream (zero disk save writes).
            local mItem = M.makeMountItem(rec);
            local ms = T.newMemStream();
            mItem.onSerialize(ms);
            ms.resetRead();
            local mItem2 = ::new("scripts/items/misc/pale_mount_item");
            mItem2.onDeserialize(ms);
            c.eq(mItem2.getRecord().UID, rec.UID, "mount item binary stream UID exact");
            c.eq(mItem2.getRecord().Dur, 41, "mount item binary stream Dur exact");
            c.eq(mItem2.getRecord().ArmorVal, 73, "mount item binary stream ArmorVal exact");

            local aItem = M.makeArmorItem(arm);
            local as = T.newMemStream();
            aItem.onSerialize(as);
            as.resetRead();
            local aItem2 = ::new("scripts/items/misc/pale_mount_armor_item");
            aItem2.onDeserialize(as);
            c.eq(aItem2.getRecord().UID, arm.UID, "armor item binary stream UID exact");
            c.eq(aItem2.getRecord().Val, 73, "armor item binary stream Val exact");

            // D: Wreck roundtrip.
            local wreck = M.makeWreck(M.newRecord("bone_warhorse", { SkipTraits = true }));
            local wreck2 = M.unpack(M.pack(wreck));
            c.eq(wreck2.Wreck, true, "Wreck flag survives roundtrip");
            c.eq(wreck2.Dur, 10, "Wreck Dur = 20% of 50 = 10");

            // E: Legacy bro with no flag.
            local roster = ::World.getPlayerRoster().getAll();
            if (roster.len() > 0)
            {
                local bro = roster[0];
                local prev = M.getBoundRecord(bro);
                M.saveRecord(bro, null);
                c.eq(M.getBoundRecord(bro), null, "legacy bro with no flag returns null");
                if (prev != null)
                    M.saveRecord(bro, prev);
            }
        });
        _next();
    };

    // #11: Weight impact W (head+body only), 50%, family caps, Iron Juggernaut precedence, ram/weapon separation.
    local function test_11_weight_impact_and_juggernaut( _arena, _next )
    {
        T.caseRun(11, "test_11_weight_impact_and_juggernaut", function(c)
        {
            local r = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 4);
            T.equipLoadout(r, "scripts/items/weapons/greatsword", null, "scripts/items/armor/coat_of_plates", "scripts/items/helmets/full_helm");
            T.setExactArmorWeight(r, 62);
            c.eq(M.getWeight(r), 62, "armor weight reads 62");
            // Equipping a different weapon must NOT alter M.getWeight.
            local wBefore = M.getWeight(r);
            T.equipLoadout(r, "scripts/items/weapons/dagger", null, "scripts/items/armor/coat_of_plates", "scripts/items/helmets/full_helm");
            T.setExactArmorWeight(r, 62);
            c.eq(M.getWeight(r), wBefore, "mainhand weapon excluded from W");

            // Mass contribution is continuous across armor classes.
            local t3HorseHooves = M.ram({ Family = "horse", Tier = 3, Distance = 4, Turned = false, WheelBonus = false, Startled = false, Weight = 62, Hooves = true, Braced = false });
            local t3HorsePlain = M.ram({ Family = "horse", Tier = 3, Distance = 4, Turned = false, WheelBonus = false, Startled = false, Weight = 62, Hooves = false, Braced = false });
            local t2HorseLightW24 = M.ram({ Family = "horse", Tier = 2, Distance = 3, Turned = false, WheelBonus = false, Startled = false, Weight = 24, IsHeavy = false, Hooves = true, Braced = false });
            local t2HorseHeavyW24 = M.ram({ Family = "horse", Tier = 2, Distance = 3, Turned = false, WheelBonus = false, Startled = false, Weight = 24, IsHeavy = true, Hooves = true, Braced = false });
            local t2WolfHooves = M.ram({ Family = "wolf", Tier = 2, Distance = 4, Turned = false, WheelBonus = false, Startled = false, Weight = 23, Hooves = true, Braced = false });
            local wolfCap = M.ram({ Family = "wolf", Tier = 3, Distance = 4, Turned = false, WheelBonus = false, Startled = false, Weight = 40, Hooves = true, Braced = false });
            local camelCap = M.ram({ Family = "camel", Tier = 2, Distance = 3, Turned = false, WheelBonus = false, Startled = false, Weight = 72, Hooves = true, Braced = false });
            local houndCap = M.ram({ Family = "hellhound", Tier = 3, Distance = 4, Turned = false, WheelBonus = false, Startled = false, Weight = 50, Hooves = true, Braced = false });
            local boarNoCap = M.ram({ Family = "boar", Tier = 3, Distance = 3, Turned = false, WheelBonus = false, Startled = false, Weight = 65, Hooves = true, Braced = false });

            c.eq(t3HorseHooves.Weight, 20, "mass-based impact: t3HorseHooves.Weight = 20");
            c.eq(t3HorseHooves.Total, 56, "mass-based impact: t3HorseHooves.Total = 56");
            c.eq(t3HorsePlain.Total, 50, "mass-based impact: t3HorsePlain.Total = 50");
            c.eq(t2HorseLightW24.Weight, 5, "mass-based impact: t2HorseLightW24.Weight = 5");
            c.eq(t2HorseHeavyW24.Weight, 5, "mass-based impact: t2HorseHeavyW24.Weight = 5");
            c.eq(t2WolfHooves.Total, 29, "mass-based impact: t2WolfHooves.Total = 29");
            c.eq(wolfCap.Weight, 13, "mass-based impact: wolfCap.Weight = 13");
            c.eq(camelCap.Weight, 23, "mass-based impact: camelCap.Weight = 23");
            c.eq(houndCap.Weight, 16, "mass-based impact: houndCap.Weight = 16");
            c.eq(boarNoCap.Weight, 21, "mass-based impact: boarNoCap.Weight = 21");
            local serpentNoCap = M.ram({ Family = "serpent", Tier = 3, Distance = 3, Turned = false, WheelBonus = false, Startled = false, Weight = 60, IsHeavy = true, Hooves = true, Braced = false });
            c.eq(serpentNoCap.Weight, 19, "mass-based impact: serpentNoCap.Weight = 19");
            foreach (fid, fdef in M.Families)
            {
                c.eq(fdef.ImpactCap, null, "family " + fid + " ImpactCap == null");
                if (fdef.Charge != null)
                {
                    c.eq(fdef.Charge.AP, 5, "family " + fid + " Charge.AP == 5");
                }
            }

            // Reforged footmen may spawn with Battle Forged. Establish the unmodified baseline first.
            if (r.getSkills().hasSkill("perk.battle_forged")) r.getSkills().removeByID("perk.battle_forged");
            r.getSkills().update();
            c.ok(!r.getSkills().hasSkill("perk.battle_forged"),"unforged loadout baseline");
            // Verify live M.getLoadWeight includes weapon + offhand + bag (100%) + accessory pet (-10),
            // while M.getWeight / M.isLight / small-mount LimitWeight remain strictly Head + Body armor only!
            T.equipLoadout(r, "scripts/items/weapons/arming_sword", "scripts/items/shields/wooden_shield", "scripts/items/armor/linen_tunic", null);
            T.setExactArmorWeight(r, 24);
            local bagSword = ::new("scripts/items/weapons/arming_sword");
            r.getItems().addToBag(bagSword);
            local petAcc = ::new("scripts/items/accessory/wardog_item");
            r.getItems().equip(petAcc);
            local wArm24 = M.getWeight(r);
            local swPen = -r.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand).getStaminaModifier();
            local shPen = -r.getItems().getItemAtSlot(::Const.ItemSlot.Offhand).getStaminaModifier();
            local bagPen = -bagSword.getStaminaModifier();
            local petPen = -petAcc.getStaminaModifier();
            local expectedLoadW = 24 + swPen + shPen + bagPen + petPen;
            c.eq(wArm24, 24, "M.getWeight stays strictly 24 (Head+Body only) despite sword+shield+bag+pet");
            c.eq(petPen, 10, "accessory pet stamina penalty reads 10");
            c.eq(M.getLoadWeight(r), expectedLoadW, "M.getLoadWeight sums armor+weapon+shield+100%bag+pet (" + expectedLoadW + ")");
            c.ok(expectedLoadW > M.WeightLimit, "total loadWeight (" + expectedLoadW + ") exceeds 30 while armor weight is 24");
            // Small mount weight limit STILL uses armor weight (24 <= 30), NOT total load weight!
            c.eq(M.checkRide(r, "dire_mount_wolf").OK, true, "small mount limit stays armor-only (24<=30 even with loadW=" + expectedLoadW + ")");

            // Equipment includes inventory. The armor class does not switch mass coefficients.
            c.eq(M.hasPerk(r, "Hooves"), false, "rider starts without Iron Hooves");
            local bareRec = M.newRecord("warhorse", { SkipTraits = true });
            M.attach(r, bareRec);
            r.getFlags().set("PaleBodyMass",80);
            c.eq(M.getEntityMass(r),80 + 60 + expectedLoadW + M.getTraitMassBonus(r),"live mounted body override");
            r.getFlags().set("PaleEntityMass",0);
            c.eq(M.getEntityMass(r),0,"live zero override");
            c.eq(M.ramInput(r,M.getState(r),4,false,false).AttackerMass,0,"live override reaches skill input");
            r.getFlags().remove("PaleEntityMass");
            r.getFlags().remove("PaleBodyMass");
            c.eq(M.isLight(r), true, "bare horse with armor=24 remains Light Cav even when loadW=" + expectedLoadW + " > 30");
            c.eq(M.getState(r).MountFatMax, M.calcMountFatigueMax("warhorse", "", expectedLoadW, false), "MountFatMax deducts floor(loadW*0.50)");
            c.eq(M.ram(M.ramInput(r, M.getState(r), 4, false, false)).Weight, (80 + expectedLoadW + M.getTraitMassBonus(r)) * 23 / 100, "mass-based impact: full mounted mass = (80 + expectedLoadW + M.getTraitMassBonus(r)) * 23 / 100");
            T.givePerk(r, "scripts/skills/perks/perk_pale_iron_hooves");
            c.eq(M.ram(M.ramInput(r, M.getState(r), 4, false, false)).Weight, (80 + expectedLoadW + M.getTraitMassBonus(r)) * 33 / 100, "mass-based impact: full mounted mass = (80 + expectedLoadW + M.getTraitMassBonus(r)) * 33 / 100");
            local medRec = M.newRecord("warhorse", { SkipTraits = true });
            M.putArmor(medRec, M.newArmorRecord("mail_barding"));
            M.attach(r, medRec);
            c.eq(M.isLight(r), false, "mail_barding horse with armor=24 becomes Heavy Cav");
            c.eq(M.ram(M.ramInput(r, M.getState(r), 4, false, false)).Weight, (86 + expectedLoadW + M.getTraitMassBonus(r)) * 33 / 100, "mass-based impact: full mounted mass = (86 + expectedLoadW + M.getTraitMassBonus(r)) * 33 / 100");
            r.getSkills().removeByID(M.Perk.Hooves);
            c.eq(M.ram(M.ramInput(r, M.getState(r), 4, false, false)).Weight, (86 + expectedLoadW + M.getTraitMassBonus(r)) * 23 / 100, "mass-based impact: full mounted mass = (86 + expectedLoadW + M.getTraitMassBonus(r)) * 23 / 100");
            local beforeForged = M.getEntityMass(r);
            T.givePerk(r, "scripts/skills/perks/perk_battle_forged");
            c.eq(M.getEntityMass(r),beforeForged+8,"live 24 armor adds 8 despite saddle, weapons, pet and bag");
            c.eq(M.ramInput(r,M.getState(r),4,false,false).AttackerMass,beforeForged+8,"live attack mass");
            c.eq(M.collisionTarget({},r).TargetMass,beforeForged+8,"live defense mass");
            c.eq(M.getEntityMass(r,null,true),beforeForged+8-66,"live dismount excludes horse and saddle");
            r.getItems().unequip(petAcc);
            r.getItems().removeFromBag(bagSword);
            T.setExactArmorWeight(r, 62);

            T.despawnUnit(r);
        });
        _next();
    };

    // #12: Paladin with Iron Juggernaut (IsImmuneToKnockBackAndGrab) can still be pulled off mount at <50% Dur.
    local function test_12_paladin_pull_dismount( _arena, _next )
    {
        T.caseRun(12, "test_12_paladin_pull_dismount", function(c)
        {
            local pal = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 4, _arena.Y + 2);
            local hooker = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 2);
            T.equipLoadout(pal, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/coat_of_plates", "scripts/items/helmets/full_helm");
            T.equipLoadout(hooker, "scripts/items/weapons/billhook", null, "scripts/items/armor/linen_tunic", null);
            try { pal.getSkills().add(::new("scripts/skills/perks/perk_bgp_iron_juggernaut")); } catch (eJ) {}
            pal.getBaseProperties().IsImmuneToKnockBackAndGrab = true;
            pal.getSkills().update();
            c.eq(pal.getCurrentProperties().IsImmuneToKnockBackAndGrab, true, "paladin is innately grab-immune");

            local rec = M.newRecord("knight_warhorse", { SkipTraits = true, Dur = 30 }); // 30/81 = 37% < 50%
            M.attach(pal, rec);
            T.ensureVisible(hooker, pal.getTile());

            local hookSk = hooker.getSkills().getSkillByID("actives.hook");
            c.ok(hookSk != null, "billhook provides hook skill");
            if (hookSk != null)
            {
                local origTileID = pal.getTile().ID;
                c.eq(hookSk.onVerifyTarget(hooker.getTile(), pal.getTile()), true, "hook can target grab-immune paladin rider");
                local outcome = M.resolvePull(pal);
                c.eq(outcome, "dismount", "paladin <50% Dur is pulled off mount");
                c.eq(M.isMounted(pal), false, "paladin is now dismounted");
                c.eq(pal.getTile().ID, origTileID, "paladin stays on original tile");
            }
            T.despawnUnit(pal);
            T.despawnUnit(hooker);
        });
        _next();
    };

    // #16: Zombie & normal Ghost riding: ghost loses glide and regains on dismount, share halved, <50% pull dismounts.
    local function test_16_zombie_ghost_riding( _arena, _next )
    {
        T.caseRun(16, "test_16_zombie_ghost_riding", function(c)
        {
            // A: Zombie permanent undead rides bone_warhorse; rending_pounce blocked.
            local zom = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 5);
            zom.getFlags().set("PalePermanentUndead", true);
            zom.getFlags().set("undead", true);
            c.eq(M.getRiderKind(zom), "undead", "zombie classified as undead rider");
            c.eq(M.checkRide(zom, "bone_warhorse").OK, true, "undead can ride bone_warhorse");
            c.eq(M.checkRide(zom, "warhorse").OK, false, "undead cannot ride living warhorse");
            M.attach(zom, M.newRecord("bone_warhorse", { SkipTraits = true }));
            c.ok(zom.hasSprite("pale_mount_back") && zom.getSprite("pale_mount_back").Visible,
                "background-less undead rider finishes attaching its mount");
            c.ok("actives.pale_rending_pounce" in M.SkillRules && M.SkillRules["actives.pale_rending_pounce"].Mounted, "rending_pounce blocked while mounted");
            T.despawnUnit(zom);

            // B: Normal ghost riding physical undead mount: share halved, loses ghost movement, regains on dismount, <50% pull dismounts.
            local gh = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 4, _arena.Y + 5);
            gh.getFlags().set("PalePermanentUndead", true);
            gh.getFlags().set("undead", true);
            gh.getSkills().add(::new("scripts/skills/racial/ghost_racial"));
            gh.m.MaxTraversibleLevels = 3;
            gh.getSkills().update();
            c.eq(M.isGhostRider(gh), true, "ghost detected as ghost rider");

            local rec = M.newRecord("bone_warhorse", { SkipTraits = true, Dur = 20 }); // 20/50 = 40% < 50%
            M.attach(gh, rec);
            local st = M.getState(gh);
            c.eq(st.Rider, "ghost", "normal ghost state.Rider == ghost");
            c.approx(M.shareOf("horse", st.Rider), 17.5, 0.01, "ghost horse share halved to 17.5%");
            c.eq(gh.m.MaxTraversibleLevels, 1, "ghost loses 3-level glide while riding physical mount");
            c.ok("actives.pale_nether_step" in M.SkillRules && M.SkillRules["actives.pale_nether_step"].Mounted, "nether_step blocked while mounted");

            // Pull at <50% dismounts ghost and restores ghost movement levels!
            local res = M.resolvePull(gh);
            c.eq(res, "dismount", "ghost on physical mount at <50% Dur pulled off");
            c.eq(gh.m.MaxTraversibleLevels, 3, "ghost regains 3-level glide after dismount");
            T.despawnUnit(gh);
        });
        _next();
    };

    // #18: Saddle wear share cap 35%, direct pierce vs non-physical, 0 body armor, overflow, armor class costs.
    local function test_18_armor_split_boundary( _arena, _next )
    {
        T.caseRun(18, "test_18_armor_split_boundary", function(c)
        {
            // Boar HP share is 45%, but saddle body-wear share is capped at 35%.
            local boarSplit = M.split({ HP = 40, Wear = 100, Share = 45.0, Durability = 60, Saddle = 80, Direct = 0.3, Kind = "normal" });
            c.eq(boarSplit.Share, 18, "boar takes 45% HP share (18)");
            c.eq(boarSplit.SaddleShare, 35, "saddle wear share capped at 35% (35, not 45)");
            c.eq(boarSplit.RiderWear, 65, "rider body wear reduced to 65");

            // Full pierce physical (Wear=0, Direct=1.0): saddle shares 0, blocks 0, mount takes full share.
            local fullP = M.split({ HP = 40, Wear = 0, Share = 35.0, Durability = 50, Saddle = 120, Direct = 1.0, Kind = "normal" });
            c.eq(fullP.SaddleShare, 0, "no body wear => 0 saddle wear share");
            c.eq(fullP.SaddleBlock, 0, "100% pierce => 0 saddle block");
            c.eq(fullP.DurabilityLoss, 14, "100% pierce => full 14 durability loss");

            // Unarmored rider (Wear=0) with 30% pierce still lets saddle block mount damage.
            local noBody = M.split({ HP = 40, Wear = 0, Share = 35.0, Durability = 50, Saddle = 120, Direct = 0.3, Kind = "normal" });
            c.eq(noBody.SaddleShare, 0, "unarmored rider => 0 saddle wear share");
            c.eq(noBody.Pierce, 4, "30% pierce on 14 => 4");
            c.eq(noBody.SaddleBlock, 10, "saddle still blocks 10 mount dmg");
            c.eq(noBody.DurabilityLoss, 4, "mount loses 4 Dur");

            // Body armor overflow: actual body wear remaining 20 (incoming 80 clamped by engine to 20).
            local ov = M.split({ HP = 40, Wear = 20, Share = 35.0, Durability = 50, Saddle = 120, Direct = 0.3, Kind = "normal" });
            c.eq(ov.SaddleShare, 7, "actual wear 20 * 35% = 7");
            c.eq(ov.RiderWear, 13, "rider body armor takes remaining 13");

            // Last 1 point of saddle armor.
            local last1 = M.split({ HP = 40, Wear = 20, Share = 35.0, Durability = 50, Saddle = 1, Direct = 0.3, Kind = "normal" });
            c.eq(last1.SaddleShare, 1, "last 1 point absorbs 1 wear");
            c.eq(last1.SaddleBlock, 0, "0 saddle left to block mount dmg");
            c.eq(last1.DurabilityLoss, 14, "mount takes full 14");

            // Rider perks protect the rider only: saddle and mount lose as much as if he had none of them.
            local raw = M.split({ HP = 20, Wear = 40, RawHP = 40, RawWear = 80, Share = 35.0, Durability = 50, Saddle = 120, Direct = 0.3, Kind = "normal" });
            c.eq(raw.RiderWear, 26, "rider keeps his own perk-reduced wear (40 - 14)");
            c.eq(raw.SaddleShare + raw.SaddleBlock, 38, "saddle loses 28 + 10 from the unreduced hit");
            c.eq(raw.RiderHP, 13, "rider keeps his own perk-reduced hitpoint loss (20 - 7)");
            c.eq(raw.DurabilityLoss, 4, "mount durability also follows the unreduced hit");
            local zero = M.split({ HP = 0, Wear = 0, RawHP = 20, RawWear = 0, Share = 35.0, Durability = 50, Saddle = 0, Direct = 0.3, Kind = "normal" });
            c.eq(zero.DurabilityLoss, 7, "mount is still hurt when perks bring the rider's own loss down to 0");

            local rider = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 2);
            local foe = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 3, _arena.Y + 2);
            T.equipLoadout(rider, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/mail_hauberk", null);
            T.equipLoadout(foe, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            T.setExactArmorWeight(rider, 10);
            local record = M.newRecord("knight_warhorse", { SkipTraits = true });
            M.putArmor(record, M.newArmorRecord("knight_barding"));
            M.attach(rider, record);
            local skills = rider.getSkills(), slash = foe.getSkills().getSkillByID("actives.slash"), body = rider.getItems().getItemAtSlot(::Const.ItemSlot.Body);
            foreach (id in ["perk.battle_forged", "perk.nimble", "perk.rf_poise", "perk.rf_man_of_steel"])
                skills.removeByID(id);
            local strike = function( _fixed, _saddle )
            {
                rider.setHitpoints(rider.getHitpointsMax());
                body.m.Condition = body.m.ConditionMax;
                record.Dur = record.DurMax;
                record.ArmorVal = _saddle;
                skills.update();
                local e = slash.getExpectedDamage(rider), hit = T.makePhysicalHit(100, 80, 0.4, ::Const.BodyPart.Body);
                if (!_fixed)
                    delete hit.PaleMountFixed;
                rider.onDamageReceived(foe, slash, hit);
                return { Saddle = _saddle - record.ArmorVal, Dur = record.DurMax - record.Dur, Body = body.m.ConditionMax - body.m.Condition, HP = rider.getHitpointsMax() - rider.getHitpoints(), Forecast = e.HitpointDamage + e.DirectDamage + e.ArmorDamage };
            };
            foreach (setup in [[false, 150], [true, 150], [false, 0]])
            {
                local fixed = setup[0], plain = strike(fixed, setup[1]);
                c.ok(plain.Saddle >= (setup[1] > 0 ? 28 : 0) && plain.Body > 0 && plain.Dur >= (setup[1] > 0 ? 1 : 8), "unperked hit: saddle " + plain.Saddle + ", durability " + plain.Dur + ", body armor " + plain.Body);
                foreach (entry in [["perk_battle_forged", "Body"], ["perk_nimble", "Body"], ["perk_rf_poise", "Body"], ["perk_rf_man_of_steel", "HP"]])
                {
                    local perk = T.givePerk(rider, "scripts/skills/perks/" + entry[0]), id = perk.getID(), res = strike(fixed, setup[1]);
                    c.eq(res.Saddle, plain.Saddle, entry[0] + " gives the saddle no reduction (fixed=" + fixed + ")");
                    c.eq(res.Dur, plain.Dur, entry[0] + " gives the mount no reduction (saddle=" + setup[1] + ")");
                    c.approx(res.Forecast, plain.Forecast, 0.01, entry[0] + " is not in the AI damage estimate, which feeds the mount split");
                    c.ok(res[entry[1]] < plain[entry[1]], entry[0] + " still protects the rider: " + entry[1] + " " + plain[entry[1]] + " -> " + res[entry[1]]);
                    skills.removeByID(id);
                    skills.update();
                }
            }

            // The saddle never counts as the rider's own armor: armor, weight and every armor perk read the same as on foot.
            local ride = M.getState(rider), readings = function( _riding )
            {
                ride.Riding = _riding;
                body.m.Condition = body.m.ConditionMax;
                record.ArmorVal = 150;
                skills.update();
                local ret = [rider.getArmor(::Const.BodyPart.Body), rider.getItems().getStaminaModifier([::Const.ItemSlot.Body, ::Const.ItemSlot.Head])];
                foreach (name in ["perk_battle_forged", "perk_nimble", "perk_rf_poise", "perk_rf_man_of_steel"])
                {
                    local perk = T.givePerk(rider, "scripts/skills/perks/" + name), id = perk.getID();
                    local p = skills.buildPropertiesForBeingHit(foe, slash, T.makePhysicalHit(100, 80, 0.4, ::Const.BodyPart.Body));
                    ret.extend([p.DamageReceivedArmorMult, p.DamageReceivedRegularMult, p.DamageReceivedDirectMult]);
                    skills.removeByID(id);
                    skills.update();
                }
                ride.Riding = true;
                return ret;
            };
            local onFoot = readings(false), inSaddle = readings(true), text = "";
            foreach (i, value in onFoot)
            {
                c.approx(inSaddle[i], value, 0.0001, "armor reading " + i + " is the same on foot and with a full saddle");
                text += " " + ::Math.round(value * 1000) * 0.001;
            }
            c.note("armor readings:" + text);
            T.despawnUnit(rider);
            T.despawnUnit(foe);

            // Non-physical soul skills excluded from split.
            c.ok("actives.pale_soul_strike" in M.NonPhysicalSkills, "pale_soul_strike in NonPhysicalSkills");
            c.ok("actives.pale_ghost_touch" in M.NonPhysicalSkills, "pale_ghost_touch in NonPhysicalSkills");
            c.eq(M.isPhysicalHit(null, { BodyPart = 0 }), false, "DoT without MV_PropertiesForUse is non-physical");

            // Saddle armor class costs & charge range penalty.
            c.eq(M.ArmorClasses.light.ChargeFatigue, 2, "light armor +2 charge fat");
            c.eq(M.ArmorClasses.medium.ChargeFatigue, 3, "medium armor +3 charge fat");
            c.eq(M.ArmorClasses.medium.Initiative, -5, "medium armor -5 init");
            c.eq(M.ArmorClasses.heavy.ChargeFatigue, 6, "heavy armor +6 charge fat");
            c.eq(M.ArmorClasses.heavy.Initiative, -10, "heavy armor -10 init");
            c.eq(M.ArmorClasses.medium.MountFatPenalty, 6, "medium armor -6 mount fatigue cap, +6 ram weight");
            c.eq(M.ArmorClasses.heavy.MountFatPenalty, 12, "heavy armor -12 mount fatigue cap, +12 ram weight");
            c.eq(M.ArmorClasses.heavy.ChargeRange, -1, "heavy armor -1 max charge range");
            if ("carpet_saddle" in M.Armors)
                c.eq(M.Armors.carpet_saddle.ChargeFatigue, -2, "carpet_saddle -2 charge fat");
        });
        _next();
    };

    // #19: Light/heavy classification (30/31, armor class, weapon swap invariant) & first-2-tile AP refund.
    local function test_19_light_heavy_refund( _arena, _next )
    {
        T.caseRun(19, "test_19_light_heavy_refund", function(c)
        {
            local r = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 2);
            T.equipLoadout(r, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);

            // Horse: W=30 + no armor => light; W=30 + light armor => light; W=31 + no armor => heavy; W=30 + medium armor => heavy.
            T.setExactArmorWeight(r, 30);
            M.attach(r, M.newRecord("warhorse", { SkipTraits = true }));
            c.eq(M.isLight(r), true, "horse W=30 no armor => light");

            local recLightA = M.newRecord("warhorse", { SkipTraits = true });
            M.putArmor(recLightA, M.newArmorRecord("linen_caparison"));
            M.attach(r, recLightA);
            c.eq(M.isLight(r), true, "horse W=30 light armor => light");

            // Weapon swap does not change light/heavy.
            T.equipLoadout(r, "scripts/items/weapons/greatsword", null, "scripts/items/armor/linen_tunic", null);
            T.setExactArmorWeight(r, 30);
            c.eq(M.isLight(r), true, "weapon swap to greatsword keeps light");

            T.setExactArmorWeight(r, 31);
            c.eq(M.isLight(r), false, "horse W=31 => heavy");

            T.setExactArmorWeight(r, 30);
            local recMedA = M.newRecord("warhorse", { SkipTraits = true });
            M.putArmor(recMedA, M.newArmorRecord("mail_barding"));
            M.attach(r, recMedA);
            c.eq(M.isLight(r), false, "horse W=30 medium armor => heavy");

            // Wolf/hyena/hellhound/spider always light; boar always heavy.
            c.eq(M.Families.wolf.Light, "always", "wolf always light");
            c.eq(M.Families.hyena.Light, "always", "hyena always light");
            c.eq(M.Families.hellhound.Light, "always", "hellhound always light");
            c.eq(M.Families.spider.Light, "always", "spider always light");
            c.eq(M.Families.boar.Light, "never", "boar always heavy");

            // First-2-tile AP refund logic (including split moves & 1-AP minimum & teleport no-refund).
            c.eq(M.lightRefund(2), 1, "2-AP step refunds 1");
            c.eq(M.lightRefund(3), 1, "3-AP step refunds 1");
            c.eq(M.lightRefund(1), 0, "1-AP step refunds 0 (min 1 AP spent)");

            T.setExactArmorWeight(r, 20);
            M.attach(r, M.newRecord("dire_mount_wolf", { SkipTraits = true }));
            local st = M.getState(r);
            st.Turn = M.newTurnState();
            r.setActionPoints(9);
            // Move 1: 1 tile (paid 2 AP) -> AP 7 -> refunded +1 => 8.
            r.setActionPoints(7);
            M.onStep(r, st, r.getTile(), 2, 4);
            M.onMoved(r, st, r.getTile());
            c.eq(r.getActionPoints(), 8, "split move 1st tile refunds 1 AP (7->8)");
            c.eq(st.Turn.Refunded, 1, "Refunded=1");
            // Move 2: 2 tiles (paid 2 AP each) -> AP 4 -> only 2nd tile refunded (+1 => 5), 3rd tile gets 0.
            r.setActionPoints(4);
            M.onStep(r, st, r.getTile(), 2, 4);
            M.onStep(r, st, r.getTile(), 2, 4);
            M.onMoved(r, st, r.getTile());
            c.eq(r.getActionPoints(), 5, "split move 2nd tile refunds +1, 3rd tile refunds 0 (4->5)");
            c.eq(st.Turn.Refunded, 2, "total refunded capped at 2");
            // Teleport (charge/wheel) does not refund.
            st.Turn = M.newTurnState();
            r.setActionPoints(5);
            st.OwnTeleport = true;
            M.onMoved(r, st, r.getTile());
            st.OwnTeleport = false;
            c.eq(r.getActionPoints(), 5, "teleport move gives 0 light refund");

            T.despawnUnit(r);
        });
        _next();
    };

    // #21: Mounted Archery (bow/throwing/light xbow/heavy xbow/handgonne/spider, running shot >=2, backtrack, wait).
    local function test_21_mounted_archery( _arena, _next )
    {
        T.caseRun(21, "test_21_mounted_archery", function(c)
        {
            local archer = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 1, _arena.Y + 3);
            local target = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 5, _arena.Y + 3);
            T.equipLoadout(archer, "scripts/items/weapons/hunting_bow", null, "scripts/items/armor/linen_tunic", null);
            T.setExactArmorWeight(archer, 10);
            M.attach(archer, M.newRecord("warhorse", { SkipTraits = true }));
            local st = M.getState(archer);
            local startT = archer.getTile();
            st.Turn = M.newTurnState();
            st.Turn.StartTile = startT;

            local qs = archer.getSkills().getSkillByID("actives.quick_shot");
            c.ok(qs != null, "hunting bow has quick_shot");
            if (qs != null)
            {
                local baseAP = qs.getBaseValue("ActionPointCost");
                c.eq(qs.getActionPointCost(), baseAP + 1, "bow pays +1 AP without Mounted Archery");
                local baseFat = qs.getBaseValue("FatigueCost"), shotFat = baseFat + M.floor(baseFat * 0.25).tointeger();
                c.eq(qs.m.FatigueCost, shotFat, "mounted shot costs +25% fatigue (" + baseFat + " -> " + shotFat + ")");
                archer.getSkills().update();
                c.eq(qs.m.FatigueCost, shotFat, "shot fatigue surcharge does not stack over updates");

                // Riding costs -10 while standing and -20 (jolt) after moving.
                st.Turn.Moved = true;
                local pNoArch = archer.getSkills().buildPropertiesForUse(qs, target);
                st.Turn.Moved = false;
                local pStill = archer.getSkills().buildPropertiesForUse(qs, target);
                st.Riding = false;
                local pFoot = archer.getSkills().buildPropertiesForUse(qs, target);
                st.Riding = true;
                c.approx(pFoot.RangedSkill - pStill.RangedSkill, 10.0, 0.1, "unperked standing shot = -10 RSk");
                c.approx(pFoot.RangedSkill - pNoArch.RangedSkill, 20.0, 0.1, "unperked moved jolt = -20 RSk");

                // Add Mounted Archery: 0 AP tax, +5 hit, running shot +20% dmg when net >= 2.
                T.givePerk(archer, "scripts/skills/perks/perk_pale_mounted_archery");
                c.eq(qs.getActionPointCost(), baseAP, "Mounted Archery exempts bow AP tax");
                st.Turn.Moved = true;
                local pArchMoved = archer.getSkills().buildPropertiesForUse(qs, target);
                c.approx(pFoot.RangedSkill - pArchMoved.RangedSkill, 15.0, 0.1, "Mounted Archery nets -15 RSk after moving (-20 jolt, +5 perk)");
                st.Turn.Moved = false;
                c.approx(archer.getSkills().buildPropertiesForUse(qs, target).RangedSkill - pStill.RangedSkill, 5.0, 0.1, "Mounted Archery gives +5 RSk while standing");
                st.Turn.Moved = true;

                // Verify involuntary teleport while OwnTile==null resets StartTile (anti-swap-cheese),
                // then restore voluntary StartTile=startT + OwnTile=dest2 to test true >=2-tile running shot.
                local dest2 = ::Tactical.getTileSquare(_arena.X + 3, _arena.Y + 3);
                st.Turn.OwnTile = null;
                T.placeAt(archer, dest2.SquareCoords.X, dest2.SquareCoords.Y);
                c.eq(st.Turn.StartTile.ID, dest2.ID, "involuntary teleport before moving resets StartTile to prevent swap cheese");

                st.Turn.StartTile = startT;
                st.Turn.OwnTile = dest2;
                c.eq(M.isRunningShot(archer, st), true, "net dist >= 2 activates running shot");
                local pRun = archer.getSkills().buildPropertiesForUse(qs, target);
                c.approx(pRun.DamageTotalMult / pArchMoved.DamageTotalMult, 1.2, 0.01, "bow running shot gives +20% DamageTotalMult");

                // Backtrack to dist 1 => running shot inactive.
                local dest1 = ::Tactical.getTileSquare(_arena.X + 2, _arena.Y + 3);
                T.placeAt(archer, dest1.SquareCoords.X, dest1.SquareCoords.Y);
                st.Turn.StartTile = startT;
                st.Turn.OwnTile = dest1;
                c.eq(M.isRunningShot(archer, st), false, "backtracking to dist 1 disables running shot");

                // Once shot is rolled, ShotUsed=true prevents second running shot.
                T.placeAt(archer, dest2.SquareCoords.X, dest2.SquareCoords.Y);
                st.Turn.StartTile = startT;
                st.Turn.OwnTile = dest2;
                M.onAttackRolled(qs, { User = archer, Target = target });
                c.eq(st.Turn.ShotUsed, true, "first shot consumes running shot");
                local pAfter = archer.getSkills().buildPropertiesForUse(qs, target);
                c.approx(pAfter.DamageTotalMult, pArchMoved.DamageTotalMult, 0.01, "second shot gets no +20% dmg");
            }

            // Throwing: running shot gives +20% dmg like bows and crossbows, no hit bonus.
            T.equipLoadout(archer, "scripts/items/weapons/javelin", null, "scripts/items/armor/linen_tunic", null);
            st.Turn = M.newTurnState();
            st.Turn.StartTile = startT;
            st.Turn.OwnTile = archer.getTile(); // dist 2 from startT, dist 2 from target at X+5
            st.Turn.Moved = false;
            local thr = archer.getSkills().getSkillByID("actives.throw_javelin");
            if (thr != null)
            {
                local pThrRun = archer.getSkills().buildPropertiesForUse(thr, target);
                st.Turn.ShotUsed = true;
                local pThrBase = archer.getSkills().buildPropertiesForUse(thr, target);
                c.approx(pThrRun.RangedSkill - pThrBase.RangedSkill, 0.0, 0.1, "throwing running shot gives no hit bonus");
                c.approx(pThrRun.DamageTotalMult / pThrBase.DamageTotalMult, 1.2, 0.01, "throwing running shot gives +20% DamageTotalMult");
            }

            // Running shot covers bows, crossbows and throwing weapons, not firearms.
            foreach (entry in [["hunting_bow", true], ["light_crossbow", true], ["crossbow", true], ["javelin", true], ["throwing_axe", true], ["oriental/handgonne", false]])
                c.eq(M.isRunningShotWeapon(::new("scripts/items/weapons/" + entry[0])), entry[1], entry[0] + " running shot damage = " + entry[1]);

            // Crossbow & Handgonne reload after move.
            st.Turn.Moved = true;
            T.equipLoadout(archer, "scripts/items/weapons/light_crossbow", null, "scripts/items/armor/linen_tunic", null);
            local rLight = archer.getSkills().getSkillByID("actives.reload_bolt");
            if (rLight != null)
                c.eq(M.getSkillBlock(rLight), null, "light crossbow allowed to reload after moving");

            T.equipLoadout(archer, "scripts/items/weapons/heavy_crossbow", null, "scripts/items/armor/linen_tunic", null);
            local rHeavy = archer.getSkills().getSkillByID("actives.reload_bolt");
            if (rHeavy != null)
                c.ok(M.getSkillBlock(rHeavy) != null, "heavy crossbow blocked from reloading after moving");

            T.equipLoadout(archer, "scripts/items/weapons/oriental/handgonne", null, "scripts/items/armor/linen_tunic", null);
            local rGun = archer.getSkills().getSkillByID("actives.reload_handgonne");
            if (rGun != null)
                c.ok(M.getSkillBlock(rGun) != null, "handgonne blocked from reloading after moving");

            // Spider ranged jolt/tax contract.
            c.eq(M.Families.spider.RangedTaxFree, true, "spider ranged tax free");
            c.eq(M.Families.spider.Jolt, -15, "spider jolt=-15");
            c.eq(M.getShotJolt({ Turn = { Moved = false }, Family = M.Families.spider }), -10, "spider standing shot = -10 like other mounts");
            c.eq(M.getShotJolt({ Turn = { Moved = true }, Family = M.Families.spider }), -15, "spider moved shot = -15");

            T.despawnUnit(archer);
            T.despawnUnit(target);
        });
        _next();
    };

    // #45: Light mount weight limit 29/30/31, Brawny invariant, positive stamina modifier as 0, pre-battle walk fallback.
    local function test_45_light_mount_weight_limit( _arena, _next )
    {
        T.caseRun(45, "test_45_light_mount_weight_limit", function(c)
        {
            local r = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 4);
            T.equipLoadout(r, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", "scripts/items/helmets/aketon_cap");

            T.setExactArmorWeight(r, 29);
            c.eq(M.checkRide(r, "dire_mount_wolf").OK, true, "W=29 allowed on wolf");
            T.setExactArmorWeight(r, 30);
            c.eq(M.checkRide(r, "dire_mount_wolf").OK, true, "W=30 allowed on wolf (exact boundary)");
            T.setExactArmorWeight(r, 31);
            local res31 = M.checkRide(r, "dire_mount_wolf");
            c.eq(res31.OK, false, "W=31 rejected on wolf");
            c.ok(res31.Reason.find("31 / 30") != null, "rejection reason displays 31 / 30");
            c.eq(M.checkRide(r, "warhorse").OK, true, "W=31 still allowed on horse");

            // Brawny perk MUST NOT lower M.getWeight.
            try { r.getSkills().add(::new("scripts/skills/perks/perk_brawny")); r.getSkills().update(); } catch (eB) {}
            c.eq(M.getWeight(r), 31, "Brawny perk does not reduce armor weight");
            c.eq(M.checkRide(r, "dire_mount_wolf").OK, false, "Brawny cannot bypass W=31 limit");

            // Positive stamina modifier on helmet must be treated as 0 (not offsetting body armor -31).
            local head = r.getItems().getItemAtSlot(::Const.ItemSlot.Head);
            if (head != null)
            {
                head.m.StaminaModifier = 5;
                head.m.BBF_BaseStaminaModifier <- 5;
                c.eq(M.getWeight(r), 31, "positive StaminaModifier treated as 0 (weight stays 31)");
            }

            // All four light-only families enforce LimitWeight=true; horse/camel/boar enforce false.
            foreach (fam in ["wolf", "hyena", "hellhound", "spider"])
                c.eq(M.Families[fam].LimitWeight, true, fam + " has LimitWeight=true");
            foreach (fam in ["horse", "camel", "boar"])
                c.eq(M.Families[fam].LimitWeight, false, fam + " has LimitWeight=false");

            T.despawnUnit(r);
        });
        _next();
    };

    // #55: Saddle armor condition thresholds (>50%, ==50%, 1, 0, repair to 1), 0-armor disables specials but keeps class weight.
    local function test_55_saddle_armor_thresholds( _arena, _next )
    {
        T.caseRun(55, "test_55_saddle_armor_thresholds", function(c)
        {
            c.eq(M.armorCondition("knight_barding", 81), "完好", "81/160 (>50%) is intact");
            c.eq(M.armorCondition("knight_barding", 80), "破损", "80/160 (==50%) is damaged");
            c.eq(M.armorCondition("knight_barding", 1), "破损", "1/160 is damaged");
            c.eq(M.armorCondition("knight_barding", 0), "已失效", "0/160 is broken/disabled");

            local r = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 3, _arena.Y + 4);
            T.equipLoadout(r, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            T.setExactArmorWeight(r, 15);
            local rec = M.newRecord("knight_warhorse", { SkipTraits = true });
            M.putArmor(rec, M.newArmorRecord("knight_barding", { Val = 1 }));
            M.attach(r, rec);
            local st = M.getState(r);

            // At Val=1: active armor valid, BlocksSpears active, heavy class penalties apply.
            c.ok(M.getActiveArmor(st) != null && M.getActiveArmor(st).BlocksSpears, "Val=1 keeps BlocksSpears active");
            c.eq(M.isLight(r), false, "Val=1 heavy armor makes horse heavy");
            c.eq(M.chargeRange(st), 3, "Val=1 heavy armor reduces horse range 4->3");
            c.eq(M.chargeCost(st).Fatigue, 35, "Val=1 heavy armor adds +6 mount charge fatigue (29+6=35)");

            // At Val=0: active armor null (BlocksSpears off), heavy class penalties RETAINED!
            rec.ArmorVal = 0;
            c.eq(M.getActiveArmor(st), null, "Val=0 disables active armor specials");
            c.eq(M.isLight(r), false, "Val=0 heavy armor STILL makes horse heavy");
            c.eq(M.chargeRange(st), 3, "Val=0 heavy armor STILL reduces range 4->3");
            c.eq(M.chargeCost(st).Fatigue, 35, "Val=0 heavy armor STILL adds +6 mount charge fatigue");

            // Repaired back to Val=1: active armor restored.
            rec.ArmorVal = 1;
            c.ok(M.getActiveArmor(st) != null && M.getActiveArmor(st).BlocksSpears, "repaired to Val=1 restores BlocksSpears");

            // BoneRepair metadata retained on armor def even at Val=0.
            c.eq(M.Armors.bone_barding.BoneRepair, true, "bone_barding retains BoneRepair");

            T.despawnUnit(r);
        });
        _next();
    };

    // #56: Exact damage split ledger (Wear=80, HP=40, S=14 across 0/30/50/70/100% direct, brace vs slay, M=1, 3-strike sequence).
    local function test_56_split_exact_ledger( _arena, _next )
    {
        T.caseRun(56, "test_56_split_exact_ledger", function(c)
        {
            // Base scenario: Wear=80, HP=40, Share=35%, Dur=65, Saddle=120.
            local s0 = M.split({ HP = 40, Wear = 80, Share = 35.0, Durability = 65, Saddle = 120, Direct = 0.0, Kind = "normal" });
            c.eq(s0.RiderHP, 26, "0% direct RiderHP=26");
            c.eq(s0.RiderWear, 52, "0% direct RiderWear=52");
            c.eq(s0.SaddleShare, 28, "0% direct SaddleShare=28");
            c.eq(s0.SaddleBlock, 14, "0% direct SaddleBlock=14 (full block)");
            c.eq(s0.DurabilityLoss, 0, "0% direct DurabilityLoss=0");

            local s30 = M.split({ HP = 40, Wear = 80, Share = 35.0, Durability = 65, Saddle = 120, Direct = 0.3, Kind = "normal" });
            c.eq(s30.RiderHP, 26, "30% normal RiderHP=26");
            c.eq(s30.SaddleShare + s30.SaddleBlock, 38, "30% normal SaddleTotal=38");
            c.eq(s30.DurabilityLoss, 4, "30% normal DurLoss=4");

            local br30 = M.split({ HP = 40, Wear = 80, Share = 35.0, Durability = 65, Saddle = 120, Direct = 0.3, Kind = "brace" });
            c.eq(br30.RiderHP, 26, "30% brace RiderHP=26");
            c.eq(br30.MountDamage, 18, "30% brace M=floor(14*1.35)=18");
            c.eq(br30.SaddleShare + br30.SaddleBlock, 41, "30% brace SaddleTotal=41");
            c.eq(br30.DurabilityLoss, 5, "30% brace DurLoss=5");
            local br30NoA = M.split({ HP = 40, Wear = 80, Share = 35.0, Durability = 65, Saddle = 0, Direct = 0.3, Kind = "brace" });
            c.eq(br30NoA.DurabilityLoss, 18, "30% brace no saddle DurLoss=18");
            local sw30NoA = M.split({ HP = 40, Wear = 80, Share = 35.0, Durability = 65, Saddle = 0, Direct = 0.3, Kind = "spearwall" });
            c.eq(sw30NoA.DurabilityLoss, 23, "30% spearwall no saddle DurLoss=23 (floor(14 * 1.70))");
            c.approx(M.getSkeletalPiercingMult(M.Mounts.bone_warhorse, null, { DamageType = ::Const.Damage.DamageType.Piercing }), 0.50, 0.001, "skeletal mount melee piercing mult == 0.50");
            c.approx(M.getSkeletalPiercingMult(M.Mounts.bone_warhorse, { isRanged = @() true }, { DamageType = ::Const.Damage.DamageType.Piercing }), 0.33, 0.001, "skeletal mount ranged piercing mult == 0.33");
            c.approx(M.getSkeletalPiercingMult(M.Mounts.bone_warhorse, null, { DamageType = ::Const.Damage.DamageType.Blunt }), 1.0, 0.001, "skeletal mount blunt mult == 1.0");
            c.approx(M.getSkeletalPiercingMult(M.Mounts.rotten_warhorse, null, { DamageType = ::Const.Damage.DamageType.Piercing }), 1.0, 0.001, "rotten mount has no skeletal piercing resist");

            local sl30 = M.split({ HP = 40, Wear = 80, Share = 35.0, Durability = 65, Saddle = 120, Direct = 0.3, Kind = "slay" });
            c.eq(sl30.RiderHP, 13, "30% slay RiderHP=floor(26*0.5)=13");
            c.eq(sl30.MountDamage, 28, "30% slay M=28");
            c.eq(sl30.SaddleShare + sl30.SaddleBlock, 42, "30% slay SaddleTotal=42");
            c.eq(sl30.DurabilityLoss, 14, "30% slay DurLoss=14");
            local sl30NoA = M.split({ HP = 40, Wear = 80, Share = 35.0, Durability = 65, Saddle = 0, Direct = 0.3, Kind = "slay" });
            c.eq(sl30NoA.DurabilityLoss, 28, "30% slay no saddle DurLoss=28");

            // Thick bone armor reduces 30% -> 15%: normal uses 15% (Pierce=2), slay floors at 50% (Pierce=14).
            local thickN = M.split({ HP = 40, Wear = 80, Share = 35.0, Durability = 65, Saddle = 120, Direct = 0.15, Kind = "normal" });
            local thickS = M.split({ HP = 40, Wear = 80, Share = 35.0, Durability = 65, Saddle = 120, Direct = 0.15, Kind = "slay" });
            c.eq(thickN.Pierce, 2, "thick bone normal 15% pierce=2");
            c.eq(thickS.Pierce, 14, "thick bone slay floors direct at 50% => pierce=14");

            // 70% direct slay keeps 70% (>50%): floor(28 * 0.7) = 19.
            local sl70 = M.split({ HP = 40, Wear = 80, Share = 35.0, Durability = 65, Saddle = 120, Direct = 0.7, Kind = "slay" });
            c.eq(sl70.DurabilityLoss, 19, "70% slay DurLoss=19");

            // M=1, Direct=30%: Pierce=1, SaddleBlock=0, DurLoss=1 (no extra saddle block deduction).
            local m1 = M.split({ HP = 3, Wear = 0, Share = 35.0, Durability = 50, Saddle = 100, Direct = 0.3, Kind = "normal" });
            c.eq(m1.MountDamage, 1, "HP=3 Share=35% => M=1");
            c.eq(m1.Pierce, 1, "M=1 Direct=30% => Pierce=1");
            c.eq(m1.SaddleBlock, 0, "M=1 Direct=30% => SaddleBlock=0");
            c.eq(m1.DurabilityLoss, 1, "M=1 Direct=30% => DurLoss=1");

            // Zero HP & zero Wear vs zero HP & 80 Wear.
            local zBoth = M.split({ HP = 0, Wear = 0, Share = 35.0, Durability = 50, Saddle = 100, Direct = 0.3, Kind = "normal" });
            c.eq(zBoth.DurabilityLoss, 0, "0 HP 0 Wear => 0 DurLoss");
            c.eq(zBoth.SaddleShare, 0, "0 HP 0 Wear => 0 SaddleShare");
            local zHP = M.split({ HP = 0, Wear = 80, Share = 35.0, Durability = 50, Saddle = 100, Direct = 0.3, Kind = "normal" });
            c.eq(zHP.DurabilityLoss, 0, "0 HP 80 Wear => 0 DurLoss");
            c.eq(zHP.SaddleShare, 28, "0 HP 80 Wear => SaddleShare=28");

            // Draft 35 Section 12.3 three consecutive slay strikes on T3 horse (Dur=65, Saddle=120): 14, 14, 20 -> 17/0.
            local dRem = 65, aRem = 120;
            local losses = [];
            for (local i = 0; i < 3; ++i)
            {
                local res = M.split({ HP = 40, Wear = 80, Share = 35.0, Durability = dRem, Saddle = aRem, Direct = 0.3, Kind = "slay" });
                losses.push(res.DurabilityLoss);
                dRem -= res.DurabilityLoss;
                aRem -= (res.SaddleShare + res.SaddleBlock);
            }
            c.eq(losses[0], 14, "slay strike 1 DurLoss=14");
            c.eq(losses[1], 14, "slay strike 2 DurLoss=14");
            c.eq(losses[2], 20, "slay strike 3 DurLoss=20");
            c.eq(dRem, 17, "after 3 slay strikes Dur remaining=17");
            c.eq(aRem, 0, "after 3 slay strikes Saddle remaining=0");

            // Low-durability overkill with lossMult < 1.0 (e.g. skeletal piercing resist or tough traits) must still kill the mount.
            local low5 = M.split({ HP = 1200, Wear = 0, Share = 30.0, Durability = 5, Saddle = 0, Direct = 1.0, Kind = "normal", LossMult = 0.85 });
            c.eq(low5.DurabilityLoss, 5, "Dur=5 overkill with LossMult=0.85 kills mount");
            local low1 = M.split({ HP = 100, Wear = 0, Share = 35.0, Durability = 1, Saddle = 0, Direct = 1.0, Kind = "normal", LossMult = 0.50 });
            c.eq(low1.DurabilityLoss, 1, "Dur=1 hit with LossMult=0.50 kills mount instead of stalling at 0");
            c.eq(low1.Share, 1, "rider still receives at most remaining mount durability as mitigation share");
        });
        _next();
    };

    // #72: a consecrated weapon or a crusader hurts an undead mount 25% more, whoever rides it; never twice.
    local function test_72_holy_weapons_vs_undead_mounts( _arena, _next )
    {
        T.caseRun(72, "test_72_holy_weapons_vs_undead_mounts", function(c)
        {
            local S = ::PaleSovereign, bane = "racial.pale_crusader_bane_undead";
            local foe = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 3, _arena.Y + 2);
            local wound = function( _mount, _undeadRider, _weapon, _crusader )
            {
                local rider = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 2);
                T.equipLoadout(rider, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
                foreach (id in ["perk.battle_forged", "perk.nimble", "perk.rf_poise", "perk.rf_man_of_steel"])
                    rider.getSkills().removeByID(id);
                if (_undeadRider)
                    rider.getFlags().add("undead");
                rider.getBaseProperties().Hitpoints = 500;
                local record = M.newRecord(_mount, { SkipTraits = true });
                record.ArmorVal = 0;
                M.attach(rider, record);
                rider.getSkills().update();
                rider.setHitpoints(rider.getHitpointsMax());
                rider.getItems().getItemAtSlot(::Const.ItemSlot.Body).m.Condition = 0;
                T.equipLoadout(foe, "scripts/items/weapons/" + _weapon, null, "scripts/items/armor/linen_tunic", null);
                foe.getSkills().removeByID(bane);
                if (_crusader)
                    foe.getSkills().add(::new("scripts/skills/racial/pale_crusader_bane_undead_racial"));
                foe.getSkills().update();
                local slash = foe.getSkills().getSkillByID("actives.slash"), props = foe.getSkills().buildPropertiesForUse(slash, rider);
                local hit = T.makePhysicalHit(::Math.round(60 * props.DamageTotalMult), 0, 1.0, ::Const.BodyPart.Body);
                delete hit.PaleMountFixed;
                delete hit.PaleMountPhysical;
                hit.MV_PropertiesForUse <- props;
                local out = { Mult = M.getHolyMountMult(rider, M.getState(rider), slash, hit) };
                rider.onDamageReceived(foe, slash, hit);
                out.HolyHP <- "FHHit" in hit ? hit.FHHit.HP[6] : 0;
                out.HolyDur <- "FHHit" in hit ? hit.FHHit.MountHP : 0;
                out.Dur <- record.DurMax - record.Dur;
                out.HP <- rider.getHitpointsMax() - rider.getHitpoints();
                T.despawnUnit(rider);
                return out;
            };
            local plain = "arming_sword", holy = "pale_crusader_sword";
            foreach (undead in [false, true])
            {
                local who = undead ? "undead rider" : "living rider", norm = wound("rotten_warhorse", undead, plain, false);
                c.ok(norm.Dur >= 12, who + ": a plain sword costs the mount " + norm.Dur);
                c.approx(norm.Mult, 1.0, 0.001, who + ": no bonus for a plain sword");
                foreach (setup in [[holy, false], [plain, true], [holy, true]])
                {
                    local res = wound("rotten_warhorse", undead, setup[0], setup[1]), what = who + ", " + setup[0] + ", crusader " + setup[1];
                    c.approx(res.Mult,1.0,0.001,what+" no global holy multiplier");
                    c.approx(res.Dur-res.HolyDur,norm.Dur,1.0,what+" mount physical share");
                    c.approx(res.HP-res.HolyHP,norm.HP,1.0,what+" rider physical share");
                    if (setup[0]==holy)
                    {
                        c.ok(res.HolyDur>0 && res.HolyDur<=12,what+" mount gets only the split holy packet");
                        c.ok(res.HolyHP>=5 && res.HolyHP<=18,what+" rider gets the separate holy packet");
                    }
                    else c.ok(!res.HolyDur && !res.HolyHP,what+" racial alone adds no packet");
                }
            }
            c.approx(wound("knight_warhorse", false, holy, true).Mult, 1.0, 0.001, "a living mount fears no holy weapon");
            local fallen = ::new("scripts/items/weapons/named/named_pale_crusader_sword");
            S.desecrateCrusaderItem(fallen);
            c.eq(S.isConsecratedItem(fallen), false, "a desecrated weapon has lost the bonus");

            // Every undead mount obeys the rule and says so; no living one does.
            local count = 0;
            foreach (id, def in M.Mounts)
            {
                local told = false;
                foreach (line in def.TraitText)
                    if (line.find("畏圣") == 0) told = true;
                c.ok(!told, id + " legacy universal weakness removed");
                c.ok(id in ::Elemental.MountRows && ::Elemental.MountRows[id].len()==8,id+" separate mount resistances");
                if (def.Undead) ++count;
            }
            c.ok(count >= 17, count + " undead mounts");
            local shown = 0;
            foreach (line in ::new("scripts/items/weapons/pale_crusader_mace").getTooltip())
                if ("text" in line && line.text.find("圣光附伤 +10–14") != null && line.text.find("对亡灵另加 4") != null) ++shown;
            c.eq(shown, 1, "the weapon tooltip shows the bonus once");
            T.despawnUnit(foe);
        });
        _next();
    };

    // #69: a monk's extra kick waits until the first one has set its man down. Killing him in flight crashed the game.
    local function test_69_extra_kick_waits_for_landing( _arena, _next )
    {
        local c = T.newChecker(), title = "test_69_extra_kick_waits_for_landing", notes = "";
        local bar = ::Tactical.TurnSequenceBar, rand = ::Math.rand, schedule = ::Time.scheduleEvent;
        if (typeof bar == "instance") bar = bar.get();
        local isActive = bar.isActiveEntity;
        local restore = function()
        {
            bar.isActiveEntity <- isActive;
            ::Math.rand <- rand;
            ::Time.scheduleEvent <- schedule;
        };
        local kickOnce = function( _unseen, _held, _then )
        {
            local line = T.findStraightLine(_arena, 3);
            local spot = function( _i ) { return line.Tiles[_i].SquareCoords; };
            local monk = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, spot(0).X, spot(0).Y);
            local man = T.spawnUnit("scripts/entity/tactical/humans/peasant", ::Const.Faction.Enemy, spot(1).X, spot(1).Y);
            T.equipLoadout(monk);
            T.equipLoadout(man);
            man.getBaseProperties().IsImmuneToKnockBackAndGrab = _held;
            man.getSkills().update();
            T.givePerk(monk, "scripts/skills/perks/perk_bp_aug_monk_training");
            monk.setActionPoints(9);
            monk.setFatigue(0);
            local from = man.getTile();
            T.ensureVisible(monk, from);
            local kick = monk.getSkills().getSkillByID("actives.bp_aug.monk_kick"), onUse = kick.onUse, run = { Kicks = 0, Flight = 0, When = "" };
            kick.onUse <- function( _user, _tile )
            {
                run.Kicks += 1;
                run.When += " " + ::Math.round(::Time.getRealTimeF() * 1000) + (::Tactical.getNavigator().isTravelling(man) ? "f" : "s");
                local ret = onUse.call(this, _user, _tile);
                if (run.Kicks == 1 && man.isAlive()) man.setHitpoints(1);
                return ret;
            };
            // Every roll of a hundred succeeds.
            ::Math.rand <- function( ... ) { return vargv.len() == 2 && vargv[0] == 1 && vargv[1] == 100 ? 1 : (vargv.len() == 2 ? rand(vargv[0], vargv[1]) : rand()); };
            bar.isActiveEntity <- function( _e ) { return true; };
            // Out of the player's sight the extra blow follows after one tick instead of 450.
            if (_unseen) ::Time.scheduleEvent <- function( _unit, _time, _func, _data ) { return schedule.call(::Time, _unit, _time == 450 ? 1 : _time, _func, _data); };
            local began = ::Time.getRealTimeF(), done = false, watch = null;
            watch = function( _tag )
            {
                if (done || ::MSU.isNull(man) || !man.isAlive() || man.isDying() || !::Tactical.getNavigator().isTravelling(man)) return;
                run.Flight = ::Time.getRealTimeF() - began;
                ::Time.scheduleEvent(::TimeUnit.Real, 5, watch, null);
            };
            try
            {
                c.ok(kick.use(from), "the kick is made");
                run.When += " travelling " + ::Tactical.getNavigator().isTravelling(man) + " at " + man.getTile().getDistanceTo(from);
                watch(null);
            }
            catch (eKick)
            {
                done = true;
                throw eKick;
            }
            T.waitUntilIdle(function()
            {
                done = true;
                restore();
                run.Alive <- man.isAlive() && !man.isDying();
                run.Moved <- run.Alive ? man.getTile().getDistanceTo(from) : 0;
                if (run.Alive) T.despawnUnit(man);
                T.despawnUnit(monk);
                _then(run);
            });
        };
        local step = function( _unseen, _held, _then )
        {
            try { kickOnce(_unseen, _held, _then); }
            catch (err)
            {
                restore();
                c.ok(false, "exception: " + err);
                T.finishCase(69, title, c);
                _next();
            }
        };
        step(false, false, function( _seen )
        {
            c.ok(_seen.Moved > 0, "a lightly armored man is kicked away: " + _seen.Moved);

            step(true, true, function( _held )
            {
                c.eq(_held.Kicks, 2, "who stands his ground gets the extra kick");
                c.eq(_held.Alive, false, "and falls to it");
                step(true, false, function( _unseen )
                {
                    foreach (r in [_seen, _held, _unseen]) notes += " [kicks " + r.Kicks + " alive " + r.Alive + " moved " + r.Moved + " flight " + ::Math.round(r.Flight * 1000) + " " + r.When + "]";
                    c.note(notes);
                    c.eq(_unseen.Kicks, 1, "nobody kicks him where he is no more");
                    c.eq(_unseen.Alive, true, "so he lands alive");
                    T.finishCase(69, title, c);
                    _next();
                });
            });
        });
    };

    T.registerGroup(mod, "g1a", {
        Title = "P1 Core Charge, Split, Dismount, Lock, Light/Heavy & Archery",
        Kind = "tactical",
        Scenario = "scenario.pale_sovereign",
        Seed = "CAVTESTG1A",
        ArenaW = 10,
        ArenaH = 7,
        OnTactical = function( _ts, _arena, _done )
        {
            T.runSeq([
                function(next) { test_01_charge_ram_cooldown(_arena, next); },
                function(next) { test_03_dismount_triggers(_arena, next); },
                function(next) { test_04_spearwall_zoc_wheel(_arena, next); },
                function(next) { test_05_charge_lock_no_root(_arena, next); },
                function(next) { test_06_staff_tax_and_nonweapon_reach(_arena, next); },
                function(next) { test_09_save_roundtrip_records(_arena, next); },
                function(next) { test_11_weight_impact_and_juggernaut(_arena, next); },
                function(next) { test_12_paladin_pull_dismount(_arena, next); },
                function(next) { test_16_zombie_ghost_riding(_arena, next); },
                function(next) { test_18_armor_split_boundary(_arena, next); },
                function(next) { test_19_light_heavy_refund(_arena, next); },
                function(next) { test_21_mounted_archery(_arena, next); },
                function(next) { test_45_light_mount_weight_limit(_arena, next); },
                function(next) { test_55_saddle_armor_thresholds(_arena, next); },
                function(next) { test_56_split_exact_ledger(_arena, next); },
                function(next) { test_72_holy_weapons_vs_undead_mounts(_arena, next); },
                function(next) { test_69_extra_kick_waits_for_landing(_arena, next); }
            ], _done);
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
