// 女妖随从 5 级的开局魅惑。沿用原版女巫魅惑的 ID、时长（2 回合）与阵营切换，免疫和驱散魅惑的效果照常生效。
this.pale_banshee_charmed_effect <- ::inherit("scripts/skills/effects/charmed_effect", {
    m = {},
    function create()
    {
        this.charmed_effect.create();
        this.m.Name = "女妖的歌声";
        this.m.IsSerialized = false;
    }

    function getDescription()
    {
        return "女妖的歌声盖过了号令，这名战士把昔日的同伴当成了敌人。将在 " + ::MSU.Text.colorNegative(this.m.TurnsLeft) + " 回合后清醒。";
    }
});
