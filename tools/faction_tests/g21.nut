local mod = ::Hooks.register("z_tmp_cavalry_test_g21", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod, "g21", {
        Title = "New game and accounts",
        Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15",
        OnWorld = function( world, done )
        {
            local F = S.FH;
            T.caseRun(211, "test_211_map", function(c)
            {
                c.ok(F.Ready && F.Enabled && !F.IsPreSim, "initialized");
                c.ok(F.D.Stages[0] && F.D.Stages[1], "stage one");
                local n = ::World.FactionManager.getFactionsOfType(::Const.FactionType.NobleHouse).len();
                local south = ::World.EntityManager.getSettlements().filter(@(_,s) ::isKindOf(s, "city_state")).len();
                c.eq(F.hubs("north").len(),n,"nobles");
                c.eq(F.hubs("south").len(),south,"south");
                local court = F.getHub("court"), holy = F.getHub("holy"), map = {}, added = 0, reused = 0;
                c.ok(court != null && F.site(court).m.IsAttackable, "court attack");
                if (S.isCrusadersEnabled()) c.ok(holy != null && F.D.Stages[2], "holy stage");
                foreach (h in F.hubs())
                {
                    local s = F.site(h);
                    c.ok(s != null && F.of(s) == h, "binding " + h.UID);
                    c.ok(F.reconcile(h), "balanced");
                    c.eq(h.Balance.StrategicCrowns, F.Mints[h.Kind], "starting crowns");
                    if (!F.isLocation(h)) c.eq(s.m.AttachedLocationsMax, h.SavedCapacity + h.Added, "capacity");
                    foreach (a in h.Children)
                    {
                        local loc = F.entity(a.ID);
                        c.ok(loc != null, "present " + a.Role);
                        c.ok(!(loc.getTile().ID in map), "unique slot");
                        map[loc.getTile().ID] <- true;
                        c.eq(loc.getFlags().get("FH_Parent"),h.UID,"parent");
                        if (!a.Reused)
                        {
                            c.ok(!loc.getTile().HasRoad, "clear of roads");
                            c.ok(loc.getTile().getDistanceTo(s.getTile()) >= 2, "separation");
                            ++added;
                        }
                        else ++reused;
                        if (F.isLocation(h))
                            foreach (owned in ::World.FactionManager.getFaction(h.Owner).getSettlements())
                                c.ok(owned.getID() != a.ID, "not in settlement list");
                    }
                }
                local frontier = F.hubs().filter(@(_,h) F.isFrontier(h.Kind)).len();
                c.eq(frontier,5,"five frontier hubs");
                c.eq(added + reused + F.D.Degraded.len(), 4*n + 4*south + (court != null ? 3 : 0) + (holy != null ? 3 : 0) + 3*frontier,"quota");
                c.Notes.push("north="+n+" south="+south+" add="+added+" reuse="+reused+" degraded="+F.D.Degraded.len());
            });
            T.caseRun(212, "test_212_accounting", function(c)
            {
                local h = F.hubs("north")[0], q = {};
                for (local i=0; i<10; ++i)
                {
                    local price = F.priceUnit(h,i<6?"foot":i<8?"crossbow":"knight",i>=8?"knight_warhorse":"");
                    F.plus(q,price.Cost);
                }
                c.eq(q.Armory,24,"public"); c.eq(q.Manpower,26,"men"); c.eq(q.WarhorsePool,32,"horse");
                local id = F.next("test");
                c.ok(F.reserve(h,id,q), "accepted");
                c.ok(F.reserve(h,id,q), "same hold");
                c.eq(h.Reserved.Armory,24,"held once");
                local r = F.commit(h,id,null,"sample");
                c.ok(r == F.commit(h,id,null,"sample"),"replay");
                c.eq(h.Balance.Armory,236,"only charged once");
                c.ok(!F.reserve(h,"bad",{Armory=-1}),"negative");
                c.ok(!F.reserve(h,"bad",{Armory=236}),"floor");
                c.ok(!F.reserve(h,"bad",{EaglePool=1}),"wrong pool");
                c.ok(F.reconcile(h),"accounting");
                local before = S.get("Reserve"), cap = S.reserveLimit();
                S.set("Reserve",cap+20); S.changeReserve(-3); S.changeReserve(6);
                c.eq(S.get("Reserve"),cap+17,"over capacity");
                S.set("Reserve",before);
            });
            T.caseRun(214, "test_214_guard_slots", function(c)
            {
                local full = { north=36, south=34, court=42, holy=33, barbarian=32, orc_bloodfang=34,
                               orc_mirefang=34, orc_skullsplitter=34, undead=40 };
                local ruined = { north=25, south=23, court=23, holy=29, barbarian=20, orc_bloodfang=22,
                                 orc_mirefang=22, orc_skullsplitter=22, undead=24 };
                foreach (h in F.hubs())
                {
                    c.eq(F.guardCount(h),full[h.Kind],h.UID+" full");
                    foreach (a in h.Children)
                        c.ok(a.Active && (F.isLocation(h) || F.entity(a.ID).isActive()),h.UID + " startup " + a.Role);
                    local masks = h.Kind == "court" ? [42,37,36,31,34,29,28,23] : null;
                    if (F.isFrontier(h.Kind))
                        masks=h.Kind=="undead"?[40,36,32,28,36,32,28,24]:h.Kind=="barbarian"?[32,28,28,24,28,24,24,20]:[34,30,30,26,30,26,26,22];
                    foreach (u in h.Roster)
                    {
                        local t = F.troop(h,u,::Const.Faction.Enemy);
                        c.ok(t.Script != "" && t.FH_UnitUID == u.UID,"troop "+u.Role);
                        foreach (air in [true,false]) foreach (riders in [true,false])
                        {
                            local profile = F.resolveUnit(h,u,air,riders);
                            c.ok(riders || profile.Mount == "" || u.Role == "grandmaster","foot eligibility");
                        }
                    }
                    for (local mask=0; mask<(1<<h.Children.len()); ++mask)
                    {
                        foreach (a in h.Children) a.Active = (mask & (1<<a.Index)) == 0;
                        if (masks != null) c.eq(F.guardCount(h),masks[mask],h.Kind+" mask "+mask);
                    }
                    c.eq(F.guardCount(h),ruined[h.Kind],h.Kind+" ruined");
                    foreach (a in h.Children) a.Active = true;
                }
            });
            T.caseRun(215, "test_215_supply", function(c)
            {
                local h = F.getHub("court"), slot = h.Children[0];
                slot.Pending.Stockpile = 20;
                slot.Pending.BatBrood = 60;
                slot.Pending.StrategicCrowns = 75;
                local gold = h.Balance.StrategicCrowns, bat = h.Balance.BatBrood;
                c.ok(F.sendNest(h,slot),"real party");
                local sh = F.D.Shipments[slot.Shipment], g = F.D.Parties[sh.PartyUID];
                c.eq(F.entity(g.ID).getFlags().get("FH_Cargo"),sh.ShipmentID,"bound manifest");
                c.ok(F.resolveShipment(sh,"delivered"),"delivered");
                c.ok(!F.resolveShipment(sh,"delivered"),"no replay");
                c.eq(h.Balance.StrategicCrowns,gold+75,"gold");
                c.eq(h.Balance.BatBrood,bat+60,"bats");
                c.ok(F.reconcile(h),"cargo ledger");
            });
            T.caseRun(213, "test_213_damage_and_roundtrip", function(c)
            {
                local h = F.hubs("north")[0], a = h.Children[0], loc = F.entity(a.ID);
                loc.setActive(false);
                c.ok(!loc.isActive() && !a.Active, "raid");
                loc.setActive(true);
                c.ok(!loc.isActive(), "no bypass");
                c.ok(!F.damageManagedFacility(a.UID,"test"), "no duplicate");
                c.eq(C.getRuined(F.site(h)).find(loc),null,"excluded from repair");

                local saved=::MSU.Class.SerializationEmulator(::MSU.System.Serialization.SerializationMetaData);
                F.save(saved);
                T.logPair("stream",{ fields=saved.getData().len(), unpackedFlags=1+2*saved.getData().len(), limit=65535 });
                local uid = h.UID;
                F.reset();
                c.ok(F.load(::MSU.Class.DeserializationEmulator(saved.getMetaData(),saved.getData())), "serialized state");
                F.rebind();
                c.ok(!F.getHub(uid).Children[0].Active && !loc.isActive(),"ruins restored");
                c.ok(F.reconcile(F.getHub(uid)),"ledger restored");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
