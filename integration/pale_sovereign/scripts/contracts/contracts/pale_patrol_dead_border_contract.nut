// Contract B4 (Undead City / Ruled Town, 2-3 Skulls): Patrol the Deadlands Frontier ("巡狩死域边疆")
// Passive while active: 2x post-battle Embalmed Corpse harvest!
// Rewards: Base Crowns + per-head bounty (45 Crowns/kill, up to +1200) + waives city's next weekly 3-corpse garrison upkeep.
this.pale_patrol_dead_border_contract <- this.inherit("scripts/contracts/pale_nether_contract", {
    m = {
        Title = "巡狩死域边疆"
    },

    function create()
    {
        this.m.Title = "巡狩死域边疆";
        this.pale_nether_contract.create();
        this.m.Type = "contract.pale_patrol_dead_border";
        this.m.Name = "巡狩死域边疆";
    }

    function start()
    {
        this.setupPalePayment(500);
        this.contract.start();
    }

    function createStates()
    {
        this.m.States.push({
            ID = "Offer",
            function start()
            {
                this.Contract.m.BulletpointsObjectives = [
                    "肃清潜入%home%死域边界的两股敌方边疆侦缉队",
                    "巡狩执行期间，战团所有战斗的战后防腐尸骸采集量翻倍",
                    "返回%home%复命"
                ];
                this.Contract.m.BulletpointsPayment = [
                    "基础军饷 %payment% 克朗，外加按歼敌首级计赏（每名 +45 克朗，最高 +1200）",
                    "免除%home%下一次每周 3 点防腐尸骸的亡灵驻军维护消耗"
                ];
                this.Contract.setScreen("Task");
            }

            function end()
            {
                local home = this.Contract.m.Home.get();
                local sk = this.Contract.getSkulls();
                this.Contract.m.Flags.set("Heads", 0);
                local p1 = ::PaleSovereign.spawnConquestEnemyParty(this.Contract, home, sk, "patrol");
                local p2 = ::PaleSovereign.spawnConquestEnemyParty(this.Contract, home, ::Math.max(1, sk - 1), "patrol");
                if (p1 != null)
                    this.Contract.m.Target = ::WeakTableRef(p1);
                if (p2 != null)
                    this.Contract.m.AuxParty = ::WeakTableRef(p2);
                ::World.Contracts.setActiveContract(this.Contract);
            }
        });

        this.m.States.push({
            ID = "Running",
            function start()
            {
                foreach (ref in [this.Contract.m.Target, this.Contract.m.AuxParty])
                {
                    if (ref != null && !ref.isNull() && ref.isAlive())
                    {
                        ref.getSprite("selection").Visible = true;
                        ref.setOnCombatWithPlayerCallback(this.onTargetAttacked.bindenv(this));
                    }
                }
                this.refreshObjectives();
            }

            function refreshObjectives()
            {
                local left = 0;
                if (this.Contract.m.Target != null && !this.Contract.m.Target.isNull() && this.Contract.m.Target.isAlive())
                    ++left;
                if (this.Contract.m.AuxParty != null && !this.Contract.m.AuxParty.isNull() && this.Contract.m.AuxParty.isAlive())
                    ++left;
                local heads = this.Contract.m.Flags.getAsInt("Heads");
                this.Contract.m.BulletpointsObjectives = [
                    "肃清" + this.Contract.m.Home.getName() + "边疆侦缉队（剩余 " + left + " 支，已斩首 " + heads + " 级）",
                    "巡狩生效中：战后防腐尸骸自动采集量 ×2"
                ];
            }

            function update()
            {
                this.refreshObjectives();
                local t1Alive = this.Contract.m.Target != null && !this.Contract.m.Target.isNull() && this.Contract.m.Target.isAlive();
                local t2Alive = this.Contract.m.AuxParty != null && !this.Contract.m.AuxParty.isNull() && this.Contract.m.AuxParty.isAlive();
                if (!t1Alive && !t2Alive)
                {
                    this.Contract.setScreen("BorderCleared");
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
                local heads = this.Contract.m.Flags.getAsInt("Heads");
                this.Contract.m.BulletpointsObjectives = [
                    "携 " + heads + " 具战果返回" + this.Contract.m.Home.getName() + "（返回交接前仍享战后双倍收尸）"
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
            Text = "[img]gfx/ui/events/pale/conquest_governor.jpg[/img]邻境诸侯与城邦的游骑近来频频越过界碑，在死域外围猎杀落单的掘墓人与运尸小队。执政录事已调拨了全套随军盐桶与裹尸油布：\n\n“请导师带队沿边疆巡狩一圈，把越界的侦缉游骑全部变成随军车厢里的存货。有随行防腐车队策应，巡狩期间每一仗能封存双倍尸骸，带回的余料更足以抵消城防驻军下周的全部消耗！”",
            Image = "",
            List = [],
            ShowEmployer = true,
            ShowDifficulty = true,
            ShowPayment = true,
            Options = [
                {
                    Text = "带上盐车，巡狩边疆！",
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
            ID = "BorderCleared",
            Title = "边疆肃靖",
            Text = "[img]gfx/ui/events/pale/conquest_governor.jpg[/img]越界的侦缉哨骑已被连根拔起，随军盐车装得满满当当。是时候率队返回城中复命了。",
            Image = "",
            List = [],
            Options = [
                {
                    Text = "班师回城。",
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
            Title = "巡狩凯旋",
            Text = "[img]gfx/ui/events/pale/conquest_choice.jpg[/img]满载尸料的随军大车驶入城门，边疆界碑外再无半骑活人哨探敢于驻足。城中驻军的尸骸补给也已提前备足。",
            Image = "",
            Characters = [],
            List = [],
            ShowEmployer = true,
            Options = [
                {
                    Text = "收队休整。",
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
                local home = this.Contract.m.Home.get();
                local heads = this.Contract.m.Flags.getAsInt("Heads");
                local headBonus = ::Math.min(1200, heads * 45);
                local totalPay = this.Contract.m.Payment.getOnCompletion() + headBonus;
                if (totalPay > 0)
                {
                    ::World.Assets.addMoney(totalPay);
                    this.List.push({ id = 10, icon = "ui/icons/asset_money.png", text = "结算巡狩军饷与斩首赏银（" + heads + " 级），共获 [color=" + ::Const.UI.Color.PositiveEventValue + "]" + totalPay + "[/color] 克朗" });
                }
                home.getFlags().set("PaleFreeUpkeepWeek", true);
                this.List.push({ id = 11, icon = "ui/icons/special.png", text = home.getName() + "已备足驻军尸料：[color=" + ::Const.UI.Color.PositiveEventValue + "]免除下一次每周 3 点防腐尸骸维护[/color]" });
            }
        });
    }
});
