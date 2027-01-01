// Occupied citadels: garrison, counter-attack, treaty and player intervention. Never save the campaign.
local mod = ::Hooks.register("z_tmp_cavalry_test_g209", "1.0.0", "Occupied citadels");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_local_rules", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T=::CavTest, S=::PaleSovereign, F=S.FH, C=::Conquest;
    T.registerGroup(mod,"g209",{
        Title="Occupied citadels",Kind="world",Scenario="scenario.pale_sovereign",Seed="CAVTESTG15",Affixes=false,
        OnWorld=function(world,done)
        {
            local d=F.D, fm=::World.FactionManager, north=F.hubs("north"), south=F.hubs("south"), user=world.getPlayer();
            world.setPause(true);S.set("IntroPending",0);
            d.Day=120;
            if (!("Live" in d.Crises)) d.Crises.Live <- "none";
            if (!("Epoch" in d.Crises)) d.Crises.Epoch <- 1;
            // Only our own calls may move the calendar and the crisis.
            local tick=F.crisisTick; F.crisisTick=function() {};
            local allies={};
            foreach (h in F.hubs()) { local f=fm.getFaction(h.Original); if (f!=null) allies[h.UID] <- clone f.m.Allies; }
            local function feud(a,b,friends)
            {
                foreach (pair in [[a,b],[b,a]])
                {
                    local f=fm.getFaction(pair[0].Original), i=f.m.Allies.find(pair[1].Original);
                    if (friends && i==null) f.m.Allies.push(pair[1].Original);
                    if (!friends && i!=null) f.m.Allies.remove(i);
                }
            }
            local function stock(h)
            {
                foreach (k,v in h.Cap) F.credit(h,k,v,"Delivered",false);
                h.LastMobilized=-30;h.LastTotal=-30;h.Suspended=0;h.Siege=false;
                foreach (a in h.Children) a.Active=true;
            }
            local function clean()
            {
                foreach (uid,g in clone d.Parties) F.endParty(g);
                foreach (id,p in clone d.Plans) F.cancelPlan(p);
                foreach (h in F.hubs())
                {
                    foreach (u in h.Roster) { u.Alive=true;u.InService=true;u.HP=1000;u.Head=1000;u.Body=1000; }
                    if (!F.isLocation(h)) stock(h);
                }
            }
            // A real order, a real party and the real off-screen assault.
            local function conquer(h,victim)
            {
                d.Crises.Live=h.Kind==F.citadelSide(victim) ? "noble" : "holy";
                stock(h);
                local site=F.site(victim), plan=F.buildOperation(h,"expedition",site,null,true);
                if (plan==null) throw "no expedition "+h.UID+" -> "+victim.UID;
                d.Day=plan.Day;
                local g="Members" in plan && plan.UID in d.Plans ? F.launchPlan(plan) : plan;
                if (g==null) throw "not launched";
                foreach (u in F.battleList(victim)) u.HP=1;
                foreach (i,u in victim.Roster) if (i>3 && !u.Boss) u.Alive=false;
                local p=F.entity(g.ID), size=g.Members.len();
                p.setPos(site.getPos());
                F.assaultTarget(h,g,p,victim);
                return {Group=g,Size=size};
            }
            local function news(key,h)
            {
                local n=0; foreach (row in d.News) if (row.Key==key && row.Hub==h.UID) ++n; return n;
            }
            local a=north[0], b=north[1], e=north.len()>2?north[2]:null;
            foreach (h in F.hubs()) { local s=F.site(h); if (s!=null) s.setDiscovered(true); }

            T.caseRun(2090,"ai_capture_and_garrison",function(c)
            {
                clean();feud(a,b,false);if (e!=null) { feud(a,e,false);feud(b,e,false); }
                local crowns=b.Balance.StrategicCrowns, epoch=b.Epoch, r=conquer(a,b), site=F.site(b);
                c.ok(b.Owner==a.Owner && b.Frozen && b.Epoch==epoch+1 && F.occupied(b),"captured");
                c.ok("Occupiers" in b && b.Occupiers.len()>0 && b.Occupiers.len()<=r.Size,"survivors stay "+b.Occupiers.len()+"/"+r.Size);
                c.ok(!(r.Group.UID in d.Parties),"army left the map");
                c.ok(b.Reconquest>=d.Day+6 && b.Reconquest<=d.Day+8 && b.Retake.Tries==0,"date "+(b.Reconquest-d.Day));
                c.ok(!F.enemyHub(a,b) && !F.enemyHub(b,a),"captor leaves its own castle alone");
                if (e!=null) c.ok(F.enemyHub(e,b),"a rival still attacks it");
                c.eq(F.guardCount(b),b.Occupiers.len(),"guard preview");
                c.ok(F.reconcile(b) && F.reconcile(a),"ledgers");
                c.eq(news("captured",b),1,"news");
                local req=C.makeRequest(site,"ConquestAssault");
                c.ok(req!=null && F.preflight(site,req),"player may assault");
                if (F.Window==null && !F.openPanel(null,"sites")) throw "panel";
                local body="", report="";
                user.setPos(site.getPos());
                F.windowPage("sites","sites","","",false);
                foreach (row in F.displayWindow().rows) if (row.id==b.UID) { body=row.flag+row.body; foreach (x in row.facts) body+="\n"+x[0]+x[1]; }
                F.windowPage("news","news","","",false);
                foreach (row in F.displayWindow().rows) if (row.body.find("人驻守")!=null) report=row.body;
                F.uiFinish();
                c.ok(body.find("被占领")!=null && body.find("固定守军 "+b.Occupiers.len())!=null && body.find("\n反攻")!=null,"castle page "+body);
                c.ok(report!="","war news");
                T.logPair("panel",{castle=body,news=report});
                T.logPair("capture",{size=r.Size,stay=b.Occupiers.len(),due=b.Reconquest-d.Day,crownsBefore=crowns,crownsAfter=b.Balance.StrategicCrowns});
            });
            T.caseRun(2091,"saved_fields",function(c)
            {
                local st=T.newMemStream();
                F.save(st);st.resetRead();
                local back=::MSU.Serialization.deserialize(st).Hubs[b.UID];
                c.ok("Retake" in back && back.Retake.Epoch==b.Epoch && back.Reconquest==b.Reconquest,"schedule");
                c.eq(back.Occupiers.len(),b.Occupiers.len(),"garrison");
                c.ok(back.Occupiers[0].UID==b.Occupiers[0].UID && back.Occupiers[0].HP==b.Occupiers[0].HP,"same soldier");
            });
            T.caseRun(2092,"counter_attack_succeeds",function(c)
            {
                local start=d.Day, due=b.Reconquest, site=F.site(b), towns=F.exileTowns(b);
                c.ok(towns.len()>0,"other towns "+towns.len());
                for (local x=start+1;x<due-5;++x) { d.Day=x;F.retakeDay(b,x); }
                c.ok(!b.Retake.Warned && news("restore",b)==0,"quiet before");
                d.Day=due-5;F.retakeDay(b,d.Day);
                c.ok(b.Retake.Warned && news("restore",b)==1 && b.Reconquest==due,"five days of notice");
                foreach (k,v in b.Cap) F.credit(b,k,v,"Delivered",false);
                local paid=clone b.Balance;
                for (local x=due-4;x<=due;++x) { d.Day=x;F.retakeDay(b,x); }
                c.ok(b.Retake.Tries==1 && b.Retake.Party in d.Parties,"marching");
                local g=d.Parties[b.Retake.Party], p=F.entity(g.ID), band=F.period(d.Day)[3];
                c.ok(g.Members.len()>=12 && g.Members.len()<=band[1]+20,"size "+g.Members.len());
                c.ok(g.Owner==b.Original && p.getFaction()==b.Original && p.getTroops().len()==g.Members.len(),"founder's banner");
                c.ok(p.getTile().getDistanceTo(towns[0].getTile())<=3,"starts at nearest town");
                c.ok(F.reconcile(b),"ledger");
                local spent={}; foreach (k,v in paid) if (v!=b.Balance[k]) spent[k] <- v-b.Balance[k];
                c.ok(spent.len()>0,"paid from the lost castle");
                d.LastHour=-1;F.updateOrders();
                c.ok(g.UID in d.Parties && g.State=="outbound","keeps marching");
                foreach (u in b.Occupiers) u.HP=1;
                p.setPos(site.getPos());
                local n=g.Members.len(), crowns=b.Balance.StrategicCrowns;
                F.retakeTick(b,g,p,true);
                c.ok(b.Owner==b.Original && !b.Frozen && !F.occupied(b),"castle back");
                c.ok(!("Occupiers" in b) && !("Retake" in b) && b.Reconquest==0,"records cleared");
                c.ok(!(g.UID in d.Parties),"army dissolved into the garrison");
                c.ok(b.Balance.StrategicCrowns>=crowns && F.reconcile(b),"treasury kept");
                c.ok(F.guardCount(b)>0 && F.canDispatch(b,"patrol",F.localDestination(b,true)),"works again");
                T.logPair("retake",{size=n,town=towns[0].getName(),guard=F.guardCount(b),spent=::MSU.Table.keys(spent).len()});
            });
            T.caseRun(2093,"two_defeats_and_no_third",function(c)
            {
                clean();feud(a,b,false);conquer(a,b);
                local site=F.site(b);
                for (local k=1;k<=2;++k)
                {
                    foreach (key,v in b.Cap) F.credit(b,key,v,"Delivered",false);
                    local start=d.Day, due=b.Reconquest;
                    c.ok(due-start>=6 && due-start<=8,"wait from capture or defeat "+(due-start));
                    while (d.Day<due && b.Retake.Party=="")
                    {
                        ++d.Day;F.retakeDay(b,d.Day);
                        c.eq(b.Retake.Warned,d.Day>=due-5,"notice day "+d.Day);
                    }
                    c.eq(d.Day,due,"exact departure "+k);
                    T.logPair("counter_timing",{attempt=k,start=start,notice=due-5,due=due,depart=d.Day,delay=d.Day-start});
                    c.eq(b.Retake.Tries,k,"attempt "+k);
                    if (!(b.Retake.Party in d.Parties)) throw "no army "+k;
                    local g=d.Parties[b.Retake.Party], p=F.entity(g.ID);
                    if (k==1)
                    {
                        // A lost field battle against the player ends in onCombatLost.
                        p.onCombatLost();
                    }
                    else
                    {
                        foreach (u in g.Members) u.HP=1;
                        foreach (u in b.Occupiers) { u.HP=1000;u.Alive=true; }
                        p.setPos(site.getPos());F.retakeTick(b,g,p,true);
                    }
                    c.ok(!(g.UID in d.Parties) && b.Frozen && b.Owner==a.Owner,"defeated "+k);
                    local next=b.Reconquest;
                    F.retakeDay(b,d.Day);
                    c.ok(b.Retake.Party=="" && b.Reconquest==next,"loss counted once");
                    if (k==1) c.ok(next-d.Day>=6 && next-d.Day<=8,"retry timed from lost battle");
                    else c.eq(next,0,"no third date");
                }
                for (local x=0;x<60;++x) { ++d.Day;F.retakeDay(b,d.Day); }
                c.ok(b.Retake.Tries==2 && b.Retake.Party=="","no third army");
                c.ok(F.occupied(b),"still occupied");
            });
            T.caseRun(2094,"peace_returns_the_castle",function(c)
            {
                local crowns=b.Balance.StrategicCrowns, stay=b.Occupiers.len(), g=null;
                d.Crises.Live="none";++d.Day;F.retakeDay(b,d.Day);
                c.ok(b.Owner==b.Original && !b.Frozen && !("Occupiers" in b) && C.ownerID(F.site(b))==b.Original,"returned");
                c.eq(b.Balance.StrategicCrowns,crowns,"no plunder");
                c.ok(F.reconcile(b) && F.reconcile(a),"ledgers");
                c.ok(!F.enemyHub(a,b),"peace");
                T.logPair("treaty",{guard=stay});
            });
            T.caseRun(2095,"poor_house_gives_up",function(c)
            {
                clean();feud(a,b,false);conquer(a,b);
                foreach (k,v in clone b.Balance) if (v>b.Reserved[k]) { local x={};x[k] <- v-b.Reserved[k];F.debit(b,"drain."+k,x,true); }
                b.Reconquest=d.Day+5;
                for (local x=0;x<7;++x) { ++d.Day;F.retakeDay(b,d.Day); }
                c.ok(b.Retake.Tries==2 && b.Retake.Party=="" && F.occupied(b),"gives up");
                c.ok(F.reconcile(b),"ledger");
                // Lean years still allow a small force.
                b.Retake.Tries=0;b.Retake.Warned=false;b.Reconquest=d.Day+5;b.LastMobilized=-30;
                F.credit(b,"Armory",60,"Delivered",false);F.credit(b,"Manpower",60,"Delivered",false);
                for (local x=0;x<7 && b.Retake.Party=="";++x) { ++d.Day;F.retakeDay(b,d.Day); }
                local n=b.Retake.Party in d.Parties?d.Parties[b.Retake.Party].Members.len():0;
                T.logPair("lean",{size=n});
                c.ok(n==0 || n>=12,"shrunk or cancelled "+n);
            });
            T.caseRun(2096,"new_owner_cancels_orders",function(c)
            {
                clean();feud(a,b,false);
                if (!F.occupied(b)) conquer(a,b);
                foreach (k,v in b.Cap) F.credit(b,k,v,"Delivered",false);
                b.Retake.Tries=0;b.Retake.Warned=false;b.Retake.Party="";b.Reconquest=d.Day+5;b.LastMobilized=-30;
                for (local x=0;x<7 && b.Retake.Party=="";++x) { ++d.Day;F.retakeDay(b,d.Day); }
                local uid=b.Retake.Party;
                c.ok(uid in d.Parties,"on the road");
                local realm=C.getRealm(true);
                c.ok(C.transfer(F.site(b),realm)!=null || C.isOwnedByPlayer(F.site(b)),"player takes it");
                c.ok(C.isOwnedByPlayer(F.site(b)) && b.Frozen && !F.occupied(b),"player castle");
                c.ok(!(uid in d.Parties) && !("Retake" in b) && !("Occupiers" in b) && b.Reconquest==0,"counter-attack cancelled");
                ++d.Day;d.Crises.Live="none";F.retakeDay(b,d.Day);
                c.ok(C.isOwnedByPlayer(F.site(b)),"peace does not take it away");
            });
            T.caseRun(2097,"holy_war_and_allies",function(c)
            {
                clean();
                if (south.len()==0) { c.ok(true,"no city state");return; }
                local x=south[0], home=e!=null?e:a, ally=home==a?e:a;
                feud(x,home,false);if (ally!=null) { feud(x,ally,false);feud(home,ally,true); }
                conquer(x,home);
                c.ok(F.occupied(home) && F.citadelSide(home)=="south","southern garrison in the north");
                if (ally!=null)
                {
                    c.ok(F.enemyHub(ally,home) && !F.enemyHub(x,home),"allies march on it");
                    conquer(ally,home);
                    c.ok(home.Owner==home.Original && !home.Frozen,"ally hands it back");
                }
                // A city state owns nothing but its city: no exile town, so only peace restores it.
                conquer(home,x);
                c.ok(F.occupied(x),"city taken");
                c.eq(F.exileTowns(x).len(),0,"no other town");
                for (local k=0;k<30;++k) { ++d.Day;F.retakeDay(x,d.Day); }
                c.ok(x.Retake.Tries==0 && x.Retake.Party=="","no army from nowhere");
                d.Crises.Live="none";++d.Day;F.retakeDay(x,d.Day);
                c.ok(x.Owner==x.Original && !x.Frozen,"peace restores the city");
            });
            T.caseRun(2098,"older_save_without_garrison",function(c)
            {
                clean();feud(a,e!=null?e:b,false);
                local v=e!=null?e:b;
                if (v.Frozen) { c.ok(true,"not available");return; }
                conquer(a,v);
                delete v.Occupiers;delete v.Retake;v.Reconquest=d.Day-40;
                local site=F.site(v), req=C.makeRequest(site,"ConquestAssault");
                c.ok(req!=null && F.preflight(site,req) && !("FH_Hub" in req),"ordinary town defense");
                local p={Entities=[]};
                c.ok(F.deploy(site,req,p) && p.Entities.len()>0 && F.Active==null,"defenders "+p.Entities.len());
                ++d.Day;F.retakeDay(v,d.Day);
                c.ok("Retake" in v && v.Reconquest>=d.Day+6 && v.Reconquest<=d.Day+8 && v.Retake.Tries==0,"schedule rebuilt");
                d.Crises.Live="none";++d.Day;F.retakeDay(v,d.Day);
                c.ok(v.Owner==v.Original,"peace works too");
            });
            T.caseRun(2099,"expedition_intervals",function(c)
            {
                // Use the real daily scheduler, controlling only target selection and order acceptance.
                clean();
                local near=F.nearHub, launch=F.launchOperation, old=clone a.Due, accept=true, calls=0;
                F.nearHub=function(home,friend,distance=999,kind=""){return b;};
                F.launchOperation=function(home,kind,dest,other=null,crisis=false)
                {
                    if (kind=="expedition") ++calls;
                    return accept ? {} : null;
                };
                foreach (key,_ in a.Due) a.Due[key]=d.Day+90;
                foreach (mode in ["none","noble","holy","greenskins"])
                {
                    d.Crises.Live=mode;
                    local war=mode=="noble" || mode=="holy", lo=war?10:25, hi=war?12:34;
                    local first=calls;
                    a.Due.Expedition=d.Day;
                    F.militaryDay(a,d.Day);
                    local span=a.Due.Expedition-d.Day;
                    c.ok(calls==first+1 && span>=lo && span<=hi,"interval "+mode+" "+span);
                    F.militaryDay(a,d.Day);
                    c.ok(calls==first+1 && a.Due.Expedition==d.Day+span,"no second order or reroll");
                    T.logPair("expedition_interval",{mode=mode,days=span});
                }
                d.Crises.Live="noble";a.Due.Expedition=d.Day+31;
                F.militaryDay(a,d.Day);
                c.ok(a.Due.Expedition>=d.Day+10 && a.Due.Expedition<=d.Day+12,"existing long date");
                a.Due.Expedition=d.Day+2;F.militaryDay(a,d.Day);
                c.eq(a.Due.Expedition,d.Day+2,"near departure preserved");
                accept=false;a.Due.Expedition=d.Day;F.militaryDay(a,d.Day);
                c.eq(a.Due.Expedition,d.Day+7,"rejected order retry unchanged");
                F.nearHub=near;F.launchOperation=launch;a.Due=old;d.Crises.Live="none";
            });
            foreach (h in F.hubs()) if (h.UID in allies) fm.getFaction(h.Original).m.Allies=allies[h.UID];
            F.crisisTick=tick;
            done();
        }
    });
},::Hooks.QueueBucket.VeryLate);
