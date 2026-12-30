// No attack simulation here. Selection decorates the defensive values but never changes them.
local T=::ModMaxiTooltips;
if (!("TacticalTooltip" in T)) T.TacticalTooltip <- {};
T.TacticalTooltip.signed <- function(v)
{
    return (v>0 ? "+" : (v<0 ? "−" : "")) + ::Math.abs(v) + "%";
};
T.TacticalTooltip.ExtraEffectIDs <- [
    "racial.orc_ironscar_berserk","effects.fh_pain","effects.fh_fracture","effects.fh_rock_fracture",
    "effects.fh_boiling_blood","effects.fh_shaken","effects.fh_red_eye","effects.fh_warcry","effects.fh_edict",
    "effects.elem_burning","effects.elem_frost","effects.elem_shock","effects.elem_acid","effects.elem_holy_burn","effects.elem_necro_blight"
];
// Use the same final values as damage resolution. Selection only marks the matching columns.
T.TacticalTooltip.resistanceCells <- function(entity, mask)
{
    local E=::Elemental, sheet=E.sheet(entity), columns=[];
    local on=E.enabled(), sparse=E.sparseTooltip();
    foreach (i,k in E.Keys)
    {
        local immune=sheet.Immune[i], val=immune ? 100 : sheet.Values[i], focused=(mask & (1 << i)) != 0;
        if (val==0 && (!on || (sparse && !focused))) continue;
        columns.push({
            key=k.tolower(), label=E.Names[i]+"抗性", value=immune ? "100%" : this.signed(val),
            positive=val>0, negative=val<0, selected=focused
        });
    }
    return columns;
};

T.TacticalTooltip.resistanceTooltip <- function(entity,skill=null)
{
    local E=::Elemental, S=::PaleSovereign, rows=[], selected={}, attacker=null;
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
    local mask=0;
    foreach (i,k in E.Keys) if (i in selected) mask=mask | (1 << i);
    local columns=this.resistanceCells(entity,mask);
    // Keep an invisible anchor so a pinned all-zero tooltip can gain its first channel.
    local row={id=8780,type="text",text=" ",fhResistActor=entity.getID(),fhFocus=mask};
    if (columns.len()) row.fhResist <- columns;
    rows.push(row);
    if (E.valid(attacker) && !attacker.isAlliedWith(entity) && attacker.isAlive() && attacker.isPlacedOnMap() && entity.isPlacedOnMap())
    {
        local reason=S.Mounts.UI.Flight.getCrossLayerOrNetHitBlock(skill,attacker,entity);
        if (reason!=null) rows.push({id=8782,type="text",icon="ui/tooltips/negative.png",text=::MSU.Text.colorNegative(reason)});
    }
    return rows;
};

// Resolve the actor afresh. A tooltip may outlive its target or the battle.
T.ModHook.hook("scripts/ui/screens/tactical/tactical_screen", function(q)
{
    q.onMaxiResistanceQuery <- function(data)
    {
        if (data==null || !::Tactical.isActive()) return null;
        local actor=::Tactical.getEntityByID(data.actorID);
        if (!::Elemental.valid(actor) || !::isKindOf(actor,"actor") || !actor.isPlacedOnMap() ||
            !actor.isAlive() || actor.isDying() || !actor.isDiscovered() || actor.isHiddenToPlayer()) return null;
        return {cells=::ModMaxiTooltips.TacticalTooltip.resistanceCells(actor,data.focus)};
    };
});
