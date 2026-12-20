// Contract A4 (Pale Castle, 2-3 Skulls): Raze Inquisition Forward Outpost ("拔除圣火前哨")
// Rewards: Crowns + 10-16 Embalmed Corpses + 15-day raid immunity on origin Pale Castle + Copper Ingots / Salt.
this.pale_destroy_inquisition_outpost_contract <- this.inherit("scripts/contracts/pale_nether_contract", {
    m = {
        Title = "拔除圣火前哨"
    },

    function create()
    {
        this.m.Title = "拔除圣火前哨";
        this.pale_nether_contract.create();
        this.m.Type = "contract.pale_destroy_inquisition_outpost";
        this.m.Name = "拔除圣火前哨";
    }

    function start()
    {
        this.setupPalePayment(620);
        this.contract.start();
    }

    function createStates()
    {
        this.m.States.push({
            ID = "Offer",
            function start()
            {
                local sk = this.Contract.getSkulls();
                this.Contract.m.BulletpointsObjectives = [
                    "踏平在%home%外围扎营窥探的圣火讨伐前哨垒",
                    "返回%home%加固外围警戒"
                ];
                this.Contract.m.BulletpointsPayment = [
                    "完事后获得 %payment% 克朗、" + (6 + sk * 3) + "–" + (8 + sk * 3) + " 点防腐尸骸与 1 块铜锭",
                    "%home%获得 15 天清净期（免受周边敌营日常袭扰）"
                ];
                this.Contract.setScreen("Task");
            }

            function end()
            {
                local sk = this.Contract.getSkulls();
                local camp = ::PaleSovereign.spawnContractInquisitionCamp(this.Contract, this.Contract.m.Home.get(), sk);
                if (camp != null)
                {
                    this.Contract.m.Destination = ::WeakTableRef(camp);
                    this.Contract.m.Flags.set("PaleTempLocation", true);
                    this.Contract.m.Flags.set("CampName", camp.getName());
                }
                ::World.Contracts.setActiveContract(this.Contract);
            }
        });

        this.m.States.push({
            ID = "Running",
            function start()
            {
                local campName = this.Contract.m.Flags.get("CampName");
                if (typeof campName != "string" || campName == "")
                    campName = "圣火前哨垒";
                if (this.Contract.m.Destination != null && !this.Contract.m.Destination.isNull() && this.Contract.m.Destination.isAlive())
                {
                    local dest = this.Contract.m.Destination.get();
                    dest.getSprite("selection").Visible = true;
                    local dir = ::Const.Strings.Direction8[this.Contract.m.Home.getTile().getDirection8To(dest.getTile())];
                    this.Contract.m.BulletpointsObjectives = [
                        "拔除位于" + this.Contract.m.Home.getName() + dir + "方向的【" + campName + "】"
                    ];
                }
            }

            function update()
            {
                if (this.Contract.m.Destination == null || this.Contract.m.Destination.isNull() || !this.Contract.m.Destination.isAlive())
                {
                    this.Contract.setScreen("CampRazed");
                    ::World.Contracts.showActiveContract();
                    this.Contract.setState("Return");
                }
            }
        });

        this.m.States.push({
            ID = "Return",
            function start()
            {
                this.Contract.m.BulletpointsObjectives = [
                    "携战利品返回" + this.Contract.m.Home.getName()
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
            Text = "[img]gfx/ui/events/pale/fort_start.jpg[/img]骨塔哨兵在夜雾尽头望见了一排刺眼的祝圣火盆——猎巫人与圣教军先遣队正在古堡外围暗筑前进木寨，囤积火油、银弩与攻城器械，企图联合附近营寨不断袭扰古堡。\n\n“与其坐等他们兵临城下，不如趁其栅栏未稳连夜出城踏平这座前哨。只要把他们的旗杆折断挂在古堡门前，周边敌营半个月内绝不敢越雷池一步！”",
            Image = "",
            List = [],
            ShowEmployer = true,
            ShowDifficulty = true,
            ShowPayment = true,
            Options = [
                {
                    Text = "率军出堡，碾碎那座前哨！",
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
            ID = "CampRazed",
            Title = "圣火熄灭",
            Text = "[img]gfx/ui/events/pale/fort_start.jpg[/img]前哨营的祝圣火盆被一脚踢翻在血泥里，银十字军旗化作焦黑碎布。骷髅兵拆下营中屯积的精铜与军资，押着满车尸骸班师回堡。",
            Image = "",
            List = [],
            Options = [
                {
                    Text = "班师回堡。",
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
            Title = "外围肃清",
            Text = "[img]gfx/ui/events/pale/fort_barracks.jpg[/img]折断的圣火军旗被高悬在古堡吊桥外侧。方圆百里的敌营见前哨覆灭，纷纷龟缩不出，古堡迎来了难得的安宁。",
            Image = "",
            Characters = [],
            List = [],
            ShowEmployer = true,
            Options = [
                {
                    Text = "正合我意。",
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
                    this.List.push({ id = 10, icon = "ui/icons/asset_money.png", text = "缴获前哨军饷，获得 [color=" + ::Const.UI.Color.PositiveEventValue + "]" + pay + "[/color] 克朗" });
                }
                local corpses = 6 + sk * 3 + ::Math.rand(0, 2);
                local beforeRes = S.get("Reserve");
                S.changeReserve(corpses);
                this.List.push({ id = 11, icon = "ui/icons/special.png", text = "收拢防腐尸骸 [color=" + ::Const.UI.Color.PositiveEventValue + "]+" + (S.get("Reserve") - beforeRes) + "[/color] 点" });

                S.pendingItem("trade/copper_ingots_item", 1);
                this.List.push({ id = 12, icon = "ui/icons/special.png", text = "拆解前哨军械获得 [color=" + ::Const.UI.Color.PositiveEventValue + "]1 块铜锭[/color]" });
                if (sk >= 3)
                {
                    S.pendingItem("trade/salt_item", 1);
                    this.List.push({ id = 13, icon = "ui/items/trade/inventory_trade_03.png", text = "缴获军粮窖藏中的 [color=" + ::Const.UI.Color.PositiveEventValue + "]1 袋矿盐[/color]" });
                }

                local today = ::World.getTime().Days;
                local until = ::Math.max(home.getFlags().getAsInt("PaleRaidImmuneUntil"), today + 15);
                home.getFlags().set("PaleRaidImmuneUntil", until);
                if ("Stronghold" in ::getroottable())
                    ::Stronghold.setCooldown(home, "AttackedCooldown", ::Math.max(15, until - today));
                this.List.push({ id = 14, icon = "ui/icons/special.png", text = home.getName() + "获得 [color=" + ::Const.UI.Color.PositiveEventValue + "]15 天外围清净期[/color]（至第 " + until + " 天免受周边敌营袭扰）" });
            }
        });
    }
});
