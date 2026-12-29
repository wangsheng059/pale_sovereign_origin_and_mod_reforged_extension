this.fh_embers <- ::inherit("scripts/skills/skill",{
    function create()
    {
        this.m.ID="racial.fh_embers";
        this.m.Name="余烬之刃";
        this.m.Description="每轮第一次用近战武器命中主目标时，附加 6–10 点火焰伤害。射击和波及目标不触发。";
        this.m.Icon="skills/fh_embers.png";
        this.m.IsActive=false;
        this.m.IsSerialized=false;
        this.m.Type=::Const.SkillType.Racial;
    }
    function getTooltip() {return this.getDefaultTooltip();}
});
