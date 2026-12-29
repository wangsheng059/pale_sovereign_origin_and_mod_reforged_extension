this.perk_elem_mastery <- ::inherit("scripts/skills/skill", {
    function create()
    {
        this.m.ID="perk.elem_mastery";
        this.m.Name=::Elemental.Perks.mastery[0];
        this.m.Description=::Elemental.Perks.mastery[1];
        this.m.Icon="ui/perks/fh_elem_mastery.png";
        this.m.Type=::Const.SkillType.Perk;
        this.m.Order=::Const.SkillOrder.Perk;
        this.m.IsActive=false;
        this.m.IsHidden=true;
    }
});
