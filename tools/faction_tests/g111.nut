local mod = ::Hooks.register("z_tmp_cavalry_test_g111", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.hook("scripts/states/tactical_state",function(q)
{
    q.tactical_combat_result_screen_onLeavePressed = @(__original) function()
    {
        local ts=this;
        ::Time.scheduleEvent(::TimeUnit.Real,1800,function(_){ __original.call(ts); },null);
    };
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g111",{
        Title="Faction world 111", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local hc=::HumanSlaveCapture, roster=::World.getPlayerRoster(), chief=S.chief(),orig=hc.getCfg;
            local enemy=::Const.Faction.Enemy, N=::BGP.Necro;
            local profiles=[
                ["south","eagle","desert_eagle",false], ["south","eagle","golden_eagle",true],
                ["north","scout","pegasus",false],["north","scout","royal_pegasus",true],
                ["north","pegasus","royal_pegasus",false],["north","pegasus","royal_pegasus",true],
                ["north","gryphon","royal_gryphon",false],["north","gryphon","royal_gryphon",true]
            ];
            S.set("IntroPending",0);
            world.setPause(true);
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- enemy;
            dummy.Variant <- 0;
            T.CombatLockEnd=true;
            T.startFlatCombat(world,"RecruitFlight",[dummy],function(ts)
            {
                local ar=T.prepareFlatArena(14,9), x=ar.X+2, y=ar.Y+2;
                T.placeAt(chief,x,y);
                hc.getCfg=function(key,val) { return key=="NetCaptureChance"?100:key=="CaptureChance"?0:orig.call(this,key,val); };
                T.caseRun(1111,"test_1111_capture_roster",function(c)
                {
                    foreach(i,row in profiles)
                    {
                        local h=F.hubs(row[0])[0], t=F.troop(h,F.unit(h,row[1],row[2],row[3]),enemy);
                        local victim=T.spawnUnit(t.Script,enemy,x+2+i,y+2,false);
                        ::Tactical.Entities.setupEntity(victim,t);
                        local script=S.scriptBase(::IO.scriptFilenameByHash(victim.ClassNameHash));
                        local mp=M.getState(victim), mount=mp!=null?mp.Record.Mount:"none";
                        local can=hc.isCapturable(victim,chief), bg=hc.resolveBackground(victim);
                        c.ok(can,"capture "+script);
                        victim.getSkills().add(::new("scripts/skills/effects/net_effect"));
                        local id=victim.getID(), champion=victim.m.IsMiniboss;
                        victim.kill(chief,null,::Const.FatalityType.None,true);
                        local found=false;
                        foreach(entry in hc.Pending) if (entry.ActorID==id)
                        {
                            entry.Brushes["_qa_unit"] <- ""+i;
                            found=true;
                            c.eq(entry.Background,bg,"frozen identity "+script);
                        }
                        c.ok(found,"pending "+script);
                        T.logPair("captured",{idx=i,role=row[1],script=script,mount=mount,champ=champion?1:0,bg=bg,can=can?1:0});
                    }
                    c.eq(hc.Pending.len(),profiles.len(),"all pending");
                });
                T.finishCombatAndContinue(ts);
            },function()
            {
                hc.getCfg=orig;
                ::Time.scheduleEvent(::TimeUnit.Real,450,function(_){
                    T.caseRun(1112,"test_1112_real_living_recruits",function(c)
                    {
                        local count=0,box=hc.getStashCaptives();
                        foreach(it in box)
                        {
                            if (!("_qa_unit" in it.m.HSC_Brushes)) continue;
                            local i=it.m.HSC_Brushes["_qa_unit"].tointeger(), prior={}, path=it.m.HSC_Background;
                            foreach(bro in roster.getAll()) prior[bro.getID()] <- true;
                            local result=S.CaptureCamp.place(it.getInstanceID(),"recruit");
                            c.ok(result.ok,"admit "+i+" "+result.msg);
                            local b=null;
                            foreach(bro in roster.getAll()) if (!(bro.getID() in prior)) b=bro;
                            if (b==null) continue;
                            local tree=b.getPerkTree(), bg=b.getBackground();
                            c.eq(hc.getBackgroundPath(bg),path,"matched "+i);
                            c.ok(tree!=null && tree.getPerkGroups().len()>0 && tree.getPerks().len()>20 && tree.toTemplate().len()>0,"built "+i);
                            local keys="";
                            foreach (k in tree.getPerkGroups()) keys+=(keys==""?"":",")+k;
                            local name=::String.replace(bg.getName()," ",""), tier=tree.toTemplate(), filled=0;
                            foreach(r in tier) if (r.len()>0) ++filled;
                            c.ok(filled>=6 && b.m.PerkPoints>0,"tiers and points "+i);
                            T.logPair("living_tree",{idx=i,role=profiles[i][1],bg=bg.getID(),name=name,groups=tree.getPerkGroups().len(),perks=tree.getPerks().len(),rows=filled,points=b.m.PerkPoints,horse=tree.hasPerkGroup(M.PerkGroupID)?1:0,champ=hc.isChampionBro(b)?1:0,mounted=M.getBoundRecord(b)==null?0:1,keys=keys});
                            ++count;
                        }
                        c.eq(count,profiles.len(),"all recruited");
                    });
                    done();
                },null);
            });

        }
    });
}, ::Hooks.QueueBucket.VeryLate);
