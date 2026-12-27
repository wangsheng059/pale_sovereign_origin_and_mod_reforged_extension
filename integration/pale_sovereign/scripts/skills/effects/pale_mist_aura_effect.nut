this.pale_mist_aura_effect <- ::inherit("scripts/skills/skill",{
    m = {},
    function create()
    {
        this.m.ID = "effects.pale_mist_aura";
        this.m.Name = "毒幕庇护";
        this.m.Description = "近战防御和远程防御各 +5，决心 +10。";
        this.m.Icon = "skills/pale_mist_aura.png";
        this.m.IconMini = "mini_pale_mist_aura";
        this.m.Overlay = "pale_mist_aura";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsSerialized = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
    }
    function onUpdate( p )
    {
        p.MeleeDefense += 5;
        p.RangedDefense += 5;
        p.Bravery += 10;
    }
});
