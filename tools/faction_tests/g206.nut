// Purge routes and exact nests. Never save the campaign.
local mod = ::Hooks.register("z_tmp_cavalry_test_g206", "1.0.0", "Purge routes and exact nests");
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
    T.registerGroup(mod,"g206",{
        Title="Purge routes and exact nests",Kind="world",Scenario="scenario.pale_sovereign",Seed="CAVTESTG15",Affixes=false,
        OnWorld=function(world,done)
        {
            local d=F.D, court=F.getHub("court"), holy=F.getHub("holy"), p=d.Court;
            local mounts=M.Enemies.isEnemyMountsEnabled, fly=S.Flight.isEnabled, screen=world.getEventScreen();
            local ev=::World.Events.getEvent("event.fr_crusader_burn_goblin_roost");
            d.Day=155;S.set("IntroPending",0);S.set("CrusaderStage",1);
            world.setPause(true);p.Invited=true;p.Proof="审判官";F.signPact();p.Exposed=true;
            F.milPage().Help=true;
            foreach(h in [court,holy]) foreach(k,n in h.Cap) F.credit(h,k,n,"Delivered",false);
            local function march(idx)
            {
                local a=F.child(court,idx), dest=F.entity(a.ID);
                local g=F.newParty(holy,F.site(holy),dest,"purge","圣廷焚巢队",F.makeFoot(holy,4));
                if (g==null) throw "no expedition "+idx;
                g.Mission="purge";g.Facility=a.UID;
                F.requestRelief(court,a,g);
                return g;
            }
            local function hall(g)
            {
                if (F.Window==null && !F.openPanel(null,"order")) throw "open";
                if (!F.windowPage("order","王庭议事厅","court","",false)) throw "hall";
                local m=F.displayWindow();
                foreach (r in m.rows) if (r.id=="purge."+g.UID) foreach (cmd in r.cmds)
                    if (cmd.label=="截击焚巢队" && cmd.disabled=="") return [m.token,m.version,"act",cmd.id,r.id,cmd.epoch,cmd.rate];
                return null;
            }
            T.caseRun(2060,"purge_disabled_mounts",function(c)
            {
                c.ok(F.signed() && F.holyAlive(),"signed court and holy");
                c.ok(ev!=null && ev.m.IsSpecial && F.storyScore("E10")==0,"manual only");
                M.Enemies.isEnemyMountsEnabled=@() false;S.Flight.isEnabled=@() false;
                local a=F.child(court,1), g=march(1), v=F.beginStory("E10");
                c.ok(v!=null && v.Child==a.UID && v.Party==g.UID && v.Target==g.ID && v.FacilityID==a.ID,"wolf and party IDs");
                c.ok(F.storyLabel(v,0,"").find("荒原狼窟")!=null && F.storyBlock(v,0)=="","choice text");
                local a2=F.child(court,2);
                g.Facility=a2.UID;
                c.ok(!F.isCurrentStory(v) && F.worldStory("E10")==null,"misdirected party invalid");
                g.Facility=a.UID;g.Recall=true;
                c.ok(!F.isCurrentStory(v) && F.worldStory("E10")==null,"recalled");
                g.Recall=false;g.State="returning";
                c.ok(!F.isCurrentStory(v),"returning");
                g.State="outbound";a.Active=false;
                c.ok(!F.isCurrentStory(v) && F.storyBlock(v,1)=="hidden","lost target blocks fake payment");
                a.Active=true;
                local b0=court.Balance.BatBrood, w0=court.Balance.WolfPack, q0=court.Balance.SpiderBrood;
                local trust=p.Trust, body=S.get("Reserve");
                local text=F.storyChoice(v,1);
                c.ok(text.find("荒原狼窟")!=null && g.Recall && !a.Active && p.Duty==null,"abandon selected only");
                c.ok(court.Balance.BatBrood==b0 && court.Balance.SpiderBrood==q0 && court.Balance.WolfPack==w0-60,"wolf resource loss only");
                c.eq(p.Trust,trust-12,"single opinion loss");
                F.storyChoice(v,1);
                c.eq(S.get("Reserve"),body+12,"salvage once");
                c.ok(F.worldStory("E10")==null && g.UID in p.Paid,"no second request");
                T.logPair("purge_wolf",{lost=w0-court.Balance.WolfPack,trust=trust-p.Trust,paid=S.get("Reserve")-body});
            });
            T.caseRun(2061,"purge_interception_and_costs",function(c)
            {
                local a=F.child(court,2), g=march(2), v=F.beginStory("E10");
                c.ok(v!=null && v.Child==a.UID && v.Party==g.UID,"spider on foot");
                local stock=court.Balance.Stockpile, trust=p.Trust;
                c.eq(F.storyChoice(v,0),"","queued");
                local b=d.Encounter;
                if (b==null) throw "missing engagement";
                c.ok(F.expeditionValid(b) && b.Choice==0 && F.locked(g.UID),"battle validated and group locked");
                local props=F.encounterProps(b);
                c.ok(props!=null && props.Entities.len()==7,"four pursuers and three foot reinforcements");
                g.Recall=true;c.ok(!F.expeditionValid(b),"recheck before encounter");
                g.Recall=false;F.finishEncounter(b,"void");
                c.ok(!F.locked(g.UID) && !g.Recall && a.Active && p.Trust==trust && court.Balance.Stockpile==stock,"void returns all");
                v=F.beginStory("E10");c.eq(F.storyChoice(v,0),"","retry after abort");
                b=d.Encounter;c.ok(F.payEncounter(b),"pay real court troops");b.Started=true;
                F.finishEncounter(b,"victory");
                c.ok(a.Active && g.Recall && p.Duty==null && F.worldStory("E10")==null,"rescue selected nest");
                c.eq(p.Trust,trust+18,"one rescue");
                c.ok(court.Balance.Stockpile<stock && F.reconcile(court),"charged once and balanced");
                F.finishStoryFight(v,b,true);
                c.eq(p.Trust,trust+18,"duplicate result inert");
                T.logPair("purge_spider",{stock=stock-court.Balance.Stockpile,trust=p.Trust-trust,ground=props.Entities.len()});
            });
            M.Enemies.isEnemyMountsEnabled=mounts;S.Flight.isEnabled=fly;
            if(d.Encounter!=null)F.finishEncounter(d.Encounter,"void");
            T.caseRun(2062,"purge_manual_event",function(c)
            {
                local g=march(0), v=F.purgeLink(g), second=march(2);
                c.ok(v!=null && hall(g)!=null && hall(second)!=null,"both expeditions offered");
                local args=hall(second);F.windowInput(args);
                local pending=F.WindowDeferred;
                c.ok(pending!=null && F.Window==null,"deferred after panel");
                if (pending==null) return;
                F.WindowDeferred=null;
                c.ok(pending.Job.Apply(),"real event fired");
                c.ok(ev.m.FH_Link!=null && ev.m.FH_Link.Party==second.UID && ev.m.FH_Link.Child==second.Facility,"picked the second party");
                c.ok(F.PurgeSelection==null,"no lingering selection");
                if (ev.m.FH_Link!=null)
                {
                    local page=ev.m.Screens[0];page.start(ev);
                    c.ok(page.Text.find("毒沼蛛巢")!=null && page.Options.len()==2,"named event screen");
                    T.logPair("purge_manual",{target=ev.m.FH_Link.Child,options=page.Options.len(),clicked=second.UID});
                }
            });
            if(F.Window!=null)F.uiFinish();
            done();
        }
    });
},::Hooks.QueueBucket.VeryLate);
