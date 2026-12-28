// Apply the Chinese presentation after all mods have registered their settings.
// Do not rename a mod, mutate a value, reorder an enum or run change callbacks.
local panelTitles = {
    mod_bbforge="汉化修改器", mod_bbforge_console="修改器开发控制台",
    bbfusion_framework="暗黑装备融合", mod_bp_perk_pruner="黑色金字塔特技精简",
    mod_conquest="征战与攻城", mod_vse="战斗技能特效",
    mod_dynamic_perks="动态特技框架", vanilla="原版快捷键",
    mod_msu="模组标准与组件", mod_dynamic_spawns="动态生成",
    mod_item_tables="物品列表", jianzong_reforged_patch="剑宗重铸补丁",
    mod_modern_hooks="现代挂钩框架", mod_modular_vanilla="模块化原版",
    mod_reforged_assets="重铸美术资源", mod_upd="统一特技描述"
};
local pageTitles = {
    mod_bbforge={ General="常规" },
    bbfusion_framework={
        ["BBFusion - Random Stats"]="随机词条",
        ["BBFusion - Advanced / Debug"]="高级与调试"
    },
    mod_conquest={ ["Завоевание / Conquest"]="征战" },
    hsc_human_slave_capture={ ["奴隶捕获设置"]="俘虏与试炼" },
    mod_vse={ Main="技能特效" },
    mod_maxi_tooltips={ Settings="战术提示" }
};
local language = { ["Auto"]="跟随游戏", ["English"]="英语", ["Русский"]="俄语", ["中文"]="简体中文" };
local visibility = { ["All"]="所有人", ["AI Only"]="仅电脑控制", ["Player Only"]="仅玩家", ["None"]="均不显示", ["仅AI"]="仅电脑控制" };
local choices = {
    bbfusion_framework={
        ["Fixed"]="固定数量", ["Geometric Dice (A_moderate)"]="逐条掷骰（温和）",
        ["A_moderate"]="温和", ["B_aggressive"]="激进"
    },
    mod_vse={ ["Blue"]="蓝色", ["Red"]="红色" },
    mod_maxi_tooltips=visibility, mod_reforged=visibility
};
local labels = {
    mod_bbforge={
        bbforge_toggle=["开关修改器","在大地图上打开或关闭修改器。"],
        bbforge_toggle_tactical=["开关战斗调试页","在战斗中打开或关闭修改器的轻量调试页。"],
        Language=["界面语言","重新打开修改器后生效。"]
    },
    mod_bbforge_console={
        onSpawnUnitBBForgeConsoleScreen=["生成单位","启用调试快捷键并关闭控制台后，生成已在控制台中指定的单位。"],
        reloadCSS=["重载样式表","重新加载全部界面样式表文件。"],
        reloadJS=["重载界面脚本","重新加载全部界面脚本文件。"],
        increaseElementInspectorLevel=["提高检查层级","每提高一级，元素检查器就改为检查鼠标所指元素的上一级节点。"],
        decreaseElementInspectorLevel=["降低检查层级","将元素检查器的检查层级降低一级。"],
        message=["普通日志文字颜色"], warning=["警告日志文字颜色"], error=["错误日志文字颜色"], system=["系统日志文字颜色"]
    },
    bbfusion_framework={
        EnableRandomStats=["启用装备随机词条","让符合条件的装备随机获得词条。关闭可停用随机词条系统。"],
        StatCountMode=["词条数量规则","固定数量按品质确定条数。逐条掷骰时，每生成一条便判定是否继续，少数装备能获得更多词条。"],
        EnableBadStats=["允许负面词条","开启后，装备可能同时带有正面与负面词条。关闭后不再生成负面词条。"],
        BadStatPreset=["负面词条概率方案","按品质决定正面与负面词条的概率。仅在允许负面词条时生效。当前版本的激进方案沿用温和方案的概率。"],
        EnablePriceScaling=["按品质调整买价","商店买价按品质提高。魔法装备为原价的 1.25 倍，稀有为 1.5 倍，独特为 2 倍，传奇为 4 倍。卖价保持不变。"],
        DebugLogging=["记录词条调试日志","将词条掷骰过程写入日志，供排查问题使用。"],
        DebugTierBoost=["调试时提高高品质概率","大幅提高野外和商店生成魔法、稀有、独特与传奇装备的概率。仅供测试，正常游玩请关闭。"],
        TooltipDebug=["显示词条调试信息","在物品提示中显示词条掷骰的内部数据，仅供测试。"]
    },
    mod_conquest={
        assault=["攻打或管理附近据点","靠近据点时打开行动菜单。若与随军军令共用快捷键，可在菜单中选择行动。"],
        debugMoney=["调试增加十万克朗","增加 100,000 克朗，仅供测试。"],
        debugSiege=["调试触发围城","对附近的己方城镇发起围攻，仅供测试。"],
        Language=["界面语言","选择征战模组的文本语言。选择「跟随游戏」时使用游戏本体语言。"],
        DebugKeys=["启用调试快捷键","默认按 Ctrl+Shift+M 增加十万克朗，按 Ctrl+Shift+S 围攻附近的己方城镇。仅供测试。"]
    },
    mod_vse={
        KillingFrenzy=["杀戮眼部光效","触发「杀戮」时，角色的双眼会发光。"],
        HeadHunter=["猎头者人偶特效","触发「猎头者」时，显示人偶特效。"],
        KillingFrenzyBrush=["眼部光效颜色","选择人类角色触发「杀戮」时的眼部光效颜色。"]
    },
    mod_stack_based_skills={ LoggingSkillID=["指定技能编号","仅记录指定技能的日志。请输入技能的内部标识。"] },
    mod_msu={
        ClosePopup=["关闭模组弹窗"], ShowPopup=["显示模组弹窗"],
        ExpandedSkillTooltips=["扩展技能提示","显示技能伤害类型等模组补充信息。"],
        ExpandedItemTooltips=["扩展物品提示","显示物品类型等模组补充信息。"],
        SuppressBaseKeybinds=["禁用原版快捷键","勾选后只使用这里配置的快捷键。例如将角色界面从 C 改为 Tab，勾选后原来的 C 键就不再打开角色界面。"],
        blockSQInput=["输入文字时禁用快捷键","在改名等输入框中打字时，避免按键同时触发游戏操作。若遇到快捷键冲突，可暂时关闭此项。"],
        VanillaBBCode=["启用原版文字加粗","恢复原版文本中的加粗标记，使指定文字以[mb]粗体[/mb]显示。"],
        msu_log=["模组框架日志"], persistenceLog=["持久化数据"], serdeLog=["存档读写","记录数据的序列化与反序列化过程。"],
        verbose=["电脑决策日志","记录电脑控制单位的详细行为，供调试使用。"]
    },
    mod_autopilot_new={
        verbose=["自动战斗调试日志","记录自动战斗的详细决策。"],
        bgpShowPlanBHud=["显示实时运算面板","自动战斗时在左下角显示胜势评估、搜索次数、评分最高的三个备选行动和战术决策过程。"],
        bgpSmartFrontline=["远程评估与盾卫前顶","敌方远程火力较弱或没有远程单位时，开局原地等待。敌人进入 2 格内或本回合移动后能够攻击时再接敌，优先让盾卫前顶举盾。本地神经网络服务在线时自动启用深层蒙特卡洛搜索与神经网络推演。"],
        bgpMicroRollout=["离线多步推演","仅在本地神经网络服务离线时启用内置的跨回合推演，衰减系数为 0.52。在线推演由服务状态和「远程评估与盾卫前顶」控制。"]
    },
    mod_reforged={
        Debug_onAnySkillExecutedFully=["技能执行完毕回调","记录技能完整执行后的回调过程，供调试使用。"],
        Debug_AIAgentFixes=["电脑行为修正","记录电脑控制单位的行为修正，供调试使用。"]
    }
};
::MSU.UI.addOnConnectCallback(function()
{
    foreach (panel in ::MSU.System.ModSettings.getPanels())
    {
        local modID = panel.getID();
        if (modID in panelTitles) panel.Name=panelTitles[modID];
        foreach (page in panel.getPages())
        {
            if (modID in pageTitles && page.getID() in pageTitles[modID]) page.Name=pageTitles[modID][page.getID()];
            foreach (item in page.getAllElementsAsArray())
            {
                local key=item.getID();
                if (modID in labels && key in labels[modID])
                {
                    local row=labels[modID][key];
                    item.Name=row[0];
                    if (row.len()>1) item.setDescription(row[1]);
                }
                if (modID=="mod_msu" && (key=="ExpandedSkillTooltips" || key=="ExpandedItemTooltips") && item.isLocked())
                    item.LockReason=::String.replace(item.LockReason,"重铸模组(mod_reforged)的运行前提","重铸模组正常运行所必需");
                if (item.getType()!="Enum") continue;
                local tableForPage = key=="Language" ? language : (modID in choices ? choices[modID] : null);
                if (tableForPage==null) continue;
                local display={};
                foreach (v in item.Array) if (v in tableForPage) display[v] <- tableForPage[v];
                if (display.len()>0) item.Data.zhChoices <- display;
            }
        }
    }
});
