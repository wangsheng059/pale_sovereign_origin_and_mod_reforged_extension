this.trait_elem_affinity_acid <- ::inherit("scripts/skills/traits/character_trait", {
    function create()
    {
        this.character_trait.create();
        this.m.ID="trait.elem_affinity_acid";
        this.m.Name="蚀酸亲和";
        this.m.Description="造成的强酸伤害 +15%，强酸抗性 +20%。";
        this.m.Icon="ui/traits/fh_elem_affinity_acid.png";
        this.m.Type=::Const.SkillType.Trait | ::Const.SkillType.StatusEffect;
        this.m.IsActive=false;
        this.m.IsHidden=false;
    }
});
