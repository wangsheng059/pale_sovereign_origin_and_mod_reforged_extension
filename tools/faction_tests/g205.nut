// Pact, remote tribal guide and captive events. Never save the campaign.
local mod = ::Hooks.register("z_tmp_cavalry_test_g205", "1.0.0", "Pact, remote tribal guide and captive events");
local fakeCamp=false;
mod.hook("scripts/states/world/asset_manager", function(q)
{
    q.isCamping = @(__original) function() {return fakeCamp || __original();};
});
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_local_rules", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T=::CavTest, S=::PaleSovereign, F=S.FH, M=S.Mounts, AI=M.AI;
    local N=::BGP.Necro, NP=::BGP.NecroPet, root="scripts/entity/tactical/";
    local player=::Const.Faction.Player, enemy=::Const.Faction.Enemy, pet=::Const.Faction.PlayerAnimals;
    local ids=::Const.AI.Behavior.ID, types=::Const.SkillType;
    T.registerGroup(mod,"g205",{
        Title="Pact, remote tribal guide and captive events",Kind="world",Scenario="scenario.pale_sovereign",Seed="CAVTESTG15",Affixes=false,
        OnWorld=function(world,done)
        {
            local H=::HumanSlaveCapture, d=F.D, court=F.getHub("court"), loc=F.site(court), user=world.getPlayer();
            local oldTime=::World.getTime, night=false;
            local camp=F.getHub("orc_bloodfang"), fort=F.site(camp), c0=d.Court;
            local function place(t,dist)
            {
                for(local dir=0;dir<6;++dir)
                {
                    local dest=t;
                    for(local i=0;i<dist;++i)
                    {
                        if (!dest.hasNextTile(dir)) {dest=null;break;}
                        dest=dest.getNextTile(dir);
                    }
                    if(dest!=null && F.land(dest) && !dest.IsOccupied)
                    {user.setPos(dest.Pos);return;}
                }
                throw "no test square at distance "+dist;
            }
            local function display(page,key="")
            {
                if (F.Window==null && !F.openPanel(null,"front")) throw "open";
                if (!F.windowPage(page,page,key,"",false)) throw "no page "+page;
                return F.displayWindow();
            }
            local function find(m,row,label)
            {
                foreach (r in m.rows) if (r.id==row) foreach (cmd in r.cmds)
                    if (cmd.label==label && cmd.disabled=="") return [m.token,m.version,"act",cmd.id,r.id,cmd.epoch,cmd.rate];
                return null;
            }
            local function click(a)
            {
                local m=F.windowInput(a);
                if (m==null || m.ask==null) throw "no confirm";
                a[2]="yes";return F.windowInput(a);
            }
            local function add(uid)
            {
                local it=::new("scripts/items/misc/hsc_captive_item");
                it.HSC_setup("militia_background","失散的士兵",4,1,false,
                    {__origin_uid=uid,__origin_script="militia",__origin_faction="north"},413);
                ::World.Assets.getStash().add(it);return it;
            }
            world.setPause(true);
            F.milPage().Help=true;S.set("IntroPending",0);
            ::World.Assets.addBusinessReputation(1300);::World.Assets.addMoney(3000);
            ::World.getTime=function()
            {
                local now=oldTime.call(::World);
                return {Days=now.Days,IsDaytime=!night,SecondsPerDay=now.SecondsPerDay,Hours=now.Hours,Minutes=now.Minutes,TimeOfDay=now.TimeOfDay};
            };
            T.caseRun(2050,"E1_request_and_eligibility",function(c)
            {
                c.ok(F.on("CrisisLink") && S.isActive(),"origin and crisis enabled");
                local ev=::World.Events.getEvent("event.fr_goblin_blood_envoy");
                c.ok(ev!=null && world.isPaused(),"event registered while paused");
                place(loc.getTile(),2);
                ev.onUpdateScore();c.eq(ev.m.Score,0,"daylight random blocked");
                night=true;fakeCamp=true;
                c.ok(::World.Assets.isCamping(),"camping override");ev.onUpdateScore();c.eq(ev.m.Score,95,"paused camp score");
                c.ok(!F.canRequestAudience(),"two tiles");
                night=false;fakeCamp=false;loc.setDiscovered(true);place(loc.getTile(),1);
                c.ok(F.invitation(false),"decline");
                c.eq(c0.RefuseUntil,d.Day+20,"refusal cooldown");
                c.ok(!F.canRequestAudience(),"cannot bypass refusal");
                c0.RefuseUntil=d.Day;c0.AlertUntil=d.Day+1;
                c.ok(!F.canRequestAudience(),"cannot bypass alert");
                c0.AlertUntil=d.Day;
                c.ok(F.canRequestAudience(),"one tile by day");
                local m=display("order","court"), a=find(m,"audience","请求觐见");
                c.ok(a!=null && find(m,"audience","强攻王庭")!=null,"both available");
                place(loc.getTile(),2);click(a);
                c.ok(!c0.Invited,"walked away");
                place(loc.getTile(),1);m=display("order","court");click(find(m,"audience","请求觐见"));
                c.ok(c0.Invited && !F.signPact(),"invitation only");
                c.ok(!F.canRequestAudience() && F.storyScore("E1")==0,"no duplicate");
                c0.Proof="审判官";c.ok(F.signPact(),"proof still works");
                F.uiFinish();
                T.logPair("E1",{day=0,camp=95,manual=c0.Invited?0:1,signed=F.signed()?1:0});
            });
            if (F.Window!=null) F.uiFinish();
            T.caseRun(2051,"hsc_front_broker_and_rescue",function(c)
            {
                local r=::World.Events.getEvent("event.hsc_front_rescue"), b=::World.Events.getEvent("event.hsc_front_broker");
                c.ok(r!=null && b!=null && F.signed(),"events and pact");
                night=true;
                local p=add("g205.a");b.onUpdateScore();c.eq(b.m.Score,0,"one captive");
                local q=add("g205.b");b.onUpdateScore();c.eq(b.m.Score,80,"signed broker at night");
                night=false;b.onUpdateScore();c.eq(b.m.Score,0,"day broker");
                foreach(k in F.Tribes) {local h=F.getHub(k); foreach(key,val in h.Cap) F.credit(h,key,val,"Delivered",false);}
                place(fort.getTile(),9);
                r.onUpdateScore();c.eq(r.m.Score,70,"9 hexes");
                local data=H.frontCandidates("rescue");c.ok(data!=null,"rescues");
                local site=F.site(F.getHub(data.Tribe));
                c.ok(F.startRescue(data.Tribe,false),"assemble the actual encounter");
                local enc=d.Encounter;
                if (enc==null) throw "no encounter";
                c.ok(F.rescueValid(enc),"queued validation accepts nine");
                q.m.HSC_Brushes.__convoy_until <- (H.getDayCount()+1).tostring();
                c.ok(!F.rescueValid(enc),"ineligible second captive");
                delete q.m.HSC_Brushes.__convoy_until;
                place(site.getTile(),10);c.ok(!F.rescueValid(enc),"10 hexes invalid");
                F.finishEncounter(enc,"void");
                c.ok(!q.m.HSC_Used && !p.m.HSC_Used,"no consumption");
                ::World.Flags.set("HSC.PitConvoyNext",H.getDayCount()+1);place(fort.getTile(),8);
                c.eq(H.frontScore("rescue"),0,"cooldown");
                T.logPair("broker_rescue",{radius=H.rescueRadius(),broker=80,rescue=70});
            });
            ::World.getTime=oldTime;fakeCamp=false;
            if(d.Encounter!=null) F.finishEncounter(d.Encounter,"void");
            T.caseRun(2052,"remote_scout_and_guide",function(c)
            {
                local src=null, other=null, start=null;
                foreach(k in F.Tribes)
                {
                    local home=F.getHub(k), target=F.neighborTribe(home,true);
                    if (target!=null) {src=home;other=target;start=F.site(src);break;}
                }
                if (src==null) {src=camp;other=F.getHub("orc_skullsplitter");start=fort;}
                local end=F.site(other);
                start.setDiscovered(true);
                local g=F.newParty(src,start,end,"patrol","部落巡军",F.makeFoot(src,4));
                if (g==null) throw "no patrol";
                g.Mission="patrol";
                local party=F.liveGroup(g.UID);
                local distance=F.wildDistance(party.getTile(),end.getTile());
                if (distance==null || distance<14 || distance>32)
                {
                    for(local dir=0;dir<6;++dir)
                    {
                        local t=end.getTile();
                        for (local n=0;n<18 && t.hasNextTile(dir);++n)t=t.getNextTile(dir);
                        if (!F.land(t))continue;
                        local gap=F.wildDistance(t,end.getTile());
                        if (gap!=null && gap>=14 && gap<=32) {party.setPos(t.Pos);break;}
                    }
                }
                place(start.getTile(),7);
                c.ok(!F.tribalAudience(src) && F.travelDist(start)==7,"not at fort");
                c.ok(!F.dispatchTribalGuide(src,g,other),"no intel");
                local gold=::World.Assets.getMoney();
                c.ok(F.payTrick(start,"scout"),"real scout order");
                c.eq(gold-::World.Assets.getMoney(),300,"single payment");
                c.ok(F.guideIntel(src,g),"fort intel");
                local m=display("front"), id="guide."+g.UID+"."+other.UID, a=find(m,id,"改道");
                c.ok(a!=null,"remote overview "+F.guideBlock(src,g,other));
                local z=F.frontierState(), key="s"+start.getID();
                z.Scout[key]=d.Day;click(a);
                c.ok(g.Mission=="patrol" && !("Guide" in g),"expired at click");
                z.Scout[key]=d.Day+3;
                m=display("tribal",src.UID);a=find(m,id,"改道");
                c.ok(a!=null,"remote tribal detail");
                g.Recall=true;c.ok(!F.dispatchTribalGuide(src,g,other),"recall");g.Recall=false;
                g.CrisisEpoch=7;c.ok(!F.dispatchTribalGuide(src,g,other),"crisis");g.CrisisEpoch=0;
                click(a);
                c.ok(g.Mission=="guide" && "Guide" in g && g.Destination==other.ID,"real route");
                c.ok(!F.dispatchTribalGuide(src,g,other),"no duplicate");
                c.ok(!F.tribalAudience(src),"no remote trade");
                T.logPair("remote_guide",{player=F.travelDist(start),route=F.wildDistance(party.getTile(),end.getTile()),mode=g.Mission});
                F.uiFinish();F.breakPact();F.guideTick(src,g,party,end,false);
                c.ok(g.State=="returning" && !("Guide" in g) && !F.guideIntel(src,g),"broken pact recalls");
            });
            if(F.Window!=null)F.uiFinish();done();
        }
    });
},::Hooks.QueueBucket.VeryLate);
