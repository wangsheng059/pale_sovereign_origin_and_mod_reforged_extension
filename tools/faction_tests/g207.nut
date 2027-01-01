// Insider shipments and stock conservation. Never save the campaign.
local mod = ::Hooks.register("z_tmp_cavalry_test_g207", "1.0.0", "Insider shipments and stock conservation");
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
    T.registerGroup(mod,"g207",{
        Title="Insider shipments and stock conservation",Kind="world",Scenario="scenario.pale_sovereign",Seed="CAVTESTG15",Affixes=false,
        OnWorld=function(world,done)
        {
            local d=F.D, list=F.hubs("north"), h=list[0], peer=list[1], user=world.getPlayer(), ev=::World.Events.getEvent("event.fr_noble_signet_in_alley");
            world.setPause(true);F.milPage().Help=true;S.set("IntroPending",0);
            d.Day=165;d.Crises.Live <- "noble";d.Crises.Epoch <- 915;
            foreach (x in list)
            {
                x.Siege=false;x.Suspended=0;x.State="ready";
                foreach(k,v in x.Cap) F.credit(x,k,v,"Delivered",false);
                foreach (a in x.Children) a.Active=true;
            }
            h.Children[0].Active=false;
            local function make(src,dest,arms)
            {
                local goods=arms?{Armory=24,Manpower=16}:{Manpower=12};
                local sh=F.sendCargo(src,dest,goods,"测试补给车");
                if (sh==null) throw "could not dispatch";
                return sh;
            }
            local function ui(page,r)
            {
                if (F.Window==null && !F.openPanel(null,"sites")) throw "open";
                F.windowPage(page,page,"","",false);
                local model=F.displayWindow();
                foreach(row in model.rows)
                    if(row.id=="signet."+r.UID)foreach(cmd in row.cmds)if(cmd.label=="依约截击")
                        return {Block=cmd.disabled,Row=row,Op=F.Window.Ops[cmd.id]};
                return null;
            }
            local function reset()
            {
                if(F.Window!=null)F.uiFinish();
                if(d.Encounter!=null)F.finishEncounter(d.Encounter,"void");
                foreach(uid,r in clone d.Contacts) F.closeContact(uid,false);
                foreach(id,sh in clone d.Shipments)
                    if (sh.State=="outbound" || sh.State=="returning") F.resolveShipment(sh,"lost");
                foreach(home in list)if ("Insider" in home) delete home.Insider;
                d.Crises.Live="noble";
            }
            reset();
            T.caseRun(2070,"returning_supply_and_locks",function(c)
            {
                c.ok(F.openSignetHome(h) && !F.openSignetHome(peer),"weak issuer only");
                local sh=make(h,peer,false), g=d.Parties[sh.PartyUID];
                c.ok(F.findCargo("arms",h)==g,"own manpower shipment");
                d.Locks[sh.ShipmentID] <- "independent";
                c.ok(F.findCargo("arms",h)==null,"locked ignored");
                delete d.Locks[sh.ShipmentID];
                c.ok(F.resolveShipment(sh,"returning"),"return leg");
                c.ok(F.findCargo("arms",h)==g,"returning accepted");
                local cnt=d.Parties.len(), v=F.beginStory("E6");
                c.ok(v!=null && v.Party==g.UID && v.Cargo==sh.ShipmentID,"actual identity");
                ev.onUpdateScore();c.eq(ev.m.Score,70,"weight");
                local r=F.storyChoice(v,0);
                c.ok(v.Claimed && v.UID in d.Contacts && r.find("天前")!=null,"contract");
                c.eq(d.Parties.len(),cnt,"no duplicate convoy");
                c.ok(F.locked(g.Cargo) && F.worldStory("E6")==null,"one contact per home");
                local note=d.Contacts[v.UID];
                c.ok(ui("jobs",note)!=null && ui("news",note)!=null,"both trackers");
                F.uiFinish();
                c.ok(F.resolveShipment(sh,"returned"),"shipment returned");
                c.ok(!F.locked(g.Cargo) && !(v.UID in d.Contacts) && !F.hasInsider(h),"return releases lock without success");
                T.logPair("return_leg",{reused=1,kind=g.Kind,state=sh.State});
            });
            reset();
            T.caseRun(2071,"quoted_convoy_accept_and_intercept",function(c)
            {
                local before=d.Parties.len(), serial=d.Serial, goods=d.Shipments.len(), stock=h.Balance.Armory;
                for(local i=0;i<20;++i){ev.onUpdateScore();c.eq(ev.m.Score,70,"stable quote "+i);}
                c.ok(d.Parties.len()==before && d.Shipments.len()==goods && serial==d.Serial && h.Balance.Armory==stock,"pure scoring");
                ev.onPrepare();
                local v=ev.m.FH_Link;
                c.ok(v!=null && v.Cargo=="" && v.Token!="" && v.Home==h.UID,"launch planned");
                if(v==null) throw "no quote";
                local source=F.getHub(v.Rival), arm=source.Balance.Armory, men=source.Balance.Manpower;
                local held=source.Reserved.Armory;
                source.Reserved.Armory=arm-source.Floor.Armory;
                c.ok(!F.isCurrentStory(v) && F.storyBlock(v,0)=="hidden","no credit from protected stock");
                F.storyChoice(v,0);
                c.ok(source.Balance.Armory==arm && d.Parties.len()==before,"no failed debit");
                source.Reserved.Armory=held;
                local point=F.findChild(source,v.Token);
                local dispatch=F.canDispatch;
                F.canDispatch=function(h,k,t,crisis=false,order=""){return false;};
                c.ok(!F.signetReady(v),"dispatch ceiling");
                F.canDispatch=dispatch;
                point.Active=false;c.ok(!F.signetReady(v),"destroyed post");point.Active=true;
                local receipt=F.storyChoice(v,0);
                c.ok(v.Claimed && v.UID in d.Contacts && v.Party in d.Parties && v.Cargo in d.Shipments,"first accept "+receipt);
                local g=d.Parties[v.Party], p=F.liveGroup(v.Party), sh=d.Shipments[v.Cargo], r=d.Contacts[v.UID];
                c.ok(r.End==d.Day+10 && g.Ends==r.End && g.SignetRun.UID==v.UID,"ten days");
                c.ok(p!=null && p.getTroops().len()==4 && sh.Items.len()==2 && g.Cargo==sh.ShipmentID,"real convoy");
                c.eq(arm-source.Balance.Armory,32,"24 cargo + 4 guards x 2");
                c.eq(men-source.Balance.Manpower,24,"16 cargo + 4 guards x 2");
                c.ok(F.reconcile(source) && F.locked(g.Cargo),"ledger and reservation");
                F.storyChoice(v,0);c.eq(d.Parties.len(),before+1,"no reaccept");
                local home=F.site(F.getHub("court"));user.setPos(home.getPos());
                local button=ui("jobs",r);
                c.ok(button!=null && button.Block!="" && !F.intercept(g.UID,v.UID),"no remote seizure");
                user.setPos(p.getPos());
                button=ui("jobs",r);
                c.ok(button!=null && button.Block=="","nearby mission");
                F.uiFinish();
                c.ok(!F.intercept(g.UID,"wrong"),"wrong contact");
                c.ok(button.Op.Apply() && d.Encounter!=null && F.expeditionValid(d.Encounter),"real side encounter");
                local b=d.Encounter;
                if (b==null) throw "no battle";
                d.Crises.Live="none";c.ok(!F.expeditionValid(b),"stale between click and fight");d.Crises.Live="noble";
                b.Started=true;F.finishEncounter(b,"victory");
                c.ok(F.hasInsider(h) && sh.State=="captured" && !F.locked(g.Cargo) && !(g.UID in d.Parties),"victory and cleanup");
                c.ok(!(v.UID in d.Contacts) && !F.closeContact(v.UID,true) && F.worldStory("E6")==null,"one insider");
                c.ok(F.reconcile(source),"balanced after interception");
                T.logPair("new_convoy",{owner=source.UID,costArmory=arm-source.Balance.Armory,costMen=men-source.Balance.Manpower,outcome=sh.State});
                ev.onClear();
            });
            reset();
            T.caseRun(2072,"signet_expiry_and_revalidation",function(c)
            {
                local cnt=d.Parties.len(), v=F.beginStory("E6");
                if(v==null) throw "no quote";
                F.storyChoice(v,1);
                c.ok(v.Claimed && d.Parties.len()==cnt,"decline does not create a target");
                v=F.beginStory("E6");
                local source=F.getHub(v.Rival), stock=source.Balance.Armory, stamp=source.Epoch;
                source.Epoch++;c.ok(!F.signetReady(v),"source transfer");source.Epoch=stamp;
                F.storyChoice(v,0);
                local g=d.Parties[v.Party], p=F.liveGroup(g.UID), sh=d.Shipments[g.Cargo], post=F.entity(g.Target), day=d.Day;
                p.setPos(post.getPos());d.Day=day+9;d.LastHour=-1;F.updateOrders();
                c.ok(sh.State=="outbound" && F.signetContact(v.UID,g),"held at transfer point on day nine");
                d.Day=day+10;d.LastHour=-1;F.updateOrders();
                c.ok(!F.signetContact(v.UID,g) && !F.locked(g.Cargo) && sh.State=="returning","ten day cutoff");
                c.ok(!F.intercept(g.UID,v.UID),"expired orders cannot attack");
                if (sh.State=="returning")F.resolveShipment(sh,"returned");
                c.eq(stock-source.Balance.Armory,8,"cargo refunded, guards once");
                c.ok(!F.hasInsider(h) && F.reconcile(source),"no free spy or stock");
                T.logPair("expired",{state=sh.State,paid=stock-source.Balance.Armory});
            });
            reset();
            done();
        }
    });
},::Hooks.QueueBucket.VeryLate);
