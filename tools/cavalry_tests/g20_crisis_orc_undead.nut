// Candidate-only probes. All campaign flags and equipment are confined to disposable worlds.
local mod=::Hooks.register("z_tmp_cavalry_test_g20","1.0.0","Frontier acceptance 20");
if (!("CavTestFastUIRegistered" in ::getroottable()))
{
    ::CavTestFastUIRegistered <- true;
    ::Hooks.registerJS("ui/mods/z_tmp_cavalry_fast_ui.js");
}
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

    local normalize=F.normalize;
    F.normalize=function(raw,pale)
    {
        local settings=clone raw;
        foreach (key in F.Switches) settings[key]=true;
        settings.ElementalPhys=true;
        return normalize.call(this,settings,pale);
    };
    local function roundtrip(c)
    {
        local saved=::MSU.Class.SerializationEmulator(::MSU.System.Serialization.SerializationMetaData);
        F.save(saved);F.writePhysical(saved);
        local restored=::MSU.Class.DeserializationEmulator(saved.getMetaData(),saved.getData());
        c.ok(F.load(restored),"deserialize world ledger");
        F.readPhysical(restored);
        F.rebind();
    }
    local function boundaries(c)
    {
        foreach (i,n in [0,60,100,125,140,150,150,150])
            c.eq(F.slotCapacity(i),n,"capital rank "+i);
        local h=F.getHub("undead"), line=F.Defense.undead, main=0, waiting=0;
        foreach (row in line) if (row.len()>4) waiting+=row[1];else main+=row[1];
        c.eq(main,24,"black stone opening");c.eq(waiting,16,"black stone reserves");
        c.ok(h!=null && h.Roster.len()>=24,"standing force");
        foreach(n in [45,46,47,56,57])
        {
            foreach(empty in [false,true]) foreach (keep in [0,1,3,8])
            {
                local a=F.waveSeats(n,keep,16,18,empty);
                c.eq(a,!empty && n>=46?0: ::Math.max(0,57-n-keep),"wave seats "+n+" "+keep+" "+empty);
                c.eq(F.waveSeats(n,keep,16,0,empty),0,"no free tile");
            }
            T.logPair("wave_"+n,{occupied=F.waveSeats(n,0,16,18,false),cleared=F.waveSeats(n,0,16,18,true)});
        }
        c.eq(F.waveBudget(20,2,2,40).First,24,"24 + 16");
        c.ok(F.waveBudget(20,2,2,40).PlanA,"continue in local combat");
        c.eq(F.waveBudget(33,5,6,40).First,4,"narrow entry");
        c.eq(F.waveBudget(34,9,8,40).First,0,"no overflow");
        c.eq(F.waveSeats(24,0,99,99,false),12,"per-wave upper bound");
        c.eq(F.waveSeats(24,0,7,99,false),7,"no new troops");
        c.eq(F.waveSeats(24,0,99,6,false),6,"tile bound");
        c.approx(F.crisisDebits(100,22,6),16,0.001,"native siege credit");
        c.approx(F.crisisDebits(40,8,10),0,0.001,"no double debit");
        local used=0,last=0,seen={};
        for(local i=0;i<10;++i)
        {
            local x=F.crisisCandidates(used,last,true,true,true);
            c.ok(x.Pool.len()>0 && x.Pool.find(last)==null,"non-repeating crisis");
            if (x.Reset) { used=0;seen.clear(); }
            local id=x.Pool[0];
            c.ok(!(id in seen),"full cycle");
            used=used | (1 << (id-1));last=id;seen[id] <- true;
            if ((i+1)%5==0) c.eq(seen.len(),5,"fifth crisis round "+i);
        }
        c.eq(F.crisisCandidates(0,0,false,false,false).Pool.len(),2,"crisis fallback");
        foreach(n in [12,17,20,24,31,32])
        {
            local a=F.tribalSplit(n);
            c.eq(a[0]+a[1]+a[2],n,"tribal headcount");
            foreach(i,key in [40,35,25]) c.approx(a[i],n*key/100.0,1.0,"tribal share "+n+"-"+i);
        }
    }
    local function accounts(c)
    {
        local h=F.getHub("orc_skullsplitter"), D=F.D, day=D.Day, initial=h.Balance.StrategicCrowns;
        local active=null;
        foreach (a in h.Children) if (F.Facilities[h.Kind][a.Index].Role=="skullsplitter_slag") active=a;
        c.ok(active!=null && active.Active,"slag camp active");
        for(local i=1;i<=5;++i)
        {
            D.Day=day+i;
            F.facilityDay(h);F.facilityDay(h);
            c.eq(h.Balance.StrategicCrowns,initial+200*i,"one mint per day "+i);
            c.ok(F.reconcile(h),"balanced production");
        }
        active.Active=false;active.Retry=D.Day+2;++D.Day;F.facilityDay(h);
        c.eq(h.Balance.StrategicCrowns,initial+1000,"offline");
        active.Active=true;
        T.logPair("slag_income",{initial=initial,after=h.Balance.StrategicCrowns,days=6});
        local balances={}, held={}, plan={UID=F.next("probe"),Holds={},Contributors=clone F.Tribes,State="reserved"};
        foreach(i,k in F.Tribes)
        {
            local a=F.getHub(k), ref=plan.UID+"."+k;
            balances[k] <- a.Balance.StrategicCrowns;
            held[k] <- a.Reserved.StrategicCrowns;
            c.ok(F.reserve(a,ref,{StrategicCrowns=20+i}),"reserve "+k);
            c.eq(a.Balance.StrategicCrowns,balances[k],"no early debit");
            plan.Holds[k] <- {Hold=ref};
        }
        D.Plans[plan.UID] <- plan;
        c.ok(!F.reserve(h,plan.UID+".short",{StrategicCrowns=10001}),"failed participant");
        F.cancelPlan(plan);
        foreach (k in F.Tribes)
        {
            local a=F.getHub(k);
            c.eq(a.Reserved.StrategicCrowns,held[k],"rollback "+k);
            c.eq(a.Balance.StrategicCrowns,balances[k],"cash intact");
            local ref=plan.UID+".transfer."+k;
            c.ok(F.reserve(a,ref,{StrategicCrowns=20}),"second order");
            c.ok(F.commit(a,ref,null,"legion")!=null && F.commit(a,ref,null,"legion")!=null,"repeat receipt");
            c.eq(a.Balance.StrategicCrowns,balances[k]-20,"commit once "+k);
            c.ok(F.reconcile(a),"reconciled "+k);
        }
        D.Day=day;
        foreach(a in h.Children) a.LastDay=day;
    }
    local function scores(c)
    {
        local z=F.frontierState();
        foreach(k in F.Tribes)
        {
            local a=F.tribeLedger(k);
            foreach (v in [20,40,60,80,100])
            {
                c.ok(F.tribeMood(v-1)!=F.tribeMood(v),"threshold "+v);
                z.Intimidation[k]=v-1;
                c.eq(F.tribePursuit(k,true,120,100),v<=80,"weak pursuit below "+v);
                z.Intimidation[k]=v;
                c.eq(F.tribePursuit(k,true,120,100),v<80,"weak pursuit at "+v);
                c.eq(F.tribePursuit(k,false,90,100),v<60,"strong pursuit at "+v);
                c.eq(F.tribePursuit(k,false,70,100),v<20,"patrol risk "+v);
                c.ok(F.tribePursuit(k,false,1,100,false),"forced quest encounter");
            }
            a.Avoid=F.D.Day+12;
            c.ok(!F.tribePursuit(k,false,200,100),"12 days safe");
            a.Avoid=F.D.Day;
            c.ok(F.tribePursuit(k,false,200,100),"expiry");
            z.Intimidation[k]=0;
        }
        local k=F.Tribes[0],h=F.getHub(k), v=F.decayScore(99,11,32);
        c.eq(v.Score,93,"two decays in 21 days");c.eq(v.Since,31,"unused day carried over");
        local r={Valid=true,Outcome="victory"}, b={UID="field.test",Kind="party",Group=null,Outcomes={},Unresolved=false,PendingWaves=[]};
        foreach(i,role in ["warlord","warlord","bog_guard","rock_guard"])
            b.Outcomes["u"+i] <- {Dead=true,PlayerKill=true,Source=k,Role=role,Champion=true,Boss=false};
        F.finishScores(h,b,r);F.finishScores(h,b,r);
        c.eq(F.intimidation(k),12,"ordinary victory cap");
        F.tribeChange(k,"probe.reset",-12,"probe");
        b.UID="siege.test";b.Kind="assault";b.Outcomes={chief={Dead=true,PlayerKill=true,Source=k,Role=k+"_boss",Champion=true,Boss=true}};
        F.finishScores(h,b,r);F.finishScores(h,b,r);
        foreach(i,tribe in F.Tribes) c.eq(F.intimidation(tribe),i==0?70:5,"unique chief/stronghold "+tribe);
        F.tribeChange(k,"full",30,"probe");
        local a=F.tribeLedger(k);
        c.eq(a.Choice,"pending","first maximum");
        a.Choice="tribute";F.tribeChange(k,"drop",-20,"probe");F.tribeChange(k,"recover",20,"probe");
        c.eq(a.Choice,"tribute","locked promise");
        c.ok(!F.tribeChange(k,"drop",-20,"probe"),"no replay");
        roundtrip(c);c.eq(F.tribeLedger(k).Choice,"tribute","save choice");
        c.eq(F.intimidation(k),100,"save score");
        c.ok((k+"_boss") in F.D.Front.Bosses,"save leader death");
    }

local function liveCrises(c)
    {
        local ge=::World.FactionManager.getGreaterEvil(),day=F.D.Day;
        local old=clone ge;
        ge.Type=2;ge.Phase=::Const.World.GreaterEvilPhase.Live;ge.Strength=100.0;
        F.crisisTick();F.syncTribes();
        c.ok(F.bloodOathReady(),"full emergency coalition");
        foreach(k in F.Tribes)
        {
            local a=F.tribeFaction(k);
            c.eq(F.campLimit(a),10,"green crisis cap");
            foreach(r in F.Tribes) if (k!=r) c.ok(a.isAlliedWith(F.tribeFaction(r).getID()),"joint ally "+r);
        }
        local h=F.getHub(F.Tribes[0]);
        F.tribeCollapse(h);F.tribeCollapse(h);
        c.approx(ge.Strength,82.0,0.01,"one crisis debit for chief and bastion");
        c.ok(!F.bloodOathReady(),"feud dissolves alliance");
        F.D.Day=day+11;F.syncTribes();c.ok(!F.bloodOathReady(),"feud day eleven");
        F.D.Day=day+12;F.syncTribes();c.ok(F.bloodOathReady(),"truce resumed day twelve");
        F.D.Day=day;
        ge.Type=5;ge.Strength=100.0;F.crisisTick();F.syncTribes();
        c.eq(F.campLimit(F.factionOf(["Barbarians"])),20,"winter cap");
        c.ok(!F.bloodOathReady(),"winter not a tribal alliance");
        c.ok(F.milestone("a","pen") && F.milestone("b","pen") && F.milestone("c","pen"),"three pens");
        c.approx(ge.Strength,100.0*0.92*0.92*0.96,0.01,"third pen reduced");
        c.ok(!F.milestone("d","pen"),"no fourth");
        c.ok(F.milestone("march","siege") && !F.milestone("siege","siege"),"either siege route");
        c.ok(F.milestone("captain","khan") && !F.milestone("capital","khan"),"single leader");
        ge.Type=3;ge.Strength=100.0;F.crisisTick();
        local campaign=F.campaign("undead"),home=F.getHub("undead"),o=null;
        c.ok(campaign!=null && campaign.Obelisks.len()>0 && campaign.Obelisks.len()<=3,"obelisk limits");
        campaign.Next=day+50;
        foreach(uid,point in campaign.Obelisks) if (point.Main) o=point;
        c.ok(o!=null && F.obeliskTaken(campaign,o.UID,"player"),"player choice");
        local amount=S.get("Reserve");S.set("Reserve",30);
        c.ok(F.chooseObelisk(o.UID,true),"pay siphon");
        c.eq(S.get("Reserve"),10,"reserve price");
        F.imperialDay(campaign,home,day+9);
        c.eq(o.State,"siphoning","not early");
        c.eq(S.get("Reserve"),::Math.min(64,S.reserveLimit()),"nine ticks");
        c.ok(!F.completeObelisk(campaign,o,true),"no early cash out");
        F.imperialDay(campaign,home,day+10);F.imperialDay(campaign,home,day+10);
        c.eq(o.State,"depleted","day ten complete");c.eq(campaign.Pressure,25,"one pressure reward");
        c.ok(!F.completeObelisk(campaign,o,true),"no duplicate jade");
        c.ok(F.imperium("crown",100,"probe") && !F.imperium("crown",100,"probe"),"single pressure receipt");
        c.eq(campaign.Pressure,100,"pressure cap");
        foreach(uid,extra in campaign.Obelisks)
        {
            if (extra.Main || extra.State!="open") continue;
            S.set("Reserve",40);
            c.ok(F.obeliskTaken(campaign,uid,"player") && F.chooseObelisk(uid,true),"second obelisk");
            ++extra.HomeEpoch;
            F.imperialDay(campaign,home,day+1);
            c.eq(extra.State,"expired","ownership invalidates pending siphon");
            break;
        }
        S.set("Reserve",amount);
        ge.Phase=::Const.World.GreaterEvilPhase.NotSet;F.crisisTick();
        foreach(k,v in old) ge[k]=v;
        F.crisisTick();
        local before=S.conquestReserveBonus();
        S.set("FH.ImperialThrone",1);
        c.eq(S.conquestReserveBonus(),before+40,"separate throne allowance");
        S.set("FH.ImperialThrone",0);
        c.eq(S.conquestReserveBonus(),before,"loss");
    }

    local function captives(c)
    {
        local H=::HumanSlaveCapture, ids={}, stash=::World.Assets.getStash();
        foreach(pair in [
            ["hsc_eightfold_trial_event", "event.hsc_eightfold_trial"],
            ["hsc_event_01_fodder_and_chains", "event.hsc_fodder_and_chains"],
            ["hsc_event_02_weight_of_conscience", "event.hsc_weight_of_conscience"],
            ["hsc_event_03_night_of_riot", "event.hsc_night_of_riot"],
            ["hsc_event_04_wounds_have_voices", "event.hsc_wounds_have_voices"],
            ["hsc_event_05_noble_gaze", "event.hsc_noble_gaze"],
            ["hsc_event_06_old_master_revenge", "event.hsc_old_master_revenge"],
            ["hsc_event_07_call_of_eightfold", "event.hsc_call_of_eightfold"],
            ["hsc_event_08_torn_shackles", "event.hsc_torn_shackles"],
            ["hsc_event_09_interrogation", "event.hsc_interrogation"],
            ["hsc_front_broker_event", "event.hsc_front_broker"],
            ["hsc_front_key_event", "event.hsc_front_key"],
            ["hsc_front_ransom_event", "event.hsc_front_ransom"],
            ["hsc_front_rescue_event", "event.hsc_front_rescue"],
            ["hsc_front_scroll_event", "event.hsc_front_scroll"],
            ["hsc_front_snow_event", "event.hsc_front_snow"],
            ["hsc_event_10_champion_duel", "event.hsc_champion_duel"]])
        {
            local entry=::new("scripts/events/events/"+pair[0]);
            c.eq(entry.m.ID,pair[1],"native event ID "+pair[0]);
            c.ok(!(entry.m.ID in ids),"unique event "+pair[0]);ids[entry.m.ID] <- true;
            c.ok(entry.m.Screens.len()>0,"event screens "+pair[0]);
            local pages={};
            foreach(page in entry.m.Screens)
            {
                c.ok(!(page.ID in pages),"no clashing screen "+pair[0]+"/"+page.ID);
                pages[page.ID] <- true;
            }
            if (pair[0].find("hsc_front_")==0) c.ok("A" in pages && "FH_Resolution" in pages,"entry and resolution");
        }
        c.eq(ids.len(),17,"all events");c.eq(H.FrontStories.len(),6,"new stories");
        c.eq(H.trialName(),"冥府献祭坑","origin label");
        local path="scripts/items/misc/hsc_captive_item";
        local make=function(uid,script,origin)
        {
            local obj=::new(path);
            obj.HSC_setup("raider_background","试验俘虏",5,0,true,
                {__origin_uid=uid,__origin_script=script,__origin_faction=origin,__captured_day="1",__origin_tribe="orc_mirefang"},200);
            return obj;
        };
        local item=make("g20.1","necromancer","north"),fake=make("g20.2","zombie_treasure_hunter","holy");
        local saved=::MSU.Class.SerializationEmulator(::MSU.System.Serialization.SerializationMetaData);
        item.onSerialize(saved);
        local copy=::new(path);copy.onDeserialize(::MSU.Class.DeserializationEmulator(saved.getMetaData(),saved.getData()));
        c.ok(H.isOrigin(copy,"north") && !H.isOrigin(copy,"holy"),"mother identity");
        c.eq(H.captiveField(copy,"origin_tribe"),"orc_mirefang","tribe readback");
        c.ok(H.isScholar(copy,true) && !H.isScholar(fake,true),"living scholar and invalid treasure captive");
        c.ok(copy.m.HSC_Champion && !copy.m.HSC_Used,"captive status");
        stash.add(copy);stash.add(fake);
        c.ok(H.frontPrisoner("g20.1")!=null,"exact captive lookup");
        c.ok(!H.consumeExact([copy,copy]) && H.frontPrisoner("g20.1")!=null,"invalid double selection is atomic");
        c.ok(H.consumeExact([copy]) && !H.consumeExact([copy]),"only one handover");
        c.ok(H.frontPrisoner("g20.1")==null && H.frontPrisoner("g20.2")!=null,"same background unaffected");
        stash.remove(fake);
        local names={};
        foreach(k,spec in F.FrontSpecs)
        {
            local job=::new("scripts/contracts/contracts/"+spec.Script+"_contract");
            c.eq(job.m.FH_Key,k,"correct contract "+k);
            c.eq(job.m.Type,"contract."+spec.Script,"native type "+k);
            c.eq(job.m.Name,spec.Name,"title "+k);
            c.ok(!(job.m.Type in names),"distinct contract "+k);names[job.m.Type] <- true;
        }
        c.eq(names.len(),33,"contract templates");
    }
    local function fullStash(c)
    {
        local bag=::World.Assets.getStash(), extra=[],key="g20.unique",trophy="g20.tribute";
        local path="weapons/legendary/pale_fh_bloodfang_cleaver";
        while (bag.hasEmptySlot() && extra.len()<800)
        {
            local item=::new("scripts/items/weapons/shortsword");
            bag.add(item);
            if (bag.getItems().find(item)==null) break;
            extra.push(item);
        }
        c.ok(!bag.hasEmptySlot() && extra.len()>2,"stash filled");
        c.ok(F.frontierAsset(key,path),"reserve first clear");
        c.ok(!F.frontierAsset(key,path),"no duplicate reservation");
        c.ok(F.orcTrophy("orc_bloodfang",trophy),"reserve tribute");
        foreach(id in [key,trophy])
        {
            local r=F.D.Rewards[id];
            c.eq(r.State,"reserved_pending","pending "+id);
            c.ok(r.Parts[0].UID in F.Physical,"physical held "+id);
        }
        roundtrip(c);
        foreach(id in [key,trophy])
        {
            local r=F.D.Rewards[id];
            c.eq(F.claimItems(r),0,"full after reload");
            bag.remove(extra.pop());
            c.eq(F.claimItems(r),1,"released once "+id);
            c.eq(F.claimItems(r),0,"no replay "+id);
            c.eq(r.State,"delivered","receipt "+id);
            c.ok(!(r.Parts[0].UID in F.Physical),"no clone in reserve");
        }
        foreach(item in extra) bag.remove(item);
        c.ok(!F.orcTrophy("orc_bloodfang",trophy),"no repeat tribute");
    }
    T.registerGroup(mod,"g20",{
        Title="Frontier supply pressure, events and two rotations",Kind="world",Affixes=false,Scenario="scenario.pale_sovereign",Seed="CAVTESTG15",
        OnWorld=function(ws,done)
        {
            T.caseRun(2001,"capital_waves_rotation",boundaries);
            T.caseRun(2002,"operating_ruined_and_shared_accounts",accounts);
            T.caseRun(2006,"events_contracts_and_captive_identity",captives);
            T.caseRun(2007,"full_stash_save_and_claim",fullStash);
            T.caseRun(2003,"three_tribe_score_and_identity",scores);
            T.caseRun(2004,"crisis_transitions_and_siphon",liveCrises);
            T.caseRun(2005,"economy_202_days",function(c)
            {
                local D=F.D, start=D.Day, cases=0;
                local north=F.hubs("north")[0], court=F.getHub("court"), fired=0;
                local seedBalances={};
                foreach (h in F.hubs()) seedBalances[h.UID] <- h.Balance.StrategicCrowns;
                F.crisisTick();
                local engineers=0, damaged=F.child(F.getHub("orc_bloodfang"),0);
                F.damageManagedFacility(damaged.UID,"raid");
                for (local n=1;n<=202;n++)
                {
                    local started=::Time.getRealTimeF();
                    D.Day=start+n;
                    foreach (home in F.hubs())
                    {
                        F.facilityDay(home);
                        foreach (fn in F.Hooks.Day) fn(home,D.Day);
                        home.LastDay=D.Day;
                        c.ok(F.reconcile(home),"ledger "+home.UID+" "+D.Day);
                        c.ok(home.Balance.StrategicCrowns>=0 && home.Balance.StrategicCrowns<=10000,"crowns "+home.UID);
                    }
                    foreach (id,g in clone D.Parties)
                    {
                        if (!(id in D.Parties)) continue;
                        local h=F.getHub(g.Source), p=F.entity(g.ID);
                        if (p==null) { F.partyLost(g); continue; }
                        if (D.Day<=g.Start) continue;
                        if (g.Cargo!="")
                        {
                            F.resolveShipment(D.Shipments[g.Cargo],g.State=="returning"?"returned":"delivered");
                            continue;
                        }
                        if (g.Kind=="engineers")
                        {
                            if (!F.arriveRepair(g,h)) F.partyLost(g,false); else ++engineers;
                            continue;
                        }
                        if ("Native" in g)
                        {
                            c.eq(g.Tier,0,"native does not use treasury mobilization");
                            F.nativeDay(g,h,p);
                            if (g.Recall) F.settleParty(h,g,p);
                            continue;
                        }
                        if (g.Kind=="border" || g.Kind=="retinue" || g.Kind=="auction") { F.goHome(g,p); F.settleParty(h,g,p); continue; }
                        if (g.State=="returning") { F.settleParty(h,g,p); continue; }
                        local k=F.missionClass(g.Kind);
                        c.ok(k!=4 || g.Start>=101 || g.CrisisEpoch>0,"no early coalition");
                        c.ok(k<3 || g.Start>=101 || g.CrisisEpoch>0,"no early expedition");
                        c.ok(g.Tier==0 || g.Start>=101,"no early mobilization");
                        if (k>=3) ++fired;
                        local dest=F.entity(g.Destination);
                        if (dest==null) F.partyLost(g,false);
                        else if (k>=2) F.updateMilitary(h,g,p,dest,true);
                        else F.goHome(g,p);
                        ++cases;
                    }
                    F.regionDay(D.Day);
                    F.measureDay(D.Day,started);
                    if (D.Day%10==0)
                    {
                        local v=F.LastInterval;
                        c.eq(v.Day,D.Day,"interval timestamp");
                        c.ok(v.Days>0 && v.Inventory.len()>0 && v.Parties>=0 && v.DayMS>=0,"campaign traffic and treasury");
                    }
                    if (n%10==0 || n==202)
                    {
                        local amount=0;
                        foreach (h in F.hubs()) amount+=h.Balance.StrategicCrowns;
                        T.logPair("day_"+n,{coins=amount,operations=cases,large=fired,parties=D.Parties.len()});
                    }
                    if (n==70 || n==150)
                    {
                        D.LastDay=D.Day;

                        local saved=::MSU.Class.SerializationEmulator(::MSU.System.Serialization.SerializationMetaData);
                        F.save(saved);
                        c.ok(F.load(::MSU.Class.DeserializationEmulator(saved.getMetaData(),saved.getData())),"day snapshot");
                        F.rebind();
                        D=F.D;
                    }
                }
                c.ok(cases>0,"orders sent");
                c.ok(fired>0,"large armies");
                c.ok(engineers>0,"engineers reached ruins");
                c.ok(F.child(F.getHub("orc_bloodfang"),0).Active,"reconstruction");
                c.eq(D.Day,start+202,"whole interval");
            });
            done();
        }
    });
},::Hooks.QueueBucket.VeryLate);
