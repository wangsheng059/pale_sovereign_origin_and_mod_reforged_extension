this.fh_sabotage <- ::inherit("scripts/skills/skill",{
    m={},
    function create()
    {
        this.m.ID="actives.fh_sabotage";
        this.m.Name="破坏工事"; this.m.Description="破坏相邻的守军设施。无需命中检定。";
        this.m.Icon="skills/pale_fh_marshal_rally.png"; this.m.IconDisabled="skills/pale_fh_marshal_rally_sw.png";
        this.m.Type=::Const.SkillType.Active; this.m.Order=::Const.SkillOrder.UtilityTargeted;
        this.m.IsActive=true; this.m.IsTargeted=true; this.m.IsAttack=false; this.m.IsTargetingActor=false;
        this.m.IsUsingHitchance=false; this.m.IsSerialized=false; this.m.IsVisibleTileNeeded=false;
        this.m.MinRange=1; this.m.MaxRange=1; this.m.MaxLevelDifference=1;
        this.m.ActionPointCost=4; this.m.FatigueCost=15;
    }
    function getTooltip()
    {
        local ret=this.skill.getDefaultUtilityTooltip(), f=::PaleSovereign.FH;
        if (f.Active!=null && "Objectives" in f.Active) foreach(o in f.Active.Objectives) if (!o.Broken)
        {
            local row=f.ObjectiveDefs[o.Key];
            ret.push({id=20,type="text",icon="ui/icons/"+(o.Key=="powder"?"warning":"special")+".png",text=row[0]+"　"+row[1]});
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
        return tile!=null && origin.getDistanceTo(tile)==1 && ::Math.abs(origin.Level-tile.Level)<=1 &&
            ::PaleSovereign.FH.objectiveAt(tile)!=null;
    }
    function onUse(user,tile) { return ::PaleSovereign.FH.breakObjective(user,tile,this); }
    function onCombatFinished() { this.removeSelf(); }
});
