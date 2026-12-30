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
        local text = S.canMarkWithoutLowHP(actor) ? "此目标生命值极低，导师可直接对其使用「缚魂锁链」。"
            : "生命值不高于 "+S.markThreshold()+"% 时，导师可用「缚魂锁链」标记它。";
        if (S.oath()==S.Oath.Scourge)
        {
            local cls=S.chainClass(actor);
            return text+(cls==null?"":"可收编为【"+S.SoulboundClasses[cls].Name+"】。"+(S.soulboundFull(cls)?"队伍里已有 1 名同类锁魂者，导师飞升前无法再收编。":""))+"击杀并获胜后确认收编消耗 1 根锁链。";
        }
        text+="击杀并获胜后可为勇士注魂，无需放出勇士或保留头颅。";
        local species = S.soulSpeciesOfActor(actor);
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
