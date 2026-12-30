// No attack simulation here. Selection decorates the defensive values but never changes them.
local T=::ModMaxiTooltips;
if (!("TacticalTooltip" in T)) T.TacticalTooltip <- {};
T.TacticalTooltip.signed <- function(v)
{
    return (v>0 ? "+" : (v<0 ? "−" : "")) + ::Math.abs(v) + "%";
};
T.TacticalTooltip.stripMarkup <- function(text)
{
    if (text == null) return "";
    local s = "" + text;
    if ("PaleSovereign" in ::getroottable() && "stripBBCodeSimple" in ::PaleSovereign)
        s = ::PaleSovereign.stripBBCodeSimple(s);
    return s;
};
T.TacticalTooltip.resistanceSummary <- function(entity, sheet)
{
    local E = ::Elemental, parts = [], immune = [], baseParts = [];
    for (local i = 0; i < 8; ++i)
    {
        if (sheet.Immune[i]) immune.push(E.Names[i]);
        if (sheet.Base[i] != 0) baseParts.push(E.Names[i] + this.signed(sheet.Base[i]));
    }
    if (immune.len())
    {
        local txt = "";
        foreach (idx, name in immune) txt += (idx == 0 ? "" : "/") + name;
        parts.push("免疫(" + txt + ")");
    }
    if (baseParts.len())
    {
        local txt = "";
        foreach (idx, item in baseParts) txt += (idx == 0 ? "" : "/") + item;
        parts.push("先天(" + txt + ")");
    }
    local order = [], grouped = {};
    foreach (add in sheet.Sources)
    {
        if (!add.Value) continue;
        local label = this.stripMarkup(add.Name);
        if (label == "") continue;
        if (!(label in grouped))
        {
            grouped[label] <- {};
            order.push(label);
        }
        if (!(add.Col in grouped[label])) grouped[label][add.Col] <- 0;
        grouped[label][add.Col] += add.Value;
    }
    local shown = 0, totalGroups = 0;
    foreach (label in order)
    {
        local cols = grouped[label], items = [];
        for (local col = 0; col < 8; ++col)
            if (col in cols && cols[col] != 0) items.push(E.Names[col] + this.signed(cols[col]));
        if (!items.len()) continue;
        ++totalGroups;
        if (shown >= 5) continue;
        local txt = "";
        foreach (idx, entry in items) txt += (idx == 0 ? "" : "/") + entry;
        parts.push(label + "(" + txt + ")");
        ++shown;
    }
    local ward = entity.getSkills().getSkillByID("effects.pale_ghost_ward");
    if (E.valid(ward) && ward.m.Charges > 0) parts.push("物理护盾(" + ward.m.Charges + "层)");
    if (!parts.len()) return "来源：无非零加成";
    local out = "来源：";
    foreach (idx, seg in parts) out += (idx == 0 ? "" : " · ") + seg;
    if (totalGroups > shown) out += " 等+" + (totalGroups - shown) + "项";
    return out;
};
T.TacticalTooltip.StackBadgeIDs <- [
    "racial.orc_ironscar_berserk","effects.fh_pain","effects.fh_fracture","effects.fh_rock_fracture",
    "effects.fh_boiling_blood","effects.fh_shaken","effects.fh_red_eye","effects.fh_warcry","effects.fh_edict",
    "effects.elem_burning","effects.elem_frost","effects.elem_shock","effects.elem_acid","effects.elem_holy_burn","effects.elem_necro_blight"
];
T.TacticalTooltip.activeStackBadges <- function(entity)
{
    local E=::Elemental, stacks=[];
    foreach (id in this.StackBadgeIDs)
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
        stacks.push({id=id,icon=eff.getIcon(),text=detail,count=n});
    }
    return stacks;
};
T.TacticalTooltip.shownStackIDs <- function(entity)
{
    local out={};
    foreach (s in this.activeStackBadges(entity)) out[s.id] <- true;
    return out;
};
T.TacticalTooltip.resistanceTooltip <- function(entity,skill=null)
{
    local E=::Elemental, S=::PaleSovereign, rows=[], columns=[], sheet=E.sheet(entity);
    local selected={}, attacker=null, details=E.breakdown(), on=E.enabled(), sparse=E.sparseTooltip();
    if (E.valid(skill) && ::isKindOf(skill,"skill"))
    {
        local c=skill.getContainer();
        if (E.valid(c)) attacker=c.getActor();
        local hostile=!E.valid(attacker) || !attacker.isAlliedWith(entity);
        local sid=skill.getID();
        if (hostile)
        {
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
    }
    foreach (i,k in E.Keys)
    {
        local val=sheet.Values[i], isImmune=sheet.Immune[i], isFocused=i in selected;
        if (!on && !isImmune && val==0) continue;
        if (on && sparse && !isImmune && val==0 && !isFocused) continue;
        local display=isImmune ? "⊘" : this.signed(val);
        local hint=E.Names[i]+"抗性 "+(isImmune ? "免疫" : display), lines=[];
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
                if (add.Col==i || (add.Col==1 && i>=2)) lines.push(this.stripMarkup(add.Name)+" "+this.signed(add.Value));
        }
        local detailText="";
        foreach (idx, line in lines) detailText+=(idx==0?"":"\n")+line;
        // Pass details as a single string rather than a string array: mod_nested_tooltips recursively inspects every array element with ("icon" in data).
        columns.push({key=k.tolower(),label=hint,details=detailText,value=display,positive=sheet.Immune[i] || val>0,negative=!sheet.Immune[i] && val<0,selected=i in selected});
    }
    local stacks=[];
    foreach (s in this.activeStackBadges(entity))
        stacks.push({icon=s.icon,text=s.text,count=s.count});
    local summary = details && on && columns.len() ? this.resistanceSummary(entity, sheet) : "";
    if (columns.len() || stacks.len()) rows.push({id=8780,type="text",text=" ",fhResist=columns,fhStacks=stacks,fhSummary=summary});
    if (E.valid(attacker) && !attacker.isAlliedWith(entity) && attacker.isAlive() && attacker.isPlacedOnMap() && entity.isPlacedOnMap())
    {
        local reason=S.Mounts.UI.Flight.getCrossLayerOrNetHitBlock(skill,attacker,entity);
        if (reason!=null) rows.push({id=8782,type="text",icon="ui/tooltips/negative.png",text=::MSU.Text.colorNegative(reason)});
    }
    return rows;
};
