// 亡灵坐骑怕火：坐骑受到的火焰伤害为 150%。敌我双方一致。
// 带火的武器打击（火铳等）照常分流，坐骑那一份 ×1.5；地面火、燃烧弹这类纯火焰不替骑手分担，
// 坐骑按种类承伤比例另吃一份 ×1.5，鞍甲先挡（见 mounts_hooks.nut 的 M.applySplit）。
local M = ::PaleSovereign.Mounts;

M.UndeadFireMult <- 1.5;
M.FireproofMounts <- { nightmare = true, hellfire_destrier = true, hellhound = true };   // 自身就燃着幽焰或出自冥府

foreach (id, def in M.Mounts)
{
    if (!def.Undead || id in M.FireproofMounts)
        continue;
    def.FireLossMult = M.UndeadFireMult;
    def.TraitText.push("易燃：坐骑火焰抗性 −" + ::Math.round((M.UndeadFireMult - 1.0) * 100) + "%");
}
