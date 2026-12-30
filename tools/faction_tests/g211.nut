// One soulbound per class, real furnace times and corrected wording. Never save the campaign.
local mod = ::Hooks.register("z_tmp_cavalry_test_g211", "1.0.0", "Soulbound limit and wording");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_local_rules", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T=::CavTest, S=::PaleSovereign, F=S.FH, M=S.Mounts, E=::Elemental;
    T.registerGroup(mod,"g211",{
        Title="Soulbound limit and wording",Kind="world",Scenario="scenario.pale_sovereign",Seed="CAVTESTG15",Affixes=true,
        OnWorld=function(world,done)
        {
            local stash=::World.Assets.getStash(), roster=::World.getPlayerRoster();
            world.setPause(true);S.set("IntroPending",0);
            S.set("Oath",S.Oath.Scourge);S.set("Ascended",0);
            ::World.Assets.m.BrothersMax=24;
            local give=function(n) { for (local i=0;i<n;++i) stash.add(::new("scripts/items/misc/pale_chain_item")); };
            local rec=@(cls,name) { Class=cls,Name=name,Stats=[70,80,110,60,65,10,5,36],Legacy="",LegacyName="",Items=[] };
            local count=function(cls) { local n=0; foreach (b in roster.getAll()) if (b.getFlags().get("PaleSoulbound")==cls) ++n; return n; };
            local screen=@() { Text="",Options=[] };
            T.caseRun(2110,"one_per_class",function(c)
            {
                give(8);
                S.saveSoulboundPending([rec("hex","甲"),rec("hex","乙"),rec("legion","丙")]);
                S.recruitSoulbound(0);
                c.eq(count("hex"),1,"first hex");
                local chains=S.countItems("misc.pale_chain"), text=S.recruitSoulbound(0);
                c.ok(count("hex")==1 && S.countItems("misc.pale_chain")==chains && S.soulboundPending().len()==2,"second hex waits, chain kept");
                c.ok(text.find("每类限收编 1 名")!=null,"reason "+text);
                S.soulboundPanel(screen());
                local rows=S.CraftPage.rows;
                c.ok(rows[0].off.find("同类名额")!=null && rows[1].off=="","row state "+rows[0].off+" / "+rows[1].off);
                S.recruitSoulbound(1);
                c.ok(count("legion")==1 && S.countItems("misc.pale_chain")==chains-1,"another class is free");
                foreach (key in S.SoulboundOrder) c.eq(S.soulboundFull(key),key=="hex" || key=="legion","seat "+key);
            });
            T.caseRun(2111,"recall_respects_limit",function(c)
            {
                local old=null; foreach (b in roster.getAll()) if (b.getFlags().get("PaleSoulbound")=="hex") old=b;
                S.savePendingList("Recall",[S.snapshotBro(old)]);
                S.changeReserve(30);
                c.eq(S.recallClass(S.pendingList("Recall")[0]),"hex","class in snapshot");
                S.recallPanel(null,screen());
                c.ok(S.CraftPage.rows[0].off.find("同类名额")!=null,"blocked "+S.CraftPage.rows[0].off);
                roster.remove(old);
                local menu=screen();S.recallPanel(null,menu);
                c.eq(S.CraftPage.rows[0].off,"","free seat");
                local fake={m={Message=""}};menu.Options[S.CraftPage.rows[0].opt].getResult(fake);
                c.ok(fake.m.Message.find("锁链收紧")!=null,"message "+fake.m.Message);
                c.eq(count("hex"),1,"recalled");
                S.savePendingList("Recall",[]);
            });
            T.caseRun(2112,"ascension_lifts_limit",function(c)
            {
                S.set("Ascended",1);
                S.saveSoulboundPending([rec("hex","乙"),rec("hex","丁")]);
                S.recruitSoulbound(0);S.recruitSoulbound(0);
                c.eq(count("hex"),3,"no cap");
                S.soulboundPanel(screen());
                c.ok(S.CraftPage.note.find("限 1 名")==null,"rule hidden after ascension");
                S.set("Ascended",0);
                c.eq(count("hex"),3,"existing duplicates stay");
                c.ok(S.soulboundFull("hex"),"new ones blocked");
            });
            T.caseRun(2116,"chain_ai_checks_the_live_roster",function(c)
            {
                // Exercise the registered score, not a copy of its formula. Only the target
                // and the battle-only legality checks are controlled in this world probe.
                local action=::BGP.Autopilot.Actions["actives.pale_soul_chain"];
                local enabled=true, cls="hex", elite=false, available=true, legal=true;
                local conf=::Autopilot.conf, canMark=S.canMarkSoul, canTarget=S.canMarkEnemy, classify=S.chainClass;
                local t={getEntity=@() {getSkills=@() {hasSkill=@(id) elite && id=="racial.champion"}}};
                local skill=S.chief().getSkills().getSkillByID("actives.pale_soul_chain");
                local score=@() action.Score(null,skill,t);
                local error=null;
                try
                {
                    ::Autopilot.conf=function(k){return k=="paleAutoChain"?enabled:conf.call(::Autopilot,k);};
                    S.canMarkSoul=@() available;
                    S.canMarkEnemy=@(target) legal;
                    S.chainClass=@(target) cls;
                    c.eq(score(),0,"full class");
                    cls="blood";c.ok(score()>0,"open class");
                    local normal=score();elite=true;c.ok(score()>normal,"champion priority");
                    cls="hex";c.eq(score(),0,"full despite champion");
                    S.set("Ascended",1);c.ok(score()>0,"ascended");
                    S.set("Ascended",0);S.set("Oath",S.Oath.Champion);c.ok(score()>0,"champion oath");
                    S.set("Oath",S.Oath.Scourge);cls="blood";
                    enabled=false;c.eq(score(),0,"disabled");enabled=true;
                    available=false;c.eq(score(),0,"already marked");available=true;
                    legal=false;c.eq(score(),0,"invalid target");
                }
                catch (e) { error=e; }
                ::Autopilot.conf=conf;S.canMarkSoul=canMark;S.canMarkEnemy=canTarget;S.chainClass=classify;
                S.set("Ascended",0);S.set("Oath",S.Oath.Scourge);
                if (error!=null) throw error;
            });
            T.caseRun(2113,"chain_tooltip_with_affixes",function(c)
            {
                local it=::new("scripts/items/misc/pale_chain_item"), all=it.getDescription();
                foreach (row in it.getTooltip()) if ("text" in row) all+=row.text;
                c.ok(all.find("每类限 1 名")!=null,"item");
                local skill=S.chief().getSkills().getSkillByID("actives.pale_soul_chain"), tip="";
                if (skill!=null) foreach (row in skill.getTooltip()) if ("text" in row) tip+=row.text;
                c.ok(skill!=null && tip.find("每类锁魂者每队限 1 名")!=null,"skill "+tip);
            });
            T.caseRun(2114,"furnace_times_and_counts",function(c)
            {
                local routes=[0,0,0], shown={};
                foreach (job in S.CastleJobs)
                {
                    ++routes["Route" in job?job.Route:0];
                    local raw="Hours" in job?job.Hours:0, hours=S.forgeHours(raw), text=S.forgeDays(raw);
                    c.eq(text,hours%24==0?hours/24+" 天":hours+" 小时","time "+job.Name);
                    shown[text] <- (text in shown?shown[text]:0)+1;
                }
                c.eq(S.CastleJobs.len(),33,"recipes");
                c.eq(routes[0]+routes[1],32,"champion");
                c.eq(routes[0]+routes[2],31,"scourge");
                foreach (k,v in shown) T.logPair("furnace",{time=::MSU.String.replace(k," ",""),recipes=v});
            });
            T.caseRun(2115,"names_and_fire",function(c)
            {
                local n=0;
                foreach (id,def in M.Mounts)
                {
                    local lines=def.TraitText.filter(@(_,x) x.find("易燃")==0).len(), real=id in E.MountRows?E.MountRows[id][2]:0;
                    c.eq(lines,def.Undead && real==-50?1:0,"fire line "+id+" resist "+real);
                    foreach (x in def.TraitText) if (x.find("易燃")==0) { ++n; c.eq(x,"易燃：坐骑火焰抗性 −50%","wording"); }
                }
                T.logPair("fire",{mounts=n});
                local bad=["飞骑","空骑","迫击炮","工程兵","奴隶兵","雪怪","掠袭手","冲锋手","双刀","吸血鬼","荣耀禁卫","古帝中甲","焦骨","什长 "];
                foreach (key,text in F.FacilityEffects) foreach (w in bad) c.ok(text.find(w)==null,key+" "+w);
                local names=::Const.Strings.EntityName, T0=::Const.EntityType, out={};
                foreach (k in ["SkeletonHeavy","RF_SkeletonHeavyElite","RF_SkeletonMediumElite","RF_SkeletonDecanus","SkeletonMedium","Vampire","Mortar","Engineer","Slave","UnholdFrost"])
                    if (k in T0) out[k] <- names[T0[k]];
                foreach (k in ["OrcSkyRaider","GoblinBatRider","OrcIronscarRavager","OrcBoneFlayer","OrcFeralBoarReaver"])
                    if (k in T0) out[k] <- names[T0[k]];
                T.logPair("names",out);
                foreach (row in [[20,"难缠的敌人"],[40,"值得挑战的对手"],[60,"令人畏惧的强者"],[80,"绿皮口中的屠夫"]]) c.eq(F.tribeMood(row[0]),row[1],"tier");
            });
            done();
        }
    });
},::Hooks.QueueBucket.VeryLate);
