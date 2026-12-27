local mod = ::Hooks.register("z_tmp_cavalry_test_g43", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g43",{
        Title="Faction world 43", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local W=::World, D=F.D, h=F.getHub("court");
            T.caseRun(431,"test_431_registry",function(c)
            {
                local writes=D.Serial;
                c.eq(F.Stories.len(),22,"stories");
                c.eq(F.JobTypes.len(),15,"contracts");
                foreach(k,s in F.Stories)
                {
                    local event=W.Events.getEvent(F.frEventID(k));
                    c.ok(event!=null && event.m.FH_Key==k,"registered "+k);
                    c.ok(s.Body.len()>200 && s.Options.len()>=2,"text");
                    c.eq(event.m.IsSpecial,k.slice(0,1)=="C","poll");
                    if (k.slice(0,1)=="E") event.onUpdateScore();
                }
                c.eq(D.Serial,writes,"score read only");
                foreach(k,s in F.JobTypes)
                {
                    local job=::new("scripts/contracts/contracts/"+s.Script+"_contract");
                    c.eq(job.getType(),"contract."+s.Script,"factory");
                    c.eq(job.getName(),s.Name,"title");
                }
                c.ok(W.Events.getEvent("event.fr_crusader_boss_escape")!=null && W.Events.getEvent("event.fr_goblin_court_fallen")!=null,"post");
            });
            T.caseRun(432,"test_432_world_markers",function(c)
            {
                foreach (site in F.hubs())
                {
                    local s=F.site(site);
                    c.ok(s.hasSprite("fh_crest") && s.getSprite("fh_crest").Visible,"badge");
                    c.eq(s.getSprite("fh_crest").getBrush().Name,"fh_mark_capital_"+site.Kind,"identity");
                    foreach (a in site.Children)
                        c.eq(F.entity(a.ID).getSprite("body").getBrush().Name,"fh_"+site.Kind+"_"+a.Index,"intact");
                }
                foreach (key in ["nest","arms","gold","levy","engineers","captured","tide","north","south","joint","grandmaster","witch_master"])
                    c.ok(::doesBrushExist("fh_party_"+key),"group "+key);
                foreach (k in ["net","bats","swarm","mist"]) for(local i=1;i<=3;++i)
                    c.ok(::doesBrushExist("fh_fx_"+k+i),"effect");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
