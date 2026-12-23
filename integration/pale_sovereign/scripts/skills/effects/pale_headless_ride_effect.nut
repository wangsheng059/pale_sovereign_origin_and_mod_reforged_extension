// Headless Rider Tier-3 exclusive passive: Severed Neck / Headless (断颈无首).
// Blocks helmet equipping and negates all incoming attacks that hit Const.BodyPart.Head
// (actual 4-point interception runs in hooks.nut::installHeadlessRiderHooks and tier_combat.nut).
this.pale_headless_ride_effect <- ::inherit("scripts/skills/effects/pale_tier_passive", {
    m = {},

    function configure( _key )
    {
        this.pale_tier_passive.configure(_key);
        this.m.Icon = "skills/pale_headless_ride_status.png";
        this.m.IconDisabled = "skills/pale_headless_ride_status.png";
    }

    function onAdded()
    {
        this.pale_tier_passive.onAdded();
        local c = this.getContainer();
        if (c != null && !::MSU.isNull(c))
        {
            local actor = c.getActor();
            if (actor != null && !::MSU.isNull(actor))
                actor.getFlags().set("PaleHeadless", true);
        }
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        ret.push({ id = 10, type = "text", icon = "ui/icons/special.png", text = "无法佩戴头盔；保留敌方正常爆头概率" });
        ret.push({ id = 11, type = "text", icon = "ui/icons/special.png", text = "所有命中头部的攻击完全落空：零伤害、零伤势、零疲劳与武器损耗，且不触发击晕/晕眩/流血/中毒等附带效果" });
        return ret;
    }
});
