// Verify the brush actually bound to each world party, including the load-time refresh.
local mod=::Hooks.register("z_tmp_cavalry_test_g214","1.0.0","Faction world figures");
mod.hook("scripts/states/world_state",function(q)
{
    q.autosave=@(__original) function() {};
    q.saveCampaign=@(__original) function(...) {};
});
mod.queue([">mod_msu",">mod_local_rules",">mod_reforged",">mod_pale_sovereign"],function()
{
    ::include("cavalry_tests/common");
    local T=::CavTest, F=::PaleSovereign.FH;
    T.registerGroup(mod,"g214",{
        Title="Faction world figures",Kind="world",Scenario="scenario.pale_sovereign",Seed="CAVTESTG15",Affixes=false,
        OnWorld=function(world,done)
        {
            world.setPause(true);
            local figures={north="figure_noble_01",south="figure_southern_01",holy="figure_pale_crusader_01",
                court="figure_goblin_05",barbarian="figure_barbarian_01",orc_bloodfang="figure_orc_01",
                orc_mirefang="figure_orc_01",orc_skullsplitter="figure_orc_01",undead="figure_skeleton_03"};
            local function inspect(c,p,expected,label)
            {
                if (p==null || !p.hasSprite("body")) throw "missing body "+label;
                local s=p.getSprite("body"), name=s.HasBrush?s.getBrush().Name:"";
                c.ok(s.Visible && s.HasBrush,label+" visible");
                local matches=expected=="skeleton" ? name.find("figure_skeleton_")==0 || name.find("figure_rf_skeleton_")==0 :
                    expected=="orc" ? name.find("figure_orc_")==0 : expected=="goblin" ? name.find("figure_goblin_")==0 : name==expected;
                c.ok(matches,label+" got "+name+" expected "+expected);
                return name;
            }
            local function company(c,key,kind,expected,localPatrol=false)
            {
                local h=F.hubs(key)[0], home=F.site(h), members=F.makeFoot(h,3), tag=key+"_"+kind;
                if (kind=="joint") foreach (tribe in F.Tribes) if (tribe!=key) members.extend(F.makeFoot(F.getHub(tribe),2));
                if (kind=="engineers" && key=="court") members[0].Role="sapper";
                local g=F.newParty(h,home,home,kind,tag,members);
                if (g==null) throw "failed to dispatch "+tag;
                local p=F.entity(g.ID), err=null;
                try
                {
                    if (kind=="joint") {g.Contributors=clone F.Tribes;F.markCompany(g,p);}
                    if (localPatrol) {p.getFlags().set("PaleUndeadParty",true);F.markCompany(g,p);}
                    local start=inspect(c,p,expected,tag);
                    if (key=="undead" && kind=="patrol")
                    {
                        local stale=clone g;
                        stale.UID=F.next("stale");
                        F.D.Parties[stale.UID] <- stale;
                        p.getSprite("body").setBrush("figure_skeleton_01");
                        F.markCompany(stale,p);
                        F.endParty(stale);
                        inspect(c,p,"figure_skeleton_01","unrelated party untouched");
                        g.Native <- true;
                        F.markCompany(g,p);
                        inspect(c,p,"figure_skeleton_01","keep template");
                        delete g.Native;
                    }
                    p.getSprite("body").setBrush("figure_noble_01");
                    if (key=="undead" && kind=="patrol") F.rebind();
                    else F.markCompany(g,p);
                    local restored=inspect(c,F.entity(g.ID),expected,tag+"_refresh");
                    c.ok(F.goHome(g,p),tag+" return route");
                    local back=inspect(c,p,expected,tag+"_return");
                    c.ok(p.hasSprite("fh_return") && p.getSprite("fh_return").Visible,tag+" return marker");
                    T.logPair("world_figure",{home=key,kind=kind,spawn=start,refresh=restored,back=back});
                }
                catch (e) {err=e;}
                F.endParty(g);
                if (err!=null) throw err;
            }
            T.caseRun(2140,"nine_factions",function(c)
            {
                foreach (key,expected in figures) company(c,key,"patrol",expected);
            });
            T.caseRun(2141,"mixed_orders",function(c)
            {
                foreach (kind in ["raid","expedition","counter","engineers"]) company(c,"undead",kind,"skeleton");
                company(c,"court","engineers","goblin");
                company(c,"barbarian","engineers","figure_barbarian_01");
                company(c,"holy","hunt","figure_pale_crusader_03");
                company(c,"holy","purge","figure_pale_crusader_02");
                company(c,"north","supply","fh_party_arms");
                company(c,"south","supply","fh_party_gold");
                foreach (key in F.Tribes) company(c,key,"engineers","orc");
                company(c,"orc_bloodfang","joint","orc");
                foreach (key in ["north","south","court"]) company(c,key,"escort","skeleton",true);
            });
            T.caseRun(2142,"quest_figures",function(c)
            {
                local function restore(p,key,expected)
                {
                    local uid=p.getFlags().get("FH_QuestID"), d=key=="G4"?F.D:F.D.Front;
                    local field=key=="G4"?"ContractID":"Job", old=field in d?d[field]:null;
                    d[field] <- uid;
                    d.Contracts[uid] <- {UID=uid,Key=key,State="active",Link=uid,Spawned=true,Target=p.getID()};
                    p.getSprite("body").setBrush("figure_noble_01");
                    p.getFlags().set("FH_QuestID","other");
                    F.restoreQuestFigures();
                    inspect(c,p,"figure_noble_01",key+" stale ID");
                    p.getFlags().set("FH_QuestID",uid);
                    F.restoreQuestFigures();
                    inspect(c,p,expected,key+" restored");
                    delete d.Contracts[uid];
                    if (old==null) delete d[field];
                    else d[field]=old;
                }
                local h=F.getHub("court"), v=F.link("G4",h);
                v.UID=F.next("figure");
                if (!F.deployObjective(v)) throw "missing bat pack";
                local p=F.entity(v.Target);
                T.logPair("quest_figure",{key="G4",body=inspect(c,p,"figure_vampiric_bat","G4")});
                restore(p,"G4","figure_vampiric_bat");
                delete F.D.QuestTargets[v.Token];
                p.die();
                foreach (key in ["tr31","tr33"])
                {
                    local spec=F.crisisSpawnSpec(key), tile=F.questPlot(F.site(h),key);
                    local squad=F.questParty(tile,F.factionOf(spec.Types),spec.Name,spec.Rows,spec.Brush,F.next("figure"));
                    T.logPair("quest_figure",{key=key,body=inspect(c,squad,"skeleton",key)});
                    restore(squad,key,spec.Brush);
                    squad.die();
                }
            });
            done();
        }
    });
},::Hooks.QueueBucket.VeryLate);
