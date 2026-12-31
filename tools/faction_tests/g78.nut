local mod = ::Hooks.register("z_tmp_cavalry_test_g78", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g78",{
        Title="Faction world 78", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local D=F.D,n=F.hubs("north")[0],other=F.hubs("north")[1],gob=F.getHub("court");
            D.Day=150;
            T.caseRun(780,"test_780_three_groups_join_one_world_battle",function(c)
            {
                local manager=::new("scripts/entity/world/combat_manager");
                local a=F.newParty(n,F.site(n),F.site(gob),"supply","护送队",F.makeFoot(n,9));
                local b=F.newParty(gob,F.site(gob),F.site(n),"supply","拦截队",F.makeFoot(gob,12));
                local k=F.newParty(n,F.site(other),F.site(gob),"supply","援军",F.makeFoot(n,6));
                local p=F.entity(a.ID),q=F.entity(b.ID),r=F.entity(k.ID);
                foreach (unit in [p,q,r]) {unit.setAttackableByAI(true);c.ok(unit.isAttackable(),"attackable");}
                manager.startCombat(p,q);
                c.ok(p.isInCombat() && q.isInCombat(),"linked");
                local first=q.getTroops()[0], combat=manager.m.Combats[0], old=first.Strength;
                first.Strength=old-0.5;
                manager.startCombat(r,q);
                c.eq(manager.m.Combats.len(),1,"one combat");
                c.eq(combat.Combatants.len(),27,"three parties");
                c.ok(first==q.getTroops()[0],"same referenced troop");
                c.eq(q.getTroops()[0].Strength,old-0.5,"attrition");
                F.rebindParties();
                local valid=true;
                foreach (unit in [p,q,r])
                foreach (t in unit.getTroops())
                    if (combat.Combatants.find(t)==null) valid=false;
                c.ok(valid,"combat references after rebind");
                if (valid)
                {
                    local limit=0;
                    while (!combat.IsResolved && ++limit<240)
                    {
                        manager.tickCombat(combat);
                        if (combat.Combatants.len()+combat.Stats.Dead!=27) throw "loss accounting";
                    }
                    c.ok(limit<240 && combat.IsResolved && combat.Stats.Dead>0,"resolution");
                    T.logPair("map_battle",{participants=27,ticks=limit,losses=combat.Stats.Dead,survivors=combat.Combatants.len()});
                }
                manager.abortAll();
                foreach (u in [a,b,k]) if (u.UID in D.Parties) F.endParty(u);
            });
            T.caseRun(781,"test_781_air_reports_and_insider",function(c)
            {
                local post=F.site(n), host=::World.FactionManager.getFaction(n.Owner);
                n.Insider <- n.Epoch;
                world.getPlayer().setPos(post.getPos());
                c.ok(F.hasInsider(n) && F.merchantNear(n),"insider");
                n.Gate <- n.Epoch;
                local request={Defense=false,ExpectedEpoch=n.Epoch,BattleUID="gate_test"}, data={Entities=[]};
                c.ok(F.deploy(post,request,data),"preparation");
                c.ok(data.Entities.len()>24 && F.Active.Insider.len()==data.Entities.len()-24 && F.Active.PendingWaves.len()==0,"delayed");
                F.cancelBattle(request);
                c.ok(F.gateReady(n),"preview not spent");
                n.GateUsed <- n.Epoch;
                c.ok(!F.gateReady(n) && F.hasInsider(n),"separate pass");
                local night=F.newParty(gob,F.site(gob),post,"supply","蝠骑侦察", [F.unit(gob,"bat_rider","cave_bat")]);
                local watcher=F.entity(night.ID);
                D.Court.Proof="头目";D.Court.Invited=true;
                ::World.Assets.addBusinessReputation(2200);
                F.signPact();D.Court.Trust=90;D.Court.Faction="bat";
                c.ok(F.batScouts().len()>=1,"bat observer");
                local enemy=F.newParty(n,post,F.site(gob),"supply","暗道运粮",F.makeFoot(n,5));
                local p=F.entity(enemy.ID);
                p.setPos(watcher.getPos());
                c.eq(F.aerialSource(p,[watcher],false,0),"夜蝠派","witness");
                p.setPos(post.getPos());
                c.eq(F.aerialSource(p,[watcher],false,0),"","last sight only");
                p.setPos(F.site(F.hubs("south")[0]).getPos());
                c.eq(F.aerialSource(p,[],true,::World.getMapSize().Y*3/10),"葬鹰远征坛","southern");
                F.endParty(enemy);F.endParty(night);
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
