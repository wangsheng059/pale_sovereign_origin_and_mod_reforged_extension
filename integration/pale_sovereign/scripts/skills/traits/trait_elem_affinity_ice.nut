this.trait_elem_affinity_ice <- ::inherit("scripts/skills/traits/character_trait", {
    function create()
    {
        this.character_trait.create();
        this.m.ID="trait.elem_affinity_ice";
        this.m.Name="凛霜亲和";
        this.m.Description="造成的冰霜伤害 +15%，冰霜抗性 +20%。";
        this.m.Icon="ui/traits/fh_elem_affinity_ice.png";
        this.m.Type=::Const.SkillType.Trait | ::Const.SkillType.StatusEffect;
        this.m.IsActive=false;
        this.m.IsHidden=false;
    }
});
