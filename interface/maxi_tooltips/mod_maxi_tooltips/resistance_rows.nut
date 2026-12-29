// No attack simulation here. Selection decorates the defensive values but never changes them.
local T=::ModMaxiTooltips;
if (!("TacticalTooltip" in T)) T.TacticalTooltip <- {};
T.TacticalTooltip.signed <- function(v)
{
    return (v>0 ? "+" : (v<0 ? "−" : "")) + ::Math.abs(v) + "%";
};
T.TacticalTooltip.resistanceTooltip <- function(entity,skill=null)
{
    local E=::Elemental, S=::PaleSovereign, rows=[], columns=[], sheet=E.sheet(entity);
    local selected={}, attacker=null, details=E.breakdown(), on=E.enabled();
    if (E.valid(skill) && ::isKindOf(skill,"skill"))
    {
        local c=skill.getContainer();
        if (E.valid(c)) attacker=c.getActor();
        local sid=skill.getID();
        if (sid in E.Conversion) selected[E.Keys.find(E.Conversion[sid].School)] <- true;
        else if (skill.isAttack())
        {
            selected[0] <- true;
            if (sid in E.Partial) selected[E.Keys.find(E.Partial[sid][0])] <- true;
            local weapon=E.hitWeapon(attacker,skill);
            if (weapon!=null)
                foreach (p in E.fixedChannels(weapon,attacker)) selected[p.Col] <- true;
            if (sid=="actives.pale_crusader_holy_smite") selected[6] <- true;
            if (sid=="actives.pale_soul_strike") selected[7] <- true;
            if (sid=="actives.rf_flaming_arrows" || sid=="actives.pale_flamewing_bite") selected[2] <- true;
        }
    }
    foreach (i,k in E.Keys)
    {
        if (!on && !sheet.Immune[i] && sheet.Values[i]==0) continue;
        local val=sheet.Values[i], display=sheet.Immune[i] ? "⊘" : this.signed(val);
        local hint=E.Names[i]+"抗性 "+(sheet.Immune[i] ? "免疫" : display), lines=[];
        if (i==1) lines.push("纯法术按此值结算，六系已计入魔法抗性。");
        if (i==2 && sheet.NativeFire!=null) lines.push("原生地火生命伤抗性 "+this.signed(E.percent(sheet,2,0,true)));
        if (i==2 && sheet.Key=="bp_ash_vulture") lines.push("免疫地火与持续灼烧，直接火伤仍生效。");
        if (i==0)
        {
            if (on) lines.push("物理抗性上限 "+sheet.Cap+"%，震裂、酸蚀与穿透在封顶后扣除。");
            local ward=entity.getSkills().getSkillByID("effects.pale_ghost_ward");
            if (E.valid(ward)) lines.push("灵体物理护盾剩余 "+ward.m.Charges+" 层");
        }
        if (details && on)
        {
            lines.push("先天 "+this.signed(sheet.Base[i]));
            foreach (add in sheet.Sources)
                if (add.Col==i || (add.Col==1 && i>=2)) lines.push(add.Name+" "+this.signed(add.Value));
        }
        columns.push({key=k.tolower(),label=hint,details=lines,value=display,positive=sheet.Immune[i] || val>0,negative=!sheet.Immune[i] && val<0,selected=i in selected});
    }
    local stacks=[];
    foreach (id in ["racial.orc_ironscar_berserk","effects.fh_pain","effects.fh_fracture","effects.fh_rock_fracture",
        "effects.fh_boiling_blood","effects.fh_shaken","effects.fh_red_eye","effects.fh_warcry","effects.fh_edict",
        "effects.elem_burning","effects.elem_frost","effects.elem_shock","effects.elem_acid","effects.elem_holy_burn","effects.elem_necro_blight"])
    {
        local eff=entity.getSkills().getSkillByID(id);
        if (!E.valid(eff) || eff.isGarbage()) continue;
        local n="Ire" in eff.m?eff.m.Ire:"Layers" in eff.m && eff.m.Channel>0?eff.m.Layers.len():"Count" in eff.m?eff.m.Count:1;
        if (n<=0) continue;
        local detail=eff.getName();
        if ("Layers" in eff.m && eff.m.Layers.len())
        {
            detail+="，各层剩余回合";
            foreach (turns in eff.m.Layers) detail+=" "+turns;
        }
        stacks.push({icon=eff.getIcon(),text=detail,count=n});
    }
    if (columns.len() || stacks.len()) rows.push({id=8780,type="text",text=" ",fhResist=columns,fhStacks=stacks});
    local state=S.Mounts.getState(entity);
    if (state!=null && state.Riding && on)
    {
        local ms=E.mountSheet(state), line="";
        for (local i=1;i<8;++i) if (ms.Values[i]!=0) line+="  "+E.Names[i]+" "+this.signed(ms.Values[i]);
        if (line!="") rows.push({id=8781,type="text",text="坐骑"+line});
    }
    if (E.valid(attacker) && attacker.isAlive() && attacker.isPlacedOnMap() && entity.isPlacedOnMap())
    {
        local reason=S.Mounts.UI.Flight.getCrossLayerOrNetHitBlock(skill,attacker,entity);
        if (reason!=null) rows.push({id=8782,type="text",icon="ui/tooltips/negative.png",text=::MSU.Text.colorNegative(reason)});
    }
    return rows;
};
