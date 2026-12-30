// Candidate-only probes. All campaign flags and equipment are confined to disposable worlds.
local mod=::Hooks.register("z_tmp_cavalry_test_g20e","1.0.0","Frontier ledger regression");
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
    T.registerGroup(mod,"g20e",{
        Title="Ledger, dispatch and persistence boundaries",Kind="world",Affixes=false,Scenario="scenario.pale_sovereign",Seed="CAVTESTG15",
        OnWorld=function(ws,done)
        {
            T.caseRun(2005,"economy_202_days",function(c)
            {
                local D=F.D, start=D.Day, cases=0;
                local fired=0;
                F.crisisTick();
                local engineers=0, damaged=F.child(F.getHub("orc_bloodfang"),0);
                F.damageManagedFacility(damaged.UID,"raid");
                for (local n=1;n<=202;n++)
                {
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
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
