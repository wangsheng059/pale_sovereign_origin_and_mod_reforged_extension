// Contract B2 (Undead City / Ruled Town, 1-2 Skulls):
//  - Mode 2 (Undead City): Reclaim Exiled Treasury ("清算流亡金库") -> High Crowns + 1 Gold Ingot + 5-8 Corpses.
//  - Mode 1 (Fear-Tax Town): Crush Blood-Tax Rebellion ("血税镇压") -> Choice between (+450 Crowns, +1 Prosperity, +4 Corpses) vs (+1 Salt, +12 Corpses).
this.pale_reclaim_treasury_contract <- this.inherit("scripts/contracts/pale_nether_contract", {
    m = {
        Title = "清算流亡金库"
    },

    function create()
    {
        this.m.Title = "清算流亡金库";
        this.pale_nether_contract.create();
        this.m.Type = "contract.pale_reclaim_treasury";
        this.m.Name = "清算流亡金库";
    }

    function syncModeTitle()
    {
        local home = (this.m.Home != null && !this.m.Home.isNull()) ? this.m.Home.get() : null;
        local isRule = home != null && ::PaleSovereign.conquestMode(home) == 1;
        local t = isRule ? "血税镇压" : "清算流亡金库";
        this.m.Title = t;
        this.m.Name = t;
    }

    function start()
    {
        this.syncModeTitle();
        this.setupPalePayment(600);
        this.contract.start();
    }

    function createStates()
    {
        this.m.States.push({
            ID = "Offer",
            function start()
            {
                this.Contract.syncModeTitle();
                local home = (this.Contract.m.Home != null && !this.Contract.m.Home.isNull()) ? this.Contract.m.Home.get() : null;
                local isRule = home != null && ::PaleSovereign.conquestMode(home) == 1;
                if (isRule)
                {
                    this.Contract.m.BulletpointsObjectives = [
                        "在抗税庄园武装逃入邻城前将其截住击溃",
                        "返回%home%裁决惩戒方式"
                    ];
                    this.Contract.m.BulletpointsPayment = [
                        "基础赏金 %payment% 克朗",
                        "裁决二选一：追缴重税（额外 +450 克朗、城镇繁荣度 +1、+4 防腐尸骸）或屠庄腌存（+12 点防腐尸骸、+1 袋矿盐）"
                    ];
                }
                else
                {
                    this.Contract.m.BulletpointsObjectives = [
                        "在旧贵族秘密金库车队逃入邻邦前截杀夺宝",
                        "押送金箱返回%home%"
                    ];
                    this.Contract.m.BulletpointsPayment = [
                        "完事后获得 %payment% 克朗、1 块金锭与 5–8 点防腐尸骸"
                    ];
                }
                this.Contract.setScreen("Task");
            }

            function end()
            {
                local home = this.Contract.m.Home.get();
                local sk = this.Contract.getSkulls();
                local dest = ::PaleSovereign.findSaltCaravanDestination(home);
                if (dest != null)
                {
                    this.Contract.m.Destination = ::WeakTableRef(dest);
                    this.Contract.m.Flags.set("EscapeDestName", dest.getName());
                }
                local party = ::PaleSovereign.spawnConquestEnemyParty(this.Contract, home, sk, "treasury");
                if (party != null)
                    this.Contract.m.Target = ::WeakTableRef(party);
                ::World.Contracts.setActiveContract(this.Contract);
            }
        });

        this.m.States.push({
            ID = "Running",
            function start()
            {
                local escName = this.Contract.m.Flags.get("EscapeDestName");
                if (typeof escName != "string" || escName == "")
                    escName = "邻近城镇";
                if (this.Contract.m.Target != null && !this.Contract.m.Target.isNull() && this.Contract.m.Target.isAlive())
                {
                    local p = this.Contract.m.Target.get();
                    p.getSprite("selection").Visible = true;
                    p.setOnCombatWithPlayerCallback(this.onTargetAttacked.bindenv(this));
                    this.Contract.m.BulletpointsObjectives = [
                        "在【" + p.getName() + "】逃抵" + escName + "之前将其截杀"
                    ];
                }
            }

            function update()
            {
                local target = this.Contract.m.Target;
                local dest = this.Contract.m.Destination;
                if (target == null || target.isNull() || !target.isAlive())
                {
                    this.Contract.setScreen("TargetCaught");
                    ::World.Contracts.showActiveContract();
                    this.Contract.setState("Return");
                    return;
                }
                if (dest != null && !dest.isNull() && dest.isAlive()
                    && target.getTile().getDistanceTo(dest.getTile()) <= 1)
                {
                    try { target.die(); } catch (e) {}
                    this.Contract.m.Target = null;
                    this.Contract.setScreen("Failure1");
                    ::World.Contracts.showActiveContract();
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
                    "押解金箱与尸骸返回" + this.Contract.m.Home.getName()
                ];
                if (this.Contract.m.Home != null && !this.Contract.m.Home.isNull())
                    this.Contract.m.Home.getSprite("selection").Visible = true;
            }

            function update()
            {
                if (this.Contract.isPlayerAt(this.Contract.m.Home))
                {
                    local home = this.Contract.m.Home.get();
                    local isRule = ::PaleSovereign.conquestMode(home) == 1;
                    this.Contract.setScreen(isRule ? "Choice1" : "Success1");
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
            Title = "清算与血税",
            Text = "",
            Image = "",
            List = [],
            ShowEmployer = true,
            ShowDifficulty = true,
            ShowPayment = true,
            Options = [
                {
                    Text = "即刻追击，别叫他们跑了！",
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
            function start()
            {
                this.Contract.syncModeTitle();
                this.Title = this.Contract.m.Title;
                local home = (this.Contract.m.Home != null && !this.Contract.m.Home.isNull()) ? this.Contract.m.Home.get() : null;
                if (home != null && ::PaleSovereign.conquestMode(home) == 1)
                    this.Text = "[img]gfx/ui/events/pale/conquest_rule.jpg[/img]城郊一处富庶庄园的乡绅私募护院、拒缴恐惧税，正趁夜将满箱银币装车逃往邻城求援。\n\n“若放任他们逃脱，城中税户难免生出异心。追上这支庄园武装，把银箱与带头抗税者的脑袋一并带回来！”";
                else
                    this.Text = "[img]gfx/ui/events/pale/conquest_raze.jpg[/img]清查城中密窖时，随从发现旧主亲信在破城前从暗道运走了一批封存金砖与族库契券，此刻正由私兵护卫逃往邻邦。\n\n“属于这座死城的金子，一分也不该落进活人口袋。赶在车队逃入邻城前截下他们！”";
            }
        });

        this.m.Screens.push({
            ID = "TargetCaught",
            Title = "追缴得手",
            Text = "[img]gfx/ui/events/pale/conquest_choice.jpg[/img]护卫私兵被尽数砍翻在车辙旁，沉甸甸的铁箍木箱尽数落入战团手中。押着战利品返回城中交割吧。",
            Image = "",
            List = [],
            Options = [
                {
                    Text = "押车回城。",
                    function getResult()
                    {
                        return 0;
                    }
                }
            ],
            function start() {}
        });

        this.m.Screens.push({
            ID = "Choice1",
            Title = "血税裁决",
            Text = "[img]gfx/ui/events/pale/conquest_rule.jpg[/img]抗税庄园的残存丁口与追回的银箱被押到了城门广场。满城百姓战战兢兢地跪在街边等候导师发落——是要罚没重金、令其戴罪复耕以稳固集市税源，还是干脆血洗庄园、尽数化作盐桶里的尸骸？",
            Image = "",
            List = [],
            Options = [
                {
                    Text = "严征罚银，留作税户（额外 +450 克朗、繁荣度 +1、+4 防腐尸骸）",
                    function getResult()
                    {
                        this.Contract.m.Flags.set("RuleRaze", false);
                        return "Success1";
                    }
                },
                {
                    Text = "血洗庄园，尽数腌存（+12 点防腐尸骸、+1 袋矿盐）",
                    function getResult()
                    {
                        this.Contract.m.Flags.set("RuleRaze", true);
                        return "Success1";
                    }
                }
            ],
            function start() {}
        });

        this.m.Screens.push({
            ID = "Success1",
            Title = "金库归仓",
            Text = "[img]gfx/ui/events/pale/conquest_raze.jpg[/img]追回的箱笼与新添的遗骸均已清点入库，城门上下鸦雀无声，再无人敢违逆导师的法度。",
            Image = "",
            Characters = [],
            List = [],
            ShowEmployer = true,
            Options = [
                {
                    Text = "悉数收下。",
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
                local isRule = S.conquestMode(home) == 1;
                local pay = this.Contract.m.Payment.getOnCompletion();
                if (isRule && this.Contract.m.Flags.get("RuleRaze") != true)
                {
                    local totalPay = pay + 450;
                    ::World.Assets.addMoney(totalPay);
                    this.List.push({ id = 10, icon = "ui/icons/asset_money.png", text = "收缴抗税罚银，共获 [color=" + ::Const.UI.Color.PositiveEventValue + "]" + totalPay + "[/color] 克朗" });
                    if ("Conquest" in ::getroottable())
                    {
                        local newP = ::Math.min(::Conquest.MaxProsperity, ::Conquest.getProsperity(home) + 1);
                        home.getFlags().set("ConquestProsperity", newP);
                        this.List.push({ id = 11, icon = "ui/icons/special.png", text = home.getName() + "农庄复耕，城镇繁荣度 [color=" + ::Const.UI.Color.PositiveEventValue + "]+1[/color]" });
                    }
                    local beforeRes = S.get("Reserve");
                    S.changeReserve(4);
                    this.List.push({ id = 12, icon = "ui/icons/special.png", text = "处决首恶收拢防腐尸骸 [color=" + ::Const.UI.Color.PositiveEventValue + "]+" + (S.get("Reserve") - beforeRes) + "[/color] 点" });
                }
                else if (isRule)
                {
                    if (pay > 0)
                    {
                        ::World.Assets.addMoney(pay);
                        this.List.push({ id = 10, icon = "ui/icons/asset_money.png", text = "查抄庄园银钱，获得 [color=" + ::Const.UI.Color.PositiveEventValue + "]" + pay + "[/color] 克朗" });
                    }
                    local beforeRes = S.get("Reserve");
                    S.changeReserve(12);
                    this.List.push({ id = 11, icon = "ui/icons/special.png", text = "血洗庄园收拢防腐尸骸 [color=" + ::Const.UI.Color.PositiveEventValue + "]+" + (S.get("Reserve") - beforeRes) + "[/color] 点" });
                    S.pendingItem("trade/salt_item", 1);
                    this.List.push({ id = 12, icon = "ui/items/trade/inventory_trade_03.png", text = "起获庄园窖藏 [color=" + ::Const.UI.Color.PositiveEventValue + "]1 袋矿盐[/color]" });
                }
                else
                {
                    if (pay > 0)
                    {
                        ::World.Assets.addMoney(pay);
                        this.List.push({ id = 10, icon = "ui/icons/asset_money.png", text = "清点流亡金箱，获得 [color=" + ::Const.UI.Color.PositiveEventValue + "]" + pay + "[/color] 克朗" });
                    }
                    S.pendingItem("loot/pale_gold_ingot_item", 1);
                    this.List.push({ id = 11, icon = "ui/icons/special.png", text = "起获族库 [color=" + ::Const.UI.Color.PositiveEventValue + "]1 块金锭[/color]" });
                    local corpses = ::Math.rand(5, 8);
                    local beforeRes = S.get("Reserve");
                    S.changeReserve(corpses);
                    this.List.push({ id = 12, icon = "ui/icons/special.png", text = "收拢私兵遗骸 [color=" + ::Const.UI.Color.PositiveEventValue + "]+" + (S.get("Reserve") - beforeRes) + "[/color] 点" });
                }
            }
        });

        this.m.Screens.push({
            ID = "Failure1",
            Title = "车队脱逃",
            Text = "[img]gfx/ui/events/pale/conquest_rule.jpg[/img]目标车队已抢先一步逃入邻城高墙之内，城门紧闭、守军戒备，这笔钱财终究没能追回来。",
            Image = "",
            List = [],
            Options = [
                {
                    Text = "记下这笔账。",
                    function getResult()
                    {
                        ::World.Contracts.finishActiveContract(true);
                        return 0;
                    }
                }
            ],
            function start() {}
        });
    }
});
