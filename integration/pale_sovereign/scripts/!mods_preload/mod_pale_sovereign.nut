::PaleSovereign <- {
    ID = "scenario.pale_sovereign",
    Chief = "background.pale_necromancer",
    ChiefScript = "scripts/skills/backgrounds/pale_necromancer_background",
    ChiefName = "亡灵法师导师",
    RosterLimit = 24,
    CombatLimit = 9,
    ScourgeRosterLimit = 24,
    ScourgeCombatLimit = 13,
    ChampionUndeadLimit = null,
    ReserveLimit = 60,
    Oath = { None = 0, Champion = 1, Scourge = 2 },
    OathNames = ["尚未立誓", "亡灵勇士", "亡灵天灾"],
    Battle = null,
    Endings = {
        Champion = "当这支令诸邦闻风丧胆的战团最终散去，%name% 并没有像人们期盼的那样重归隐匿，而是带着那尊由无数古老战魂浇筑而成的不朽勇士，独自踏入了北方终年不散的苍茫迷雾。数月之间，世间再无他的音讯，直到那个大雪纷飞的寒夜——当年联手围剿他的几座领主城堡与圣殿，相继在一夜之间化作了死寂无声的空城。寥寥几位逃出火海的幸存者在酒馆里发疯般地尖叫，说他们看见漫天幽蓝魂火映亮了漆黑的夜空，一道披着残破古甲、周身缠绕黄铜锁链的枯骨身影只身踏碎了包铁城门，所过之处铁骑尽碎；而那位早已“死去”的亡灵法师导师，就静静站在尸山血海之后，拄着骸骨权杖冷冷地注视着一切。自那以后，再没有哪位领主敢轻言圣火足以净化尘世，人们只在私下里颤抖着相传：苍白之主从未真正离去，他的勇士仍在暗影中静候下一次清算。",
        Scourge = "战团的旗帜缓缓落下之时，尘世真正的噩梦才刚刚拉开帷幕。%name% 将多年征战积攒下来的防腐尸骸尽数启封，在荒野深处挥动千魂法杖，带着绵延数里的亡者大军重返当年将他逼入绝境的旧地。这一次，没有仓皇的逃亡，也没有半分怜悯。曾经高举圣火围剿他的领主、牧师与披甲执锐的重装骑士，在无穷无尽的尸潮、蔓延不绝的诅咒与震耳欲聋的尸爆面前，显得如此脆弱而可笑。坚固的高墙在漫天飞舞的残肢与腐毒雾霭中轰然倒塌，昔日的焦土彻底沦为死者的国度。数十年过去，那片领地再也没有升起过一缕炊烟；偶有迷路的旅人误入终年笼罩在灰雾中的荒原，仍能听见风中传来成千上万具枯骨行军的咔哒声。而 %name% 的名讳，从此成为诸邦典籍中严令抹去、却无人敢忘的永恒禁忌。",
        Bad = "圣火、长矛与不知疲倦的猎巫人，终究还是追上了这具从荒冢深处爬出的残躯。在一座荒废已久、屋顶坍塌的乡间教堂外，%name% 耗尽了体内最后一丝幽蓝魂火，亲眼看着身旁的枯骨守卫在熊熊烈焰与圣水之中寸寸崩碎。他曾以为自己早已战胜了死亡，可当冰冷的箭矢贯透胸膛时，凡人血肉的脆弱依然无情地拽住了他的脚步。这一次，没有无人问津的荒冢供他喘息，也没有新的古老契约能将他从深渊拉回尘世。烈火很快吞没了他破旧的巫师袍，连同那柄相伴已久的骷髅法杖一起化作漫天飞灰。不久之后，教堂的钟声重新敲响，各地的领主举杯欢庆旧日噩梦的彻底终结；只是每逢寒冬深夜，荒野的冷风掠过那片焦黑的废墟时，路过的守夜人仍总觉得耳边回荡着一声沙哑而不甘的低语。",
        Ascend = "那场在荒野深夜举行的登神仪式没有任何活人得以近观，诸邦的史官们只记得，那一夜天地骤暗，寒风如泣，从北方终年积雪的冻土到南方炽热的荒漠，世间所有墓园与古冢里的枯骨都曾挣脱泥土，齐齐向着同一个方向俯首跪拜。%name% 在滔天的幽蓝魂火中彻底燃尽了那具曾被圣火灼伤、在泥泞里挣扎求生的凡人躯壳，以纯粹而永恒的苍白神火重塑了不朽之躯。昔日领主的围剿、圣职的追杀、仇恨与尘世王朝的兴衰更迭，在如今的他眼中早已渺小得如同脚下微尘。自那以后，酒馆与教堂里再无所谓“亡灵法师”的传闻——有的只是一位高居死寂王座之上、俯瞰众生的苍白之神。每当生者闭上双眼、灵魂坠入永恒黑暗的那一刻，耳边听见的最后一阵低语，都是他冷酷而威严的名讳。"
    },
    ItemDir = "scripts/items/",
    SkillDir = "scripts/skills/"
};

::PaleSovereign.Mod <- ::Hooks.register("mod_pale_sovereign", "2.0.0", "亡灵主宰");
::PaleSovereign.Mod.require("mod_local_rules >= 1.6.9");
::Hooks.registerJS("ui/mods/pale_sovereign.js");
::Hooks.registerCSS("ui/mods/pale_sovereign.css");
::Hooks.registerJS("ui/mods/pale_wyvern_tack.js");
::Hooks.registerJS("ui/mods/pale_promotion.js");
::Hooks.registerCSS("ui/mods/pale_promotion.css");
::Hooks.registerJS("ui/mods/pale_inspectors.js");
::Hooks.registerCSS("ui/mods/pale_inspectors.css");
::Hooks.registerJS("ui/mods/pale_ledger.js");
::Hooks.registerCSS("ui/mods/pale_ledger.css");
::Hooks.registerJS("ui/mods/pale_craft.js");
::Hooks.registerCSS("ui/mods/pale_craft.css");
::Hooks.registerJS("ui/mods/pale_faction.js");
::Hooks.registerCSS("ui/mods/pale_faction.css");
::Hooks.registerJS("ui/mods/pale_mounts.js");
::Hooks.registerCSS("ui/mods/pale_mounts.css");
::Hooks.registerJS("ui/mods/pale_mount_bar.js");
::Hooks.registerCSS("ui/mods/pale_mount_bar.css");
::Hooks.registerJS("ui/mods/pale_flight.js");
::Hooks.registerCSS("ui/mods/pale_flight.css");
::Hooks.registerJS("ui/mods/pale_formation.js");
::Hooks.registerCSS("ui/mods/pale_formation.css");

::PaleSovereign.Mod.queue(">mod_msu", function()
{
    ::PaleSovereign.MSU <- ::MSU.Class.Mod("mod_pale_sovereign", "2.0.0", "亡灵主宰");
    local page = ::PaleSovereign.MSU.ModSettings.addPage("Crusaders", "圣教军扩展");
    page.addBooleanSetting("PaleCrusaders_Enabled", true,
        "启用圣教军阵营与净世圣廷",
        "在中后期引入与北方贵族结盟的宿敌阵营「净世圣教军」、近镇营地及传奇总部「净世圣廷」。");
    page.addBooleanSetting("PaleCrusaders_AllOrigins", false,
        "在全部起源中启用圣教军",
        "开启后，其他常规起源战役也会生成圣教军与净世圣廷挑战。");
    page.addRangeSetting("PaleCrusaders_Intensity", 1.0, 0.5, 2.0, 0.1,
        "圣教军部队资源强度倍率",
        "缩放圣教军野外巡逻队与围剿猎杀队的生成资源倍率（默认 1.0）。");
    page.addRangeSetting("PaleCrusaders_DayFallback", 0, 0, 250, 5,
        "无危机天数兜底触发",
        "设为大于 0 的天数（如 110）时，若战役关闭了终局危机或达到该天数，也会进入全面围剿阶段；为 0 时仅在首场终局危机结束后由《净世讨伐敕令》触发。");
    page.addBooleanSetting("PaleCrusaders_EnhanceDavkul", true,
        "达库尔崛起高阶祭司被动增强",
        "开启后，「达库尔崛起」的先驱、先知与大祭司获得契合风格的背景专属被动特技。");

    local factionPage = ::PaleSovereign.MSU.ModSettings.addPage("FactionRework", "阵营与活态世界");
    foreach (row in [
        ["NobleCitadels", "北方家族主堡", "每家一座主堡，新增附属设施、皇家比武和双首领守军。"],
        ["SouthernCities", "南方城邦与御苑", "为每座城邦增设御苑、物资运输与双首领守军。"],
        ["GoblinEcology", "地精王庭三兽生态", "新战役开始即可攻打地精王庭。关闭后恢复原有解锁条件。"],
        ["GoblinPaleDiplomacy", "暗夜密约与暗影议事厅", "仅亡灵主宰起源且开启地精生态时可用。"],
        ["CrusaderLink", "净世圣廷联动", "圣廷出现后开放三类设施、巡边和联防，独立于圣教军原有开关。"],
        ["CrisisLink", "天灾与事件联动", "启用四大天灾联动和新增战役事件与合同变数。"],
        ["DavkulLink", "达库尔村落与押运", "开启灯下点名、无灯夜和归来者的口供，保留原有的达库尔战役。"]
    ]) factionPage.addBooleanSetting("FactionRework_" + row[0], true, row[1], "新战役开始时锁定。" + row[2]);
    factionPage.addRangeSetting("PaleRetinueLimit", 1, 1, 6, 1, "全团随军上限", "要塞征调、冥卫团、首都巡逻队和地精军事贡赋共用。");
    factionPage.addRangeSetting("PaleRetinueHireDays", 10, 10, 90, 1, "整队雇佣冷却（天）", "王庭付费分队、冥卫团和巡逻队随军征调全团共用。雇佣成功时确定下次日期，提前归建或战败不重置。免费军事贡赋、剧情援军和单人招募不受影响。");
    factionPage.addRangeSetting("PaleRetinueHireTerm", 15, 1, 90, 1, "付费随军服役天数", "王庭付费分队、亡灵古堡冥卫团和付费征调的巡逻队共用。到期归建，冷却结束后可提前换队。仅新雇佣生效。");
    local diffPage = ::PaleSovereign.MSU.ModSettings.addPage("Difficulty", "起源难度");
    diffPage.addEnumSetting("PaleDiff_Preset", "标准强化", ["关闭", "温和", "标准强化", "高难灾厄", "自定义"],
        "天数递增难度档位",
        "仅「亡灵主宰」起源生效。前 30 天保护，第 31 天起缓增，第 50 至 100 天加速，之后放缓，至第 350 天封顶。\n\n「标准强化」：第 100 / 200 / 350 天分别为 +95% / +133% / +164%；「温和」取 65%，「高难灾厄」取 150%。净世圣教军取自身后期增幅与本项的较高值，不叠加。修改后对新生成部队与重刷营地生效。");
    diffPage.addRangeSetting("PaleDiff_CustomIntensity", 100, 0, 200, 5,
        "自定义额外增幅强度",
        "仅当难度档位选为「自定义」时生效。100% 等同「标准强化」，150% 等同「高难灾厄」，0% 等同「关闭」。");
    diffPage.addBooleanSetting("PaleDiff_SoftCapOverflow", true,
        "敌军规模上限与溢出转冠军",
        "标准强化下，第 50 至 100 天折算起点由 900 渐升至 1188，超出部分按 40% 计入兵力。营地上限由 1500 渐升至 1980，游荡与合同由 1100 渐升至 1452。溢出每 30 点使冠军率 +1%（上限 +24%，野兽除外）。");
    diffPage.addBooleanSetting("PaleDiff_LateStatTemper", true,
        "极后期溢出单体属性微增",
        "溢出资源达到 100 起，常规敌军（不含首领）按溢出量获得 1–5 阶「苍白宿敌淬炼」：每阶最大生命值 +3%，近/远攻、近战防御与远程防御各 +1。");
    diffPage.addBooleanSetting("PaleDiff_ContractScaling", true,
        "合同与冥府军令同步增幅",
        "常规合同与冥府军令按当前天数额外增幅的 75% 同步递增；竞技场、亡灵古堡攻城与传奇地点不受影响。");
});

// 骑兵系统（活人骑乘对全部战役开放，不受起源和 AC 门控）。
// 底层契约先载入；战斗钩子放在 Late，等各模组的技能与角色钩子都就位；
// mount_modules 下的文件自动逐个载入，后续模块各写各的文件，不改这里。
::PaleSovereign.Mod.queue([">mod_msu", ">mod_local_rules", ">mod_modular_vanilla", ">mod_dynamic_perks", ">mod_reforged"], function()
{
    ::include("pale_sovereign/mounts");
    ::include("pale_sovereign/mounts_traits");
    ::include("pale_sovereign/mounts_trait_combat");
    ::PaleSovereign.Mounts.registerPerks();
    ::include("pale_sovereign/flight");
});

::PaleSovereign.Mod.queue([">mod_msu", ">mod_local_rules", ">mod_modular_vanilla", ">mod_dynamic_perks", ">mod_reforged", ">mod_local_necromancy_companions", ">mod_AC", ">mod_stronghold", ">mod_EIMO"], function()
{
    foreach (file in [
        "mounts_charge",
        "mounts_hooks",
        "mounts_settlement",
        "mounts_content",
        "mounts_pets",
        "mounts_coffins",
        "mounts_raise",
        "mounts_enemies",
        "champion_names",
        "mounts_ai",
        "mounts_ai_tactics",
        "mounts_ai_crusader",
        "mounts_ai_strike",
        "mounts_ai_turn",
        "mounts_ai_autopilot",
        "fire_ai",
        "mounts_ui",
        "mounts_visuals"
    ])
        ::include("pale_sovereign/" + file);
    local modules = ::IO.enumerateFiles("pale_sovereign/mount_modules");
    if (modules != null)
    {
        local moduleSet = {};
        foreach (file in modules)
            moduleSet[file] <- true;
        local orderedFlightModules = [
            "pale_sovereign/mount_modules/wyverns",
            "pale_sovereign/mount_modules/flying_raptors_vultures",
            "pale_sovereign/mount_modules/flying_pegasus_gryphons",
            "pale_sovereign/mount_modules/flying_bats_endgame"
        ];
        local loadedModules = {};
        foreach (file in orderedFlightModules)
        {
            if (file in moduleSet)
            {
                loadedModules[file] <- true;
                ::include(file);
            }
        }
        foreach (file in modules)
        {
            if (!(file in loadedModules))
                ::include(file);
        }
    }
    if ("Mounts" in ::PaleSovereign && "ash_vulture" in ::PaleSovereign.Mounts.Mounts)
    {
        local M = ::PaleSovereign.Mounts;
        if ("FireproofMounts" in M && M.FireproofMounts != null)
            M.FireproofMounts.ash_vulture <- true;
        local av = M.Mounts.ash_vulture;
        av.FireLossMult = 1.0;
        if ("TraitText" in av && typeof av.TraitText == "array")
            av.TraitText = av.TraitText.filter(@(_, line) typeof line != "string" || line.find("易燃：") != 0);
    }
    if ("FH" in ::PaleSovereign && ::PaleSovereign.FH.Ready) ::include("pale_sovereign/faction_mount_link");
    local psFiles = ::IO.enumerateFiles("pale_sovereign");
    local psSet = {};
    if (psFiles != null)
        foreach (f in psFiles)
            psSet[f] <- true;
    foreach (file in [
        "flight_hooks",
        "flight_charge",
        "flight_ai",
        "flight_visuals",
        "flight_juvenile_tack",
        "flight_wyvern_body",
        "flight_skill_fx",
        "flight_ui",
        "mounts_formation_charge"
    ])
    {
        local path = "pale_sovereign/" + file;
        if (psFiles == null || (path in psSet))
            ::include(path);
    }
}, ::Hooks.QueueBucket.Late);

::PaleSovereign.Mod.queue([">mod_dynamic_perks", ">mod_reforged"], function()
{
    ::PaleSovereign.Mounts.registerPerkGroup();
    ::PaleSovereign.Mounts.installNavigatorHooks();
}, ::Hooks.QueueBucket.AfterHooks);

::PaleSovereign.Mod.queue([">mod_local_necromancy_companions", ">mod_dynamic_perks", ">mod_AC", ">mod_reforged", ">mod_stronghold", ">mod_pandoras_hobby", ">mod_conquest", ">mod_davkul_rising"], function()
{
    if (!::BGP.HasAC)
        return;
    foreach (file in ["company", "combat", "souls", "faction_souls", "sites", "undead_recruits", "undead_lore", "guard_lore", "undead_perks", "tier_data", "tier_ranged_data", "tier_promotion", "tier_ledger", "events", "hooks", "events_filter", "champion_ai", "battle_loading", "loading", "ambition_data", "ambitions", "battle_rewards", "tier_combat", "tier_ranged_combat", "lich", "undead_events", "soulbound", "battle_art", "embalm_craft", "ledger_pages", "reserve_ops", "jade_ops", "scourge_refine", "chain_ops", "pet_inspector", "living_bond", "living_events"])
        ::include("pale_sovereign/" + file);
    ::include("pale_sovereign/formation_ai");
    if ("Stronghold" in ::getroottable())
        foreach (file in ["stronghold", "castle_services", "castle_armor", "castle_siege", "castle_rites", "castle_forge"])
            ::include("pale_sovereign/" + file);
    if ("Conquest" in ::getroottable())
        foreach (file in ["conquest", "conquest_governor"])
            ::include("pale_sovereign/" + file);
    if ("Stronghold" in ::getroottable() || "Conquest" in ::getroottable())
    {
        ::include("pale_sovereign/castle_garrison");
        ::include("pale_sovereign/pale_contracts");
    }
    if ("PandorasHobby" in ::getroottable())
        ::include("pale_sovereign/followers");
    if ("HumanSlaveCapture" in ::getroottable())
        ::include("pale_sovereign/captives");
    if (::Hooks.hasMod("mod_pale_soundtrack"))
        ::include("pale_soundtrack/activate");
    foreach (file in ["species_balance", "crusader_config", "crusader_items", "crusader_fx", "crusader_world", "crusader_events", "crusader_davkul_buff"])
        ::include("pale_sovereign/" + file);
    ::include("pale_sovereign/faction_bridge");
    ::include("pale_sovereign/faction_story_data");
    if ("Conquest" in ::getroottable()) ::include("pale_sovereign/faction_governance");
    if (::PaleSovereign.FH.Ready)
        foreach (file in ["faction_economy", "faction_hub_core", "faction_facilities", "faction_rosters", "faction_logistics", "faction_tactical", "faction_bosses", "faction_magic", "faction_battles", "faction_rewards", "faction_intel", "faction_orders", "faction_formations", "faction_wild_rosters", "faction_field_watch", "faction_power", "faction_crisis", "faction_war", "faction_border", "faction_court", "faction_retinue", "faction_shop", "faction_recruits", "faction_goblins", "faction_heraldry", "faction_targets", "faction_encounters", "faction_stories", "faction_job_targets", "faction_contracts", "faction_job_battles", "faction_bids", "faction_sabotage", "faction_market", "faction_games", "davkul_hub_link", "faction_ui", "faction_ui_map", "faction_ui_jobs", "faction_ui_services", "faction_court_services","faction_campaign_records","faction_objectives","faction_regions"])
            ::include("pale_sovereign/" + file);
    ::include("pale_sovereign/difficulty_scaling");
    ::include("pale_sovereign/ui_inspectors");
    ::include("pale_sovereign/ledger_ui");
    if ("HumanSlaveCapture" in ::getroottable() && "AC" in ::getroottable())
        ::include("pale_sovereign/acquisition_camp");
});

// Install Headless Rider outermost head-hit negation and Pale Sovereign day-scaling hooks in VeryLate
// (after Late mounts_hooks/mounts_enemies & Reforged/MV/DynamicSpawns hooks, before AfterHooks finalization).
::PaleSovereign.Mod.queue([">mod_local_necromancy_companions", ">mod_AC", ">mod_reforged", ">mod_modular_vanilla", ">mod_dynamic_spawns"], function()
{
    if ("installHeadlessRiderHooks" in ::PaleSovereign)
        ::PaleSovereign.installHeadlessRiderHooks();
    if ("applyVanillaReforgedMusic" in ::PaleSovereign)
        ::PaleSovereign.applyVanillaReforgedMusic();
    if ("Difficulty" in ::PaleSovereign && ::PaleSovereign.Difficulty != null && "installVeryLateHooks" in ::PaleSovereign.Difficulty)
        ::PaleSovereign.Difficulty.installVeryLateHooks();
}, ::Hooks.QueueBucket.VeryLate);

// Register Soulbound, Permanent Undead, and Crusader DynamicSpawns/PerkGroups in AfterHooks.
::PaleSovereign.Mod.queue([">mod_local_necromancy_companions", ">mod_AC", ">mod_reforged", ">mod_dynamic_perks", ">mod_dynamic_spawns"], function()
{
    if ("registerSoulboundPerkGroups" in ::PaleSovereign)
        ::PaleSovereign.registerSoulboundPerkGroups();
    if ("registerUndeadPerkGroups" in ::PaleSovereign)
        ::PaleSovereign.registerUndeadPerkGroups();
    if ("installConsecratedHookTree" in ::PaleSovereign)
        ::PaleSovereign.installConsecratedHookTree();
    ::include("pale_sovereign/crusader_spawns");
    if ("installCrusaderDetachmentHooks" in ::PaleSovereign)
        ::PaleSovereign.installCrusaderDetachmentHooks();
    if ("AC_PH_Compat" in ::getroottable() && ::AC_PH_Compat != null && "registerFlightPets95Plus" in ::AC_PH_Compat)
        ::AC_PH_Compat.registerFlightPets95Plus();
    if ("Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts && "installAfterHooks" in ::PaleSovereign.Mounts.Enemies)
        ::PaleSovereign.Mounts.Enemies.installAfterHooks();
    if ("Flight" in ::PaleSovereign && ::PaleSovereign.Flight != null && "installWorldAfterHooks" in ::PaleSovereign.Flight)
        ::PaleSovereign.Flight.installWorldAfterHooks();
    if ("Difficulty" in ::PaleSovereign && ::PaleSovereign.Difficulty != null && "installAfterHooks" in ::PaleSovereign.Difficulty)
        ::PaleSovereign.Difficulty.installAfterHooks();
}, ::Hooks.QueueBucket.AfterHooks);

::PaleSovereign.Mod.queue([">mod_local_rules", ">mod_autopilot_new"], function()
{
    if (::BGP.HasAC && "Autopilot" in ::BGP)
        ::include("pale_sovereign/autopilot");
});

::PaleSovereign.Mod.queue(">bbfusion_framework", function()
{
    if (!("BBFusion" in ::getroottable()) || !("IsEligible" in ::BBFusion))
        return;
    local eligible = ::BBFusion.IsEligible;
    ::BBFusion.IsEligible = function( _item )
    {
        if (_item != null)
        {
            local id = _item.getID();
            // 1.6.15：只排除初生骷髅法杖；蜕变后的骸骨权杖 / 千魂法杖是红装，参与融合
            if ("FH" in ::PaleSovereign && "MakingKit" in ::PaleSovereign.FH)
            {
                local f = ::PaleSovereign.FH;
                if (f.MakingKit != null && ::IO.scriptFilenameByHash(_item.ClassNameHash) == f.MakingKit) return false;
                if (f.isCopy(_item)) return false;
            if ("goblinsAllowed" in f && ("FH_GoblinFit" in _item.m) && _item.m.FH_GoblinFit && !f.goblinsAllowed(_item)) return false;
            }
            if (id == "weapon.pale_staff")
                return false;
            if ("PaleReplica" in _item.m && _item.m.PaleReplica)
                return false;
            // 坐骑与坐骑护甲是固定属性
            if ("Mounts" in ::PaleSovereign && ::PaleSovereign.Mounts.isMountGear(_item))
                return false;
        }
        return eligible(_item);
    };
    if ("ApplyFusionArmorItem" in ::BBFusion)
    {
        local applyArmorStats = ::BBFusion.ApplyFusionArmorItem;
        ::BBFusion.ApplyFusionArmorItem = function( _item, _stats, _properties = null )
        {
            if (_item == null || _stats == null || !("PaleGildedBonus" in _item.m) || !::BBFusion.IsEligible(_item))
                return applyArmorStats(_item, _stats, _properties);
            // Fusion rebuilds durability from its own base. Keep the soul furnace bonus outside that base.
            local condition = _item.m.Condition;
            local maximum = _item.m.ConditionMax;
            local bonus = _item.m.PaleGildedBonus;
            _item.m.ConditionMax -= bonus;
            _item.m.Condition = ::Math.minf(condition, _item.m.ConditionMax);
            local result;
            try { result = applyArmorStats(_item, _stats, _properties); }
            catch (e)
            {
                _item.m.ConditionMax = maximum;
                _item.m.Condition = condition;
                throw e;
            }
            _item.m.ConditionMax += bonus;
            _item.m.Condition = ::Math.minf(condition, _item.m.ConditionMax);
            return result;
        };
    }
});
