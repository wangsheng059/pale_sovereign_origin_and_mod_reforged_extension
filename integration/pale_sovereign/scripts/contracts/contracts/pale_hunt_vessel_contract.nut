// Contract A2 (Pale Castle, 2-3 Skulls): Hunt Soul-Vessel Leader ("猎捕缚魂宿体")
// Base Reward: Crowns + 6-10 Embalmed Corpses + 1 Soul Chain (misc/pale_chain_item).
// Bonus Bounty (NO extra Soul Jade): If leader soul-chained/captured (or slain cleanly on non-Champion oath),
// ALL coffins (companyCoffins + castleTombs + town PaleGovernor coffins) have Wounds cleared to 0 and gain +1000 XP!
this.pale_hunt_vessel_contract <- this.inherit("scripts/contracts/pale_nether_contract", {
    m = {
        Title = "猎捕缚魂宿体"
    },

    function create()
    {
        this.m.Title = "猎捕缚魂宿体";
        this.pale_nether_contract.create();
        this.m.Type = "contract.pale_hunt_vessel";
        this.m.Name = "猎捕缚魂宿体";
    }

    function start()
    {
        this.setupPalePayment(580);
        this.contract.start();
    }

    function createStates()
    {
        this.m.States.push({
            ID = "Offer",
            function start()
            {
                local sk = this.Contract.getSkulls();
                local bonusCond = ::PaleSovereign.oath() == ::PaleSovereign.Oath.Champion
                    ? "额外赏格（战中以缚魂锁链锚定目标精锐）：全战团与陵寝棺椁伤势全清，并各获 +1000 经验"
                    : "额外赏格（阵斩宿体统领勿使其逃脱）：全战团与陵寝棺椁伤势全清并各获 +1000 经验（无棺椁时常驻亡灵获经验加持）";
                this.Contract.m.BulletpointsObjectives = [
                    "追猎游弋在%home%外围的精锐宿体卫队",
                    "返回%home%交割战魂与锁链"
                ];
                this.Contract.m.BulletpointsPayment = [
                    "完事后获得 %payment% 克朗、" + (4 + sk * 2) + "–" + (6 + sk * 2) + " 点防腐尸骸与 1 条缚魂锁链",
                    bonusCond
                ];
                this.Contract.setScreen("Task");
            }

            function end()
            {
                local sk = this.Contract.getSkulls();
                ::World.Flags.set("Pale.ContractVesselSlain", 0);
                ::World.Flags.set("Pale.ContractVesselBonus", 0);
                local party = ::PaleSovereign.spawnContractVesselParty(this.Contract, this.Contract.m.Home.get(), sk);
                if (party != null)
                {
                    this.Contract.m.Target = ::WeakTableRef(party);
                    this.Contract.m.Flags.set("PartyName", party.getName());
                }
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
                        "猎杀在" + this.Contract.m.Home.getName() + "周边游弋的【" + p.getName() + "】"
                    ];
                }
            }

            function update()
            {
                if (this.Contract.m.Target == null || this.Contract.m.Target.isNull() || !this.Contract.m.Target.isAlive())
                {
                    this.Contract.setScreen("VesselDown");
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
                    "携残魂返回" + this.Contract.m.Home.getName()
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
            Text = "[img]gfx/ui/events/pale/fort_forge.jpg[/img]古堡骨塔上的夜枭带回了血腥气十足的消息：一支由百战名将统领的精锐卫队正沿着荒原边界巡弋。那名统领生平杀人无数，魂魄凝实滚烫，正是滋养棺椁与缚魂锁链的上等宿体。\n\n“古堡锻台已备好一条黄铜锁链。若能在战场上将那名统领的魂魄生生拘回，古堡地脉便能借这股凶悍血魂洗尽所有棺椁的暗伤，令沉睡其中的勇士大受裨益。”",
            Image = "",
            List = [],
            ShowEmployer = true,
            ShowDifficulty = true,
            ShowPayment = true,
            Options = [
                {
                    Text = "带上锁链，去取他的魂魄。",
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
            ID = "VesselDown",
            Title = "宿体伏诛",
            Text = "[img]gfx/ui/events/pale/fort_forge.jpg[/img]卫队的阵线彻底溃散，滚烫的战意被冰冷的铜环死死锁在残骸之中。收拢战场上的合格尸首后，是时候返回古堡举行灌魂仪轨了。",
            Image = "",
            List = [],
            Options = [
                {
                    Text = "起程返回古堡。",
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
            Title = "战魂归棺",
            Text = "[img]gfx/ui/events/pale/fort_tombs.jpg[/img]黄铜锁链在古堡地窖中央绷得笔直，宿体生前凝练的杀伐本源顺着阵纹一缕缕注入每一口停放的橡木棺椁。棺盖在幽绿冷焰中微微震颤，裂痕与创伤肉眼可见地弥合如初。",
            Image = "",
            Characters = [],
            List = [],
            ShowEmployer = true,
            Options = [
                {
                    Text = "善加封存。",
                    function getResult()
                    {
                        ::World.Flags.set("Pale.ContractVesselSlain", 0);
                        ::World.Flags.set("Pale.ContractVesselBonus", 0);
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
                local sk = this.Contract.getSkulls();
                local pay = this.Contract.m.Payment.getOnCompletion();
                if (pay > 0)
                {
                    ::World.Assets.addMoney(pay);
                    this.List.push({ id = 10, icon = "ui/icons/asset_money.png", text = "缴获宿体卫队军资，获得 [color=" + ::Const.UI.Color.PositiveEventValue + "]" + pay + "[/color] 克朗" });
                }
                local corpses = 4 + sk * 2 + ::Math.rand(0, 2);
                local beforeRes = S.get("Reserve");
                S.changeReserve(corpses);
                this.List.push({ id = 11, icon = "ui/icons/special.png", text = "收拢防腐尸骸 [color=" + ::Const.UI.Color.PositiveEventValue + "]+" + (S.get("Reserve") - beforeRes) + "[/color] 点" });

                S.pendingItem("misc/pale_chain_item", 1);
                this.List.push({ id = 12, icon = "ui/items/misc/pale_chain.png", text = "获得 [color=" + ::Const.UI.Color.PositiveEventValue + "]1 条缚魂锁链[/color]" });

                local gotBonus = ::World.Flags.getAsInt("Pale.ContractVesselBonus") != 0
                    || (S.oath() != S.Oath.Champion && ::World.Flags.getAsInt("Pale.ContractVesselSlain") != 0)
                    || S.get("PendingSoul") > 0;
                if (gotBonus)
                {
                    local healedCoffins = S.healAndEmpowerAllCoffins(1000);
                    if (healedCoffins > 0)
                    {
                        this.List.push({ id = 13, icon = "ui/icons/special.png", text = "额外赏格达成：[color=" + ::Const.UI.Color.PositiveEventValue + "]全部 " + healedCoffins + " 口棺椁伤势全清，并各获 +1000 经验[/color]" });
                    }
                    else
                    {
                        local boosted = 0;
                        foreach (bro in S.undead())
                        {
                            bro.addXP(350, false);
                            bro.updateLevel();
                            ++boosted;
                        }
                        if (boosted > 0)
                            this.List.push({ id = 13, icon = "ui/icons/special.png", text = "额外赏格达成（当前无棺椁）：全体 " + boosted + " 名常驻亡灵各获 [color=" + ::Const.UI.Color.PositiveEventValue + "]+350 经验[/color]" });
                    }
                }
            }
        });
    }
});
