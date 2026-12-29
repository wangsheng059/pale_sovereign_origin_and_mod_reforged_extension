this.perk_elem_empower <- ::inherit("scripts/skills/skill", {
    function create()
    {
        this.m.ID="perk.elem_empower";
        this.m.Name=::Elemental.Perks.empower[0];
        this.m.Description=::Elemental.Perks.empower[1];
        this.m.Icon="ui/perks/fh_elem_empower.png";
        this.m.Type=::Const.SkillType.Perk;
        this.m.Order=::Const.SkillOrder.Perk;
        this.m.IsActive=false;
        this.m.IsHidden=true;
    }
});
