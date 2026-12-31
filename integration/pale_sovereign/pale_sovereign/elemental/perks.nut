local E=::Elemental;
E.Perks <- {
    empower=["元素赋能","六系元素与纯魔法伤害 +30%，魔法抗性 +12%。"],
    mastery=["元素精通","两层异常即可引爆终结。终结伤害 +35%，每次行动因引爆最多恢复 4 点疲劳。"]
};
local defs=[];
foreach (k,v in E.Perks)
    defs.push({ID="perk.elem_"+k,Script="scripts/skills/perks/perk_elem_"+k,Name=v[0],Tooltip=v[1],
        Icon="ui/perks/fh_elem_"+k+".png",IconDisabled="ui/perks/fh_elem_"+k+"_sw.png"});
::DynamicPerks.Perks.addPerks(defs);
E.enemyPerks <- function(tier,roll)
{
    if (tier=="caster") return roll<=20 ? 2 : (roll<=50 ? 1 : 0);
    if (tier=="champion") return roll<=15 ? 2 : (roll<=35 ? 1 : 0);
    return tier=="elite" && roll<=15 ? 1 : 0;
};
E.equipEnemy <- function(a)
{
    if (!this.enabled() || !this.valid(a) || a.isPlayerControlled() || a.isAlliedWithPlayer() || a.getFlags().has("FH_ElemRolled")) return;
    if (!("FHSpawnTroop" in a.m) || a.m.FHSpawnTroop==null) return;
    local flags=a.getFlags(), k=this.keyOf(a), sk=a.getSkills();
    flags.set("FH_ElemRolled",true);
    foreach (flag in ["PaleSummoned","PaleFormationSummon","PaleRaised","bgp_necro_minion","BGP_Guard","PaleNoResurrection","FH_NoCapture"])
        if (flags.has(flag)) return;
    if (flags.has("FH_Boss") || k.find("_boss")!=null || k=="fh_ascended_emperor" || k=="mod_cultist_sacrifice") return;
    local member=a.m.FHSpawnTroop;
    if ("FH_UnitUID" in member && flags.has("FH_Source"))
    {
        local u=::PaleSovereign.FH.findUnit(flags.get("FH_Source"),member.FH_UnitUID);
        if (u!=null) member=u;
    }
    local caster=["skeleton_priest","rf_draugr_shaman","orc_shaman","pale_crusader_high_priest","pale_crusader_priest",
        "orc_crimson_chanter","mod_cultist_high_priest","mod_cultist_prophet","rr_dark_prior","lich"].find(k)!=null;
    if (caster)
    {
        caster=false;
        foreach (skill in sk.m.Skills)
        {
            if (skill==null || skill.isGarbage()) continue;
            local sid=skill.getID();
            if (sid in this.Conversion || ["actives.miasma","actives.rf_ancestral_summons","actives.mod_dark_chant","actives.sacrifice_ally"].find(sid)!=null)
                { caster=true; break; }
        }
    }
    local tier="none";
    if (caster) tier="caster";
    else
    {
        local it=this.equipped(a,::Const.ItemSlot.Mainhand);
        if (it==null || this.fixedChannels(it).len()==0) tier="none";
        else if (sk.hasSkill("trait.champion") || sk.hasSkill("racial.champion") || a.m.IsMiniboss) tier="champion";
        else if (["knight","hedge_knight","swordmaster","rf_marshal","rf_knight_anointed","orc_warlord","barbarian_champion",
            "barbarian_chosen","rf_draugr_hero","rf_skeleton_legatus","rf_skeleton_centurion","pale_crusader_paladin_exemplar",
            "rr_skeleton_chief","orc_ironscar_ravager","barbarian_firstborn"].find(k)!=null) tier="elite";
    }
    if (!("FHElementRoll" in member)) member.FHElementRoll <- tier=="none"?0:this.enemyPerks(tier,::Math.rand(1,100));
    local award=member.FHElementRoll;
    if (sk.hasSkill("perk.elem_mastery")) award=2;
    flags.set("FH_ElementAward",award);
    if (award>0 && !sk.hasSkill("perk.elem_empower")) sk.add(::new("scripts/skills/perks/perk_elem_empower"));
    if (award>1 && !sk.hasSkill("perk.elem_mastery")) sk.add(::new("scripts/skills/perks/perk_elem_mastery"));
};
E.HooksMod.hook("scripts/entity/tactical/player",function(q)
{
    q.setStartValuesEx = @(__original) function(...)
    {
        local args=[this]; args.extend(vargv);
        local ret=__original.acall(args), flags=this.getFlags();
        if (!E.enabled() || flags.has("FH.AffinityRolled") || (vargv.len()>1 && !vargv[1])) return ret;
        local bg=null;
        try { bg=this.getBackground(); } catch (e) { bg=null; }
        if (bg==null || ::MSU.isNull(bg)) return ret;
        flags.set("FH.AffinityRolled",true);
        if (this.getFlags().has("undead") || bg.getID().find("background.pale_")==0) return ret;
        local roll=::Math.rand(1,100);
        if (roll<=27)
        {
            local good=roll<=12, index=::Math.rand(0,good ? 5 : 2);
            this.getSkills().add(::new("scripts/skills/traits/trait_elem_"+(good ? "affinity_" : "fear_")+E.Schools[index].tolower()));
        }
        return ret;
    };
});
E.HooksMod.hook("scripts/skills/skill_container",function(q)
{
    q.add = @(__original) function(...)
    {
        if (vargv.len()>0 && typeof vargv[0]=="table" && "ClassName" in vargv[0] && vargv[0].ClassName=="rf_dented_armor_effect" && !("FHExpiry" in vargv[0].m))
        {
            local old=this.getSkillByID("effects.rf_dented_armor");
            if (E.valid(old) && !old.isGarbage() && "FHExpiry" in old.m) old.m.FHOriginal <- true;
        }
        local args=[this];args.extend(vargv);
        return __original.acall(args);
    };
    q.onCombatStarted = @(__original) function()
    {
        E.equipEnemy(this.getActor());
        local result=__original();
        return result;
    };
});
foreach (bone in ["scripts/skills/effects/rf_bone_platings_effect","scripts/items/armor_upgrades/legendary/ph_champ_bone_plating_upgrade"])
    E.HooksMod.hook(bone,function(q)
    {
        q.onBeforeDamageReceived = @(__original) function(a,sk,h,p)
        {
            if (E.enabled())
            {
                if (!("FHHit" in h) || !h.FHHit.Physical || h.FHHit.Block || "FHWard" in h || "FHNoGuard" in h || "FHBone" in h) return;
                if (p.DamageReceivedTotalMult==0.0) return;
                local def=::Tactical.State.MV_getCurrentHitInfo();
                if (def==null) return;
                if ("FHWardReady" in h && h.FHWardReady) return;
                local result=__original(a,sk,h,p);
                if (p.DamageReceivedTotalMult==0.0) h.FHBone <- true;
                return result;
            }
            return __original(a,sk,h,p);
        };
    });
E.HooksMod.hook("scripts/skills/items/firearms_resistance_skill",function(q)
{
    q.onBeforeDamageReceived = @(__original) function(a,sk,h,p)
    {
        if (E.enabled() && "FHHit" in h && !h.FHHit.Physical) return;
        return __original(a,sk,h,p);
    };
});
