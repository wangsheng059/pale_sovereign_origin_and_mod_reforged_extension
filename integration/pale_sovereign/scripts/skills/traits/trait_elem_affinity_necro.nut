this.trait_elem_affinity_necro <- ::inherit("scripts/skills/traits/character_trait", {
    function create()
    {
        this.character_trait.create();
        this.m.ID="trait.elem_affinity_necro";
        this.m.Name="冥渊亲和";
        this.m.Description="造成的死灵伤害 +15%，死灵抗性 +20%。";
        this.m.Icon="ui/traits/fh_elem_affinity_necro.png";
        this.m.Type=::Const.SkillType.Trait | ::Const.SkillType.StatusEffect;
        this.m.IsActive=false;
        this.m.IsHidden=false;
    }
});
