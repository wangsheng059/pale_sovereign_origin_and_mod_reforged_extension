local mod = ::Hooks.register("z_tmp_cavalry_test_g48", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g48",{
        Title="Faction world 48", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local D=F.D,h=F.getHub("court"),w=::World.Assets,api=::World.Contracts;
            D.Day=160;
            w.addMoney(9000);
            w.addBusinessReputation(2000);
            D.Court.Proof="头目";D.Court.Invited=true;
            F.signPact();
            F.opinion("fixture","trust",[50,10]);
            T.caseRun(481,"test_481_native",function(c)
            {
                local m=w.getMoney();
                local q=F.quoteJob("C4",F.hubs("north")[0]);
                c.eq(F.wage(q),3000,"locked"); c.eq(q.Advance,600,"advance");
                c.eq(F.expeditionPayment(q,160),4200,"tail"); c.eq(F.expeditionPayment(q,40),600,"reduced");
                local j=F.acceptJob("C1",h);
                c.ok(j!=null && F.nativeJob(j)!=null,"manager");
                c.eq(api.getActiveContract().getType(),"contract.goblin_court_tame_spider_brood","id");
                c.eq(w.getMoney()-m,576,"paid");
                c.eq(F.acceptJob("G6",h),null,"single slot");
                c.eq(api.getActiveContract().getSkulls(),3,"skulls");
                local old=D.Court.Trust;
                api.removeContract(api.getActiveContract());
                c.eq(w.getMoney(),m,"payback"); c.eq(F.jobActive(),null,"released");
                c.eq(D.Court.Trust,old-8,"one cancellation");
                c.ok(!F.cancelAgreement(j.UID),"closed");
                c.ok(!F.locked(F.child(h,2).UID),"nest unlocked");
            });
            T.caseRun(482,"test_482_court",function(c)
            {
                D.Day+=1;
                local j=F.acceptJob("G6",h);
                c.ok(j!=null && F.nativeJob(j)!=null,"mandate");
                local m=w.getMoney();
                c.ok(F.closeAgreement(j,"success",100,6),"closed");
                c.eq(w.getMoney()-m,3360,"payment");
                c.ok(!F.closeAgreement(j,"success",100,6),"no double");
                c.eq(api.getActiveContract(),null,"native end");
                c.eq(F.acceptJob("G6",h),null,"delay");
            });
            T.caseRun(483,"test_483_objective",function(c)
            {
                D.Crises.Live="greenskins"; D.Crises.Since <- D.Day-11;
                F.ensureOverseer();
                local v=F.jobTarget("C2",h);
                c.ok(v!=null && v.Target!=0,"real team");
                local old=v.Target, m=w.getMoney();
                F.ensureOverseer();
                local j=F.acceptJob("C2",h,true);
                c.ok(j!=null && j.Target==old,"same squad");
                c.eq(w.getMoney()-m,1500,"bargain");
                c.ok(F.expireContracts("crisis"),"ended");
                c.eq(w.getMoney(),m,"returned");
                D.Crises.Live="undead";D.Crises.Epoch++;
                local linked=D.Locked.UndeadHub;
                D.Locked.UndeadHub=false;
                j=F.acceptJob("C9",h);
                c.ok(j!=null,"obelisk"); c.ok(F.entity(j.Target).isLocation(),"independent");
                c.ok(F.entity(j.Target).getTypeID()=="location.fh_siphon_obelisk","not legendary");
                D.Crises.Epoch++;
                c.ok(F.expireContracts(),"epoch");
                c.eq(w.getMoney(),m,"no penalty");
                D.Locked.UndeadHub=linked;
                if (linked)
                {
                    D.Day+=2;
                    F.frontCrisis(D.Crises);
                    local real=F.nextObelisk();
                    if (real==null) throw "no managed obelisk";
                    local task=F.acceptJob("C9",h);
                    c.ok(task!=null && task.Target==real.ID && F.managedObjective(D.Events[task.Link]),"real linked objective");
                    c.ok(F.expireContracts("crisis"),"linked contract closed");
                    c.eq(w.getMoney(),m,"no penalty on linked objective");
                    F.retireFront(D.Crises.Epoch);
                    D.Crises.Live="none";
                }
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
