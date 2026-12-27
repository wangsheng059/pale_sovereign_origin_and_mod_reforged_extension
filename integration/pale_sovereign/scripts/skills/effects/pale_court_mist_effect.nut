this.pale_court_mist_effect <- ::inherit("scripts/skills/skill",{
    m = { Turns = 2 },
    function create()
    {
        this.m.ID = "effects.pale_court_mist";
        this.m.Name = "王庭毒幕";
        this.m.Description = "为周围三格内本阵营的活体地精提供护佑。";
        this.m.Icon = "skills/pale_court_mist.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsSerialized = false;
        this.m.IsRemovedAfterBattle = true;
    }
    function onTurnEnd() { if (--this.m.Turns <= 0) this.removeSelf(); }
    function onRemoved() { ::PaleSovereign.FH.syncMist(); }
    function onDeath( type ) { this.removeSelf(); }
});
