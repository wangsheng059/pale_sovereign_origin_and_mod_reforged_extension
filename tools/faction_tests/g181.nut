// Exercise the native duel panel, including the no-contender and cooldown states.
local mod=::Hooks.register("z_tmp_cavalry_test_g181","1.0.0","Northern duel UI");
mod.hook("scripts/states/world_state",function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu",">mod_reforged",">mod_pale_sovereign",">mod_conquest",">mod_stronghold"],function()
{
    ::Hooks.registerJS("ui/mods/z_tmp_cavalry_fast_ui.js");
    ::include("cavalry_tests/common");
    local T=::CavTest,N=::NorthMod,F=::PaleSovereign.FH;
    T.registerGroup(mod,"g181",{
        Title="Duel details",Kind="world",Scenario="scenario.early_access",Seed="CAVTESTG15",Affixes=false,
        OnWorld=function(world,done)
        {
            local c=T.newChecker(), s=F.site(F.getHub("barbarian")), n=N.Screens.DuelCircleScreen;
            F.frontierState().NorthRelation=85;
            F.syncNorth();
            world.setPause(true);
            local point=F.departure(s);
            world.getPlayer().setPos(point==null?s.getPos():point.Pos);
            local next=null, total=0, rows=["champion","empty","cooldown"];
            local function finish()
            {
                c.eq(total,rows.len(),"duel states");
                T.finishCase(1810,"test_181_duel_pages",c);
                done();
            }
            next=function(i)
            {
                try
                {
                    if (i==rows.len()) {finish();return;}
                    local circle=N.duelCircle(s);
                    circle.m.Champion=i==0?N.Const.DuelChampions[3]:null;
                    circle.m.ChampionName=i==0?"冰河碎盾者 · 哈尔瓦尔":null;
                    if (i==2) circle.setCooldown(5);
                    local data=circle.prepareScreenData();
                    c.eq(data.Opponent!=null,i==0,"opponent visibility");
                    c.eq(data.Bros.len()>0,i==0,"available brothers");
                    c.ok(data.Text!="","description");
                    n.setDuelingCircle(circle);
                    n.show(data);
                    ++total;
                    ::Time.scheduleEvent(::TimeUnit.Real,1450,function(_)
                    {
                        T.logPair("screen_capture",{page=rows[i]});
                        ::Time.scheduleEvent(::TimeUnit.Real,2000,function(_)
                        {
                            n.onLeaveButtonPressed();
                            if (i==0)
                            {
                                local level=circle.m.Level;
                                circle.championDefeated();
                                circle.championDefeated();
                                c.eq(circle.m.Level,level+4,"reward once");
                                c.ok(!circle.isDuelAvailable() && !s.getFlags().getAsInt("NEM_duel_champion"),"no stale opponent");
                            }
                            ::Time.scheduleEvent(::TimeUnit.Real,850,next,i+1);
                        },null);
                    },null);
                }
                catch (e) {c.ok(false,"duel page "+i+" "+e);finish();}
            };
            ::Time.scheduleEvent(::TimeUnit.Real,1800,next,0);
        }
    });
},::Hooks.QueueBucket.VeryLate);
