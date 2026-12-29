this.trait_elem_affinity_thunder <- ::inherit("scripts/skills/traits/character_trait", {
    function create()
    {
        this.character_trait.create();
        this.m.ID="trait.elem_affinity_thunder";
        this.m.Name="雷霆亲和";
        this.m.Description="造成的雷电伤害 +15%，雷电抗性 +20%。";
        this.m.Icon="ui/traits/fh_elem_affinity_thunder.png";
        this.m.Type=::Const.SkillType.Trait | ::Const.SkillType.StatusEffect;
        this.m.IsActive=false;
        this.m.IsHidden=false;
    }
});
