this.trait_elem_fear_thunder <- ::inherit("scripts/skills/traits/character_trait", {
    function create()
    {
        this.character_trait.create();
        this.m.ID="trait.elem_fear_thunder";
        this.m.Name="恐雷症";
        this.m.Description="雷电抗性 −20%。这份恐惧可以通过历练克服。";
        this.m.Icon="ui/traits/fh_elem_fear_thunder.png";
        this.m.Type=::Const.SkillType.Trait | ::Const.SkillType.StatusEffect;
        this.m.IsActive=false;
        this.m.IsHidden=false;
    }
});
