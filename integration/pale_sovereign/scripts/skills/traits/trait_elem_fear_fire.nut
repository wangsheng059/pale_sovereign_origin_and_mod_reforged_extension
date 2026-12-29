this.trait_elem_fear_fire <- ::inherit("scripts/skills/traits/character_trait", {
    function create()
    {
        this.character_trait.create();
        this.m.ID="trait.elem_fear_fire";
        this.m.Name="恐火症";
        this.m.Description="火焰抗性 −20%。这份恐惧可以通过历练克服。";
        this.m.Icon="ui/traits/fh_elem_fear_fire.png";
        this.m.Type=::Const.SkillType.Trait | ::Const.SkillType.StatusEffect;
        this.m.IsActive=false;
        this.m.IsHidden=false;
    }
});
