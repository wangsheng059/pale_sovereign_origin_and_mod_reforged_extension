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
            if (k=="undead") c.ok(h.Owner>0 && mgr.getFaction(h.Owner)!=null,"undead obelisk bound to live undead faction (D1)");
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
    local function holyAndPaleStanding(c)
    {
        local holy=F.getHub("holy"), north=F.hubs("north")[0], mire=F.getHub("orc_mirefang");
        c.ok(holy!=null && north!=null && mire!=null,"required hubs for standing checks");
        // Holy hub collapse / CrusaderStage==2 downgrade and recovery.
        local oldStage=S.crusaderStage(), oldFrozen=holy.Frozen;
        local oldCrises=clone F.D.Crises, oldDay=F.D.Day;
        S.set("CrusaderStage",1);holy.Frozen=false;
        c.ok(F.holyAlive(),"holy hub alive in stage 1");
        S.set("CrusaderStage",2);
        c.ok(!F.holyAlive(),"holy hub dead when CrusaderStage==2");
        c.eq(F.frontCommand(holy,F.site(north),"CrusaderPurge","圣焰","raid"),null,"dead holy refuses frontCommand");
        local ge=::World.FactionManager.getGreaterEvil(), oldGe=clone ge;
        ge.Type=3;ge.Phase=::Const.World.GreaterEvilPhase.Live;ge.Strength=100.0;
        F.crisisTick();
        c.eq(F.chooseFrontTarget("uc2",F.site(holy)),null,"uc2 disabled when holy destroyed");
        S.set("CrusaderStage",oldStage);holy.Frozen=true;
        c.ok(!F.holyAlive(),"frozen holy hub is inactive");
        holy.Frozen=oldFrozen;
        ge.Phase=::Const.World.GreaterEvilPhase.NotSet;F.crisisTick();
        foreach (k,v in oldGe) ge[k]=v;
        F.D.Crises=oldCrises;F.D.Day=oldDay;F.crisisTick();

        // Pale Sovereign enemy/ally standing vs living relations.
        c.ok(S.isActive(),"scenario is Pale Sovereign");
        c.ok(!F.tolerates(holy),"Pale Sovereign hostile to holy");
        c.ok(F.tolerates(north),"Pale Sovereign starts neutral to northern houses");
        c.ok(!F.minorOrcs().isAlliedWith(player),"minor orcs hostile to Pale Sovereign");
        foreach (k in F.Tribes) c.ok(!F.tribeFaction(k).isAlliedWith(player),"tribe hostile "+k);
        local z=F.frontierState(), oldRel=z.NorthRelation;
        z.NorthRelation=14;F.syncNorth();c.ok(!F.northNeutral(),"north hostile at 14");
        z.NorthRelation=15;F.syncNorth();c.ok(F.northNeutral(),"north peaceful entry at 15");
        z.NorthRelation=oldRel;F.syncNorth();

        // C2 overseer degradation when Mirefang wyvern nest is ruined.
        local nest=F.child(mire,0,false);
        c.ok(nest!=null,"mirefang wyvern nest exists");
        local oldNestActive=nest.Active;
        nest.Active=false;
        local deg=F.frontTemplate(mire,"raid",20,0,false,11,400);
        c.ok(deg!=null,"ruined nest fallback roster valid");
        foreach (u in deg.Members) c.ok(u.Role!="dragon_whelp" && u.Role!="dragon_beast" && u.Role!="sky_raider" && u.Role!="wyvern_rider","ruined nest blocks wyvern/flyers");
        nest.Active=oldNestActive;
    }
    local function switchCrossMatrix(c)
    {
        local mire=F.getHub("orc_mirefang"), barb=F.getHub("barbarian"), blood=F.getHub("orc_bloodfang");
        local camp=F.site(barb), oldDay=F.D.Day, oldLocked=F.D.Locked.ElementalPhys;
        local user=::World.State.getPlayer(), oldPos=user.getPos();
        local oldOverride=M.Enemies.SettingsOverride;
        local flSet=S.MSU.ModSettings.getSetting("PaleFlight_Enabled");
        local oldFl=flSet.getValue();
        local z=F.frontierState(), oldRel=z.NorthRelation;
        local savedBal={};
        F.D.Day=130;
        foreach (h in [mire,barb,blood])
        {
            savedBal[h.UID] <- clone h.Balance;
            foreach (k,v in h.Balance) h.Balance[k]=::Math.max(v,300);
        }
        try
        {

        // 1. Flight OFF + EnemyMounts ON
        flSet.set(false,true,false);
        c.ok(!S.Flight.isEnabled(),"flight toggled off in memory");
        local rNoAir=F.frontTemplate(mire,"raid",20,0,false,17,450);
        c.ok(rNoAir!=null,"mirefang roster valid without flight");
        foreach (u in rNoAir.Members)
            c.ok(u.Role!="sky_raider" && u.Role!="wyvern_rider" && u.Role!="dragon_whelp" && u.Role!="dragon_beast","flight off removes flyers/wyverns");
        local dep=F.departure(camp);
        user.setPos(dep==null?camp.getPos():dep.Pos);
        z.NorthRelation=85;F.syncNorth();
        c.ok(F.northBlock(camp,"frost",F.NorthGoods.frost).find("飞行")!=null,"frost eagle mount blocked when flight off");
        z.NorthRelation=oldRel;F.syncNorth();
        user.setPos(oldPos);
        flSet.set(oldFl,true,false);

        // 2. Flight ON + EnemyMounts OFF
        M.Enemies.SettingsOverride={Enabled=false,RateMult=0.0};
        c.ok(!M.Enemies.isEnemyMountsEnabled(),"enemy mounts toggled off in memory");
        local rNoMount=F.frontTemplate(barb,"expedition",20,1,false,17,500);
        c.ok(rNoMount!=null,"barbarian roster valid without enemy mounts");
        local mamCount=0;
        foreach (u in rNoMount.Members)
        {
            c.eq(u.Mount,"","enemy mounts off produces dismounted barbarian "+u.Role);
            if (u.Role=="battle_mammoth") ++mamCount;
        }
        c.ok(mamCount<=2,"enemy mounts off does not flood solo mammoths ("+mamCount+")");
        local rBloodNoMount=F.frontTemplate(blood,"raid",16,0,false,17,320);
        c.ok(rBloodNoMount!=null,"bloodfang roster valid without enemy mounts");
        foreach (u in rBloodNoMount.Members) c.eq(u.Mount,"","enemy mounts off removes boar mounts");
        M.Enemies.SettingsOverride=oldOverride;

        // 3. ElementalPhys OFF vs ON + Affixes toggle
        F.D.Locked.ElementalPhys=false;F.syncBalance();
        c.eq(::Const.Tactical.Actor.WildWyvern.Hitpoints,580,"elemental off restores vanilla wyvern HP");
        c.eq(::Const.World.Spawn.Troops.OrcSkyRaider.Strength,49,"elemental off lifts sky raider floor to 49");
        F.D.Locked.ElementalPhys=true;F.syncBalance();
        c.eq(::Const.Tactical.Actor.WildWyvern.Hitpoints,430,"elemental on applies rebalanced wyvern HP");
        c.eq(::Const.Tactical.Actor.WildWyvernYoung.Hitpoints,270,"elemental on applies rebalanced young wyvern HP");
        c.eq(::Const.World.Spawn.Troops.OrcSkyRaider.Strength,48,"elemental on applies dedicated sky raider price 48");
        T.setRandomAffixes(true);c.ok(B.Diablo.MSU.EnableRandomStats,"affixes toggle on");
        T.setRandomAffixes(false);c.ok(!B.Diablo.MSU.EnableRandomStats,"affixes toggle off");
        }
        catch (e)
        {
            flSet.set(oldFl,true,false);M.Enemies.SettingsOverride=oldOverride;
            z.NorthRelation=oldRel;F.syncNorth();user.setPos(oldPos);
            foreach (h in [mire,barb,blood]) if (h.UID in savedBal) h.Balance=savedBal[h.UID];
            F.D.Locked.ElementalPhys=oldLocked;F.syncBalance();F.D.Day=oldDay;
            throw e;
        }

        foreach (h in [mire,barb,blood]) if (h.UID in savedBal) h.Balance=savedBal[h.UID];
        F.D.Locked.ElementalPhys=oldLocked;F.syncBalance();
        F.D.Day=oldDay;
    }
    local function rosterSamplingAndPricing(c)
    {
        local oldDay=F.D.Day, FC=S.FlightContent;
        // 1. 5 timestamps x 7 active factions (frontiers + north/south/court) across patrol/expedition & rich/starved.
        local hubs=[
            F.hubs("north")[0], F.hubs("south")[0], F.getHub("court"),
            F.getHub("barbarian"), F.getHub("orc_bloodfang"), F.getHub("orc_mirefang"), F.getHub("orc_skullsplitter"), F.getHub("undead")
        ];
        local savedBal={};
        foreach (h in hubs)
        {
            if (h==null) continue;
            savedBal[h.UID] <- clone h.Balance;
            foreach (k,v in h.Balance) h.Balance[k]=::Math.max(v,400);
        }
        try
        {
        local sampled=0;
        foreach (d in [30,31,60,61,100,101,150,151,200,201])
        {
            F.D.Day=d;
            foreach (h in hubs)
            {
                if (h==null) continue;
                local isFr=F.isFrontier(h.Kind);
                local expIdx=isFr && F.FrontierLines[h.Kind].len()>1 ? 1 : 0;
                local pat=isFr ? F.frontTemplate(h,"patrol",16,0,false,d+7,320) : F.template(h,"patrol",16);
                local exp=isFr ? F.frontTemplate(h,"expedition",20,expIdx,d>=151,d+13,480) : F.template(h,"expedition",20);
                c.ok(pat!=null && pat.Members.len()>0,"patrol roster "+h.Kind+" d"+d);
                c.ok(exp!=null && exp.Members.len()>0,"expedition roster "+h.Kind+" d"+d);
                if (isFr && d>=151)
                {
                    foreach (u in exp.Members)
                        c.ok(u.Role!="young" && u.Role!="scar_snatcher" && u.Role!="thrall" && u.Role!="aux_light",
                            "late expedition zero weak troops "+h.Kind+" d"+d+" got "+u.Role);
                }
                ++sampled;
            }
        }
        T.logPair("roster_sampling",{samples=sampled,days=10,hubs=hubs.len()});

        // 2. Young wyvern 29/30 x 114/115 & Day 65 159/160 adult wyvern boundary + WildWyvernYoung StartingResourceMin.
        local dsYoung=("DynamicSpawns" in ::getroottable() && FC.WorldAfterHooksInstalled) ? ::DynamicSpawns.Public.getUnit("Unit.Pale.WildWyvernYoung") : null;
        if (dsYoung!=null) c.eq(("m" in dsYoung && "StartingResourceMin" in dsYoung.m) ? dsYoung.m.StartingResourceMin : dsYoung.StartingResourceMin,115,"WildWyvernYoung DS StartingResourceMin==115");
        local mire=F.getHub("orc_mirefang");
        local sawYoung30_115=false, sawAdult65_160=false;
        foreach (pair in [[29,115,false],[30,114,false],[30,115,true]])
        {
            F.D.Day=pair[0];
            for (local sd=1;sd<=20;++sd)
            {
                local res=F.frontTemplate(mire,"patrol",16,0,false,sd,pair[1]);
                c.ok(res!=null,"mirefang boundary d"+pair[0]+" b"+pair[1]);
                foreach (u in res.Members)
                {
                    if (!pair[2]) c.ok(u.Role!="dragon_whelp" && u.Role!="dragon_beast","no wyvern at d"+pair[0]+" b"+pair[1]);
                    else
                    {
                        c.ok(u.Role!="dragon_beast","no adult wyvern on d30");
                        if (u.Role=="dragon_whelp") sawYoung30_115=true;
                    }
                }
            }
        }
        c.ok(sawYoung30_115,"young wyvern eligible at day 30 budget 115");
        F.D.Day=65;
        for (local sd=1;sd<=30;++sd)
        {
            local res159=F.frontTemplate(mire,"patrol",16,0,false,sd,159);
            foreach (u in res159.Members) c.ok(u.Role!="dragon_beast","no adult wyvern at d65 budget 159");
            local res160=F.frontTemplate(mire,"patrol",16,0,false,sd,160);
            foreach (u in res160.Members) if (u.Role=="dragon_beast") sawAdult65_160=true;
        }
        c.ok(sawAdult65_160,"adult wyvern eligible at day 65 budget 160");
        // Native orc army FC.airProposals 29/30 x 114/115 young wyvern & 65 x 159/160 adult wyvern boundaries (#45).
        local lowRng={ nextInt = @(lo, hi) lo };
        local orcCnt={ Orc = 6, Zombie = 0, Goblin = 0, Noble = 0, Blood = 0, Ancient = 0, Size = 6, ShamanDuty = false };
        c.eq(FC.airProposals(lowRng,29,115,orcCnt).len(),0,"FC.airProposals day 29 blocks young wyvern");
        c.eq(FC.airProposals(lowRng,30,114,orcCnt).len(),0,"FC.airProposals budget 114 blocks young wyvern");
        local p30_115=FC.airProposals(lowRng,30,115,orcCnt);
        c.ok(p30_115.len()>0,"FC.airProposals day 30 budget 115 allows young wyvern");
        foreach (row in p30_115) c.eq(row.Key,"WildWyvernYoung","FC.airProposals d30 b115 only WildWyvernYoung");
        local p65_159=FC.airProposals(lowRng,65,159,orcCnt);
        c.ok(p65_159.len()>0,"FC.airProposals day 65 budget 159 proposes young wyverns");
        foreach (row in p65_159) c.ok(row.Key!="WildWyvern","FC.airProposals d65 b159 blocks adult WildWyvern");
        local p65_160=FC.airProposals(lowRng,65,160,orcCnt), sawNativeAdult=false;
        foreach (row in p65_160) if (row.Key=="WildWyvern") sawNativeAdult=true;
        c.ok(sawNativeAdult,"FC.airProposals day 65 budget 160 allows adult WildWyvern");

        // 3. Shaman size boundaries 14/15/29/30 + authorized flag.
        c.eq(FC.shamanLimit(14,true),0,"shaman limit size 14");
        c.eq(FC.shamanLimit(15,true),1,"shaman limit size 15");
        c.eq(FC.shamanLimit(29,true),1,"shaman limit size 29");
        c.eq(FC.shamanLimit(30,true),2,"shaman limit size 30");
        c.eq(FC.shamanLimit(30,false),0,"shaman limit unauthorized");
        c.eq(F.shamanSlots(14,60,300,true,1),0,"front shamanSlots size 14");
        c.eq(F.shamanSlots(30,44,300,true,1),0,"front shamanSlots day 44");
        c.eq(F.shamanSlots(30,45,249,true,1),0,"front shamanSlots budget 249");
        c.ok(F.shamanSlots(15,60,250,true,1)<=1,"front shamanSlots size 15 cap 1");
        c.ok(F.shamanSlots(30,60,250,true,1)<=2,"front shamanSlots size 30 cap 2");

        // 4. Generic infantry 40 -> 40 -> 40 saddle/dismount & dedicated cavalry full-chain consistency.
        c.eq(F.mountedPrice(40,"","warhorse"),40,"generic infantry warhorse 40->40");
        c.eq(F.mountedPrice(40,"foot","golden_eagle"),40,"generic infantry golden eagle 40->40");
        c.eq(F.mountedPrice(40,"knight","knight_warhorse"),49,"dedicated T3 knight seat 40+9=49");
        c.eq(F.mountedPrice(20,"eagle","desert_eagle"),40,"dedicated eagle archer 40");
        c.eq(F.mountedPrice(30,"rider","giant_spider"),50,"dedicated giant spider rider 50");
        c.eq(F.mountedPrice(50,"rider","sanctum_gryphon"),88,"dedicated sanctum gryphon 88");
        local tr=clone ::Const.World.Spawn.Troops.BanditRaider;
        tr.Strength=40;tr.Cost=40;
        M.Enemies.setBaseStrength(tr,40);
        c.eq(tr.Strength,40,"foot infantry starts at 40");
        tr.Script=M.Enemies.mountedScriptOf("bandit_raider","warhorse");
        M.Enemies.setBaseStrength(tr,40);
        c.eq(tr.Strength,40,"saddled generic infantry retains 40 strength");
        c.eq(tr.PaleMountBaseStrength,40,"saddled generic infantry retains 40 base strength");
        tr.Script=M.Enemies.baseScriptOf(tr.Script);
        M.Enemies.setBaseStrength(tr,40);
        c.eq(tr.Strength,40,"dismounted generic infantry remains 40 (40->40->40)");
        local troops=::Const.World.Spawn.Troops;
        foreach (k,row in F.DedicatedPrices)
        {
            local expected=row[1]==null ? row[0] : ::Math.max(row[0],troops[row[1]].Strength+1);
            c.eq(troops[k].Strength,expected,"dedicated troop strength "+k);
            c.eq(troops[k].Cost,expected,"dedicated troop cost "+k);
        }

        }
        catch (e)
        {
            foreach (h in hubs) if (h!=null && h.UID in savedBal) h.Balance=savedBal[h.UID];
            F.D.Day=oldDay;
            throw e;
        }

        // Restore hub balances and day.
        foreach (h in hubs) if (h!=null && h.UID in savedBal) h.Balance=savedBal[h.UID];
        F.D.Day=oldDay;
    }
    local function polishWorldA2B3B4C2(c)
    {
        local E=::Elemental, B=::BBFusion, z=F.frontierState(), stash=::World.Assets.getStash();
        local user=::World.State.getPlayer(), oldPos=user.getPos(), oldMoney=::World.Assets.getMoney();
        local oldRel=z.NorthRelation, hadBloodCd="blood_aid" in z.Cooldowns;
        local barb=F.getHub("barbarian"), camp=F.site(barb);
        local approach=function(site)
        {
            local t=F.departure(site);
            user.setPos(t==null?site.getPos():t.Pos);
        };

        // 1. A2: townHasSmith, ironServiceReady, refitIronAt under Affixes=false and Affixes=true.
        local smithTown=null;
        foreach (s in ::World.EntityManager.getSettlements())
            if (s!=null && !::MSU.isNull(s) && s.isAlive() && F.townHasSmith(s)) { smithTown=s; break; }
        c.ok(smithTown!=null,"found settlement with smith building");
        c.ok(!F.townHasSmith(camp),"barbarian camp is not a town smith");
        approach(camp);
        z.NorthRelation=35;F.syncNorth();
        c.ok(F.ironServiceReady(camp),"barbarian camp provides iron refit at relation 35");
        foreach (aff in [false,true])
        {
            T.setRandomAffixes(aff);
            local ingot=::new("scripts/items/misc/orc_black_iron_ingot");
            local axe=::new("scripts/items/weapons/greenskins/orc_axe");
            stash.add(ingot);stash.add(axe);
            local ingotsBefore=S.countItems("misc.orc_black_iron_ingot");
            local origLoad=axe.m.StaminaModifier, origMax=axe.m.RegularDamageMax, origFat=B.field(axe,"FatigueOnSkillUse");
            c.ok(F.ironEligible(axe),"orc axe iron eligible aff="+aff);
            local msg=F.refitIronAt(camp,axe);
            c.ok(typeof msg=="string" && msg.find("削柄配重")!=null,"refitIronAt succeeds aff="+aff);
            c.eq(S.countItems("misc.orc_black_iron_ingot"),ingotsBefore-1,"refit consumes 1 ingot aff="+aff);
            c.eq(E.flag(E.storeGetFlags(axe),"BlackIronGrip"),1,"BlackIronGrip flag set aff="+aff);
            local uid=E.storeAssignUID(axe);
            c.ok(("grip."+uid) in z.Costs,"z.Costs records grip uid aff="+aff);
            c.ok(!F.ironEligible(axe) && F.refitIronAt(camp,axe)==false,"second iron refit rejected aff="+aff);
            if (!aff)
            {
                c.eq(axe.m.StaminaModifier,::Math.round(origLoad*0.80).tointeger(),"refit load -20% aff=false");
                c.eq(axe.m.RegularDamageMax,::Math.max(axe.m.RegularDamage,::Math.round(origMax*0.95).tointeger()),"refit max dmg -5% aff=false");
                c.eq(axe.m.FatigueOnSkillUse,::Math.round(origFat*0.60).tointeger(),"refit extra fatigue -40% aff=false");
            }
            else
            {
                local r=B.field(axe,"BBF",null);
                if (r!=null && r.Kind=="weapon") c.eq(r.IronVersion,1,"BBFusion IronVersion==1 aff=true");
                local baseLoad=(r!=null && r.Kind=="weapon" && "Original" in r && "StaminaModifier" in r.Original)?r.Original.StaminaModifier:origLoad;
                local baseFat=(r!=null && r.Kind=="weapon" && "Original" in r && "FatigueOnSkillUse" in r.Original)?r.Original.FatigueOnSkillUse:origFat;
                c.eq(axe.m.StaminaModifier,::Math.round(baseLoad*0.80).tointeger(),"refit load -20% from base aff=true");
                c.eq(axe.m.FatigueOnSkillUse,baseFat>0?::Math.round(baseFat*0.60).tointeger():baseFat,"refit extra fatigue -40% from base aff=true");
            }
            local sawTip=false;
            foreach (row in axe.getTooltip())
                if ("id" in row && row.id==9191 && "text" in row && row.text.find("削柄配重")!=null) sawTip=true;
            c.ok(sawTip,"refitted weapon tooltip shows BlackIronGrip line aff="+aff);
            stash.remove(axe);
            if (("grip."+uid) in z.Costs) delete z.Costs["grip."+uid];
        }
        T.setRandomAffixes(false);

        // 2. B3: populateOilShop stocks alchemist/marketplace/marketplace_oriental within caps, skips weaponsmith & mismatched stash.
        local oilTested=false, wsTested=false;
        foreach (s in ::World.EntityManager.getSettlements())
        {
            if (s==null || ::MSU.isNull(s) || !s.isAlive()) continue;
            foreach (b in s.getBuildings())
            {
                if (b==null || ::MSU.isNull(b)) continue;
                local bid="", bStash=null;
                try { bid=b.getID(); bStash=b.m.Stash; } catch (e) { continue; }
                if (bStash==null) continue;
                if (!wsTested && (bid=="building.weaponsmith" || bid=="building.weaponsmith_oriental"))
                {
                    local wsAdded=0;
                    for (local i=0;i<5;++i) wsAdded+=F.populateOilShop(b,bStash);
                    c.eq(wsAdded,0,"populateOilShop excludes weaponsmith "+bid);
                    wsTested=true;
                }
                local eligible=bid=="building.alchemist" || bid=="building.marketplace_oriental"
                    || (bid=="building.marketplace" && (s.hasBuilding("building.temple") || s.isMilitary() || s.getSize()>=2));
                if (!oilTested && eligible)
                {
                    c.eq(F.populateOilShop(b,stash),0,"populateOilShop rejects mismatched stash");
                    local unwrap=@(e) typeof e=="table" && !("m" in e) && ("item" in e) ? e.item : e;
                    local keep={};
                    foreach (entry in bStash.getItems())
                    {
                        if (entry==null) continue;
                        local it=unwrap(entry);
                        if (it!=null && !::MSU.isNull(it)) keep[it] <- true;
                    }
                    local added=0;
                    for (local i=0;i<15;++i) added+=F.populateOilShop(b,bStash);
                    c.ok(added>0,"populateOilShop stocks eligible shop "+bid);
                    c.ok(F.shopOilCount(bStash,"misc.fh_oil_fire")<=2,"shop fire oil cap <=2");
                    c.ok(F.shopOilCount(bStash,"misc.fh_oil_thunder")<=1,"shop thunder oil cap <=1");
                    c.ok(F.shopOilCount(bStash,"misc.fh_oil_holy")<=2,"shop holy oil cap <=2");
                    local toRemove=[];
                    foreach (entry in bStash.getItems())
                    {
                        if (entry==null) continue;
                        local it=unwrap(entry);
                        if (it!=null && !::MSU.isNull(it) && !(it in keep)) toRemove.push(it);
                    }
                    foreach (it in toRemove) bStash.remove(it);
                    oilTested=true;
                }
                if (oilTested && wsTested) break;
            }
            if (oilTested && wsTested) break;
        }
        c.ok(oilTested,"tested at least one oil-eligible town shop");
        c.ok(wsTested,"tested weaponsmith exclusion for oil shop");

        // 3. B4: Northern capital vs side camp independent shelf cooldowns & NorthCapitalOnly gating.
        ::World.Assets.addMoney(25000);
        F.credit(barb,"TribalWarband",120);
        F.credit(barb,"MammothHerd",120);
        F.credit(barb,"FrostEaglePool",120);
        z.NorthRelation=85;F.syncNorth();
        local sideCamp=null, bf=F.factionOf(["Barbarians"]);
        if (bf!=null)
            foreach (s in bf.getSettlements())
                if (s!=camp && F.campValid(s) && F.NorthCamps.find(s.getTypeID())!=null) { sideCamp=s; break; }
        c.ok(F.isNorthCapital(camp),"Frostmane Great Tent identified as north capital");
        c.ok(sideCamp!=null && !F.isNorthCapital(sideCamp),"found non-capital northern side camp");
        if (sideCamp!=null)
        {
            local kCap=F.northStockKey(camp,"fur"), kSide=F.northStockKey(sideCamp,"fur");
            c.eq(kCap,"shelf."+camp.getID()+".fur","capital regular shelf key");
            c.eq(kSide,"shelf."+sideCamp.getID()+".fur","side camp regular shelf key");
            c.ok(kCap!=kSide,"regular goods have per-camp independent shelf keys");
            c.eq(F.northStockKey(sideCamp,"veteran"),"shelf.veteran","capital-only good uses global shelf key");
            approach(sideCamp);
            foreach (capKey in ["veteran","barding","named"])
                c.ok(F.northBlock(sideCamp,capKey,F.NorthGoods[capKey]).find("霜鬃大帐")!=null,"side camp blocks capital-only "+capKey);
            c.eq(F.northBlock(sideCamp,"fur",F.NorthGoods.fur),"","side camp allows regular fur purchase");
            local furBefore=S.countItems("misc.mammoth_hide");
            c.ok(F.northTrade(sideCamp,"fur",false,F.northPrice(F.NorthGoods.fur)),"side camp buys fur");
            c.ok(F.northBlock(sideCamp,"fur",F.NorthGoods.fur).find("补货")!=null,"side camp fur enters cooldown");
            approach(camp);
            c.eq(F.northBlock(camp,"fur",F.NorthGoods.fur),"","capital fur unaffected by side camp cooldown");
            c.eq(F.northBlock(camp,"veteran",F.NorthGoods.veteran),"","capital allows veteran purchase at 85");
            if (S.countItems("misc.mammoth_hide")>furBefore) S.takeItems("misc.mammoth_hide",1);
            if (kSide in z.Stocks) delete z.Stocks[kSide];
        }

        // 4. C2: MinorOrcs vs three-tribe tooltips (no ID/faction/flag mutation) + 84/85 Blood-Pact gating & reconcile.
        local minorCamp=null;
        foreach (s in F.minorOrcs().getSettlements()) if (F.ordinaryCamp(s,true)) { minorCamp=s; break; }
        c.ok(minorCamp!=null,"found minor orc camp");
        if (minorCamp!=null)
        {
            local oldID=minorCamp.getID(), oldFac=minorCamp.getFaction();
            local mtt=minorCamp.getTooltip(), sawMinor=false;
            c.eq(minorCamp.getID(),oldID,"minor camp ID unchanged");
            c.eq(minorCamp.getFaction(),oldFac,"minor camp faction unchanged");
            c.ok(!minorCamp.getFlags().has("FH_Tribe"),"minor camp has no FH_Tribe flag");
            c.ok(mtt[0].text.find("无主散部")!=null,"minor camp title tagged 无主散部");
            foreach (e in mtt) if ("id" in e && e.id==9412 && e.text.find("无主散部（不计三部威慑")!=null) sawMinor=true;
            c.ok(sawMinor,"minor camp tooltip explains non-intimidation rule");
            local mParty=F.minorOrcs().spawnEntity(minorCamp.getTile(),"散部测试队",false,::Const.World.Spawn.OrcRoamers,120);
            local ptt=mParty.getTooltip(), sawPartyMinor=false;
            c.ok(ptt[0].text.find("无主散部")!=null,"minor party title tagged 无主散部");
            foreach (e in ptt) if ("id" in e && e.id==9412 && e.text.find("无主散部（不计三部威慑")!=null) sawPartyMinor=true;
            c.ok(sawPartyMinor && !mParty.getFlags().has("FH_Tribe"),"minor party tooltip tagged without FH_Tribe");
            mParty.die();
        }
        local mireSite=F.site(F.getHub("orc_mirefang")), ttt=mireSite.getTooltip(), sawTribe=false;
        c.ok(ttt[0].text.find("腐鳞毒沼")!=null,"major tribe camp title tagged with tribe name");
        foreach (e in ttt) if ("id" in e && e.id==9412 && e.text.find("计入腐鳞毒沼")!=null) sawTribe=true;
        c.ok(sawTribe,"major tribe camp tooltip explains intimidation tracking");

        approach(camp);
        z.NorthRelation=84;F.syncNorth();
        foreach (k in ["blood_mammoth","blood_eagle"])
            c.ok(F.bloodAidBlock(camp,k).find("85")!=null,"blood aid blocked at relation 84: "+k);
        foreach (k in ["blood_champ","blood_beast"])
            c.ok(F.bloodArenaBlock(camp,k).find("85")!=null,"blood arena blocked at relation 84: "+k);
        z.NorthRelation=85;F.syncNorth();
        c.eq(F.bloodAidBlock(camp,"blood_mammoth"),"","blood_mammoth unlocked at 85");
        if (S.Flight.isEnabled()) c.eq(F.bloodAidBlock(camp,"blood_eagle"),"","blood_eagle unlocked at 85 with flight");
        if (::World.getTime().IsDaytime)
        {
            c.eq(F.bloodArenaBlock(camp,"blood_champ"),"","blood_champ unlocked at 85 daytime");
            c.eq(F.bloodArenaBlock(camp,"blood_beast"),"","blood_beast unlocked at 85 daytime");
        }
        else
        {
            c.ok(F.bloodArenaBlock(camp,"blood_champ").find("白昼")!=null,"blood_champ daytime gate at night");
            c.ok(F.bloodArenaBlock(camp,"blood_beast").find("白昼")!=null,"blood_beast daytime gate at night");
        }
        c.ok(F.summonBloodPactAid(camp,"blood_mammoth"),"summon blood_mammoth escort at 85");
        c.ok(F.bloodAidActive()!=null,"bloodAidActive tracks active escort");
        c.ok(F.bloodAidBlock(camp,"blood_eagle").find("已有")!=null,"blocks simultaneous second blood aid");
        c.ok(F.releaseBloodAid(false),"release blood_mammoth escort early");
        c.eq(F.bloodAidActive(),null,"bloodAidActive cleared after release");
        c.ok(F.reconcile(barb),"barbarian hub ledger reconciled after northTrade + bloodAid");

        if (!hadBloodCd && "blood_aid" in z.Cooldowns) delete z.Cooldowns.blood_aid;
        z.NorthRelation=oldRel;F.syncNorth();
        ::World.Assets.addMoney(oldMoney-::World.Assets.getMoney());
        user.setPos(oldPos);
    }
    local function v60FollowersProsperityDavkul(c)
    {
        local z=F.frontierState(), C=::Conquest, origFL=S.followerLevel, mockFL={};
        S.followerLevel=@(k) (k in mockFL)?mockFL[k]:0;
        try
        {

        // 1. M8 Davkul lampPrune: expired cooldowns removed in F.D.Lantern, lamp* History capped at 64, non-lamp preserved.
        local lan=F.lantern();
        local oldLantern={Origin=clone lan.Origin, Village=clone lan.Village, Cargo=clone lan.Cargo};
        local oldHist=clone F.D.History, dayNow=F.D.Day;
        lan.Origin["g19.exp"] <- dayNow;
        lan.Origin["g19.live"] <- dayNow+5;
        lan.Village["g19.exp"] <- dayNow-1;
        lan.Village["g19.live"] <- dayNow+3;
        lan.Cargo["g19.exp"] <- dayNow;
        lan.Cargo["g19.live"] <- dayNow+2;
        F.D.History["Obelisk.keep.g19"] <- {Day=1};
        for (local i=1;i<=70;++i) F.D.History["lamp.g19."+i] <- {Day=i};
        F.lampPrune(dayNow);
        c.ok(!("g19.exp" in lan.Origin) && ("g19.live" in lan.Origin),"lampPrune Origin expired vs live");
        c.ok(!("g19.exp" in lan.Village) && ("g19.live" in lan.Village),"lampPrune Village expired vs live");
        c.ok(!("g19.exp" in lan.Cargo) && ("g19.live" in lan.Cargo),"lampPrune Cargo expired vs live");
        c.ok("Obelisk.keep.g19" in F.D.History,"lampPrune preserves non-lamp History key");
        local lampCount=0;
        foreach (hk,_ in F.D.History) if (hk.find("lamp")==0) ++lampCount;
        c.ok(lampCount<=64,"lampPrune caps lamp* History entries <= 64 ("+lampCount+")");
        lan.Origin=oldLantern.Origin; lan.Village=oldLantern.Village; lan.Cargo=oldLantern.Cargo;
        F.D.History=oldHist;

        // 2. M6 Conquest prosperity: cooldown overflow preservation, permanent close clears TradeDue, besieged defers +1, blood_steward Lv6 threshold 5.
        mockFL.blood_steward <- 0;
        c.eq(C.tradeThreshold(),6,"default Conquest tradeThreshold == 6");
        mockFL.blood_steward <- 6;
        c.eq(C.tradeThreshold(),5,"blood_steward Lv6 Conquest tradeThreshold == 5");
        mockFL.blood_steward <- 0;
        local town=null;
        foreach (s in ::World.EntityManager.getSettlements())
            if (s!=null && !::MSU.isNull(s) && s.isAlive() && C.tradeOpen(s)) { town=s; break; }
        c.ok(town!=null,"found open Conquest-eligible settlement for prosperity check");
        if (town!=null)
        {
            local tf=town.getFlags(), saveKeys=["ConquestProsperity","ConquestTrade","ConquestNextTrade","ConquestTradeDue","ConquestRole"];
            local saved={};
            foreach (sk in saveKeys) if (tf.has(sk)) saved[sk] <- tf.get(sk);
            tf.set("ConquestProsperity",2);
            tf.set("ConquestTrade",5);
            tf.set("ConquestNextTrade",dayNow+5);
            tf.remove("ConquestTradeDue");
            C.tradeCredit(town,2,dayNow);
            c.eq(tf.getAsInt("ConquestTrade"),7,"cooldown overflow preserves 7 trade points (no truncation to 6)");
            c.eq(tf.getAsInt("ConquestTradeDue"),dayNow+5,"cooldown schedules TradeDue at NextTrade");
            C.tradeCredit(town,0,dayNow+5);
            c.eq(tf.getAsInt("ConquestProsperity"),3,"tradeCredit upgrades prosperity at NextTrade");
            c.eq(tf.getAsInt("ConquestTrade"),1,"tradeCredit retains 1 remainder after upgrade");
            // Blood steward Lv6 threshold 5 immediately upgrades at 5 points.
            mockFL.blood_steward <- 6;
            tf.set("ConquestTrade",5);
            tf.set("ConquestNextTrade",dayNow+5);
            C.tradeCredit(town,0,dayNow+5);
            c.eq(tf.getAsInt("ConquestProsperity"),4,"blood_steward Lv6 upgrades prosperity at 5 points");
            mockFL.blood_steward <- 0;
            // Permanently closed undead_city clears ConquestTradeDue immediately.
            tf.set("ConquestRole","undead_city");
            tf.set("ConquestTradeDue",dayNow+1);
            C.tradeCredit(town,0,dayNow+1);
            c.ok(!tf.has("ConquestTradeDue"),"permanently closed undead_city clears ConquestTradeDue");
            tf.remove("ConquestRole");
            // Temporarily besieged defers ConquestTradeDue by +1 day.
            local siegeSit=::new("scripts/entity/world/settlements/situations/besieged_situation");
            town.addSituation(siegeSit);
            tf.set("ConquestTradeDue",dayNow+2);
            C.tradeCredit(town,0,dayNow+2);
            c.eq(tf.getAsInt("ConquestTradeDue"),dayNow+3,"temporarily besieged town defers TradeDue to day+1");
            town.removeSituationByID("situation.besieged");
            foreach (sk in saveKeys)
                if (sk in saved) tf.set(sk,saved[sk]); else tf.remove(sk);
        }

        // 3. Gravekeeper Lv3 facility-role & faction-fallback rare material table + Lv5 bad-terrain speed -25%.
        c.eq(F.gravekeeperFacilityMat(F.getHub("orc_bloodfang"),{Role="bloodfang_rock_pit"})[0],"misc/rock_unhold_core","GK3 bloodfang_rock_pit -> rock_unhold_core");
        c.eq(F.gravekeeperFacilityMat(F.getHub("orc_bloodfang"),{Role="bloodfang_forge"})[0],"misc/orc_black_iron_ingot","GK3 bloodfang_forge -> orc_black_iron_ingot");
        c.eq(F.gravekeeperFacilityMat(F.getHub("barbarian"),{Role="barbarian_frost_aerie"})[0],"misc/frost_eagle_plumes_item","GK3 barbarian_frost_aerie -> frost_eagle_plumes_item");
        c.eq(F.gravekeeperFacilityMat(F.getHub("south"),{Role="southern_serpent_menagerie"})[0],"misc/serpent_skin_item","GK3 southern_serpent_menagerie -> serpent_skin_item");
        c.eq(F.gravekeeperFacilityMat(F.getHub("orc_mirefang"),{Role="generic"})[0],"misc/wyvern_venom_gland_item","GK3 orc_mirefang fallback -> wyvern_venom_gland_item");
        foreach (hk in ["north","south","court","holy","barbarian","orc_bloodfang","orc_mirefang","orc_skullsplitter","undead"])
            c.ok(hk in F.GravekeeperFacilityMats,"GK3 fallback defined for "+hk);
        local oldTerrain=clone ::World.Assets.m.TerrainTypeSpeedMult;
        foreach (ti,bv in ::Const.World.TerrainTypeSpeedMult)
            if (ti<::World.Assets.m.TerrainTypeSpeedMult.len()) ::World.Assets.m.TerrainTypeSpeedMult[ti]=bv;
        S.followerAssets("gravekeeper",5);
        local checkedBad=0;
        foreach (ti,bv in ::Const.World.TerrainTypeSpeedMult)
        {
            if (ti>=::World.Assets.m.TerrainTypeSpeedMult.len()) continue;
            local cur=::World.Assets.m.TerrainTypeSpeedMult[ti];
            if (bv>0.0 && bv<1.0)
            {
                local expected=1.0-(1.0-bv)*0.75;
                c.ok(::Math.abs(cur-expected)<0.005,"GK5 bad terrain "+ti+" penalty -25%");
                ++checkedBad;
            }
            else c.ok(::Math.abs(cur-bv)<0.001,"GK5 normal/impassable terrain "+ti+" unchanged");
        }
        c.ok(checkedBad>0,"GK5 verified bad-terrain speed reductions");
        ::World.Assets.m.TerrainTypeSpeedMult=oldTerrain;

        // 4. Blood Steward Lv2 food +7d (no double stack), Lv4 decay -25% & intel rumor, Lv5 -15% discount, Lv6 +20%/+15% (cap 12).
        local oldFood=::World.Assets.m.FoodAdditionalDays;
        mockFL.blood_steward <- 2;
        ::World.Assets.resetToDefaults();
        local fd1=::World.Assets.m.FoodAdditionalDays;
        ::World.Assets.resetToDefaults();
        local fd2=::World.Assets.m.FoodAdditionalDays;
        c.ok(fd1>=7 && fd1==fd2,"blood_steward Lv2 adds +7 food days without double stacking ("+fd1+")");
        mockFL.blood_steward <- 0;
        ::World.Assets.resetToDefaults();
        c.eq(::World.Assets.m.FoodAdditionalDays,fd1-7,"blood_steward Lv0 removes +7 food days");
        ::World.Assets.m.FoodAdditionalDays=oldFood;

        mockFL.blood_steward <- 0;
        c.eq(F.decayScore(60,0,40).Score,48,"base tribe decay over 40d == 48");
        mockFL.blood_steward <- 4;
        c.eq(F.decayScore(60,0,40).Score,51,"blood_steward Lv4 tribe decay over 40d == 51 (-25%)");
        local rumor=S.bloodStewardIntelRumor();
        c.ok(typeof rumor=="string" && rumor.len()>0,"blood_steward Lv4 intel rumor non-empty");

        mockFL.blood_steward <- 0;
        local baseFur=F.northPrice(F.NorthGoods.fur), baseArena=F.bloodArenaFee("blood_champ");
        mockFL.blood_steward <- 5;
        c.eq(F.northPrice(F.NorthGoods.fur),::Math.round(baseFur*0.85).tointeger(),"blood_steward Lv5 northPrice -15%");
        c.eq(F.bloodArenaFee("blood_champ"),1020,"blood_steward Lv5 blood_champ 1200->1020");
        c.eq(F.bloodArenaFee("blood_beast"),1275,"blood_steward Lv5 blood_beast 1500->1275");

        local oldNorthRel=z.NorthRelation, oldBloodInt=z.Intimidation.orc_bloodfang;
        local bloodRec=F.tribeLedger("orc_bloodfang"), oldBloodLast=bloodRec.Last, oldBloodChange=bloodRec.LastChange;
        mockFL.blood_steward <- 6;
        z.NorthRelation=40;
        c.ok(F.northChange("g19.bs6.north",5,"测试"),"blood_steward Lv6 northChange fires");
        c.eq(z.NorthRelation,46,"blood_steward Lv6 north positive +20% (5->6)");
        z.Intimidation.orc_bloodfang=20;bloodRec.Last=F.D.Day;
        c.ok(F.tribeChange("orc_bloodfang","g19.bs6.tribe",10,"测试"),"blood_steward Lv6 tribeChange fires");
        c.eq(z.Intimidation.orc_bloodfang,32,"blood_steward Lv6 tribe positive +15% (10->12)");
        z.Intimidation.orc_bloodfang=20;
        c.ok(F.tribeChange("orc_bloodfang","g19.bs6.cap.field",12,"测试"),"blood_steward Lv6 .field tribeChange fires");
        c.eq(z.Intimidation.orc_bloodfang,32,"blood_steward Lv6 .field respects RoundLimit 12 cap");
        z.NorthRelation=oldNorthRel;z.Intimidation.orc_bloodfang=oldBloodInt;
        bloodRec.Last=oldBloodLast;bloodRec.LastChange=oldBloodChange;
        foreach (ek in ["g19.bs6.tribe","g19.bs6.cap.field"]) if (ek in bloodRec.ScoreEvents) delete bloodRec.ScoreEvents[ek];
        if ("Relations" in z && "g19.bs6.north" in z.Relations) delete z.Relations["g19.bs6.north"];
        F.syncNorth();

        // 5. Banshee Lv3/5 isWaryHumanParty covers all hostile factions (holy/barbarian/tribes/minor/court) and excludes player.
        mockFL.banshee <- 3;
        local testFactions=[F.tribeFaction("orc_bloodfang"),F.minorOrcs(),F.factionOf(["Barbarians"]),::World.FactionManager.getFaction(F.getHub("holy").Owner)];
        foreach (tfac in testFactions)
        {
            if (tfac==null) continue;
            local p=tfac.spawnEntity(F.site(F.getHub("barbarian")).getTile(),"警戒测试队",false,null,0);
            c.ok(S.isWaryHumanParty(p),"banshee Lv3 wary covers hostile faction "+tfac.getID());
            p.die();
        }
        c.ok(!S.isWaryHumanParty(::World.State.getPlayer()),"banshee Lv3 wary excludes player party");
        }
        catch (e) { S.followerLevel=origFL; throw e; }
        S.followerLevel=origFL;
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
                T.caseRun(1906,"holy_collapse_and_pale_standing",holyAndPaleStanding);
                T.caseRun(1907,"switch_cross_matrix",switchCrossMatrix);
                T.caseRun(1908,"roster_sampling_and_pricing_consistency",rosterSamplingAndPricing);
                T.caseRun(1909,"polish_world_a2_b3_b4_c2",polishWorldA2B3B4C2);
                T.caseRun(1910,"v60_followers_prosperity_davkul",v60FollowersProsperityDavkul);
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
            local trial=function(ts)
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
            };
            // Drain queued world UI queries before switching the native active state.
            // The tooltip bridge needs the world camera until its deferred reply.
            ws.setPause(true);
            ::Time.scheduleEvent(::TimeUnit.Real,800,function(_)
            {
                T.startFlatCombat(ws,"FrontierTeams",[dummy],trial);
            },null);
        }
    });
    T.Plans=[];
    for(local i=0;i<count;++i)
        T.Plans.push({Kind="world",Groups=["g19"],Scenario="scenario.pale_sovereign",Seed=i==0?"CAVTESTG15":"VFRONT"+(1000+i),Affixes=false});
},::Hooks.QueueBucket.VeryLate);
