// 活物坐骑的口粮：每匹每天 2 点食物，绑定、闲置和待领取的都算，亡灵坐骑不吃。
// 并入战团的每日食物总量，随原版每小时结算一起扣，地形消耗和食物天数提示自动跟着变。
local S = ::PaleSovereign, M = S.Mounts;

M.LivingDailyFood <- 2;

M.countLivingMounts <- function()
{
    local seen = {};
    local note = function( _record )
    {
        if (_record != null && M.isKnown(_record) && !_record.Wreck && !M.Mounts[_record.Mount].Undead)
            seen[_record.UID] <- true;
    };
    foreach (bro in ::World.getPlayerRoster().getAll())
        note(this.getBoundRecord(bro));
    foreach (entry in this.Content.stashMountItems())
        note(entry.Record);
    foreach (entry in this.getPending())
        if (!entry.IsArmor)
            note(entry.Record);
    return seen.len();
};

foreach (id, def in M.Mounts)
    if (!def.Undead)
        def.TraitText.push("口粮：每天消耗 " + M.LivingDailyFood + " 点食物");

S.Mod.hook("scripts/states/world/asset_manager", function(q)
{
    q.getDailyFoodCost = @(__original) function()
    {
        return __original() + M.countLivingMounts() * M.LivingDailyFood;
    };
});

S.Mod.hook("scripts/ui/screens/tooltip/tooltip_events", function(q)
{
    q.general_queryUIElementTooltipData = @(__original) function( _entityId, _elementId, _elementOwner )
    {
        local ret = __original(_entityId, _elementId, _elementOwner);
        if (_elementId != "assets.Food" || ret == null)
            return ret;
        local count = M.countLivingMounts();
        if (count > 0)
            ret.push({ id = 20, type = "text", icon = "ui/icons/asset_daily_food.png", text = "其中 " + count + " 匹活物坐骑每天消耗 " + count * M.LivingDailyFood + " 点" });
        return ret;
    };
});
