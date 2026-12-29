// Capture the actual world overlay, including a long warning with a four-digit day.
local mod=::Hooks.register("z_tmp_cavalry_test_g179","1.0.0","World dispatch notices");
mod.hook("scripts/states/world_state",function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu",">mod_reforged",">mod_pale_sovereign",">mod_conquest",">mod_stronghold"],function()
{
    ::Hooks.registerJS("ui/mods/z_tmp_cavalry_fast_ui.js");
    ::include("cavalry_tests/common");
    local T=::CavTest,F=::PaleSovereign.FH;
    T.registerGroup(mod,"g179",{
        Title="Long and short notices",Kind="world",Scenario="scenario.early_access",Seed="CAVTESTG15",Affixes=false,
        OnWorld=function(world,done)
        {
            local c=T.newChecker();
            local rows=[
                ["expedition","巴托兰家族主堡已集结远征军，预计第 129 天出发，目标为赤疤颅骨营附近。"],
                ["long","北方诸侯联合军驻白石河谷西部山口主堡已集结远征军，预计第 1289 天出发，目标为腐鳞毒沼大寨以南的双足飞龙峭壁巢附近。"],
                ["short","追踪目标已经离场。"]
            ];
            local show=null;
            show=function(i)
            {
                if (i==rows.len())
                {
                    T.finishCase(1790,"test_179_world_notices",c);
                    done();
                    return;
                }
                local row=rows[i];
                c.ok(F.uiPush("factionToast",row[1]),"UI handle "+row[0]);
                ::Time.scheduleEvent(::TimeUnit.Real,900,function(_)
                {
                    T.logPair("screen_capture",{page=row[0]});
                    ::Time.scheduleEvent(::TimeUnit.Real,2500,show,i+1);
                },null);
            };
            ::Time.scheduleEvent(::TimeUnit.Real,1750,show,0);
        }
    });
},::Hooks.QueueBucket.VeryLate);
