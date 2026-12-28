local mod = ::Hooks.register("z_tmp_cavalry_test_g151", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g151",{
        Title="Faction world 151", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            F.D.Day=125;
            T.caseRun(1510,"test_1510_town",function(c)
            {
                local n=0;
                foreach(town in ::World.EntityManager.getSettlements())
                {
                    if(F.of(town)!=null || !C.canTarget(town) || C.isOwnedByPlayer(town)) continue;
                    local p={Entities=[]}, second={Entities=[]};
                    if(!F.deploy(town,{Defense=false},p)) continue;
                    ++n;
                    c.ok(p.Entities.len()>0,"ordinary defenses");
                    c.ok(F.deploy(town,{Defense=false},second),"rematch");
                    c.eq(second.Entities.len(),p.Entities.len(),"same headcount");
                    foreach(i,t in p.Entities)
                    {
                        c.ok(t.Script==second.Entities[i].Script && t.Variant==second.Entities[i].Variant && t.Name==second.Entities[i].Name,"retreat stable");
                        c.ok(t.Script.find("pegasus_scout")==null,"no scouts");
                    }
                    T.logPair("town",{id=town.getID(),military=town.isMilitary(),size=p.Entities.len()});
                }
                c.ok(n>0,"assault hook");
            });
            T.caseRun(1511,"test_1511_orders",function(c)
            {
                local h=F.hubs("holy")[0];
                foreach(a in h.Children) a.Active=true;
                foreach(k,v in h.Cap) F.credit(h,k,v-h.Balance[k]);
                local target=F.site(F.hubs("north")[0]), pick=F.pickLine;
                F.pickLine=@(h,kind,crisis=false) {Index=2,Seed=73};
                local plan=F.buildOperation(h,"purge",target);
                F.pickLine=pick;
                c.ok(plan!=null && plan.Pure,"pure raid reserved");
                if(plan==null) return;
                c.ok(!F.pureOpen(h,"raid"),"reserved uniqueness");
                F.D.Day=plan.Day;
                local party=F.launchPlan(plan);
                c.ok(party!=null && party.Pure && h.LastLine==2,"real paid raid");
                if(party==null) return;
                foreach(t in F.entity(party.ID).getTroops()) c.ok(t.FH_Profile.Mount!="","mounted");
                c.ok(!F.pureOpen(h,"raid"),"exclusive");
                h.LastLine=0;
                c.ok(!F.pureOpen(h,"hunt"),"active army excludes chase");
                c.ok(F.reconcile(h),"paid");
                T.logPair("pure",{n=party.Members.len(),power=party.Power});
            });
            T.caseRun(1513,"test_1513_chase",function(c)
            {
                local h=F.hubs("holy")[0], pick=F.pickLine;
                foreach(k,v in h.Cap) F.credit(h,k,v-h.Balance[k]);
                local ids=[];
                foreach(id,g in F.D.Parties) if("Pure" in g && g.Pure) ids.push(id);
                foreach(id in ids) F.endParty(F.D.Parties[id]);
                h.LastLine <- 0;
                F.pickLine=@(h,kind,crisis=false) {Index=2,Seed=73};
                local p=F.spawnFromTemplate(h,"hunt",S.getCrusaderFaction(),F.departure(F.site(h)),"QA",::Const.World.Spawn.PaleCrusaderInquisition,850,10,@(p) S.ensureInquisitionSquadElites(p));
                F.pickLine=pick;
                c.ok(p!=null,"pursuit");
                if(p==null) return;
                local g=F.D.Parties[p.getFlags().get("FH_Group")];
                c.ok("Pure" in g && g.Pure && g.Members.len()>=10 && F.reconcile(h),"funded chase");
                foreach(u in g.Members) c.ok(u.Mount!="","no foot escort");
            });
            T.caseRun(1512,"test_1512_guards",function(c)
            {
                foreach(h in F.hubs())
                {
                    local n=h.Roster.len(), side=h.DefenseLine, bosses=0;
                    foreach(a in h.Children) a.Active=true;
                    foreach(k,v in h.Cap) F.credit(h,k,v-h.Balance[k]);
                    for(local day=125;day<137;++day) F.replenish(h,day);
                    local wings=0, ready=[];
                    foreach(u in h.Roster)
                    {
                        if(u.Boss) ++bosses;
                        c.ok(u.Role!="scout","no scouts");
                        if(u.Mount!="" && S.Flight.isFlyingMount(u.Mount)) ++wings;
                        ready.push(F.troop(h,u,::Const.Faction.Enemy));
                    }
                    local backup={};
                    F.orderReserve(h,ready,12);
                    foreach(t in ready) backup[t.FH_UnitUID] <- true;
                    c.ok(n==h.Roster.len() && h.DefenseLine==side && bosses>=2 && backup.len()==n,"fixed duties");
                    T.logPair("guard",{kind=h.Kind,side=side,size=n,wings=wings,bosses=bosses});
                }
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
