// Natural purge orders under dismounted rules. Never save the campaign.
local mod = ::Hooks.register("z_tmp_cavalry_test_g208", "1.0.0", "Natural purge orders under dismounted rules");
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
    T.registerGroup(mod,"g208",{
        Title="Natural purge orders under dismounted rules",Kind="world",Scenario="scenario.pale_sovereign",Seed="CAVTESTG15",Affixes=false,
        OnWorld=function(world,done)
        {
            local d=F.D, h=F.getHub("holy"), court=F.getHub("court"), mil=d.Court;
            local origMount=M.Enemies.isEnemyMountsEnabled, origFlight=S.Flight.isEnabled;
            world.setPause(true);S.set("IntroPending",0);S.set("CrusaderStage",1);
            d.Day=165;mil.Invited=true;mil.Proof="试验投名状";F.signPact();mil.Exposed=true;
            foreach(uid,g in clone d.Parties)if(g.Source=="holy" && g.Kind=="patrol" && "Native" in g)F.settleParty(h,g,F.entity(g.ID));
            foreach(k,_ in h.Due) h.Due[k]=1000;
            local function stock()
            {
                foreach(k,v in h.Cap) F.credit(h,k,v,"Delivered",false);
                h.LastMobilized=-30;h.LastTotal=-30;h.Suspended=0;
            }
            M.Enemies.isEnemyMountsEnabled=@() false;S.Flight.isEnabled=@() false;
            T.caseRun(2080,"daily_purge_rotation",function(c)
            {
                c.ok(F.signed() && F.holyAlive(),"eligible court");
                for(local i=0;i<3;++i)
                {
                    stock();
                    local a=court.Children[i];
                    h.Due.Raid=d.Day;
                    F.militaryDay(h,d.Day);
                    local wasPlan=false;
                    foreach(id,plan in clone d.Plans)if(plan.Source==h.UID && plan.Kind=="purge")
                    {
                        wasPlan=true;
                        c.ok(mil.Duty==null && F.worldStory("E10")==null,"no phantom group");
                        d.Day=plan.Day;
                        c.ok(F.launchPlan(plan)!=null,"real launch");
                    }
                    local v=F.worldStory("E10");
                    if (v==null)throw "no operation "+i+" nearHub="+(F.nearHub(h,false,999)!=null)+" due="+h.Due.Raid+
                        " ready="+F.canDispatch(h,"purge",F.entity(a.ID))+" day="+d.Day;
                    local g=d.Parties[v.Party], p=F.liveGroup(v.Party);
                    c.ok(g.Facility==a.UID && g.Target==a.ID && v.Child==a.UID && mil.Duty!=null && mil.Duty.UID==g.UID && mil.Duty.ID==p.getID(),"real IDs "+i);
                    c.ok(g.Members.len()>=10 && p.getTroops().len()>0,"real force");
                    local riders=0;
                    foreach(u in g.Members) if (u.Mount!="") ++riders;
                    c.eq(riders,0,"no forced mounts");
                    T.logPair("natural_"+i,{child=v.Child,party=v.Party,size=g.Members.len(),mounted=riders,deferred=wasPlan?1:0});
                    c.ok(F.resolveDuty(g.UID,"waive") && F.worldStory("E10")==null,"waiver precludes double rescue");
                    F.settleParty(h,g,p);
                    d.Day+=23;
                }
            });
            T.caseRun(2081,"obsolete_purge",function(c)
            {
                local a=court.Children[0], dest=F.entity(a.ID), trust=mil.Trust;
                foreach(reason in ["lost","rebuilt","pact","on_road"])
                {
                    stock();
                    local held=h.Holds.len(), money=h.Balance.StrategicCrowns;
                    local plan=F.buildOperation(h,"purge",dest);
                    if (plan==null) throw "no reservation "+reason;
                    c.ok("PurgeNest" in plan && plan.PurgeNest.Slot==a.UID && F.validPurgeNest(plan),"bind "+reason);
                    d.Day=plan.Day;
                    if (reason=="lost") a.Active=false;
                    if (reason=="rebuilt") ++a.Damage;
                    if (reason=="pact") ++mil.Epoch;
                    local g=F.launchPlan(plan);
                    if (reason!="on_road")
                    {
                        c.ok(g==null && plan.State=="cancelled" && !(plan.UID in d.Plans),"cancel "+reason);
                        c.ok(h.Holds.len()==held && h.Balance.StrategicCrowns==money && F.reconcile(h),"no debit "+reason);
                        a.Active=true;
                    }
                    else
                    {
                        c.ok(g!=null && F.purgeLink(g)!=null,"launched");
                        local party=F.liveGroup(g.UID);
                        ++a.Damage;
                        c.ok(F.purgeLink(g)==null,"no stale intercept");
                        F.updateMilitary(h,g,party,dest,true);
                        c.ok(g.State=="returning" && mil.Duty==null && mil.Trust==trust,"turn back");
                        foreach(slot in court.Children) c.ok(slot.Active,"no substitute raid");
                        F.settleParty(h,g,party);
                    }
                    c.ok(mil.Duty==null && F.worldStory("E10")==null,"no stale request "+reason);
                    d.Day+=23;
                }
            });
            M.Enemies.isEnemyMountsEnabled=origMount;S.Flight.isEnabled=origFlight;
            done();
        }
    });
},::Hooks.QueueBucket.VeryLate);
