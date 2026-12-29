this.fh_sabotage <- ::inherit("scripts/skills/skill",{
    m={},
    function create()
    {
        this.m.ID="actives.fh_sabotage";
        this.m.Name="破坏工事"; this.m.Description="破坏相邻工事。可持弓弩从两至六格外射击巫骨图腾桩和赤菇桶，消耗一支弹药。";
        this.m.Icon="skills/fh_sabotage.png"; this.m.IconDisabled="skills/fh_sabotage_sw.png";
        this.m.Type=::Const.SkillType.Active; this.m.Order=::Const.SkillOrder.UtilityTargeted;
        this.m.IsActive=true; this.m.IsTargeted=true; this.m.IsAttack=false; this.m.IsTargetingActor=false;
        this.m.IsUsingHitchance=false; this.m.IsSerialized=false; this.m.IsVisibleTileNeeded=false;
        this.m.MinRange=1; this.m.MaxRange=6; this.m.MaxLevelDifference=1;
        this.m.ActionPointCost=4; this.m.FatigueCost=15;
    }
    function getTooltip()
    {
        local ret=this.skill.getDefaultUtilityTooltip(), f=::PaleSovereign.FH;
        if (f.Active!=null && "Objectives" in f.Active) foreach(o in f.Active.Objectives) if (!o.Broken)
        {
            local row=f.ObjectiveDefs[o.Key];
            local icon="ui/fh/"+(o.Key=="banner"?"staff":o.Art)+".png";
            local reason=o.Key=="powder"?"[color=#8c2415]"+row[1]+"[/color]":row[1];
            ret.push({id=20+ret.len(),type="text",icon=icon,text="[b]"+row[0]+"[/b]　"+reason});
        }
        return ret;
    }
    function isHidden()
    {
        local b=::PaleSovereign.FH.Active;
        if (b!=null && "Objectives" in b) foreach(o in b.Objectives) if (!o.Broken) return false;
        return true;
    }
    function onVerifyTarget(origin,tile)
    {
        return ::PaleSovereign.FH.canSabotage(this.getContainer().getActor(),origin,tile);
    }
    function onUse(user,tile) { return ::PaleSovereign.FH.breakObjective(user,tile,this); }
    function onCombatFinished() { this.removeSelf(); }
});
