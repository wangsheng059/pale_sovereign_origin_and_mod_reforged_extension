local mod = ::Hooks.register("z_tmp_cavalry_test_g104", "1.0.0", "Faction live map");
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
    T.registerGroup(mod,"g104",{
        Title="Faction world 104", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local screen=::MSU.SettingsScreen, checker=T.newChecker();
            local steps=["audit","stats","tips","keys","colors","roster"], pos=0, advance=null;
            local function finish(msg)
            {
                if(msg!="") checker.ok(false,msg);
                T.finishCase(1041,"test_1041_settings",checker);
                done();
            }
            screen.zhChecked <- function(row)
            {
                if (pos>=steps.len()) return;
                checker.eq(row.id,steps[pos],"page");
                checker.eq(row.err,"",row.id+" localized controls "+row.err);
                if (row.id!="audit") T.logPair("screen_capture",{page=row.id});
                else T.logPair("settings_audit",{pages=row.pages,options=row.total,enums=row.enums});
                pos++;
                ::Time.scheduleEvent(::TimeUnit.Real,2000,advance,null);
            };
            advance=function(_)
            {
                try
                {
                    if (pos==steps.len()) { finish(""); return; }
                    screen.m.JSHandle.asyncCall("zhInspect",steps[pos]);
                }
                catch(e){ finish("ui "+e); }
            };
            ::Time.scheduleEvent(::TimeUnit.Real,1650,function(_){
                screen.show(null);
                ::Time.scheduleEvent(::TimeUnit.Real,1300,advance,null);
            },null);

        }
    });
}, ::Hooks.QueueBucket.VeryLate);
