// 活物坐骑的分阶口粮：T1–T2 每天 2 点、T3 每天 4 点、T4 每天 6 点食物，绑定、闲置和待领取的都算，亡灵坐骑不吃。
// 并入战团的每日食物总量，随原版每小时结算一起扣，地形消耗和食物天数提示自动跟着变。
local S = ::PaleSovereign, M = S.Mounts;

M.LivingDailyFood <- 2;
M.LivingDailyFoodByTier <- [0, 2, 2, 4, 6];

M.livingMountDailyFood <- function( _mountDef )
{
    if (_mountDef == null)
        return this.LivingDailyFood;
    local t = "Tier" in _mountDef ? _mountDef.Tier : 1;
    if (t >= 4)
        return this.LivingDailyFoodByTier[4];
    if (t == 3)
        return this.LivingDailyFoodByTier[3];
    return this.LivingDailyFoodByTier[1];
};

M.countLivingMounts <- @() this.countMountsBy(false);

M.getLivingDailyFoodCost <- function()
{
    local food = 0;
    foreach (uid, rec in this.collectMountsBy(false))
        food += this.livingMountDailyFood(this.Mounts[rec.Mount])+this.Traits.sumStat(rec,"Food");
    return food;
};

foreach (id, def in M.Mounts)
    if (!def.Undead)
        def.TraitText.push("口粮：每天消耗 " + M.livingMountDailyFood(def) + " 点食物");

S.Mod.hook("scripts/states/world/asset_manager", function(q)
{
    q.getDailyFoodCost = @(__original) function()
    {
        return __original() + M.getLivingDailyFoodCost();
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
            ret.push({ id = 20, type = "text", icon = "ui/icons/asset_daily_food.png", text = "其中 " + count + " 匹活物坐骑每天消耗 " + M.getLivingDailyFoodCost() + " 点" });
        return ret;
    };
});
