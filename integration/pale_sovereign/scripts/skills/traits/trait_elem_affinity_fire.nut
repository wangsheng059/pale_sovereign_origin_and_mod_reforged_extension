this.trait_elem_affinity_fire <- ::inherit("scripts/skills/traits/character_trait", {
    function create()
    {
        this.character_trait.create();
        this.m.ID="trait.elem_affinity_fire";
        this.m.Name="烈焰亲和";
        this.m.Description="造成的火焰伤害 +15%，火焰抗性 +20%。";
        this.m.Icon="ui/traits/fh_elem_affinity_fire.png";
        this.m.Type=::Const.SkillType.Trait | ::Const.SkillType.StatusEffect;
        this.m.IsActive=false;
        this.m.IsHidden=false;
    }
});
