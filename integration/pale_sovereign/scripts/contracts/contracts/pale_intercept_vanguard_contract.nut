// Contract B1 (Undead City / Ruled Town, 1-3 Skulls): Intercept Avenging Vanguard ("截击复仇先遣军")
// Rewards: Crowns + 6-12 Embalmed Corpses + delays next Conquest counter-siege by +12 days
//          (or if town is already besieged: weakens besieging army by -20% and strips Holy Siege!).
this.pale_intercept_vanguard_contract <- this.inherit("scripts/contracts/pale_nether_contract", {
    m = {
        Title = "截击复仇先遣军"
    },

    function create()
    {
        this.m.Title = "截击复仇先遣军";
        this.pale_nether_contract.create();
        this.m.Type = "contract.pale_intercept_vanguard";
        this.m.Name = "截击复仇先遣军";
    }

    function start()
    {
        this.setupPalePayment(540);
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
                local besieged = home != null && ("Conquest" in ::getroottable()) && ::Conquest.isBesieged(home);
                local siegeEffect = besieged
                    ? "当前围城敌军兵力削弱 20%，并扑灭圣火讨伐加成"
                    : "%home%下一次遭敌方反扑围城的周期推迟 12 天";
                this.Contract.m.BulletpointsObjectives = [
                    "在城外截杀前来刺探%home%虚实的复仇先遣军",
                    "返回%home%悬首示众"
                ];
                this.Contract.m.BulletpointsPayment = [
                    "完事后获得 %payment% 克朗与 " + (4 + sk * 2) + "–" + (6 + sk * 2) + " 点防腐尸骸",
                    siegeEffect
                ];
                this.Contract.setScreen("Task");
            }

            function end()
            {
                local sk = this.Contract.getSkulls();
                local party = ::PaleSovereign.spawnConquestEnemyParty(this.Contract, this.Contract.m.Home.get(), sk, "vanguard");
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
                        "歼灭逼近" + this.Contract.m.Home.getName() + "的【" + p.getName() + "】"
                    ];
                }
            }

            function update()
            {
                if (this.Contract.m.Target == null || this.Contract.m.Target.isNull() || !this.Contract.m.Target.isAlive())
                {
                    this.Contract.setScreen("VanguardCrushed");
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
                    "携先遣军旌旗返回" + this.Contract.m.Home.getName()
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
            Text = "[img]gfx/ui/events/pale/conquest_raze.jpg[/img]旧主势力并不甘心失去这座重镇。城头骨哨发现一支携着攻城测绘图的复仇先遣军已经潜入近郊，正在勘测城墙薄弱处与水源营地，为后续主力大军铺路。\n\n“趁他们主力尚未合围，出城把这支先遣队连同向导一并剁碎。没有了前锋接应，旧主大军至少十余日内不敢轻举妄动！”",
            Image = "",
            List = [],
            ShowEmployer = true,
            ShowDifficulty = true,
            ShowPayment = true,
            Options = [
                {
                    Text = "开城迎猎，一个不留。",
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
            ID = "VanguardCrushed",
            Title = "先遣覆没",
            Text = "[img]gfx/ui/events/pale/conquest_raze.jpg[/img]复仇先遣军倒毙在荒野血泊之中，散落的攻城测绘图被魂火付之一炬。把他们的军旗与尸骸带回城头示众吧。",
            Image = "",
            List = [],
            Options = [
                {
                    Text = "返回城中。",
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
            Title = "敌胆俱寒",
            Text = "[img]gfx/ui/events/pale/conquest_choice.jpg[/img]先遣军残破的纹章旗被倒插在城门垛口上。远方窥探的敌军斥候见前锋全军覆没，连夜拔营后撤。",
            Image = "",
            Characters = [],
            List = [],
            ShowEmployer = true,
            Options = [
                {
                    Text = "城防稳固。",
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
                    this.List.push({ id = 10, icon = "ui/icons/asset_money.png", text = "搜刮军资，获得 [color=" + ::Const.UI.Color.PositiveEventValue + "]" + pay + "[/color] 克朗" });
                }
                local corpses = 4 + sk * 2 + ::Math.rand(0, 2);
                local beforeRes = S.get("Reserve");
                S.changeReserve(corpses);
                this.List.push({ id = 11, icon = "ui/icons/special.png", text = "收拢防腐尸骸 [color=" + ::Const.UI.Color.PositiveEventValue + "]+" + (S.get("Reserve") - beforeRes) + "[/color] 点" });

                local flags = home.getFlags();
                if (("Conquest" in ::getroottable()) && ::Conquest.isBesieged(home))
                {
                    local hadHoly = flags.get("PaleHolySiege") == true;
                    flags.set("PaleHolySiege", false);
                    flags.set("PaleSiegeWeakened", true);
                    flags.set("ConquestLastResult", "先遣粮道被断，城外围军兵力削弱 20%" + (hadHoly ? "，随军圣火仪仗已被驱散。" : "。"));
                    this.List.push({ id = 12, icon = "ui/icons/special.png", text = "围城敌军粮道断绝：[color=" + ::Const.UI.Color.PositiveEventValue + "]本轮攻城兵力 −20%" + (hadHoly ? " 且圣火讨伐加成已扑灭" : "") + "[/color]" });
                }
                else if ("Conquest" in ::getroottable())
                {
                    local today = ::World.getTime().Days;
                    local curDelay = flags.getAsInt("PaleSiegeDelayUntil");
                    local baseDay = ::Math.max(today + ::Conquest.SiegeGraceDays, curDelay);
                    local newUntil = ::Math.max(today + 12, curDelay + 12);
                    if (newUntil > baseDay + 12)
                        newUntil = baseDay + 12;
                    flags.set("PaleSiegeDelayUntil", newUntil);
                    flags.set("ConquestCaptureDay", ::Math.max(flags.getAsInt("ConquestCaptureDay"), newUntil - ::Conquest.SiegeGraceDays));
                    this.List.push({ id = 12, icon = "ui/icons/special.png", text = home.getName() + "反扑围城推迟 [color=" + ::Const.UI.Color.PositiveEventValue + "]+12 天[/color]（至第 " + newUntil + " 天前无新围城）" });
                }
            }
        });
    }
});
