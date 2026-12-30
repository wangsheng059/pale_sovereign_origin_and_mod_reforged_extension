// Live skill tooltips and blood soulbound. Never save the campaign.
local mod = ::Hooks.register("z_tmp_cavalry_test_g200", "1.0.0", "Live skill tooltips and blood soulbound");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_local_rules", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T=::CavTest, S=::PaleSovereign, F=S.FH, M=S.Mounts, AI=M.AI;
    local N=::BGP.Necro, NP=::BGP.NecroPet, root="scripts/entity/tactical/";
    local player=::Const.Faction.Player, enemy=::Const.Faction.Enemy, pet=::Const.Faction.PlayerAnimals;
    local ids=::Const.AI.Behavior.ID, types=::Const.SkillType;
    T.registerGroup(mod,"g200",{
        Title="Nested tooltip dispatch", Kind="tactical", Scenario="scenario.pale_sovereign",
        Seed="CAVTESTG3", ArenaW=12, ArenaH=10, Affixes=false,
        OnTactical=function(ts,ar,done)
        {
            T.enableTurbo50(ts);
            T.caseRun(2000,"nested_status_and_perk_links",function(c)
            {
                local a=T.spawnUnit(root+"bgp_pet/bgp_pet_skeleton_light",pet,ar.X+4,ar.Y+4);
                local it=::new("scripts/items/accessory/wardog_item");
                it.setType(::Const.Companions.TypeList.BGP_skeleton_light);
                NP.fillFromEntity(it,a);a.setItem(it);a.applyCompanionScaling();
                T.lightArena();T.ensureVisible(a,a.getTile());
                local sc=a.getSkills(), nt=::ModMaxiTooltips.NestedTooltips, mt=::ModMaxiTooltips.Mod.Tooltips;
                S.applyLichSkills(a,null);
                foreach (kind in ["dead_command","grave_blade","bone_break","stench"])
                {
                    local sk=::new("scripts/skills/effects/pale_tier_status");sk.configure(kind);
                    if(!sc.hasSkill(sk.getID()))sc.add(sk);
                }
                foreach (kind in ["grief_echo","cold_pierce","mist_ward"])
                {
                    local sk=::new(S.SkillDir+S.TierTalents[kind].Script);sk.configure(kind);sc.add(sk);
                }
                sc.update();
                local raw=function(rows)
                {
                    if (rows==null) return "null";
                    local txt="";
                    foreach (r in rows)
                        if ("text" in r && r.text!=null && typeof r.text=="string")
                            foreach (w in ::split(r.text," \r\n\t"))txt+=w;
                    return txt.len()==0?"empty":txt;
                };
                local grid=::ModMaxiTooltips.TacticalTooltip.getTooltipEffects(a,7), linkCount=0;
                local dispatched=function(tag)
                {
                    local encoded=mt.parseString(tag), eq=encoded.find("="), stop=encoded.find("]");
                    if (eq==null || stop==null || stop<=eq)throw "broken encoded tooltip";
                    local decoded=::MSU.Class.TooltipsModAddon.decodeString(encoded.slice(eq+1,stop));
                    local dot=decoded.find(".");
                    if (dot==null)throw "missing tooltip owner";
                    local rows=::TooltipEvents.onQueryMSUTooltipData({modId=decoded.slice(0,dot),elementId=decoded.slice(dot+1),
                        contentType="msu-nested-tooltip-source",entityId=a.getID()});
                    return raw(rows);
                };
                foreach(s in sc.query(types.StatusEffect|types.PermanentInjury,false,true))
                {
                    local id=s.getID(), ex="entityId:"+a.getID(), tag=nt.getNestedSkillImage(s,ex);
                    ++linkCount;
                    local data={entityId=a.getID(),skillId=id,filename=s.ClassName};
                    local encoded=mt.parseString(tag), shown=false;
                    foreach (r in grid) if("text" in r && r.text!=null && r.text.find(encoded)!=null)shown=true;
                    local native=raw(s.__MSU_getNestedTooltipSafe()), resolved="?", legacy="?", full="?";
                    try {resolved=raw(::TooltipEvents.general_querySkillNestedTooltipData(data));} catch(err){resolved="error"+err;}
                    full=dispatched(tag);
                    local plain=dispatched(nt.getNestedSkillName(s,ex,true));
                    c.eq(full,native,id+" live image link");
                    c.eq(plain,native,id+" live text link");
                    // Normalize both sides. Reforged appends a space before weapon qualifiers.
                    local title=raw([{text=s.getName()}]);
                    c.ok(title!="empty" && full.find(title)!=null && full.len()>title.len(),id+" title and content");
                    if (id=="effects.pale_dead_command" || id=="effects.pale_dead_command_status")
                    {
                        c.ok(full.find("+3")!=null && full.find("+6%")!=null && full.find("3格")!=null,id+" correct aura");
                        c.ok(full.find("剩余2回合")==null && shown,id+" no dummy expiry");
                    }
                    try {legacy=raw(::TooltipEvents.general_querySkillNestedTooltipData({entityId=a.getID(),filename=s.ClassName}));}catch(err){legacy="error"+err;}
                    if (s.ClassName.find("pale_tier_")==0 || s.ClassName=="pale_ghost_tier_effect")
                        c.ok(legacy.find(title)!=null,id+" legacy fallback");
                    local shorten=@(x) x.len()>246?x.slice(0,246):x;
                    T.logPair(id,{icon=s.getIcon(),name=s.getName(),className=s.ClassName,direct=shorten(native),
                        query=shorten(resolved),full=shorten(full),legacy=shorten(legacy),shown=shown?1:0,
                        link=tag});
                }
                c.ok(grid.len()>0 && linkCount>=9,"effects shown");
                local retired=sc.getSkillByID("effects.pale_bone_break_status"), old=nt.getNestedSkillImage(retired,"entityId:"+a.getID());
                sc.removeByID("effects.pale_bone_break_status");sc.update();
                c.eq(dispatched(old),"null","expired link never substitutes a different effect");
                foreach (sk in sc.getAllSkillsOfType(types.Active))
                {
                    if (sk.isGarbage() || sk.isHidden())continue;
                    local activeText=dispatched(nt.getNestedSkillImage(sk,"entityId:"+a.getID(),true));
                    c.ok(activeText!="null" && activeText!="empty",sk.getID()+" active link");
                }
                it.setEntity(null);T.despawnUnit(a);
            });
            T.caseRun(2001,"soulbound_blood_melee",function(c)
            {
                foreach (key in S.SoulboundOrder)
                {
                    local a=T.spawnUnit(root+"player",player,ar.X+5,ar.Y+5);
                    a.setStartValuesEx(["pale_sb_"+key+"_background"],false);
                    a.getFlags().set("PaleSoulbound",key);
                    local sc=a.getSkills(), bg=a.getBackground();
                    c.eq(bg.getID(),"background.pale_sb_"+key,key+" background");
                    a.getBaseProperties().MeleeSkill=81;
                    sc.update();local now=a.getCurrentProperties().MeleeSkill;
                    local copy=a.getBaseProperties().getClone();
                    bg.onUpdate(copy);
                    c.eq(copy.MeleeSkill,key=="blood"?71:81,key+" isolated background");
                    sc.update();sc.update();S.ensureSoulboundSkills(a);sc.update();
                    c.eq(a.getCurrentProperties().MeleeSkill,now,key+" no accumulation");
                    c.eq(a.getBaseProperties().MeleeSkill,81,key+" base unchanged");
                    if(key=="blood")
                    {
                        c.ok(sc.hasSkill("actives.darkflight"),"blood keeps flight");
                        c.eq(S.bloodMeleeSkill(81),71,"recruit preview");
                        c.eq(S.bloodMeleeSkill(6),1,"positive skill lower bound");
                    }
                    T.logPair("soulbound_"+key,{stored=81,after=copy.MeleeSkill,current=now});
                    T.despawnUnit(a);
                }
            });
            done();
        }
    });
},::Hooks.QueueBucket.VeryLate);
