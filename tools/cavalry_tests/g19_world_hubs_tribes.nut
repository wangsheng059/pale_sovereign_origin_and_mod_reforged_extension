// Candidate-only probes. All campaign flags and equipment are confined to disposable worlds.
local mod=::Hooks.register("z_tmp_cavalry_test_g19","1.0.0","Frontier acceptance 19");
if (!("CavTestFastUIRegistered" in ::getroottable()))
{
    ::CavTestFastUIRegistered <- true;
    ::Hooks.registerJS("ui/mods/z_tmp_cavalry_fast_ui.js");
}
local observing=0;
mod.hook("scripts/factions/actions/build_orc_camp_action",function(q)
{
    q.onExecute = @(__original) function(_faction)
    {
        ++observing;
        local out=__original(_faction);
        --observing;
        return out;
    };
});
mod.hook("scripts/states/world_state",function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu",">mod_reforged",">mod_pale_sovereign",">mod_conquest",">mod_stronghold",">mod_elemental_reforged",">bbfusion_framework"],function()
{
    ::include("cavalry_tests/common");
    local T=::CavTest,S=::PaleSovereign,F=S.FH,M=S.Mounts,E=::Elemental,B=::BBFusion;
    local player=::Const.Faction.Player,enemy=::Const.Faction.Enemy;

    // The first unpaused simulation tick can already execute a native build action.
    // Snapshot the setup boundary, then account for actual new sites by world entity ID.
    local snapshots={}, populate=F.populateTribeCamps;
    F.populateTribeCamps=function()
    {
        local result=populate.call(this);
        if (!this.on("OrcHub") || T.PlanIndex in snapshots || this.minorOrcs()==null) return result;
        local snap={Initial={},Added={}};
        foreach (camp in this.minorOrcs().getSettlements())
            if (this.ordinaryCamp(camp,true)) snap.Initial[camp.getID()] <- true;
        snapshots[T.PlanIndex] <- snap;
        return result;
    };
    // Record the owner at addSettlement time. Action arguments may be weak references.
    local registered=F.registerTribeCamp;
    F.registerTribeCamp=function(fac,camp)
    {
        local result=registered.call(this,fac,camp);
        if (!(T.PlanIndex in snapshots) || this.IsPreSim || this.Loading || !this.on("OrcHub")) return result;
        local minor=this.minorOrcs();
        if (minor==null || fac.getID()!=minor.getID() || camp==null) return result;
        local id=camp.getID(), snap=snapshots[T.PlanIndex];
        if (id in snap.Initial || id in snap.Added || this.OrcCamps.find(camp.getTypeID())==null) return result;
        if (observing>0) snap.Added[id] <- true;
        T.logPair("native_expansion",{index=T.PlanIndex,day=::World.getTime().Days,site=id,type=camp.getTypeID(),native=observing});
        if (observing<=0)
            for (local i=1;i<12;++i)
            {
                local info=::getstackinfos(i);
                if (info==null) break;
                ::logInfo("[g19] "+i+" "+info.src+" "+info.func);
            }
        return result;
    };
    local normalize=F.normalize;
    local count=30, maps=0, sites=0, routes=0;
    F.normalize=function(raw,pale)
    {
        local settings=clone raw;
        foreach (key in F.Switches) settings[key]=true;
        settings.ElementalPhys=true;
        if (T.PlanIndex==count-3) {settings.GoblinEcology=false;settings.CrusaderLink=false;}
        if (T.PlanIndex==count-2) settings.CrisisLink=false;
        if (T.PlanIndex==count-1) {settings.OrcHub=false;settings.BarbarianHub=false;settings.UndeadHub=false;settings.ElementalPhys=false;}
        return normalize.call(this,settings,pale);
    };
    local start=T.logGroupStart, finish=T.logGroupDone;
    T.logGroupStart=function(id,title) { if (!this.PlanIndex) start.call(this,id,title); };
    T.logGroupDone=function(id) { if (this.Failed>0) this.Plans.resize(this.PlanIndex+1); if (this.PlanIndex+1==this.Plans.len()) finish.call(this,id); };
    local function verifyAllies(c,mgr)
    {
        local list=mgr.getFactionsOfType(::Const.FactionType.Orcs), groups={};
        c.eq(list.len(),4,"three warlords and the original orcs");
        local minor=mgr.getFaction(F.D.Front.MinorOrcs);
        c.ok(minor!=null && minor.getID()==mgr.getFactionOfType(::Const.FactionType.Orcs).getID(),"vanilla orcs remain first");
        c.ok(!minor.isAlliedWith(player) && F.tribeID(minor.getID())==null,"independent original orcs");
        groups[minor.getID()] <- "native";
        c.ok(mgr.m.Factions.len()<256,"world serialization capacity");
        foreach (k in F.Tribes)
        {
            local id=F.D.Front.Tribes[k], a=mgr.getFaction(id);
            c.ok(a!=null && a.getID()==id && a.getType()==::Const.FactionType.Orcs,"actual indexed faction "+k);
            c.ok(!(id in groups),"exclusive faction ID");groups[id] <- k;
            c.ok(!a.isAlliedWith(player),"hostile to player");
            foreach (b in list) if (a!=b) c.ok(!a.isAlliedWith(b.getID()),"truce initially off");
            foreach (b in mgr.getFactionsOfType(::Const.FactionType.RF_Beckoned))
                c.ok(a.isAlliedWith(b.getID()) && b.isAlliedWith(id),"beckoned bidirectional");
        }
    }
    local function verifyMap(c,index)
    {
        local mgr=::World.FactionManager,z=F.frontierState(), ids={}, localSites=0, roadCount=0;
        c.ok(F.Enabled && F.D.Stages[1] && !F.IsPreSim && !F.Creating && !F.Loading,"map complete");
        local before=F.D.Order.len(), factions=mgr.m.Factions.len();
        F.finishMap();
        c.eq(F.D.Order.len(),before,"idempotent finish");
        c.eq(mgr.m.Factions.len(),factions,"no second faction split");
        c.eq(F.on("BarbarianCrisis"),index<count-2,"crisis dependencies");
        c.eq(E.enabled(),index!=count-1,"locked combat setting");
        local north=F.factionOf(["Barbarians"]);
        if (index==count-1)
        {
            c.eq(mgr.getFactionsOfType(::Const.FactionType.Orcs).len(),1,"disabled single orc faction");
            c.eq(F.campLimit(north),null,"native camp limit");
            c.eq(F.minorOrcs(),null,"no separate minor system when disabled");
            c.eq(::Const.Tactical.Actor.WildWyvern.Hitpoints,580,"disabled original health");
            c.eq(::Const.World.Spawn.Troops.OrcSkyRaider.Strength,49,"disabled solo floor");
        }
        else
        {
            verifyAllies(c,mgr);
            c.eq(F.campLimit(north),14,"north regular cap");
            local census={}, labels={}, locations=[], extra=[], plan=F.tribePlan();
            F.populateTribeCamps();
            c.ok(plan.Filled && plan.Total>=20 && plan.Total<=25,"map target");
            c.eq(plan.Initial+plan.Added,plan.Total,"one-time deficit only");
            c.ok(F.tentCity("location.orc_settlement") && !F.tentCity("location.orc_camp"),"native sea of tents");
            foreach (k in F.Tribes)
            {
                local owner=F.tribeFaction(k), cap=F.campLimit(owner), total=0;
                foreach (camp in owner.getSettlements())
                {
                    if (F.campValid(camp))
                    {
                        local type=camp.getTypeID();
                        if (!(type in labels)) labels[type] <- 0;
                        ++labels[type];
                    }
                    if (!F.ordinaryCamp(camp,true)) continue;
                    c.ok(!(camp.getID() in census),"one camp address "+camp.getID());
                    census[camp.getID()] <- k;
                    c.eq(camp.getFaction(),owner.getID(),"camp faction "+k);
                    c.eq(camp.getFlags().get("FH_Tribe"),k,"camp affiliation "+k+" "+camp.getTypeID()+" #"+camp.getID());
                    c.ok(camp.getFlags().has("OrcBiome"),"camp terrain "+k+" "+camp.getTypeID());
                    locations.push(camp);
                    if (camp.getFlags().has("FH_AddedCamp"))
                    {
                        extra.push(camp);
                        c.ok(!camp.getTile().HasRoad,"off roads "+k);
                        c.ok(F.wildDistance(F.site(F.getHub(k)).getTile(),camp.getTile())!=null,"accessible "+k);
                        c.ok(camp.getBanner()=="fh_"+k+"_flag","clan banner "+k);
                        c.ok(camp.getResources()>0,"defenders have budget "+k);
                    }
                    ++total;
                }
                c.eq(total,F.activeCamps(owner),"active census "+k);
                c.ok(cap>=6 && cap<=9 && cap==plan.Limits[k],"independent camp cap "+k);
                c.eq(total,cap,"active ordinary camps "+k);
                c.ok(F.tribalActionReady(owner,"test.tribal.launch"),"two-camp dispatch threshold "+k);
                c.eq(F.tribeID(owner.getID()),k,"origin address");
            }
            c.eq(census.len(),plan.Total,"active ordinary total");
            local minor=F.minorOrcs(), nativeCount=0, guards=0;
            c.eq(F.campLimit(minor),null,"native expansion score");
            local snap=snapshots[index];
            c.eq(plan.MinorInitial+plan.MinorAdded,8,"native population at start");
            c.eq(snap.Initial.len(),8,"actual independent sites immediately after generation");
            foreach (camp in minor.getSettlements())
            {
                if (!F.ordinaryCamp(camp,true)) continue;
                local flags=camp.getFlags();
                ++nativeCount;
                c.ok(!(camp.getID() in census) && camp.getFaction()==minor.getID(),"native settlement unique");
                c.ok(F.nativeOrcBand(camp) && !flags.has("FH_Tribe") && !flags.has("OrcBiome") && !flags.has("FH_AddedCamp"),"independent camp");
                c.ok(camp.getBanner()!=null && camp.getBanner()!="" && camp.getBanner().find("fh_")!=0,"original banner");
                locations.push(camp);
                c.ok(camp.getID() in snap.Initial || camp.getID() in snap.Added,"site has a generation or native action receipt");
                if (!plan.MinorInitial && camp.getID() in snap.Initial) extra.push(camp);
                if (index==0 || plan.MinorAdded>0)
                {
                    camp.createDefenders();
                    c.ok(camp.getTroops().len()>0 && !flags.has("FH_LocalLine") && !flags.has("PaleFlightSpawnInjected"),"native garrison");
                    c.ok(!F.arrangeLocal(camp,"OrcDefenders",true),"skip frontier formations");
                    foreach (t in camp.getTroops())
                    {
                        c.ok(!("FH_Profile" in t) && !("PaleMountDecided" in t && t.PaleMountDecided) && t.Script.find("orc_rock_unhold")==null && t.Script.find("orc_bog_unhold")==null,"no tribal troops "+t.Script);
                        ++guards;
                    }
                }
            }
            c.eq(nativeCount,F.activeCamps(minor),"native census");
            c.eq(nativeCount,snap.Initial.len()+snap.Added.len(),"native settlements after action ticks");
            T.logPair("minor_census",{index=index,initial=plan.MinorInitial,added=plan.MinorAdded,built=snap.Added.len(),total=nativeCount,guards=guards});
            c.eq(extra.len(),plan.Added+(plan.MinorInitial?0:plan.MinorAdded),"saved supplements");
            foreach (x in extra)
            {
                local d=999;
                foreach (s in locations) if (s.getID()!=x.getID()) d=::Math.min(d,s.getTile().getDistanceTo(x.getTile()));
                c.ok(d>=7,"retained camp spacing #"+x.getID()+" d="+d);
                d=999;
                foreach (s in ::World.EntityManager.getSettlements())
                    if (s!=null && !::MSU.isNull(s) && s.isAlive()) d=::Math.min(d,s.getTile().getDistanceTo(x.getTile()));
                c.ok(d>=10,"civilian spacing #"+x.getID()+" d="+d);
            }
            local list="";
            foreach (type,n in labels) list+=type+"="+n+",";
            T.logPair("frontier_census",{index=index,total=census.len(),initial=plan.Initial,added=plan.Added,sites=list==""?"none":list});
            if (index==count-3)
            {
                c.ok(F.getHub("court")==null && z.Road.len()==0 && z.ExtortRivalTribe=="","no-court fallback");
                c.ok(!F.on("CrusaderLink") && F.getHub("holy")==null,"no holy headquarters");
            }
            if (index==count-2) c.eq(F.northernKeys().len(),10,"ordinary contracts stay enabled");
            if (F.getHub("court")!=null)
            {
                local last=0, court=F.site(F.getHub("court"));
                foreach (r in z.Road)
                {
                    local s=F.site(F.getHub(r.Kind)), distance=F.wildDistance(court.getTile(),s.getTile());
                    c.eq(r.Length,distance,"navigator road length "+r.Kind);
                    c.ok(distance>0 && distance>=last,"reachable ordered routes");
                    last=distance;++roadCount;
                }
                c.ok(roadCount>0 && z.ExtortRivalTribe==z.Road[0].Kind,"nearest campaign rival");
                c.ok(z.Smuggler!=0 && F.entity(z.Smuggler)!=null,"mire trade endpoint");
            }
        }
        foreach (k,v in F.Frontiers)
        {
            local h=F.getHub(k);
            if (index==count-1) {c.ok(h==null,"hub disabled "+k);continue;}
            c.ok(h!=null && F.isLocation(h) && F.freshHome(h),"legitimate location "+k);
            if (h==null) continue;
            local s=F.site(h);
            c.ok(s!=null && s.getFaction()==h.Original && F.of(s)==h,"site owner "+k);
            c.ok(!(h.ID in ids),"unique site");ids[h.ID] <- k;
            c.eq(h.Children.len(),3,"three facilities "+k);
            foreach (o in h.Children)
            {
                local e=F.entity(o.ID);
                c.ok(e!=null && !(o.ID in ids),"distinct child "+o.UID);
                ids[o.ID] <- o.UID;
                if (e!=null) c.ok(F.wildDistance(s.getTile(),e.getTile())!=null,"connected child "+o.UID);
            }
            c.ok(h.Prepared && h.Roster.len()>0,"retained garrison "+k);
            c.ok(F.reconcile(h),"balanced hub "+k);
            ++localSites;
        }
        c.eq(localSites,index==count-1?0:5,"complete hub map");
        if (index!=count-1) c.ok(::NorthMod.stone()!=null,"stone heroes spawned");
        foreach (p in F.D.Degraded) T.logPair("frontier_fallback",{index=index,slot=p});
        T.logPair("frontier_map",{seed=T.Plans[index].Seed,count=localSites,roads=roadCount,teams=factions,
            index=index,degraded=F.D.Degraded.len(),camps=F.activeCamps(north),north=z.NorthRelation,
            blood=index==count-1?0:F.activeCamps(F.tribeFaction("orc_bloodfang")),
            mire=index==count-1?0:F.activeCamps(F.tribeFaction("orc_mirefang")),
            scar=index==count-1?0:F.activeCamps(F.tribeFaction("orc_skullsplitter"))});
        ++maps;sites+=localSites;routes+=roadCount;
    }
    local function firstWorld(c)
    {
        local mgr=::World.FactionManager,z=F.frontierState();
        verifyAllies(c,mgr);
        local tableID=clone z.Tribes, nativeID=F.minorOrcs().getID(), n=F.activeCamps(F.minorOrcs()), quote=F.northPrice(F.NorthHearth.skald);
        local fields=::MSU.Class.SerializationEmulator(::MSU.System.Serialization.SerializationMetaData);
        F.save(fields);
        local factionStream=::MSU.Class.SerializationEmulator(::MSU.System.Serialization.SerializationMetaData);
        mgr.onSerialize(factionStream);
        local copy=::new("scripts/factions/faction_manager");
        copy.onDeserialize(::MSU.Class.DeserializationEmulator(factionStream.getMetaData(),factionStream.getData()));
        verifyAllies(c,copy);
        F.reset();
        c.ok(F.load(::MSU.Class.DeserializationEmulator(fields.getMetaData(),fields.getData())),"load hub stream");
        F.rebind();
        c.ok(F.splitTribes(),"reuse existing identities");
        c.eq(F.minorOrcs().getID(),nativeID,"minor ID stream");
        c.eq(F.activeCamps(F.minorOrcs()),n,"native sites on reload");
        foreach (k,id in tableID) c.eq(F.tribeFaction(k).getID(),id,"preserve IDs "+k);
        c.eq(F.northPrice(F.NorthHearth.skald),quote,"shop readback");
        verifyAllies(c,mgr);
        T.logPair("frontier_serial",{factions=factionStream.getData().len(),fields=fields.getData().len(),tribes=tableID.len()});
    }
    local function nativeHunt(c)
    {
        local nativeFaction=F.minorOrcs(), camp=nativeFaction.getSettlements()[0];
        local party=nativeFaction.spawnEntity(camp.getTile(),"兽人猎队",false,::Const.World.Spawn.OrcRoamers,180);
        c.ok(party!=null && party.getTroops().len()>0 && F.nativeOrcBand(party),"native roaming band");
        local flags=party.getFlags();
        c.ok(!flags.has("FH_Group") && !flags.has("FH_Tribe") && !flags.has("FH_LocalLine") && !flags.has("PaleFlightSpawnInjected"),"non-hub field party");
        foreach (t in party.getTroops())
            c.ok(!("FH_Profile" in t) && !M.Enemies.isMountedScript(t.Script),"vanilla hunter "+t.Script);
        local ctl=party.getController(), order=::new("scripts/ai/world/orders/move_order"), tiles={};
        order.setDestination(camp.getTile());
        ctl.addOrder(::new("scripts/ai/world/orders/roam_order"));
        ctl.addOrder(order);
        ctl.addOrder(::new("scripts/ai/world/orders/despawn_order"));
        local stamp=F.worldTileKey(camp.getTile());
        tiles[stamp] <- "orc_mirefang";
        c.eq(F.orcPartyCamp(party,{},tiles),"orc_mirefang","pre-sim return order identifies moved home");
        tiles[stamp]=null;
        c.eq(F.orcPartyCamp(party,{},tiles),null,"native return order preserved");
        c.eq(ctl.getOrders().len(),3,"order queue unchanged");
        party.die();
    }
    local function relations(c)
    {
        local z=F.frontierState(),old=z.NorthRelation,oldC=F.D.Crises;
        foreach (row in [[0,14,"血仇"],[15,29,"戒备"],[30,49,"中立"],[50,69,"友好"],[70,84,"敬重"],[85,100,"血盟"]])
            foreach (n in [row[0],row[1]])
            {
                z.NorthRelation=n;F.syncNorth();
                c.eq(F.northStanding(n),row[2],"north tier "+n);
                c.eq(F.northNeutral(),n>=15,"parley limit "+n);
            }
        z.NorthRelation=85;
        F.D.Crises={Live="barbarian",Epoch=901,Pivot=false};
        F.frontCrisis(F.D.Crises);
        c.ok(z.BloodPact && F.northNeutral(),"blood pact does not force war");
        c.eq(F.campLimit(F.factionOf(["Barbarians"])),20,"invasion camp cap");
        c.ok(F.northChange("v46.raid",-15,"主动袭击"),"attack breaks oath");
        c.ok(!z.BloodPact && !F.northNeutral(),"war after breach");
        c.ok(!F.northChange("v46.raid",-10,"弃约"),"no duplicate penalty");
        local town=null;
        foreach (site in ::World.EntityManager.getSettlements())
            if (F.occupyWinterVillage(site)) {town=site;break;}
        c.ok(town!=null && town.getFlags().has("FH_WinterOccupation"),"temporary occupation");
        F.retireFront(901);
        if (town!=null) c.ok(!town.getFlags().has("FH_WinterOccupation"),"restore village");
        c.eq(z.NorthRelation,70,"real penalty retained");
        F.D.Crises={Live="greenskins",Epoch=902,Pivot=false};
        F.syncTribes();
        foreach(k in F.Tribes)
        {
            local a=F.tribeFaction(k);
            c.eq(F.campLimit(a),10,"wartime tribe cap");
            c.eq(F.campLimit(F.minorOrcs()),null,"vanilla crisis actions");
            c.ok(a.isAlliedWith(F.minorOrcs().getID()) && F.minorOrcs().isAlliedWith(a.getID()),"minor crisis truce");
            foreach (q in F.Tribes) if (q!=k) c.ok(a.isAlliedWith(F.tribeFaction(q).getID()),"shared oath");
        }
        F.D.Crises=oldC; z.NorthRelation=old;
        F.syncNorth();F.syncTribes();
        verifyAllies(c,::World.FactionManager);
    }

local function selection(c)
    {
        local w=::Const.World, b=w.GreaterEvilTypeBit;
        c.eq(w.GreaterEvilType.BarbarianInvasion,5,"fifth crisis value");
        c.ok(w.GreaterEvilType.None!=5 && w.GreaterEvilType.Random==0 && b.BarbarianInvasion==16,"no enum collision");
        c.ok(::Const.Strings.RumorsGreaterEvil.len()>5 && ::Const.Strings.RumorsGreaterEvil[5].len()>0,"rumors");
        local mask=0,last=0;
        for (local cycle=0;cycle<2;++cycle)
            for (local round=0;round<5;++round)
            {
                local result=F.crisisCandidates(mask,last,true,true,true);
                c.ok(result.Pool.find(last)==null && result.Pool.len()>0,"no direct repetition");
                if (result.Reset) mask=0;
                local pick=result.Pool[0];
                c.eq(mask & (1<<(pick-1)),0,"no reused crisis bit");
                mask=mask | (1<<(pick-1));last=pick;
                if (round==4) c.eq(mask,31,"all five used");
            }
        c.ok(F.crisisCandidates(0,0,false,false,false).Pool.find(5)==null,"winter opt-out");
        foreach (d in [100,101,150,151])
        {
            local f=F.overseerSlots(d,700,true), g=F.overseerSlots(d,700,false);
            c.eq(f[0],d<=100?5:d<=150?1:0,"C2 young limit");
            c.eq(f[3]+f[4],4,"C2 riders");
            c.eq(g[3]+g[4],0,"C2 grounded");
            c.eq(g[0]+g[1]+g[2],12,"C2 no shaman");
        }
        c.eq(F.overseerFaction().getID(),F.tribeFaction("orc_mirefang").getID(),"C2 owner");
        foreach(k,row in F.NorthHearth) if (row.len()>10)
        {
            local price=F.northPrice(row);
            c.ok(price>=row[4] && price<=row[9],"hearth price "+k);
            c.eq(F.northPrice(row),price,"same offer "+k);
        }
    }
    T.registerGroup(mod,"g19",{
        Title="Faction roundtrip before thirty fresh worlds",Kind="world",Affixes=false,
        OnWorld=function(ws,done)
        {
            local idx=T.PlanIndex;
            if (idx==0)
            {
                T.caseRun(1901,"four_faction_first_stream",firstWorld);
                T.caseRun(1902,"winter_selection_and_c2",selection);
                T.caseRun(1903,"north_services_occupation_oath",relations);
                T.caseRun(1905,"native_orc_hunt_and_return",nativeHunt);
            }
            T.caseRun(1930+idx,"frontier_map_"+idx,function(c){verifyMap(c,idx);});
            if (idx==count-1)
                T.caseRun(1999,"seed_total",function(c)
                {
                    c.eq(maps,count,"all maps complete");c.eq(sites,5*(count-1),"all active sites complete");
                    c.ok(routes>0,"route receipts");
                });
            if (idx>0 || T.Failed>0) {done();return;}
            T.CombatLockEnd=true;
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- enemy;dummy.Variant <- 0;
            T.startFlatCombat(ws,"FrontierTeams",[dummy],function(ts)
            {
                T.caseRun(1904,"world_to_tactical_teams",function(c)
                {
                    local arena=T.prepareFlatArena(10,6),units=[];
                    foreach(i,k in F.Tribes)
                    {
                        local id=F.tribeFaction(k).getID();
                        local a=T.spawnUnit("scripts/entity/tactical/enemies/orc_young",id,arena.X+1+i*2,arena.Y+1);
                        c.ok(a!=null && a.getFaction()==id,"mapping "+k);
                        foreach (other in units) c.ok(!a.isAlliedWith(other) && !other.isAlliedWith(a),"three-sided combat");
                        units.push(a);
                    }
                    local nativeID=F.minorOrcs().getID(), nativeUnit=T.spawnUnit("scripts/entity/tactical/enemies/orc_young",nativeID,arena.X+7,arena.Y+1);
                    c.ok(nativeUnit!=null && nativeUnit.getFaction()==nativeID && !nativeUnit.getFlags().has("FH_Tribe"),"independent native actor");
                    foreach (other in units) c.ok(!nativeUnit.isAlliedWith(other) && !other.isAlliedWith(nativeUnit),"independent combat");
                    local original=units[0].getFaction();
                    units[0].setFaction(units[1].getFaction());c.ok(units[0].isAlliedWith(units[1]),"temporary charm");
                    units[0].setFaction(original);c.ok(!units[0].isAlliedWith(units[1]),"restored team");
                    foreach (u in units) T.despawnUnit(u);
                });
                T.CombatLockEnd=false;done(ts);
            });
        }
    });
    T.Plans=[];
    for(local i=0;i<count;++i)
        T.Plans.push({Kind="world",Groups=["g19"],Scenario="scenario.pale_sovereign",Seed=i==0?"CAVTESTG15":"VFRONT"+(1000+i),Affixes=false});
},::Hooks.QueueBucket.VeryLate);
