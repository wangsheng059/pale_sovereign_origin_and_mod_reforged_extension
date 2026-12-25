// 1.7.4 冠军路线：敌阵里可被缚魂锁链标记的强敌带这个提示状态（纯提示，不改属性）；被锚定后移除
this.pale_soul_elite_effect <- ::inherit("scripts/skills/skill", {
    m = {},
    function create()
    {
        this.m.ID = "effects.pale_soul_elite";
        this.m.Name = "可缚之魂";
        this.m.Icon = "skills/pale_mark_soul_elite.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsSerialized = false;
        this.m.IsRemovedAfterBattle = true;
        this.m.IsStacking = false;
    }

    function getDescription()
    {
        local S = ::PaleSovereign;
        local actor = this.getContainer().getActor();
        local text = S.canMarkWithoutLowHP(actor)
            ? "此目标生命极低，导师可直接对其使用「缚魂锁链」锚定"
                + (actor.getFlags().has("ghost") ? "；击杀它并赢得战斗后，可将其灵魂注入勇士。" : "；胜利且头颅完整后，可将其灵魂注入勇士。")
            : "生命不高于 " + S.markThreshold()
                + "% 时，导师可用「缚魂锁链」锚定它；胜利且头颅完整后，可将其灵魂注入勇士。";
        local species = S.soulSpecies(::IO.scriptFilenameByHash(actor.ClassNameHash));
        if (species > 0 && species < S.Souls.len())
            text += "\n\n吞魂可得：【" + S.Souls[species].Name + "】" + S.Souls[species].Desc;
        local inherit = S.inheritPreview(actor);
        text += "\n承誓可得：" + (inherit == "" ? "无" : inherit);
        if (S.Battle != null && S.Battle.Mark != null)
            text += "\n\n本场已经锚定了另一名强敌。";
        else if (S.countItems("misc.pale_chain") == 0)
            text += "\n\n战团现在没有缚魂锁链。";
        return text;
    }
});
