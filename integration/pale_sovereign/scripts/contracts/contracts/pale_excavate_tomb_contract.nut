// Contract A1 (Pale Castle, 1-3 Skulls): Excavate Sealed Ancient Tomb ("掘开封存古冢")
// Rewards: Crowns + 8-16 Embalmed Corpses + chance/3-skull guaranteed 1 Ancient Soul Jade
//          + 1-2 extra 9-star (3x3 prioritized on Fat/MAtk/MDef/RAtk/Init) rare-positive-trait Tier-2 undead candidates in castle recruit pool.
this.pale_excavate_tomb_contract <- this.inherit("scripts/contracts/pale_nether_contract", {
    m = {
        Title = "掘开封存古冢"
    },

    function create()
    {
        this.m.Title = "掘开封存古冢";
        this.pale_nether_contract.create();
        this.m.Type = "contract.pale_excavate_tomb";
        this.m.Name = "掘开封存古冢";
    }

    function start()
    {
        this.setupPalePayment(520);
        this.contract.start();
    }

    function createStates()
    {
        this.m.States.push({
            ID = "Offer",
            function start()
            {
                local sk = this.Contract.getSkulls();
                local jadeNote = sk >= 3 ? "必得 1 枚古代魂玉" : ("有 " + (sk == 2 ? "65%" : "35%") + " 概率掘出 1 枚古代魂玉");
                local recNote = sk >= 3 ? "2 名" : (sk == 2 ? "1–2 名" : "1 名");
                this.Contract.m.BulletpointsObjectives = [
                    "深入荒野攻破并启封新近显露的远古秘冢",
                    "返回%home%清点陪葬魂玉与铅封石棺"
                ];
                this.Contract.m.BulletpointsPayment = [
                    "完事后获得 %payment% 克朗与 " + (6 + sk * 3) + "–" + (8 + sk * 3) + " 点防腐尸骸",
                    jadeNote,
                    "古堡待选名册额外刷出 " + recNote + " 九星稀有正特质中阶常驻亡灵"
                ];
                this.Contract.setScreen("Task");
            }

            function end()
            {
                local sk = this.Contract.getSkulls();
                local camp = ::PaleSovereign.spawnContractAncientTomb(this.Contract, this.Contract.m.Home.get(), sk);
                if (camp != null)
                {
                    this.Contract.m.Destination = ::WeakTableRef(camp);
                    this.Contract.m.Flags.set("PaleTempLocation", true);
                    this.Contract.m.Flags.set("TombName", camp.getName());
                }
                // 2-3 skulls: 45% chance an Inquisition / Witch-Hunter sealing squad also stalks near the tomb
                if (camp != null && sk >= 2 && ::Math.rand(1, 100) <= 45)
                {
                    local hFact = ::PaleSovereign.findHostileHumanFactionNear(this.Contract.m.Home.get(), false);
                    local spawnFact = ("Stronghold" in ::getroottable() && ::Stronghold.getHostileFaction() != null)
                        ? ::Stronghold.getHostileFaction() : hFact;
                    if (spawnFact != null)
                    {
                        local res = (115 + sk * 45) * this.Contract.getDifficultyMult() * this.Contract.getScaledDifficultyMult();
                        local hunter = spawnFact.spawnEntity(camp.getTile(), "封冢猎巫小队", false, ::Const.World.Spawn.Noble, res);
                        if (hunter != null)
                        {
                            hunter.setVisibleInFogOfWar(true);
                            hunter.setDiscovered(true);
                            local hc = hunter.getController();
                            local roam = ::new("scripts/ai/world/orders/roam_order");
                            roam.setPivot(camp);
                            roam.setMinRange(1);
                            roam.setMaxRange(4);
                            roam.setAllTerrainAvailable();
                            roam.setTerrain(::Const.World.TerrainType.Ocean, false);
                            roam.setTerrain(::Const.World.TerrainType.Shore, false);
                            roam.setTerrain(::Const.World.TerrainType.Mountains, false);
                            hc.addOrder(roam);
                            this.Contract.m.AuxParty = ::WeakTableRef(hunter);
                        }
                    }
                }
                ::World.Contracts.setActiveContract(this.Contract);
            }
        });

        this.m.States.push({
            ID = "Running",
            function start()
            {
                local tombName = this.Contract.m.Flags.get("TombName");
                if (typeof tombName != "string" || tombName == "")
                    tombName = "封存古冢";
                if (this.Contract.m.Destination != null && !this.Contract.m.Destination.isNull() && this.Contract.m.Destination.isAlive())
                {
                    local dest = this.Contract.m.Destination.get();
                    dest.getSprite("selection").Visible = true;
                    local dir = ::Const.Strings.Direction8[this.Contract.m.Home.getTile().getDirection8To(dest.getTile())];
                    this.Contract.m.BulletpointsObjectives = [
                        "攻克位于" + this.Contract.m.Home.getName() + dir + "方向的【" + tombName + "】"
                    ];
                }
            }

            function update()
            {
                if (this.Contract.m.Destination == null || this.Contract.m.Destination.isNull() || !this.Contract.m.Destination.isAlive())
                {
                    this.Contract.setScreen("TombCleared");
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
                    "押送启封石棺返回" + this.Contract.m.Home.getName()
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
            Text = "[img]gfx/ui/events/pale/fort_tombs.jpg[/img]死寂录事捧来一卷沾着湿泥的堪舆残图。连日地脉震动震裂了远郊的一处山脊，露出一座从未被盗墓贼染指的铅封古冢——墓门上的旧王朝封印虽然还在侵蚀闯入者，但石室深处完好封存着旧日精锐甲士的遗骸与陪葬魂玉。\n\n“墓中守卫已经苏醒，寻常盗墓贼有去无回。若由导师亲自率众破开冥室，里面的上等骨相与古玉尽归古堡所有。”",
            Image = "",
            List = [],
            ShowEmployer = true,
            ShowDifficulty = true,
            ShowPayment = true,
            Options = [
                {
                    Text = "备齐军铲与盐袋，即刻启封古冢。",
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
            ID = "TombCleared",
            Title = "古冢洞开",
            Text = "[img]gfx/ui/events/pale/fort_tombs.jpg[/img]最后一具守墓古骸轰然散落，幽暗的主墓室终于向导师敞开。防腐师与盗墓贼们撬开内室两侧未曾朽坏的铅封石棺，从祭坛暗格中收拢陪葬品与上佳遗骸，装车运往古堡。",
            Image = "",
            List = [],
            Options = [
                {
                    Text = "押运石棺回堡清点。",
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
            Title = "古冢遗珍入库",
            Text = "[img]gfx/ui/events/pale/fort_barracks.jpg[/img]铅封石棺被一具具抬入古堡地窖。防腐师揭开封泥后不由得屏住呼吸——棺中沉睡的古战骨筋络天成、骨相奇佳，绝非寻常战场拼凑的残躯可比，随时可受魂火唤起入列。",
            Image = "",
            Characters = [],
            List = [],
            ShowEmployer = true,
            Options = [
                {
                    Text = "很好，登记造册。",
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
                    this.List.push({ id = 10, icon = "ui/icons/asset_money.png", text = "清点古冢陪葬金银，获得 [color=" + ::Const.UI.Color.PositiveEventValue + "]" + pay + "[/color] 克朗" });
                }
                local corpses = 6 + sk * 3 + ::Math.rand(0, 2);
                local beforeRes = S.get("Reserve");
                S.changeReserve(corpses);
                this.List.push({ id = 11, icon = "ui/icons/special.png", text = "收拢防腐尸骸 [color=" + ::Const.UI.Color.PositiveEventValue + "]+" + (S.get("Reserve") - beforeRes) + "[/color] 点（要求奖励 +" + corpses + "）" });

                local jadeChance = sk >= 3 ? 100 : (sk == 2 ? 65 : 35);
                if (::Math.rand(1, 100) <= jadeChance)
                {
                    S.pendingItem("misc/pale_jade_item", 1);
                    this.List.push({ id = 12, icon = "ui/items/misc/pale_jade.png", text = "从主棺口含中起出 [color=" + ::Const.UI.Color.PositiveEventValue + "]1 枚古代魂玉[/color]" });
                }

                local eliteCount = sk >= 3 ? 2 : (sk == 2 && ::Math.rand(1, 100) <= 50 ? 2 : 1);
                local spawned = S.spawnTombEliteRecruits(home, eliteCount);
                if (spawned > 0)
                {
                    local whereText = S.castleHas(home, "pale_dead_barracks") ? "亡者兵营待选名册" : "古堡【古冢出土亡灵候补】偏殿";
                    this.List.push({ id = 13, icon = "ui/icons/special.png", text = whereText + "额外刷出 [color=" + ::Const.UI.Color.PositiveEventValue + "]" + spawned + " 名九星（3×★★★）稀有正特质中阶常驻亡灵[/color]" });
                }
            }
        });
    }
});
