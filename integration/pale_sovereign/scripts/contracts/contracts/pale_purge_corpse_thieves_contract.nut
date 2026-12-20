// Contract B3 (Undead City / Ruled Town, 1-2 Skulls): Purge Corpse-Thieves / Expand Corpse Supply ("肃清盗尸群")
// Rewards: Crowns + 10-18 Embalmed Corpses + immediately refreshes city's undead recruitPool for free
//          with +1~+2 bonus starting levels on that batch (or 1 Bound Skeleton/Archer + 1 Salt on Mode 1 towns).
this.pale_purge_corpse_thieves_contract <- this.inherit("scripts/contracts/pale_nether_contract", {
    m = {
        Title = "肃清盗尸群"
    },

    function create()
    {
        this.m.Title = "肃清盗尸群";
        this.pale_nether_contract.create();
        this.m.Type = "contract.pale_purge_corpse_thieves";
        this.m.Name = "肃清盗尸群";
    }

    function start()
    {
        this.setupPalePayment(460);
        this.contract.start();
    }

    function createStates()
    {
        this.m.States.push({
            ID = "Offer",
            function start()
            {
                local sk = this.Contract.getSkulls();
                local home = (this.Contract.m.Home != null && !this.Contract.m.Home.isNull()) ? this.Contract.m.Home.get() : null;
                local isUndeadCity = home == null || ::PaleSovereign.conquestMode(home) == 2;
                local bonusLv = sk >= 2 ? 2 : 1;
                local extraLine = isUndeadCity
                    ? "立即免费刷新%home%常驻亡灵待选名册，且本批新征召亡灵起始等级 +" + bonusLv
                    : "额外夺回 1 具受缚骷髅/骷髅射手与 1 袋矿盐";
                this.Contract.m.BulletpointsObjectives = [
                    "清剿潜入%home%近郊墓园偷盗遗骸的盗尸群",
                    "返回%home%回填墓穴尸库"
                ];
                this.Contract.m.BulletpointsPayment = [
                    "完事后获得 %payment% 克朗与 " + (10 + (sk - 1) * 4) + "–" + (14 + (sk - 1) * 4) + " 点防腐尸骸",
                    extraLine
                ];
                this.Contract.setScreen("Task");
            }

            function end()
            {
                local sk = this.Contract.getSkulls();
                local party = ::PaleSovereign.spawnCorpseThievesParty(this.Contract, this.Contract.m.Home.get(), sk);
                if (party != null)
                    this.Contract.m.Target = ::WeakTableRef(party);
                ::World.Contracts.setActiveContract(this.Contract);
            }
        });

        this.m.States.push({
            ID = "Running",
            function start()
            {
                if (this.Contract.m.Target != null && !this.Contract.m.Target.isNull() && this.Contract.m.Target.isAlive())
                {
                    local p = this.Contract.m.Target.get();
                    p.getSprite("selection").Visible = true;
                    p.setOnCombatWithPlayerCallback(this.onTargetAttacked.bindenv(this));
                    this.Contract.m.BulletpointsObjectives = [
                        "剿灭在" + this.Contract.m.Home.getName() + "墓园外徘徊的【" + p.getName() + "】"
                    ];
                }
            }

            function update()
            {
                if (this.Contract.m.Target == null || this.Contract.m.Target.isNull() || !this.Contract.m.Target.isAlive())
                {
                    this.Contract.setScreen("ThievesSlain");
                    ::World.Contracts.showActiveContract();
                    this.Contract.setState("Return");
                }
            }

            function onTargetAttacked( _dest, _isPlayerAttacking = true )
            {
                ::World.Contracts.showCombatDialog(_isPlayerAttacking);
            }
        });

        this.m.States.push({
            ID = "Return",
            function start()
            {
                this.Contract.m.BulletpointsObjectives = [
                    "押送缴获尸骸返回" + this.Contract.m.Home.getName()
                ];
                if (this.Contract.m.Home != null && !this.Contract.m.Home.isNull())
                    this.Contract.m.Home.getSprite("selection").Visible = true;
            }

            function update()
            {
                if (this.Contract.isPlayerAt(this.Contract.m.Home))
                {
                    this.Contract.setScreen("Success1");
                    ::World.Contracts.showActiveContract();
                }
            }
        });
    }

    function createScreens()
    {
        this.importScreens(::Const.Contracts.Overview);

        this.m.Screens.push({
            ID = "Task",
            Title = this.m.Title,
            Text = "[img]gfx/ui/events/pale/town_cemetery.jpg[/img]城外墓园昨夜被刨开了十几座新冢，连防腐盐缸都被砸碎了好几口。守墓骷髅顺着拖拽血迹追出数里，发现是一群闻风而至的盗尸贼与食尸恶兽正在分食、盗运城中储备的尸源。\n\n“竟敢在苍白之主的领地偷坟掘墓——把这些不知死活的东西连同它们偷走的尸体一并装回我们的盐车！”",
            Image = "",
            List = [],
            ShowEmployer = true,
            ShowDifficulty = true,
            ShowPayment = true,
            Options = [
                {
                    Text = "出城清剿，连本带利收回来。",
                    function getResult()
                    {
                        this.Contract.setState("Running");
                        return 0;
                    }
                },
                {
                    Text = "暂置案头，稍后再议。",
                    function getResult()
                    {
                        return 0;
                    }
                },
                {
                    Text = "撤下这道军令。",
                    function getResult()
                    {
                        ::World.Contracts.removeContract(this.Contract);
                        if (::World.State.getTownScreen() != null)
                            ::World.State.getTownScreen().updateContracts();
                        return 0;
                    }
                }
            ],
            function start() {}
        });

        this.m.Screens.push({
            ID = "ThievesSlain",
            Title = "盗尸群伏诛",
            Text = "[img]gfx/ui/events/pale/town_cemetery.jpg[/img]盗尸群尽数倒在了乱葬岗边。不仅被盗的盐封遗骸完璧归赵，盗尸贼本身的躯壳也成了上好的新添库存。",
            Image = "",
            List = [],
            Options = [
                {
                    Text = "装车回城。",
                    function getResult()
                    {
                        return 0;
                    }
                }
            ],
            function start() {}
        });

        this.m.Screens.push({
            ID = "Success1",
            Title = "尸库充盈",
            Text = "[img]gfx/ui/events/pale/conquest_recruit.jpg[/img]大批完整的尸骸被重新抬入城中地窖分类登记，待选的常驻亡灵队列顿时焕然一新。",
            Image = "",
            Characters = [],
            List = [],
            ShowEmployer = true,
            Options = [
                {
                    Text = "甚好。",
                    function getResult()
                    {
                        ::World.Contracts.finishActiveContract();
                        return 0;
                    }
                }
            ],
            function start()
            {
                if (this.Contract.m.Flags.get("PaleRewarded") == true)
                    return;
                this.Contract.m.Flags.set("PaleRewarded", true);
                local S = ::PaleSovereign;
                local home = this.Contract.m.Home.get();
                local sk = this.Contract.getSkulls();
                local pay = this.Contract.m.Payment.getOnCompletion();
                if (pay > 0)
                {
                    ::World.Assets.addMoney(pay);
                    this.List.push({ id = 10, icon = "ui/icons/asset_money.png", text = "清理贼窝杂物，获得 [color=" + ::Const.UI.Color.PositiveEventValue + "]" + pay + "[/color] 克朗" });
                }
                local corpses = 10 + (sk - 1) * 4 + ::Math.rand(0, 4);
                local beforeRes = S.get("Reserve");
                S.changeReserve(corpses);
                this.List.push({ id = 11, icon = "ui/icons/special.png", text = "扩充尸源储备 [color=" + ::Const.UI.Color.PositiveEventValue + "]+" + (S.get("Reserve") - beforeRes) + "[/color] 点（奖励 +" + corpses + "）" });

                if (S.conquestMode(home) == 2)
                {
                    local bonusLv = sk >= 2 ? 2 : 1;
                    home.getFlags().set("PaleRecruitDay", -100);
                    S.recruitPool(home);
                    home.getFlags().set("PaleRecruitBonusLv", bonusLv);
                    this.List.push({ id = 12, icon = "ui/icons/special.png", text = home.getName() + "常驻亡灵待选名册已免费刷新，本批新兵起始等级 [color=" + ::Const.UI.Color.PositiveEventValue + "]+" + bonusLv + "[/color]" });
                }
                else
                {
                    local boundName = S.giveBoundSkeletonOrArcher();
                    S.pendingItem("trade/salt_item", 1);
                    this.List.push({ id = 12, icon = "ui/icons/special.png", text = "起获 [color=" + ::Const.UI.Color.PositiveEventValue + "]" + boundName + "[/color] 与 [color=" + ::Const.UI.Color.PositiveEventValue + "]1 袋矿盐[/color]" });
                }
            }
        });
    }
});
