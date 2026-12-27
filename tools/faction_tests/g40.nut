local mod = ::Hooks.register("z_tmp_cavalry_test_g40", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g40",{
        Title="Faction world 40", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local D=F.D, h=F.getHub("holy"), site=F.site(h), W=::World, fac=S.getCrusaderFaction(), E=M.Enemies;
            local nInitial=0;
            foreach (g0 in D.Parties) if (g0.Source=="holy" && "Native" in g0 && g0.Kind=="patrol") ++nInitial;
            D.Day=80;
            S.set("CrusaderStage",1);
            foreach (pool,v in h.Cap) F.credit(h,pool,v-h.Balance[pool]);
            T.caseRun(401,"test_401_crusade",function(c)
            {
                c.ok(nInitial<=1,"one early patrol");
                local before=h.Balance.Zeal;
                local p=S.spawnEdictCompany(fac,F.departure(site),"受命巡防",::Const.World.Spawn.PaleCrusaderInquisition,330,10,"hunt");
                if (p==null) throw "no company";
                local id=p.getFlags().get("FH_Group"), g=D.Parties[id];
                c.eq(F.SpawnCtx,null,"exit");
                c.ok(g.Native && g.Members.len()>0 && p.getFlags().has("PaleFlightSpawnInjected"),"authorized");
                c.eq(g.Members.len(),p.getTroops().len(),"world");
                local uids={}, n=p.getTroops().len();
                foreach (t in p.getTroops()) { c.ok(t.FH_UnitUID!="" && !(t.FH_UnitUID in uids),"identity"); uids[t.FH_UnitUID] <- true; }
                c.ok(h.Balance.Zeal<before,"paid");
                local charge=h.Balance.Zeal;
                E.finalizeWorldEntity(p,{Force=true});
                c.eq(h.Balance.Zeal,charge,"no roll");
                ::Const.World.Common.addTroop(p,{Type=::Const.World.Spawn.Troops.PaleCrusaderMonk},false,0);
                E.finalizeWorldEntity(p,{Incremental=true});
                c.eq(h.Balance.Zeal,charge-2,"new member only");
                c.eq(p.getTroops().len(),n+1,"one added");
                local dup=0;
                foreach (t in p.getTroops()) if (t.FH_UnitUID in uids) ++dup;
                c.eq(dup,n,"old IDs");
                p.onBeforeCombatStarted();
                c.eq(h.Balance.Zeal,charge-2,"entry");
                c.ok(F.reconcile(h),"ledger");
                F.endParty(D.Parties[id]);
            });
            T.caseRun(402,"test_402_scope",function(c)
            {
                local a=F.spawnSource(h,"a","patrol"), b=F.spawnSource(h,"b","hunt"), prev=F.SpawnCtx;
                local nested=F.withSpawn(a,function()
                {
                    if (F.SpawnCtx!=a) return false;
                    local inner=F.withSpawn(b,function(){ return F.SpawnCtx==b; });
                    return F.SpawnCtx==a && inner;
                });
                c.ok(nested && F.SpawnCtx==prev,"nested");
                a.SourceEpoch-=1;
                c.eq(F.spawnHome(a),null,"stale");
                c.ok(!F.authorizeRecruits(a,[]),"blocked");
                local southern=F.hubs("south")[0], st=F.site(southern), fake={ getHome=function(){return st;} };
                local old=southern.Balance.EaglePool;
                southern.Balance.EaglePool=59;
                c.ok(!F.arenaAllowed(fake,"desert_hawk"),"below");
                southern.Balance.EaglePool=60;
                c.ok(F.arenaAllowed(fake,"desert_hawk"),"inclusive");
                c.eq(southern.Balance.EaglePool,60,"arena free");
                southern.Balance.EaglePool=old;
                southern.Children[1].Active=false;
                c.ok(!F.arenaAllowed(fake,"wild_gryphon") && F.arenaAllowed(fake,"noble_pegasus_scout"),"beasts only");
                southern.Children[1].Active=true;
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
