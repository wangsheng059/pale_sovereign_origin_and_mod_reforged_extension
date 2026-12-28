local mod = ::Hooks.register("z_tmp_cavalry_test_g125", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g125",{
        Title="Faction world 125", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local G=S.EventGrowth, oldDay=G.day, oldRoll=G.roll, day=80;
            S.set("IntroPending",0);
            world.setPause(true);
            G.day=function(){return day;};
            G.roll=function(chance){return true;};
            local function unit()
            {
                local a=S.createUndead("zombie",null,false), skills=a.getSkills();
                foreach (sk in skills.query(::Const.SkillType.Trait))
                    if (sk.getID().find("trait.pale_")==0 || G.baseTraits.find(sk.getID())!=null) skills.removeByID(sk.getID());
                skills.collectGarbage(); skills.update();
                return a;
            }
            local function fixture(a,id)
            {
                local ev=::new("scripts/events/events/pale_zombie_rain_bloat_event");
                ev.m.ID="event.pale_"+id;
                ev.m.Target=a;
                ev.m.Effects=[];
                return ev;
            }
            local function reward(a,id,key,amount)
            {
                local ev=fixture(a,id);
                G.resolve(ev,function(e){S.uevtStat(e,a,key,amount);});
                return ev;
            }
            T.caseRun(1251,"test_1251_caps",function(c){
                local a=unit(),orig=a.getBaseProperties(),hp=orig.Hitpoints,ms=orig.MeleeSkill;
                local ev=reward(a,"first","MeleeSkill",5);
                c.eq(orig.MeleeSkill,ms+1,"max one");
                c.eq(G.points(a),2,"cost");
                c.eq(S.uevtCount(a,"first"),1,"once");
                day+=14;
                local no=reward(a,"too_soon","Hitpoints",5);
                c.eq(orig.Hitpoints,hp,"no day14");
                c.eq(no.m.Effects.len(),1,"one fallback");
                c.ok(no.m.Effects[0].text.find("180")!=null,"xp");
                ++day;
                reward(a,"first","Hitpoints",5);
                c.eq(orig.Hitpoints,hp,"same story day15");
                reward(a,"second","Hitpoints",5);
                c.eq(orig.Hitpoints,hp+3,"day15");
                c.eq(G.points(a),5,"soft cost");
                day+=15;
                reward(a,"overflow","MeleeSkill",3);
                c.eq(G.points(a),5,"no partial spend");
                local e=fixture(a,"third");
                G.resolve(e,function(ev){
                    S.uevtStat(ev,a,"Hitpoints",1);
                    S.uevtStat(ev,a,"MeleeDefense",2);
                });
                c.eq(G.points(a),6,"hard cap");
                c.eq(e.m.Effects.len(),1,"no pileup");
                day+=25;
                local full=reward(a,"full","Hitpoints",2);
                c.eq(orig.Hitpoints,hp+4,"full");
                c.ok(full.m.Effects[0].text.find("180")!=null,"full xp");
                local snap=S.snapshotBro(a), revived=S.rebuildUndead(snap);
                c.ok(revived!=null && G.points(revived)==6,"recall budget");
                c.eq(S.uevtCount(revived,"first"),2,"recall participation");
                c.eq(revived.getFlags().getAsInt("PaleEvt.LastGrowDay"),day-25,"recall cooldown");
            });
            T.caseRun(1252,"test_1252_traits",function(c){
                local a=unit(),ev=fixture(a,"cure"),skills=a.getSkills();
                c.eq(S.uevtPositiveTraitCount(a),0,"clean");
                foreach(key in ["gem_eyes","former_comrade","soul_scar"]) skills.add(::new(S.uevtTraitScript(key)));
                c.eq(S.uevtPositiveTraitCount(a),0,"specials");
                foreach (key in ["salted","gnawing","zombie_bulwark_mass"])
                {
                    local e=fixture(a,key);
                    G.resolve(e,function(v){
                        c.ok(S.uevtGiveTrait(v,a,key,35),"first "+key);
                        c.ok(!S.uevtGiveTrait(v,a,"grudge",40),"no second");
                        S.uevtStat(v,a,"Hitpoints",1);
                    });
                    c.eq(e.m.Effects.len(),1,"one result");
                    c.eq(S.uevtCount(a,key),1,"one mark");
                    day+=15;
                }
                c.eq(S.uevtPositiveTraitCount(a),3,"three");
                c.eq(G.points(a),0,"no points");
                local e=fixture(a,"full");
                G.resolve(e,function(v){c.ok(!S.uevtGiveTrait(v,a,"grudge"),"no fourth");});
                c.ok(e.m.Effects[0].text.find("180")!=null,"fallback");
                skills.add(::new(S.uevtTraitScript("zombie_holy_dread")));
                a.getFlags().set("PaleEvt.LastGrowDay",day);
                local score=S.uevtWeight(ev,[a],8,["trait.pale_zombie_holy_dread"],2.5);
                c.approx(score,6.5,0.01,"negative");
                c.ok(S.uevtCleanseOrTeach(ev,a,["zombie_holy_dread"],["grudge"],35),"cleanse through cap and cooldown");
                c.ok(!skills.hasSkill("trait.pale_zombie_holy_dread"),"removed");
                c.approx(S.uevtWeight(ev,[a],8,["trait.pale_gnawing"],2.2),5,0.01,"no positive boost");
                a.getFlags().set("PaleEvt.StatPts",6);
                c.approx(S.uevtWeight(ev,[a],8,["trait.pale_gnawing"],2.2),2.5,0.01,"full");
            });
            T.caseRun(1253,"test_1253_story",function(c){
                local a=unit(),ev=fixture(a,"zombie_rain_bloat");
                S.set("Reserve",30);
                ::World.Assets.setMoney(5000);
                local scr=ev.m.Screens[0];
                scr.start(ev);
                c.eq(scr.Options[0].getResult(ev),"B","apply");
                c.eq(S.uevtCount(a,"zombie_rain_bloat"),1,"participation");
                c.eq(S.uevtPositiveTraitCount(a),1,"learn");
                day+=30;
                scr.start(ev);
                c.eq(scr.Options[0].getResult(ev),"B","replay");
                c.eq(S.uevtCount(a,"zombie_rain_bloat"),2,"second");
                c.eq(S.uevtPositiveTraitCount(a),1,"no repeat");
            });
            G.day=oldDay;G.roll=oldRoll;
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
