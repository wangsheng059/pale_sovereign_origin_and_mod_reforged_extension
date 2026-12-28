local mod = ::Hooks.register("z_tmp_cavalry_test_g89", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g89",{
        Title="Faction world 89", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local court=F.getHub("court"), holy=F.getHub("holy"), w=::World.Assets, squad=F.site(court), D=F.D;
            D.Day=163;
            foreach (mask,size in [42,37,36,31,34,29,28,23])
            T.caseRun(890+mask,"test_"+(890+mask)+"_partial",function(c)
            {
                foreach (a in court.Children) a.Active=(mask&(1<<a.Index))==0;
                local us=F.battleList(court), old=[];
                foreach (u in us) old.push(clone u);
                c.eq(us.len(),size,"before");
                local b=F.battleSession(F.next("withdraw"),court,"location",squad.getFaction()), rows=[];
                foreach(u in us) rows.push(F.troop(court,u,b.Team,squad));
                F.prepareWaves(court,b,rows,16,0,0);
                local lost=us[0],hurt=us[1];
                foreach(i,u in us)
                    if (i<5) b.Outcomes[u.UID] <- {Source=court.UID,Role=u.Role,Boss=u.Boss,Mount=u.Mount,Dead=i==0,
                        HP=i==1?481:1000,Durability=i==1?387:1000,Head=908,Body=760,ArmorHP=513,WoundedWing=false};
                b.Started=true;b.Disengaged=true;b.Completed=true;
                F.Active=b;
                local report=F.endDirect(false);
                c.ok(!report.Valid && report.Outcome=="retreat","retreat");
                c.eq(report.Dead.len(),1,"actual dead");
                c.eq(report.Absent.len(),size-5,"absent");
                c.eq(F.battleList(court).len(),size-1,"no resurrection on re-entry");
                c.eq(hurt.HP,481,"health");
                c.eq(hurt.Durability,387,"mount health");
                c.ok(!lost.Alive && !court.Frozen && !("FirstMount.goblin_king_boss" in D.Rewards),"no capture");
                c.eq(squad.getTroops().len(),size-1,"published");
                local newBattle=F.battleSession(F.next("resume"),court,"location",squad.getFaction());
                F.prepareWaves(court,newBattle,squad.getTroops(),16,0,0);
                c.ok(!(lost.UID in newBattle.Enlisted) && hurt.UID in newBattle.Enlisted,"same roster");
                F.closeBats(newBattle);
                foreach (i,u in us) foreach (k,v in old[i]) u[k] <- v;
                court.FirstKills.clear();
                foreach (a in court.Children) a.Active=true;
                F.refreshLocation(court);
            });
            T.caseRun(898,"test_898_workshops",function(c)
            {
                local cash=w.getMoney(), claim={Valid=true, Outcome="victory", SourceEpoch=court.Epoch, BattleUID="court.qa"};
                w.addMoney(24000);
                S.changeReserve(50);
                S.pendingItem("misc/pale_jade_item",3);
                c.ok(F.onLocationVictory(court,claim) && F.decideCourt(true,claim.BattleUID),"court transfer");
                local tally=0, worlds=::World.getTime().Days;
                foreach (entry in [["north","border_keep",["death_forge","sky_altar"]],["south","gilded_necropolis",["eagle_altar","salt_works"]],["court","goblin_necropolis",["bat","spider","wolf"]]])
                {
                    foreach(i,special in entry[2])
                    {
                        local h=F.hubs(entry[0])[entry[0]=="court"?0:i], city=F.site(h), flags=city.getFlags();
                        if (entry[0]!="court")
                        {
                            C.capture(city);
                            flags.set("PaleConquestPending",true);
                            c.ok(S.conquestChoose(city,2,entry[1])!=null,"captured");
                        }
                        S.changeReserve(42);
                        local before=S.get("Reserve");
                        c.ok(F.setUpgrade(city,special),"choice "+special);
                        c.ok(!F.setUpgrade(city,special),"idempotent");
                        c.eq(S.get("Reserve"),before-(entry[0]=="court" && i>0?20:0),"change price");
                        local def=F.Upgrades[special],today=worlds;
                        foreach (round in [0,1])
                        {
                            today+=def[1];
                            c.ok(!F.workshopOutput(city,special,today-1),"early");
                            local goods=def[2+round%(def.len()-2)], prior={};
                            foreach (g in goods)
                            {
                                local item=::new("scripts/items/"+g[0]);
                                prior[g[0]] <- [item.getID(),S.countItems(item.getID())];
                                c.ok(S.rewardPaths().find(g[0])!=null,"delivery "+g[0]);
                            }
                            c.ok(F.workshopOutput(city,special,today),"produce");
                            c.ok(!F.workshopOutput(city,special,today),"no duplicate");
                            foreach(g in goods)
                            {
                                local t=prior[g[0]];
                                c.eq(S.countItems(t[0])-t[1],g[1],"delivered "+g[0]);
                            }
                        }
                        local followers=0;
                        foreach (r in D.Retinue)
                            if (r.Source==h.UID && r.Kind==special && r.Mode=="local" && F.entity(r.ID)!=null) ++followers;
                        c.eq(followers,1,"one patrol "+special);
                        ++tally;
                    }
                }
                c.eq(tally,7,"all capital upgrades");
                T.logPair("capital_forges",{branches=tally,days=2,patrols=D.Retinue.len()});
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
