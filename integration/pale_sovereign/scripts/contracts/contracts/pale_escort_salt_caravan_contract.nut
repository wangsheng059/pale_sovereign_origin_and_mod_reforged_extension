// Contract A3 (Pale Castle, 1-2 Skulls): Escort Netherworld Salt Caravan ("武装护送冥途盐车")
// Rewards: High Crowns + ALL active Soul Furnace jobs in the origin castle complete immediately!
//          (Fallback if Soul Furnace is idle: 1 Copper Ingot + 1 Salt + free 5-battle Thick-Bone Plating rite on all permanent undead.)
this.pale_escort_salt_caravan_contract <- this.inherit("scripts/contracts/pale_nether_contract", {
    m = {
        Title = "武装护送冥途盐车"
    },

    function create()
    {
        this.m.Title = "武装护送冥途盐车";
        this.pale_nether_contract.create();
        this.m.Type = "contract.pale_escort_salt_caravan";
        this.m.Name = "武装护送冥途盐车";
    }

    function start()
    {
        this.setupPalePayment(640);
        this.contract.start();
    }

    function createStates()
    {
        this.m.States.push({
            ID = "Offer",
            function start()
            {
                this.Contract.m.BulletpointsObjectives = [
                    "护送%home%发出的冥途盐车安全抵达交接据点",
                    "击退沿途窥伺的猎巫劫车伏兵"
                ];
                this.Contract.m.BulletpointsPayment = [
                    "盐车安全抵达后立得 %payment% 克朗",
                    "%home%魂炉内所有正在淬炼的委托当场全部成器完工",
                    "（若魂炉空置：改获 1 块铜锭、1 袋矿盐，并为全体常驻亡灵免费施加 5 场【厚骨覆甲】秘仪）"
                ];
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
                    this.Contract.m.Flags.set("DestName", dest.getName());
                    local spawned = ::PaleSovereign.spawnSaltCaravanAndAmbush(this.Contract, home, dest, sk);
                    if (spawned != null)
                    {
                        if (spawned.Caravan != null)
                            this.Contract.m.AuxParty = ::WeakTableRef(spawned.Caravan);
                        if (spawned.Ambusher != null)
                            this.Contract.m.Target = ::WeakTableRef(spawned.Ambusher);
                    }
                }
                ::World.Contracts.setActiveContract(this.Contract);
            }
        });

        this.m.States.push({
            ID = "Running",
            function start()
            {
                local destName = this.Contract.m.Flags.get("DestName");
                if (typeof destName != "string" || destName == "")
                    destName = "交接点";
                if (this.Contract.m.AuxParty != null && !this.Contract.m.AuxParty.isNull() && this.Contract.m.AuxParty.isAlive())
                    this.Contract.m.AuxParty.getSprite("selection").Visible = true;
                if (this.Contract.m.Destination != null && !this.Contract.m.Destination.isNull() && this.Contract.m.Destination.isAlive())
                    this.Contract.m.Destination.getSprite("selection").Visible = true;
                if (this.Contract.m.Target != null && !this.Contract.m.Target.isNull() && this.Contract.m.Target.isAlive())
                {
                    this.Contract.m.Target.getSprite("selection").Visible = true;
                    this.Contract.m.Target.setOnCombatWithPlayerCallback(this.onAmbusherAttacked.bindenv(this));
                }
                this.Contract.m.BulletpointsObjectives = [
                    "护卫冥途盐车安全驶抵【" + destName + "】，切勿令盐车被毁"
                ];
            }

            function update()
            {
                local caravan = this.Contract.m.AuxParty;
                local dest = this.Contract.m.Destination;
                if (caravan == null || caravan.isNull() || !caravan.isAlive())
                {
                    this.Contract.setScreen("Failure1");
                    ::World.Contracts.showActiveContract();
                    return;
                }
                if (dest == null || dest.isNull() || !dest.isAlive()
                    || caravan.getTile().getDistanceTo(dest.getTile()) <= 1)
                {
                    try { caravan.die(); } catch (e) {}
                    this.Contract.m.AuxParty = null;
                    this.Contract.setScreen("Success1");
                    ::World.Contracts.showActiveContract();
                }
            }

            function onAmbusherAttacked( _dest, _isPlayerAttacking = true )
            {
                ::World.Contracts.showCombatDialog(_isPlayerAttacking);
            }
        });
    }

    function createScreens()
    {
        this.importScreens(::Const.Contracts.Overview);

        this.m.Screens.push({
            ID = "Task",
            Title = this.m.Title,
            Text = "[img]gfx/ui/events/pale/reserve_salt.jpg[/img]古堡地窖门外已经套好了几辆沉重的黑木辎重车，油布底下码满了粗盐桶、防腐骨粉与魂炉急需的阴脉矿料。死寂录事指了指远处的荒道：\n\n“附近几伙猎巫人最近盯上了我们的盐道。只要导师亲自押送这趟冥途盐车完成交接，换回的阴脉寒炭足以令古堡魂炉炉火暴涨，让炉膛里正在淬炼的器物当场成器！”",
            Image = "",
            List = [],
            ShowEmployer = true,
            ShowDifficulty = true,
            ShowPayment = true,
            Options = [
                {
                    Text = "拔营随车护送（出立前可先在魂炉投料）。",
                    function getResult()
                    {
                        this.Contract.setState("Running");
                        return 0;
                    }
                },
                {
                    Text = "暂置案头，先去魂炉安排淬炼。",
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
            ID = "Success1",
            Title = "盐车顺利交接",
            Text = "[img]gfx/ui/events/pale/fort_forge.jpg[/img]沉重的冥途盐车伴着车轮轧雪的闷响顺利驶抵交接点。随车换回的高纯阴脉骨炭与矿盐由夜行骨骑连夜疾驰送回古堡，魂炉深处的碧冷寒焰骤然暴涨数尺！",
            Image = "",
            Characters = [],
            List = [],
            ShowEmployer = true,
            Options = [
                {
                    Text = "满载而归。",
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
                local home = (this.Contract.m.Home != null && !this.Contract.m.Home.isNull()) ? this.Contract.m.Home.get() : null;
                local pay = this.Contract.m.Payment.getOnCompletion();
                if (pay > 0)
                {
                    ::World.Assets.addMoney(pay);
                    this.List.push({ id = 10, icon = "ui/icons/asset_money.png", text = "结清盐道交割收益，获得 [color=" + ::Const.UI.Color.PositiveEventValue + "]" + pay + "[/color] 克朗" });
                }
                local finishedJobs = (home != null && ("completeAllCastleForgeJobs" in S)) ? S.completeAllCastleForgeJobs(home) : 0;
                if (finishedJobs > 0)
                {
                    this.List.push({ id = 11, icon = "ui/icons/special.png", text = home.getName() + "魂炉寒焰暴涨：[color=" + ::Const.UI.Color.PositiveEventValue + "]" + finishedJobs + " 项正在淬炼的魂炉委托当场全部完工！[/color]" });
                }
                else
                {
                    S.pendingItem("trade/copper_ingots_item", 1);
                    S.pendingItem("trade/salt_item", 1);
                    this.List.push({ id = 11, icon = "ui/items/trade/inventory_trade_03.png", text = "魂炉当前空置，盈余物资折算入库：[color=" + ::Const.UI.Color.PositiveEventValue + "]1 块铜锭 + 1 袋矿盐[/color]" });
                    if (S.undead().len() > 0 && ("applyRite" in S))
                    {
                        S.applyRite(0, null, true);
                        this.List.push({ id = 12, icon = "ui/icons/special.png", text = "全体常驻亡灵免费获得 5 场【厚骨覆甲】防腐秘仪" });
                    }
                }
            }
        });

        this.m.Screens.push({
            ID = "Failure1",
            Title = "盐车覆灭",
            Text = "[img]gfx/ui/events/pale/reserve_salt.jpg[/img]冥途盐车在半途被敌军焚毁，整车粗盐与防腐尸料尽数化作焦灰。这趟押运无功而返。",
            Image = "",
            List = [],
            Options = [
                {
                    Text = "下次绝不轻饶他们。",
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
