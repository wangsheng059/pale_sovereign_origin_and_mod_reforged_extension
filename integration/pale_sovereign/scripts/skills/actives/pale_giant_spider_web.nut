this.pale_giant_spider_web <- ::inherit("scripts/skills/actives/pale_mount_web", {
    m = { OwnWeb = null },
    function create()
    {
        this.pale_mount_web.create();
        this.m.ID = "actives.pale_giant_spider_web";
        this.m.Name = "巨蛛剧毒吐网";
        this.m.Description = "从腹囊中喷出带毒的强韧蛛丝。网住目标并施加普通蛛毒。对空中目标需判定命中，失手也会消耗次数。";
        this.m.Icon = "skills/pale_giant_spider_web.png";
        this.m.IconDisabled = "skills/pale_giant_spider_web_sw.png";
        this.m.Overlay = "pale_giant_spider_web";
        this.m.ActionPointCost = 4;
        this.m.FatigueCost = 18;
        this.m.MinRange = 1;
        this.m.MaxRange = 3;
        this.resetWeb();
    }
    function resetWeb()
    {
        this.m.OwnWeb = { Riding = true, WebUses = 0, LastWebRound = -100, Mount = { Name = "暗洞巨蛛", WebMaxUses = 3, WebPoison = true, Tier = 3 } };
    }
    function onCombatStarted() { this.resetWeb(); }
    function getState() { return this.m.OwnWeb; }
    function getMaxUses() { return 3; }
    function getFatigueCost() { return 18; }
    function getMountFatigueCost() { return 0; }
    function isHidden() { return false; }
    function getBlockReason()
    {
        if (this.getUsesUsed() >= 3) return "本场蛛丝已耗尽";
        if (this.getCooldownLeft() > 0) return "吐网仍在冷却";
        return null;
    }
    function isUsable() { return this.skill.isUsable() && this.getBlockReason() == null; }
    function payUse( _user, _state )
    {
        ++_state.WebUses;
        _state.LastWebRound = ::Time.getRound();
    }
    function getTooltip()
    {
        local r = this.skill.getDefaultUtilityTooltip();
        r.push({ id = 11, type = "text", icon = "ui/icons/special.png", text = "每战 3 次，还可使用 " + (3 - this.getUsesUsed()) + " 次，冷却 2 回合" });
        if (this.getCooldownLeft() > 0) r.push({ id = 12, type = "text", icon = "ui/icons/warning.png", text = "还需等待 " + this.getCooldownLeft() + " 回合" });
        return r;
    }
});
