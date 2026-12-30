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
        local und0=F.child(home,0,false), und0Active=und0!=null?und0.Active:true, und0HadRet=und0!=null && ("Retired" in und0);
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
        if (und0!=null)
        {
            und0.Active=und0Active;
            if (!und0HadRet && ("Retired" in und0)) delete und0.Retired;
        }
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
    local function bc4C9AndLeaders(c)
    {
        local ge=::World.FactionManager.getGreaterEvil(), oldGe=clone ge;
        local oldCrises=clone F.D.Crises, z=F.frontierState(), barb=F.getHub("barbarian");
        local startStr=::Const.Factions.GreaterEvilStartStrength;
        // Snapshot & clear barbarian hub/boss state possibly dirtied by #2005 202-day random simulation.
        local oldBarbDestroyed=barb.Destroyed, oldBarbFrozen=barb.Frozen, oldBarbOwner=barb.Owner;
        local hadKhanBoss="barbarian_khan_boss" in z.Bosses, oldKhanBoss=hadKhanBoss?z.Bosses.barbarian_khan_boss:null;
        local hadKhanAway="barbarian_khan_boss" in barb.Away, oldKhanAway=hadKhanAway?barb.Away.barbarian_khan_boss:null;
        local bCamp=null, oldRefuge=false;
        local undHub=F.getHub("undead"), undChild0=F.child(undHub,0,false);
        local oldChild0Active=undChild0!=null?undChild0.Active:true;
        local oldChild0HadRet=undChild0!=null && ("Retired" in undChild0);
        local oldStage=S.crusaderStage(), obKey="";
        local function restoreBc4State()
        {
            if (bCamp!=null) bCamp.Refuge=oldRefuge;
            barb.Destroyed=oldBarbDestroyed;barb.Frozen=oldBarbFrozen;barb.Owner=oldBarbOwner;
            if (hadKhanBoss) z.Bosses.barbarian_khan_boss <- oldKhanBoss;
            else if ("barbarian_khan_boss" in z.Bosses) delete z.Bosses.barbarian_khan_boss;
            if (hadKhanAway) barb.Away.barbarian_khan_boss <- oldKhanAway;
            else if ("barbarian_khan_boss" in barb.Away) delete barb.Away.barbarian_khan_boss;
            S.set("CrusaderStage",oldStage);
            if (obKey!="" && obKey in F.D.History) delete F.D.History[obKey];
            if (undChild0!=null)
            {
                undChild0.Active=oldChild0Active;
                if (!oldChild0HadRet && ("Retired" in undChild0)) delete undChild0.Retired;
            }
            ge.Phase=::Const.World.GreaterEvilPhase.NotSet;F.crisisTick();
            foreach (k,v in oldGe) ge[k]=v;
            F.D.Crises=oldCrises;F.crisisTick();
        }
        try
        {
        // 1. bc4 55% threshold vs alternate (Nests>=3 && Vanguards>=2) decapitation condition.
        barb.Destroyed=false;barb.Frozen=false;barb.Owner=barb.Original;
        if ("barbarian_khan_boss" in z.Bosses) delete z.Bosses.barbarian_khan_boss;
        if ("barbarian_khan_boss" in barb.Away) delete barb.Away.barbarian_khan_boss;
        ge.Type=5;ge.Phase=::Const.World.GreaterEvilPhase.Live;ge.Strength=startStr*0.60;
        F.crisisTick();
        bCamp=F.campaign("barbarian");
        if (bCamp!=null) { oldRefuge=bCamp.Refuge; bCamp.Refuge=false; }
        F.D.Crises.Nests <- 2;F.D.Crises.Vanguards <- 1;
        c.eq(F.chooseFrontTarget("bc4",F.site(barb)),null,"bc4 locked above 55% without alt kills");
        F.D.Crises.Nests=3;F.D.Crises.Vanguards=2;
        local altTarget=F.chooseFrontTarget("bc4",F.site(barb));
        c.ok(altTarget!=null && altTarget.Target!=null,"bc4 unlocked via alt condition (3 nests + 2 vanguards)");
        F.D.Crises.Nests=0;F.D.Crises.Vanguards=0;ge.Strength=startStr*0.54;
        local pctTarget=F.chooseFrontTarget("bc4",F.site(barb));
        c.ok(pctTarget!=null && pctTarget.Target!=null,"bc4 unlocked below 55% crisis strength");
        z.Bosses.barbarian_khan_boss <- {Home=barb.UID,Day=F.D.Day,State="probe"};
        c.eq(F.chooseFrontTarget("bc4",F.site(barb)),null,"bc4 locked once khan dead");
        delete z.Bosses.barbarian_khan_boss;

        // 2. Old C9 & uc1 same-target single settlement + holy destroyed fallback.
        if (undChild0!=null) { undChild0.Active=true; if ("Retired" in undChild0) delete undChild0.Retired; }
        ge.Type=3;ge.Strength=100.0;F.crisisTick();
        local camp=F.campaign("undead"), mainO=null;
        foreach (uid,o in camp.Obelisks) if (o.Main) mainO=o;
        c.ok(mainO!=null,"undead campaign main obelisk");
        S.set("CrusaderStage",2);
        c.eq(F.chooseFrontTarget("uc2",F.site(undHub)),null,"uc2 disabled when holy destroyed");
        c.ok(F.chooseFrontTarget("uc1",F.site(undHub))!=null,"uc1 stays open when holy destroyed");
        S.set("CrusaderStage",oldStage);
        c.ok(F.obeliskTaken(camp,mainO.UID,"player"),"take main obelisk");
        c.ok(F.completeObelisk(camp,mainO,false),"smash obelisk once");
        c.ok(!F.completeObelisk(camp,mainO,false),"same obelisk cannot settle twice (C9/uc1 dedupe)");
        obKey="obelisk."+camp.Epoch+"."+mainO.UID;
        }
        catch (e) { restoreBc4State(); throw e; }
        restoreBc4State();
    }
    local function pitEventsAndCourtBreak(c)
    {
        local z=F.frontierState(), blood=F.getHub("orc_bloodfang"), mire=F.getHub("orc_mirefang");
        local user=::World.State.getPlayer(), siteB=F.site(blood), siteM=F.site(mire);
        local oldPos=user.getPos(), oldDay=F.D.Day, oldPit=("Pit" in z ? z.Pit : null);
        local oldMoney=::World.Assets.getMoney();
        local function moveNear(s) { local t=F.departure(s); user.setPos(t==null?s.getPos():t.Pos); }
        moveNear(siteB);
        F.credit(blood,"WarbandStock",120);
        F.credit(mire,"WyvernBrood",80);
        local makePit=function(uid)
        {
            local p={UID=uid,Home=blood.UID,Epoch=blood.Epoch,Start=F.D.Day,End=F.D.Day+10,Radius=10,Phase=0,Invited=false,Ignored=false,Done=false,Raid=""};
            z.Pit <- p;
            return p;
        };
        try
        {

        // Choice 1: pass
        local p1=makePit("pit.pass");
        c.ok(F.pitReply(p1,"pass") && p1.Ignored && !p1.Done,"blood pit choice 1: pass");
        // Choice 2: slay envoy
        local p2=makePit("pit.slay");
        c.ok(F.pitReply(p2,"slay") && p2.Done && F.tribeLedger("orc_bloodfang").Revenge=="pit.slay","blood pit choice 2: slay");
        F.tribeLedger("orc_bloodfang").Revenge="";
        // Choice 3: poison mushrooms (requires Pale Sovereign or pact)
        local p3=makePit("pit.poison"), stockBefore=F.available(blood,"WarbandStock");
        c.ok(F.pitReply(p3,"poison") && p3.Done,"blood pit choice 3: poison");
        c.ok(F.available(blood,"WarbandStock")<stockBefore,"poison debits 20% WarbandStock");
        c.ok(!F.bloodOathReady(),"poison triggers tribal feud");
        // Choice 4: pitRaid during contest (outer facility -25% garrison)
        local p4=makePit("pit.raid"), child=F.child(blood,0);
        c.ok(child!=null && child.Active,"bloodfang child 0 active for pitRaid");
        local childSite=F.entity(child.ID);
        moveNear(childSite);
        if (F.pitRaid(p4,child))
        {
            c.ok(p4.Done && p4.Phase==3 && F.D.Encounter!=null && "PitRaid" in F.D.Encounter,"blood pit choice 4: pitRaid");
            F.finishEncounter(F.D.Encounter,"void");
        }
        // Choice 5: pit two-round foot challenge (win & lose)
        moveNear(siteB);
        local p5=makePit("pit.fight"), roster=::World.getPlayerRoster().getAll(), seats=[];
        foreach (a in roster) if (F.duelEligible(a) && ::NorthMod.duelSafe(a)) { seats.push(a.getID()); if (seats.len()==1) break; }
        if (seats.len()>0)
        {
            local scoreBefore=F.intimidation("orc_bloodfang");
            c.ok(F.openFootChallenge(siteB,"pit",seats),"blood pit choice 5: start round 1");
            local d=z.Duel, b1=F.D.Encounter;
            c.ok(d!=null && d.Round==1 && b1!=null,"pit round 1 active");
            b1.Started=true;
            F.finishEncounter(b1,"victory");
            c.eq(d.Round,2,"pit advances to round 2 on win");
            local b2=F.D.Encounter;
            if (b2!=null) { b2.Started=true; F.finishEncounter(b2,"victory"); }
            c.ok(d.Done && F.tribeLedger("orc_bloodfang").Avoid>=F.D.Day+12,"pit round 2 win grants 12-day avoidance");
            c.ok(::World.Assets.getMoney()>=oldMoney+1800,"pit win grants 1800 crowns");
            if (scoreBefore<=80) c.ok(F.intimidation("orc_bloodfang")>scoreBefore,"pit win increases intimidation");
        }

        // Three orc exclusive events + goblin court pact break.
        local court=F.getHub("court");
        if (court!=null)
        {
            court.Route="hostile";
            court.Frozen=false;
            court.Destroyed=false;
            F.D.Court.Signed=false;
            F.D.Court.Invited=true;
            F.D.Court.Proof="头目";
            F.D.Court.AlertUntil=0;
            if (F.D.Court.Trust<=0 && F.D.Court.Dread<50) F.D.Court.Trust=40;
        }
        F.signPact();
        c.ok(F.signed(),"goblin pact signed");
        moveNear(siteM);
        z.Intimidation.orc_mirefang=80;
        local mireRec=F.tribeLedger("orc_mirefang");
        mireRec.Trade=0;
        local scales=::new("scripts/items/misc/wyvern_scales_item");
        ::World.Assets.getStash().add(scales);
        c.ok(F.tribalTrade(mire,scales,false),"orc exclusive 1: tribalTrade");
        c.ok(mireRec.Trade>F.D.Day,"tribalTrade sets 20-day cooldown");

        local coffin=::new("scripts/items/accessory/wardog_item");
        coffin.setType(::Const.Companions.TypeList.BGP_orc_scar_snatcher);
        M.Pets.setPetMeta(coffin,{FH_OriginUID="g20.warlord.1",FH_Tribe="orc_mirefang",FH_OriginRole="warlord",FH_Raised="1"});
        ::World.Assets.getStash().add(coffin);
        local retMsg=F.tribalReturn(mire,coffin);
        c.ok(typeof retMsg=="string" && ("show.g20.warlord.1" in z.Records),"orc exclusive 2: tribalReturn warlord coffin");
        c.eq(F.tribalReturn(mire,coffin),false,"tribalReturn single-use per warlord");
        ::World.Assets.getStash().remove(coffin);

        // Court pact dissolution puts court on 10-day alert and clears pact.
        F.breakPact(true);
        c.ok(!F.signed() && F.D.Court.AlertUntil>=F.D.Day+10,"court pact break sets 10-day alert");
        }
        catch (e) { z.Pit=oldPit;F.D.Day=oldDay;user.setPos(oldPos); throw e; }

        z.Pit=oldPit;F.D.Day=oldDay;user.setPos(oldPos);
    }
    local function feudCapitalAndJadeCap(c)
    {
        // 1. Feud timestamp checks (preparing / outbound / combat) preserve unique party member UIDs across save/load.
        local oldDay=F.D.Day;
        F.tribalWar(12,"测试内讧","orc_bloodfang","orc_mirefang");
        c.ok(!F.bloodOathReady(),"feud active blocks blood oath");
        local seenUID={};
        foreach (h in F.hubs())
            foreach (u in h.Roster)
            {
                c.ok(!(u.UID in seenUID),"unique hub roster UID "+u.UID);
                seenUID[u.UID] <- true;
            }
        roundtrip(c);
        local seenAfter={};
        foreach (h in F.hubs())
            foreach (u in h.Roster)
            {
                c.ok(!(u.UID in seenAfter),"no duplicated UID after feud roundtrip "+u.UID);
                seenAfter[u.UID] <- true;
            }

        // 2. Capital 150 reserve cap + Imperial Throne +40 + daily capital Pale Jade cap = 1.
        local beforeBonus=S.conquestReserveBonus();
        c.eq(F.slotCapacity(5),150,"5 capitals cap at 150");
        c.eq(F.slotCapacity(6),150,"6 capitals still cap at 150");
        S.set("FH.ImperialThrone",1);
        c.eq(S.conquestReserveBonus(),beforeBonus+40,"imperial throne adds +40");
        S.set("FH.ImperialThrone",0);
        c.eq(S.conquestReserveBonus(),beforeBonus,"imperial throne removed");

        // Verify FH.CapitalJadeDay caps random capital Pale Jade to at most 1 per day.
        local today=::World.getTime().Days, flags=::World.Flags;
        local oldJadeDay=flags.getAsInt("FH.CapitalJadeDay");
        local countJades=function()
        {
            local n=S.get("Reward.misc/pale_jade_item");
            foreach (it in ::World.Assets.getStash().getItems())
                if (it!=null && !::MSU.isNull(it) && it.getID()=="misc.pale_jade") ++n;
            return n;
        };
        flags.set("FH.CapitalJadeDay",today);
        local jadeBefore=countJades();
        S.conquestDay();
        c.eq(countJades(),jadeBefore,"daily capital pale jade cap prevents second drop on same day");
        flags.set("FH.CapitalJadeDay",oldJadeDay);
        F.D.Day=oldDay;
    }
    local function captivesTriggersAndClaims(c)
    {
        local H=::HumanSlaveCapture, A=::AC.Claims;
        // 1. All 17 events onUpdateScore safe execution.
        local eventScripts=[
            "hsc_eightfold_trial_event","hsc_event_01_fodder_and_chains","hsc_event_02_weight_of_conscience",
            "hsc_event_03_night_of_riot","hsc_event_04_wounds_have_voices","hsc_event_05_noble_gaze",
            "hsc_event_06_old_master_revenge","hsc_event_07_call_of_eightfold","hsc_event_08_torn_shackles",
            "hsc_event_09_interrogation","hsc_event_10_champion_duel",
            "hsc_front_broker_event","hsc_front_key_event","hsc_front_ransom_event",
            "hsc_front_rescue_event","hsc_front_scroll_event","hsc_front_snow_event"
        ];
        foreach (sc in eventScripts)
        {
            local ev=::new("scripts/events/events/"+sc);
            ev.onUpdateScore();
            c.ok(ev.m.Score>=0,"event onUpdateScore safe "+sc);
        }

        // 2. Tarnished champion trait + living human candidates exclude avatar/undead/goblin.
        local tr=::new("scripts/skills/traits/hsc_tarnished_champion_trait");
        c.ok(tr!=null && tr.getID()==H.TarnishedChampionID,"tarnished champion trait constructible");
        c.ok("useTarnishedCaptiveChampion" in S,"Pale Sovereign tarnished champion bridge present");
        local living=H.getLivingHumanCandidates(true);
        foreach (bro in living)
        {
            c.ok(!bro.getFlags().has("undead"),"living candidate excludes undead");
            c.ok(!bro.getSkills().hasSkill("trait.player"),"living candidate excludes player avatar");
        }

        // 3. AC.Claims net-kill vs necro raise mutual exclusion.
        A.reset();
        local fakeEntry={Background="raider_background",BackgroundName="测试劫匪",Netted=true};
        c.ok(A.reserve(998877,fakeEntry),"net-kill reserves actor once");
        c.ok(!A.reserve(998877,fakeEntry),"duplicate reservation rejected");
        c.ok(A.withdraw(998877,"raised"),"necro raise withdraws net-kill prisoner reservation");
        c.eq(A.Pending.len(),0,"withdrawn prisoner removed from pending list");
        c.ok(!A.withdraw(998877,"raised"),"second withdrawal rejected");
        A.reset();
    }
    local function polishWorldA3A4B4(c)
    {
        local z=F.frontierState(), stash=::World.Assets.getStash(), user=::World.State.getPlayer();
        local oldPos=user.getPos(), oldMoney=::World.Assets.getMoney();
        local approach=function(site)
        {
            local t=F.departure(site);
            user.setPos(t==null?site.getPos():t.Pos);
        };

        // 1. A3: S.CastleJobs appended egg temper + 5 brew recipes; mireNestPick never returns input; tribalTributePack & full-stash tribalTribute.
        c.ok("fh_temper_Acid_egg" in F.ForgeLine,"CastleJobs includes fh_temper_Acid_egg");
        local eggIdx=F.ForgeLine.fh_temper_Acid_egg, eggJob=S.CastleJobs[eggIdx];
        c.eq(eggJob.FHProduct,"temper","fh_temper_Acid_egg is temper job");
        c.eq(eggJob.Output,"Acid","fh_temper_Acid_egg outputs Acid");
        c.ok(F.ForgeLine.fh_mammoth<eggIdx,"new Soul Furnace jobs appended after legacy indices");
        local brewKeys={};
        foreach (job in S.CastleJobs) if ("FHProduct" in job && job.FHProduct=="brew") brewKeys[job.Key] <- true;
        c.eq(brewKeys.len(),5,"exact 5 Soul Furnace brew oil jobs");
        foreach (bk in ["fh_brew_egg_acid","fh_brew_necro","fh_brew_ice","fh_brew_thunder","fh_brew_fire"])
            c.ok(bk in brewKeys,"brew recipe present: "+bk);

        foreach (inID in ["misc.fh_wyvern_egg","misc.wyvern_venom_gland","misc.wyvern_scales"])
        {
            local seen={};
            for (local sd=0;sd<20;++sd)
            {
                local pick=F.mireNestPick({Seed=sd},inID);
                c.ok(pick!=null && pick.len()==3 && pick[0]!=inID,"mireNestPick excludes input "+inID+" seed="+sd);
                seen[pick[0]] <- true;
            }
            c.eq(seen.len(),2,"mireNestPick spans both alternative nest materials for "+inID);
        }

        local pB=F.tribalTributePack("orc_bloodfang"), pM=F.tribalTributePack("orc_mirefang"), pS=F.tribalTributePack("orc_skullsplitter");
        c.eq(pB.Crowns,1200,"bloodfang tribute 1200 crowns");
        c.eq(pB.Items[0][0],"misc/orc_black_iron_ingot","bloodfang tribute black iron");
        c.eq(pB.Items[0][1],2,"bloodfang tribute 2 ingots");
        c.eq(pM.Crowns,0,"mirefang tribute 0 crowns");
        c.eq(pM.Items[0][0],"misc/fh_wyvern_egg","mirefang tribute egg");
        c.eq(pM.Items[0][1],1,"mirefang tribute 1 egg");
        c.eq(pM.Items[1][1],2,"mirefang tribute 2 oils");
        c.eq(pS.Crowns,1500,"skullsplitter tribute 1500 crowns");
        c.eq(pS.Items[0][0],"accessory/berserker_mushrooms_item","skullsplitter tribute mushrooms");
        c.eq(pS.Items[0][1],2,"skullsplitter tribute 2 mushrooms");

        local blood=F.getHub("orc_bloodfang"), bSite=F.site(blood), bRec=F.tribeLedger("orc_bloodfang");
        local oldChoice=bRec.Choice, oldLast=bRec.Last, oldIntim=z.Intimidation.orc_bloodfang;
        local tKey="tribute.orc_bloodfang", hadOldRew=tKey in F.D.Rewards, oldRew=hadOldRew?F.D.Rewards[tKey]:null;
        if (hadOldRew) delete F.D.Rewards[tKey];
        F.credit(blood,"WarbandStock",40);
        z.Intimidation.orc_bloodfang=100;bRec.Choice="pending";
        approach(bSite);
        local fillers=[];
        while (stash.hasEmptySlot() && fillers.len()<500)
        {
            local it=::new("scripts/items/accessory/bandage_item");
            stash.add(it);
            if (stash.getItems().find(it)==null) break;
            fillers.push(it);
        }
        c.ok(!stash.hasEmptySlot(),"stash filled for full-stash tribalTribute");
        local moneyBefore=::World.Assets.getMoney(), ingotsBefore=S.countItems("misc.orc_black_iron_ingot");
        c.eq(F.tribalTribute(blood),true,"full-stash tribalTribute succeeds");
        c.eq(::World.Assets.getMoney(),moneyBefore+1200,"bloodfang tribute delivers 1200 crowns immediately");
        c.ok(tKey in F.D.Rewards && F.D.Rewards[tKey].Parts.len()==2 && F.D.Rewards[tKey].State=="reserved_pending","tribute pack safely reserved on full stash");
        c.ok(F.reconcile(blood),"bloodfang hub reconciled after tribute");
        foreach (it in fillers) stash.remove(it);
        fillers.clear();
        c.ok(F.collectPrizes()>=2,"collectPrizes delivers reserved tribute pack");
        c.eq(F.D.Rewards[tKey].State,"delivered","tribute pack marked delivered");
        c.eq(S.countItems("misc.orc_black_iron_ingot"),ingotsBefore+2,"2 black iron ingots delivered on free space");
        S.takeItems("misc.orc_black_iron_ingot",2);
        if (hadOldRew) F.D.Rewards[tKey] <- oldRew; else delete F.D.Rewards[tKey];
        bRec.Choice=oldChoice;bRec.Last=oldLast;z.Intimidation.orc_bloodfang=oldIntim;

        // 2. A4: siegePlayerWon, remoteFrontOrder, oil_merchant defer_escort, WinterRout 2-day hold, obelisk ambush 5-day hold & 10-tile validWellBattle.
        local fakeF={Waves=["w1","w2"]};
        c.ok(F.siegePlayerWon({Tasks={w1={Result="dispersed"},w2={Result="player"}}},fakeF),"siegePlayerWon true for dispersed + player");
        c.ok(!F.siegePlayerWon({Tasks={w1={Result="breach"},w2={Result="player"}}},fakeF),"siegePlayerWon false when wave breached");
        c.ok(!F.siegePlayerWon({Tasks={w1={Result="dispersed"},w2={Result="expired"}}},fakeF),"siegePlayerWon false without player victory");

        foreach (rk in ["bc1","bc3","uc2"]) c.ok(F.remoteFrontOrder(rk),"remoteFrontOrder enabled for "+rk);
        foreach (nk in ["bc2","bc4","uc1","uc3","n1","oil","tr11"]) c.ok(!F.remoteFrontOrder(nk),"remoteFrontOrder disabled for "+nk);

        local ge=::World.FactionManager.getGreaterEvil(), oldGe=clone ge;
        local oldCrises=clone F.D.Crises, oldStories=("StoryQueue" in z)?clone z.StoryQueue:[];
        local oldJob=("Job" in z)?z.Job:null, oldContracts=clone z.Contracts;
        ge.Type=5;ge.Phase=::Const.World.GreaterEvilPhase.Live;ge.Strength=::Const.Factions.GreaterEvilStartStrength;
        F.crisisTick();
        local bc=F.campaign("barbarian");
        c.ok(bc!=null,"barbarian campaign active for oil defer & WinterRout checks");
        if (bc!=null)
        {
            z.Job <- "g20.busy";
            z.Contracts["g20.busy"] <- {State="active",Key="n1",UID="g20.busy",Crisis=0};
            local sid="oil_merchant.g20defer";
            z.Records[sid] <- {State="queued",Day=F.D.Day};
            if (!("StoryQueue" in z)) z.StoryQueue <- [];
            z.StoryQueue.insert(0,{ID=sid,Key="oil_merchant",Ref="g20defer",Epoch=bc.Epoch});
            local opts=F.frontStoryOptions(F.nextFrontStory()), sawDefer=false;
            foreach (opt in opts) if (opt[1]=="defer_escort") sawDefer=true;
            c.ok(sawDefer,"oil_merchant offers defer_escort when contract active");
            c.ok(F.frontStoryResolve(sid,"defer_escort"),"oil_merchant defer_escort resolves");
            c.ok("OilReserve" in bc && bc.OilReserve!=null && bc.OilReserve.Until==F.D.Day+3 && !bc.OilReserve.Used,"oil_merchant sets 3-day OilReserve");
            delete z.Records[sid];

            // Verify WinterRout Hold = Day + 2 retains holding state in specialMarch.
            local barb=F.getHub("barbarian"), bFac=::World.FactionManager.getFaction(barb.Owner), keep=F.site(F.hubs("north")[0]);
            local pRout=bFac.spawnEntity(keep.getTile(),"溃军测试队",false,null,0);
            local rID="g20.wrout", gID="g20.wrout.g";
            pRout.getFlags().set("FH_Group",gID);
            F.D.Parties[gID] <- {UID=gID,ID=pRout.getID(),Source=barb.UID,CrisisEpoch=bc.Epoch,Ends=F.D.Day+10,State="holding",Recall=false,FrontTask=rID};
            bc.Tasks[rID] <- {UID=rID,Epoch=bc.Epoch,Role="WinterRout",Source=barb.UID,Target=keep.getID(),TargetFaction=keep.getFaction(),
                HomeEpoch=barb.Epoch,At="",Plan="",Group=gID,Party=pRout.getID(),Day=F.D.Day,Limit=F.D.Day+10,Status="retreat",Result="",Hold=F.D.Day+2,Name="极北溃军"};
            c.ok(F.specialMarch(barb,F.D.Parties[gID],pRout,keep,false),"WinterRout specialMarch holds during 2-day window");
            c.eq(F.D.Parties[gID].State,"holding","WinterRout stays holding while Day < Hold");
            delete F.D.Parties[gID];delete bc.Tasks[rID];pRout.die();
        }

        // Obelisk ambush sets Hold >= Day + 5 and validWellBattle checks <=10 vs >10 tiles.
        ge.Phase=::Const.World.GreaterEvilPhase.NotSet;F.crisisTick();
        ge.Type=3;ge.Phase=::Const.World.GreaterEvilPhase.Live;ge.Strength=::Const.Factions.GreaterEvilStartStrength;
        F.crisisTick();
        local uc=F.campaign("undead"), holy=F.getHub("holy"), hUnd=F.getHub("undead");
        local o=null;
        if (uc!=null) foreach (ok,ob in uc.Obelisks) { o=ob; break; }
        c.ok(uc!=null && o!=null && F.holyAlive(),"undead campaign, obelisk & holy alive for ambush check");
        if (uc!=null && o!=null && F.holyAlive())
        {
            local oSite=F.entity(o.ID), oTile=oSite.getTile();
            local tileNear=null, tileFar=null, sz=::World.getMapSize();
            for (local x=2;x<sz.X-2 && (tileNear==null || tileFar==null);x+=2)
                for (local y=2;y<sz.Y-2 && (tileNear==null || tileFar==null);y+=2)
                {
                    local tile=::World.getTileSquare(x,y);
                    if (tile.Type==::Const.World.TerrainType.Ocean || tile.Type==::Const.World.TerrainType.Impassable) continue;
                    local d=tile.getDistanceTo(oTile);
                    if (tileNear==null && d>=8 && d<=10) tileNear=tile;
                    if (tileFar==null && d>=11 && d<=13) tileFar=tile;
                }
            c.ok(tileNear!=null && tileFar!=null,"found valid near (<=10) and far (>10) tiles around obelisk");
            if (tileNear!=null && tileFar!=null)
            {
                approach(oSite);
                local pLeg=::World.FactionManager.getFaction(hUnd.Owner).spawnEntity(tileNear,"古帝测试军",false,null,0);
                local pPur=::World.FactionManager.getFaction(holy.Owner).spawnEntity(tileNear,"圣廷测试军",false,null,0);
                local gL="g20.leg.g", gP="g20.pur.g", tL="g20.leg", tP="g20.pur";
                pLeg.getFlags().set("FH_Group",gL);pPur.getFlags().set("FH_Group",gP);
                F.D.Parties[gL] <- {UID=gL,ID=pLeg.getID(),Source=hUnd.UID,CrisisEpoch=uc.Epoch,Ends=F.D.Day+3,State="holding",Recall=false,FrontTask=tL};
                F.D.Parties[gP] <- {UID=gP,ID=pPur.getID(),Source=holy.UID,CrisisEpoch=uc.Epoch,Ends=F.D.Day+3,State="holding",Recall=false,FrontTask=tP};
                uc.Tasks[tL] <- {UID=tL,Epoch=uc.Epoch,Role="ImperialLegion",Source=hUnd.UID,Target=oSite.getID(),TargetFaction=oSite.getFaction(),
                    HomeEpoch=hUnd.Epoch,At=o.UID,Plan="",Group=gL,Party=pLeg.getID(),Day=F.D.Day,Limit=F.D.Day+3,Status="arrived",Result="",Hold=F.D.Day+1,Name="古帝军团"};
                uc.Tasks[tP] <- {UID=tP,Epoch=uc.Epoch,Role="CrusaderPurge",Source=holy.UID,Target=oSite.getID(),TargetFaction=oSite.getFaction(),
                    HomeEpoch=holy.Epoch,At=o.UID,Plan="",Group=gP,Party=pPur.getID(),Day=F.D.Day,Limit=F.D.Day+3,Status="arrived",Result="",Hold=F.D.Day+1,Name="圣廷净化军"};
                o.State="siphoning";o.Choice="";o.Legion=tL;o.Purge=tP;
                local oid="obelisk.g20amb";
                z.Records[oid] <- {State="queued",Day=F.D.Day};
                z.StoryQueue.insert(0,{ID=oid,Key="obelisk",Ref=o.UID,Epoch=uc.Epoch});
                c.ok(F.frontStoryResolve(oid,"ambush"),"obelisk ambush story choice resolves");
                c.eq(o.Choice,"ambush","obelisk choice recorded as ambush");
                c.ok(uc.Tasks[tL].Hold>=F.D.Day+5 && uc.Tasks[tP].Hold>=F.D.Day+5,"obelisk ambush extends Hold to Day + 5");
                local bCheck={Key="TwinSiege"}, vCheck={Token=o.UID,Target=o.ID};
                c.ok(F.validWellBattle(bCheck,vCheck),"validWellBattle allows TwinSiege at distance <=10");
                pLeg.setPos(tileFar.Pos);
                c.ok(pLeg.getTile().getDistanceTo(oTile)>10,"moved legion party outside 10-tile range");
                c.ok(!F.validWellBattle(bCheck,vCheck),"validWellBattle rejects TwinSiege at distance >10");
                delete z.Records[oid];
                delete F.D.Parties[gL];delete F.D.Parties[gP];
                delete uc.Tasks[tL];delete uc.Tasks[tP];
                pLeg.die();pPur.die();
            }
        }
        ge.Phase=::Const.World.GreaterEvilPhase.NotSet;F.crisisTick();
        foreach (k,v in oldGe) ge[k]=v;
        F.D.Crises=oldCrises;z.StoryQueue=oldStories;z.Contracts=oldContracts;
        if (oldJob==null) { if ("Job" in z) delete z.Job; } else z.Job=oldJob;
        F.crisisTick();

        // 3. B4: All 15 tr11..tr53 contracts have distinct names & goals; n2 warns live net capture.
        local trNames={}, trGoals={};
        for (local ph=1;ph<=5;++ph)
            for (local st=1;st<=3;++st)
            {
                local key="tr"+ph+st;
                c.ok(key in F.FrontSpecs,"tr contract spec exists: "+key);
                local sp=F.FrontSpecs[key];
                trNames[sp.Name] <- true;
                trGoals[sp.Goal] <- true;
            }
        c.eq(trNames.len(),15,"all 15 tr11..tr53 contract names are unique");
        c.eq(trGoals.len(),15,"all 15 tr11..tr53 contract goals are unique");
        c.ok(F.FrontSpecs.n2.Goal.find("活体用网驯捕")!=null && F.FrontSpecs.n2.Goal.find("击杀或亡灵复活")!=null,"n2 goal warns live net capture");

        ::World.Assets.addMoney(oldMoney-::World.Assets.getMoney());
        user.setPos(oldPos);
    }
    local function v60Track2AAndFollowersCamp(c)
    {
        local H=::HumanSlaveCapture, stash=::World.Assets.getStash();
        local origFL=S.followerLevel, mockFL={};
        S.followerLevel=@(k) (k in mockFL)?mockFL[k]:0;
        try
        {

        // 1. V7 castle_armor: empty slot serialize clears PaleGildedCondition, deserialize clamps stale oversized value.
        local tmpRoster=::World.getTemporaryRoster();
        local gBro=tmpRoster.create("scripts/entity/tactical/player");
        gBro.setStartValuesEx(["daytaler_background"]);
        foreach (sl in [::Const.ItemSlot.Body,::Const.ItemSlot.Head])
        {
            local startIt=gBro.getItems().getItemAtSlot(sl);
            if (startIt!=null) gBro.getItems().unequip(startIt);
        }
        gBro.getFlags().set("PalePermanentUndead",true);
        gBro.getFlags().set("PaleGilded",1);
        gBro.getFlags().set("PaleGildedTier",1);
        local heavy=::new("scripts/items/armor/coat_of_plates");
        gBro.getItems().equip(heavy);
        S.gildArmor(gBro);
        local bodyKey="PaleGildedCondition."+::Const.ItemSlot.Body;
        local em1=::MSU.Class.SerializationEmulator(::MSU.System.Serialization.SerializationMetaData);
        gBro.onSerialize(em1);
        c.ok(gBro.getFlags().has(bodyKey),"V7 equipped gilded armor writes PaleGildedCondition");
        gBro.getItems().unequip(heavy);
        local em2=::MSU.Class.SerializationEmulator(::MSU.System.Serialization.SerializationMetaData);
        gBro.onSerialize(em2);
        c.ok(!gBro.getFlags().has(bodyKey),"V7 empty armor slot clears stale PaleGildedCondition on serialize");
        // Simulate oversized stored condition > max and verify deserialize strictly clamps to getConditionMax().
        local tunic=::new("scripts/items/armor/linen_tunic");
        gBro.getItems().equip(tunic);
        S.gildArmor(gBro);
        tunic.m.Condition=320.0;
        local em3=::MSU.Class.SerializationEmulator(::MSU.System.Serialization.SerializationMetaData);
        gBro.onSerialize(em3);
        local gCopy=tmpRoster.create("scripts/entity/tactical/player");
        gCopy.setStartValuesEx(["daytaler_background"]);
        gCopy.onDeserialize(::MSU.Class.DeserializationEmulator(em3.getMetaData(),em3.getData()));
        local gArmor=gCopy.getItems().getItemAtSlot(::Const.ItemSlot.Body);
        c.ok(gArmor!=null && gArmor.getCondition()<=gArmor.getConditionMax(),"V7 deserialize clamps gilded condition <= max");
        tmpRoster.remove(gBro);tmpRoster.remove(gCopy);

        // 2. M6 captives resetRuntimeCombatState clears Trial & EventCombat flags.
        H.Trial.Active=true;H.EventCombat.Active=true;H.EventCombat.NoCapture=true;
        H.resetRuntimeCombatState();
        c.ok(!H.Trial.Active && !H.EventCombat.Active && !H.EventCombat.NoCapture,"M6 resetRuntimeCombatState clears all stuck combat flags");

        // 3. M8 Tarnished Champion (duel victor) tooltip matches +7% / +6% (no stale '翻倍'/'doubled').
        local tBro=tmpRoster.create("scripts/entity/tactical/player");
        tBro.setStartValuesEx(["daytaler_background"]);
        tBro.getFlags().set("HSC_DuelVictor",true);
        local tr=::new("scripts/skills/traits/hsc_tarnished_champion_trait");
        tBro.getSkills().add(tr);
        local sawId18=false;
        foreach (row in tr.getTooltip())
        {
            if ("id" in row && row.id==18 && "text" in row)
            {
                sawId18=true;
                c.ok(row.text.find("翻倍")==null && row.text.find("doubled")==null,"M8 tarnished champion tooltip drops stale doubled copy");
                c.ok(row.text.find("+7%")!=null && row.text.find("+6%")!=null,"M8 tarnished champion tooltip matches +7%/+6%");
            }
        }
        c.ok(sawId18,"M8 tarnished champion tooltip contains id=18 duel victor line");
        tmpRoster.remove(tBro);

        // 4. Embalmer Lv6: Soul Furnace Reserve -25% on brew & saddle (wash unchanged) + repairAllUndead +25% bone & non-bone armor.
        mockFL.embalmer <- 0;
        local brewIdx=F.ForgeLine.fh_brew_necro, sadIdx=F.ForgeLine.fh_bone_barding, washIdx=0;
        local baseBrew=S.forgeJobReserve(brewIdx), baseSad=S.forgeJobReserve(sadIdx), baseWash=S.forgeJobReserve(washIdx);
        mockFL.embalmer <- 6;
        c.eq(S.forgeJobReserve(brewIdx),::Math.max(1,::Math.floor(baseBrew*0.75).tointeger()),"Embalmer Lv6 brew Reserve -25%");
        c.eq(S.forgeJobReserve(sadIdx),::Math.max(1,::Math.floor(baseSad*0.75).tointeger()),"Embalmer Lv6 saddle Reserve -25%");
        c.eq(S.forgeJobReserve(washIdx),baseWash,"Embalmer Lv6 does not discount wash Reserve");

        local rBone=M.newRecord("undead_mammoth",{SkipTraits=true,Source="g20_emb6",FactoryGiven=true});
        c.ok(M.putArmor(rBone,M.newArmorRecord("nether_bone_mammoth_barding",{Source="g20_emb6"})),"attach bone mammoth barding");
        rBone.Dur=10;rBone.ArmorVal=10;rBone.CareDay=0;rBone.ArmorCareDay=0;
        local itBone=M.makeMountItem(rBone);
        local rNonBone=M.newRecord("undead_mammoth",{SkipTraits=true,Source="g20_emb6",FactoryGiven=true});
        c.ok(M.putArmor(rNonBone,M.newArmorRecord("mammoth_iron_spiked_barding",{Source="g20_emb6"})),"attach non-bone mammoth barding");
        rNonBone.Dur=10;rNonBone.ArmorVal=10;rNonBone.CareDay=0;rNonBone.ArmorCareDay=0;
        local itNonBone=M.makeMountItem(rNonBone);
        stash.add(itBone);stash.add(itNonBone);
        M.Coffins.repairAllUndead(true);
        local boneRecAfter=itBone.getRecord(), nonBoneRecAfter=itNonBone.getRecord();
        local boneMax=M.Armors.nether_bone_mammoth_barding.Armor, nonBoneMax=M.Armors.mammoth_iron_spiked_barding.Armor;
        c.ok(boneRecAfter.ArmorVal>=10+::Math.floor(boneMax*0.35).tointeger(),"Embalmer Lv6 repairs bone barding by ratio+25% ("+boneRecAfter.ArmorVal+")");
        c.ok(nonBoneRecAfter.ArmorVal>=10+::Math.floor(nonBoneMax*0.25).tointeger(),"Embalmer Lv6 piggybacks +25% on non-bone barding ("+nonBoneRecAfter.ArmorVal+")");
        stash.remove(itBone);stash.remove(itNonBone);

        // 5. Blood Steward Lv1: followerVictory heals living mounts (+20% DurMax) and living pets (-20 wounds), skips undead mounts.
        mockFL.embalmer <- 0;mockFL.blood_steward <- 1;
        local rLiv=M.newRecord("tundra_mammoth",{SkipTraits=true,Source="g20_bs1",FactoryGiven=true});
        rLiv.Dur=10;
        local itLiv=M.makeMountItem(rLiv);
        local rUnd=M.newRecord("undead_mammoth",{SkipTraits=true,Source="g20_bs1",FactoryGiven=true});
        rUnd.Dur=10;
        local itUnd=M.makeMountItem(rUnd);
        local itPet=::new("scripts/items/accessory/wardog_item");
        itPet.setType(::Const.Companions.TypeList.WildTundraMammoth);
        itPet.m.Wounds=50;
        stash.add(itLiv);stash.add(itUnd);stash.add(itPet);
        S.followerVictory();
        c.eq(itLiv.getRecord().Dur,10+::Math.max(1,::Math.floor(rLiv.DurMax*0.20).tointeger()),"Blood Steward Lv1 heals living mount +20%");
        c.eq(itPet.m.Wounds,30,"Blood Steward Lv1 heals living pet wounds -20");
        c.eq(itUnd.getRecord().Dur,10,"Blood Steward Lv1 skips undead mount durability");
        stash.remove(itLiv);stash.remove(itUnd);stash.remove(itPet);
        }
        catch (e) { S.followerLevel=origFL; throw e; }
        S.followerLevel=origFL;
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
            T.caseRun(2008,"bc4_c9_leaders_and_holy_fallback",bc4C9AndLeaders);
            T.caseRun(2009,"blood_pit_five_choices_orc_events_and_court_break",pitEventsAndCourtBreak);
            T.caseRun(2010,"feud_timestamps_capital_150_and_jade_daily_cap",feudCapitalAndJadeCap);
            T.caseRun(2011,"captives_17_triggers_tarnished_avatar_and_claims",captivesTriggersAndClaims);
            T.caseRun(2013,"polish_world_a3_a4_b4",polishWorldA3A4B4);
            T.caseRun(2014,"v60_track2a_and_followers_camp",v60Track2AAndFollowersCamp);

            // Real tactical siege wave 45/46/47/56/57 cap + 3-round no-free-tile deferral + boss souls #5/#36/#37/#38 & Ascended P2.
            T.CombatLockEnd=true;
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- enemy;dummy.Variant <- 0;
            T.startFlatCombat(ws,"FrontierSiegeWaves",[dummy],function(ts)
            {
                T.caseRun(2012,"tactical_siege_waves_and_boss_souls",function(c)
                {
                    local arena=T.prepareFlatArena(14,10), spawned=[];
                    local h=F.getHub("undead"), b=F.battleSession("g20.wave",h,"assault",enemy);
                    local prevActive=F.Active;
                    F.Active=b;
                    local function addPending(n)
                    {
                        for (local i=0;i<n;++i)
                        {
                            local t=clone dummy;
                            t.FH_UnitUID <- "g20.w."+b.PendingWaves.len()+"."+i;
                            t.FH_Profile <- {Origin="undead",Kind="undead",Role="aux_light",Mount="",Armor="",Boss=false,Champion=false,Bloodline=false,SourceHubUID=h.UID,UnitUID=t.FH_UnitUID};
                            b.PendingWaves.push(t);
                            b.Waiting[t.FH_UnitUID] <- true;
                            b.Enlisted[t.FH_UnitUID] <- true;
                        }
                    }
                    // Bring live entity count up to 45 and verify non-forced wave enters without crossing 57.
                    local sz=::Tactical.getMapSize();
                    for (local x=2;x<sz.X-5 && F.activeCount()<45;++x)
                        for (local y=2;y<sz.Y-2 && F.activeCount()<45;++y)
                        {
                            local tile=::Tactical.getTileSquare(x,y);
                            if (!tile.IsEmpty || tile.IsOccupiedByActor) continue;
                            local u=T.spawnUnit("scripts/entity/tactical/enemies/bandit_thug",enemy,x,y);
                            if (u!=null) spawned.push(u);
                        }
                    c.eq(F.activeCount(),45,"live actors brought to 45");
                    addPending(12);
                    local entered45=F.beginWave(b,2,false);
                    c.ok(entered45>0 && F.activeCount()<=57,"wave enters at 45 and stays <=57 (entered="+entered45+")");
                    // At >=46 live actors, non-forced wave holds (0), while force=true (field cleared) allows up to 57.
                    c.ok(F.activeCount()>=46,"live actors >=46 after wave");
                    c.eq(F.beginWave(b,4,false),0,"non-forced wave holds at >=46 live");
                    if (F.activeCount()<57 && b.PendingWaves.len()>0)
                    {
                        local enteredForce=F.beginWave(b,5,true);
                        c.ok(enteredForce>=0 && F.activeCount()<=57,"forced wave respects 57 hard cap");
                    }
                    // Test 3 consecutive rounds with zero free edge tiles -> Deferred & Unresolved.
                    local b2=F.battleSession("g20.blocked",h,"assault",enemy);
                    F.Active=b2;
                    local oldPending=b2.PendingWaves;
                    for (local i=0;i<4;++i)
                    {
                        local t=clone dummy;
                        t.FH_UnitUID <- "g20.blk."+i;
                        t.FH_Profile <- {Origin="undead",Kind="undead",Role="aux_light",Mount="",Armor="",Boss=false,Champion=false,Bloodline=false,SourceHubUID=h.UID,UnitUID=t.FH_UnitUID};
                        oldPending.push(t);b2.Waiting[t.FH_UnitUID] <- true;b2.Enlisted[t.FH_UnitUID] <- true;
                    }
                    // Despawn extra actors so live < 46, then reserve all edge slots for 3 rounds.
                    foreach (u in spawned) T.despawnUnit(u);
                    spawned.clear();
                    foreach (u in ::Tactical.Entities.getInstancesOfFaction(enemy))
                        if (u!=null && !::MSU.isNull(u) && u.getFlags().has("FH_UnitUID")) T.despawnUnit(u);
                    local edgeAll=F.edgeSlots(true);
                    local realOpen=F.openTile;
                    F.openTile=@(tile) false;
                    c.eq(F.beginWave(b2,2,false),0,"blocked round 1");
                    c.eq(b2.Blocked,1,"blocked count 1");
                    c.eq(F.beginWave(b2,3,false),0,"blocked round 2");
                    c.eq(b2.Blocked,2,"blocked count 2");
                    c.eq(F.beginWave(b2,4,false),0,"blocked round 3 defers waves");
                    F.openTile=realOpen;
                    c.ok(b2.Unresolved && b2.Deferred.len()==4 && b2.PendingWaves.len()==0,"3 blocked rounds defer remaining troops to inner keep");
                    F.Active=prevActive;

                    // Boss soul species (#5 vs #38, #36, #37, proxy 0) & Ascended Conqueror Phase 2 once-only.
                    local skBase=T.spawnUnit("scripts/entity/tactical/enemies/skeleton_boss",enemy,arena.X+2,arena.Y+2);
                    c.eq(S.soulSpeciesOfActor(skBase),5,"un-ascended skeleton_boss yields soul #5");
                    local skAsc=T.spawnUnit("scripts/entity/tactical/enemies/skeleton_boss",enemy,arena.X+4,arena.Y+2);
                    F.frontAttributes(skAsc,"skeleton_boss");
                    skAsc.getFlags().set("FH_Source","undead");
                    skAsc.getFlags().set("FH_EmperorPhase",1);
                    c.eq(S.soulSpeciesOfActor(skAsc),38,"ascended skeleton_boss yields soul #38");
                    skAsc.setHitpoints((skAsc.getHitpointsMax()*0.75).tointeger());
                    F.checkEmperor(skAsc);
                    c.eq(skAsc.getFlags().getAsInt("FH_EmperorPhase"),1,"conqueror stays phase 1 above 60% HP");
                    skAsc.setHitpoints((skAsc.getHitpointsMax()*0.55).tointeger());
                    F.checkEmperor(skAsc);
                    c.eq(skAsc.getFlags().getAsInt("FH_EmperorPhase"),2,"conqueror ascends to phase 2 at <=60% HP");
                    F.checkEmperor(skAsc);
                    c.eq(skAsc.getFlags().getAsInt("FH_EmperorPhase"),2,"phase 2 transition is idempotent");

                    local khan=T.spawnUnit("scripts/entity/tactical/enemies/barbarian_khan_boss",enemy,arena.X+6,arena.Y+2);
                    F.frontAttributes(khan,"barbarian_khan_boss");
                    khan.getFlags().set("FH_Role","barbarian_khan_boss");
                    c.eq(S.soulSpeciesOfActor(khan),36,"frostmane khan yields soul #36");
                    local proxy=T.spawnUnit("scripts/entity/tactical/enemies/orc_bloodfang_boss",enemy,arena.X+8,arena.Y+2);
                    F.frontAttributes(proxy,"orc_bloodfang_boss");
                    proxy.getFlags().set("FH_Role","orc_bloodfang_boss");
                    c.eq(S.soulSpeciesOfActor(proxy),37,"orc warlord boss yields soul #37");
                    proxy.getFlags().set("FH_PatrolBoss","proxy.1");
                    c.eq(S.soulSpeciesOfActor(proxy),0,"patrol proxy boss yields no legendary soul");
                    local phIn=E.innate("phylactery");
                    c.eq(phIn.len(),8,"phylactery innate 8 cols");
                    foreach (pv in phIn) c.eq(pv,0,"phylactery has zero innate resistance");

                    foreach (u in [skBase,skAsc,khan,proxy]) T.despawnUnit(u);
                });
                T.CombatLockEnd=false;
                done(ts);
            });
        }
    });
},::Hooks.QueueBucket.VeryLate);
