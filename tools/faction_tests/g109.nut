local mod = ::Hooks.register("z_tmp_cavalry_test_g109", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::Hooks.registerJS("ui/mods/z_tmp_cavalry_fast_ui.js");
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g109",{
        Title="Faction world 109", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local c=T.newChecker(), w=::World.Assets, U=M.UI, A=M.Traits;
            S.set("IntroPending",0);
            world.setPause(true);
            w.addMoney(30000);
            local town=F.site(F.hubs("north")[0]);
            world.getPlayer().setPos(town.getPos());
            local r=M.newRecord("warhorse",{Traits="horse_spear_shy,living_nimble",Victories=9});
            local money=w.getMoney();
            w.getStash().add(M.makeMountItem(r));
            local function finish(_)
            {
                local after=A.owned(r.UID).Record;
                c.ok(after.Trained && after.Traits=="living_nimble","executed via detail");
                c.eq(after.Victories,9,"history");
                c.eq(after.GivenName,"追风","rename via UI");
                c.eq(w.getMoney(),money-300*M.Mounts.warhorse.Tier,"paid once");
                if (S.inLedger()) S.closeLedger();
                T.finishCase(1091,"test_1091_detail_ui",c);
                done();
            }
            ::Time.scheduleEvent(::TimeUnit.Real,1750,function(_)
            {
                c.ok(S.openEvent("camp",true),"open");
                ::Time.scheduleEvent(::TimeUnit.Real,1100,function(_)
                {
                    c.ok(S.ledgerGo("x_mounts_prep",0,""),"mount page");
                    ::Time.scheduleEvent(::TimeUnit.Real,1750,function(_)
                    {
                        T.logPair("screen_capture",{page="traits"});
                        ::Time.scheduleEvent(::TimeUnit.Real,5900,function(_)
                        {
                            T.logPair("screen_capture",{page="trained"});
                            ::Time.scheduleEvent(::TimeUnit.Real,1750,finish,null);
                        },null);
                    },null);
                },null);
            },null);

        }
    });
}, ::Hooks.QueueBucket.VeryLate);
