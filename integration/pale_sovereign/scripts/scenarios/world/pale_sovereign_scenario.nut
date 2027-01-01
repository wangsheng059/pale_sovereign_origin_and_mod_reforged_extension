this.pale_sovereign_scenario <- ::inherit("scripts/scenarios/world/starting_scenario", {
    m = {},
    function create()
    {
        this.m.ID = ::PaleSovereign.ID;
        this.m.Name = "亡灵主宰";
        this.m.Description = "[p=c][img]gfx/ui/events/pale_sovereign.png[/img][/p][p]世人以为你的名讳早已随那场围剿化作寒灰，却不知腐土之下，连死亡本身也在听候低语。你在无名荒冢的断碑间拾回了失落的古咒，又从一口铁链崩断的石棺里，唤起了那具不肯安息的荒坟守卫。如今伴你出冢的，唯有这副残骨与两名贪财的掘墓人——活人总爱遗忘枯骨的仇怨，那便让沉眠的死者重披锈甲，将这片尘世重新拖入苍白寂静。\n\n[color=#bcad8c]开局：[/color] 亡灵法师导师、一具残破的荒坟守卫、两名盗墓贼与两根缚魂锁链。只有导师能装备初生骷髅法杖，法杖会随誓约蜕变。\n[color=#bcad8c]誓约抉择：[/color] 导师学会首个路线独有特技时永久立誓，另一条路线随之封闭。\n[color=#bcad8c]亡灵勇士：[/color] 以缚魂锁链标记强敌（不限血量，敌阵会挂「可缚之魂」提示），战后注魂强化棺中勇士、吞噬特质或继承名器；荒坟守卫并肩十胜后可晋升尸妖王，常驻亡灵 7 级后可升阶为骷髅王、尸山巨像等中/高阶形态。\n[color=#bcad8c]亡灵天灾：[/color] 全队可消耗防腐尸骸投掷尸弹，落地尸体可直接复活或引爆；导师可用「缚魂锁链」标记敌方亡灵精锐，击杀并获胜后消耗一根锁链收编为锁魂者（每类限 1 名，飞升后不限），并册封魂玉统领率领大规模亡者战阵。\n[color=#bcad8c]常驻亡灵：[/color] 不领薪水、不吃粮食、免疫士气，但生命值不会自愈；每名皆有随机外貌、头衔、身世与专属亡灵特技组，两条路线均不限数量。\n[color=#bcad8c]防腐尸骸：[/color] 每场胜利自动封存战场合格遗骸（天灾路线每 2 具封存 1 点，未立誓与勇士路线每 3 具封存 1 点），初始上限 60 点。有受伤常驻亡灵时每日为每名受伤者消耗 1 点，修补 30% 生命值。\n[color=#bcad8c]亡者营地：[/color] 点击大地图顶栏名册按钮左侧的营地按钮打开亡者营地，管理防腐尸骸、缚魂锁链与古代魂玉；攻破古代遗址后自动弹出「遗址古藏」结算，立誓后可在战场或遗址附近耗 4 点防腐尸骸征召常驻亡灵（完成野心「死者的队列」后降为 3 点）。\n[color=#bcad8c]死者王国与飞升：[/color] 可在荒野修建亡灵古堡抵御讨伐，攻占城池统治收税或屠城征兵；导师成长至后期将迎来飞升仪式，不同路线与抉择导向不同结局。\n[color=#bcad8c]战团编制：[/color] 名册上限 24 人。未立誓与勇士路线每场部署 9 人；天灾路线 13 人，完成「禁忌的初窥」后 14 人，飞升后 16 人。饰品宠物与临时复活/召唤亡灵不占编制。\n[color=#bcad8c]世人的戒心：[/color] 贵族、誓约者、圣职者、猎巫人、骑士、剑术大师与统帅不愿加入你的战团。\n[color=#bcad8c]夜行者：[/color] 夜间战斗时导师决心 +20；大地图夜间视野惩罚减半。\n[color=#bcad8c]化身：[/color] 亡灵法师导师无法解雇；若导师阵亡，战役即告结束。[/p]";
        this.m.Difficulty = 2;
        this.m.Order = 108;
        this.m.IsFixedLook = false;
        this.m.RF_RebuildPerkTreeAfterSpawn <- false;
    }

    function isValid()
    {
        return ::BGP.HasAC;
    }

    function onInit()
    {
        ::PaleSovereign.applyRosterLimits();
        if ("syncCaptiveChampionsOnRoster" in ::PaleSovereign)
            ::PaleSovereign.syncCaptiveChampionsOnRoster();
    }

    function onSpawnAssets()
    {
        local s = ::PaleSovereign;
        local chief = s.spawnBrother("pale_necromancer_background", ["armor/wizard_robe", "weapons/pale_staff"], 13);
        chief.getSkills().add(::new("scripts/skills/traits/player_character_trait"));
        chief.getFlags().set("IsPlayerCharacter", true);
        chief.getFlags().set("PaleChief", true);
        s.nameChief(chief);
        chief.getItems().equip(s.makeGuard(true));
        chief.getSkills().update();
        local robbers = [
            s.spawnBrother("graverobber_background", ["armor/thick_tunic", "weapons/militia_spear", "shields/wooden_shield"], 4),
            s.spawnBrother("graverobber_background", ["armor/thick_tunic", "weapons/knife", "tools/throwing_net"], 5)
        ];
        local stories = [
            "%name% 曾是墓园里的老手，为了一袋来路不明的金币，亲手替导师撬开了那座无名荒冢的石门。亲眼见过旧棺掀开的那一幕后，他明白跟着活人领主卖命，远不如替死人干活稳妥。",
            "%name% 因盗掘贵族陵墓被全境通缉，走投无路时撞见了重返人间的导师。他不在乎雇主还有没有心跳，只要工钱按时到手、车厢里的大家伙别半夜爬出来咬他就行。"
        ];
        foreach (i, bro in robbers)
        {
            local background = bro.getBackground();
            background.m.RawDescription = stories[i];
            background.buildDescription(true);
        }
        ::World.Flags.set("Pale.IntroPending", 1);
        s.addMaterials("chain", 2);
        local stash = ::World.Assets.getStash();
        stash.add(::new("scripts/items/supplies/bread_item"));
        stash.add(::new("scripts/items/supplies/ground_grains_item"));
        ::World.Assets.m.BusinessReputation = 0;
    }

    function onSpawnPlayer()
    {
        local start = null;
        foreach (town in ::World.EntityManager.getSettlements())
        {
            if (town.isMilitary() || town.isIsolatedFromRoads())
                continue;
            local tile = town.getTile();
            for (local d = 0; d < 6; ++d)
            {
                if (!tile.hasNextTile(d))
                    continue;
                local next = tile.getNextTile(d);
                if (!next.IsOccupied && next.HasRoad)
                {
                    start = next;
                    break;
                }
            }
            if (start != null)
                break;
        }
        if (start == null)
            start = ::World.EntityManager.getSettlements()[0].getTile();
        ::World.State.m.Player = ::World.spawnEntity("scripts/entity/world/player_party", start.Coords.X, start.Coords.Y);
        ::World.Assets.updateLook(1);
        ::World.getCamera().setPos(::World.State.m.Player.getPos());
    }

    function onUpdateHiringRoster( _roster )
    {
        foreach (bro in clone _roster.getAll())
            if (::PaleSovereign.isRejected(bro.getBackground().getID()))
                _roster.remove(bro);
    }

    function onBattleWon( _combatLoot )
    {
        if ("FH" in ::PaleSovereign && "inContest" in ::PaleSovereign.FH && ::PaleSovereign.FH.inContest()) return;
        ::PaleSovereign.onVictory(_combatLoot);
    }

    function onCombatFinished()
    {
        return ::PaleSovereign.chief() != null;
    }
});
