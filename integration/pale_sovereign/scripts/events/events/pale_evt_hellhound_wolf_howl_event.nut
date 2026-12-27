// P5 World-Map Random Event (event.pale_evt_hellhound_wolf_howl, Section 5.4).
this.pale_evt_hellhound_wolf_howl_event <- ::inherit("scripts/events/event", {
    m = {
        Bro1 = null,
        Bro2 = null,
        MountEntry = null,
        PetEntry = null,
        Message = "",
        Effects = [],
        Banner = "evt_mount_hellhound_howl.jpg"
    },

    // Shared safe roster, mount, pet, and reward helpers (safe for both natural score & forced P5 test fire)
    function ps()
    {
        return ("PaleSovereign" in ::getroottable()) ? ::PaleSovereign : null;
    }

    function mounts()
    {
        local S = this.ps();
        return (S != null && "Mounts" in S) ? S.Mounts : null;
    }

    function flightEnabled()
    {
        local S = this.ps();
        if (S != null && "Flight" in S && S.Flight != null && "isEnabled" in S.Flight)
        {
            try { return S.Flight.isEnabled() == true; } catch (e) {}
        }
        return true;
    }

    function isPaleActive()
    {
        local S = this.ps();
        return S != null && ("isActive" in S) && S.isActive() && ("chief" in S) && S.chief() != null;
    }

    function chief()
    {
        local S = this.ps();
        return (S != null && "chief" in S) ? S.chief() : null;
    }

    function allBros()
    {
        local r = ::World.getPlayerRoster();
        if (r == null) return [];
        return r.getAll().filter(@(_, b) b != null && !::MSU.isNull(b) && b.isAlive());
    }

    function livingBros()
    {
        local S = this.ps();
        if (S != null && "livingBros" in S)
            return S.livingBros().filter(@(_, b) b != null && !::MSU.isNull(b) && b.isAlive());
        return this.allBros().filter(@(_, b) !b.getFlags().has("undead"));
    }

    function undeadBros()
    {
        local S = this.ps();
        if (S != null && "undead" in S)
            return S.undead().filter(@(_, b) b != null && !::MSU.isNull(b) && b.isAlive());
        return this.allBros().filter(@(_, b) b.getFlags().has("undead"));
    }

    function bgIdOf( _bro )
    {
        if (_bro == null || ::MSU.isNull(_bro)) return "";
        try { return _bro.getBackground().getID(); } catch (e) { return ""; }
    }

    function hasBgIn( _bro, _list )
    {
        local id = this.bgIdOf(_bro);
        return id != "" && _list.find(id) != null;
    }

    function hasCraftKey( _bro, _keys )
    {
        local S = this.ps();
        if (S == null || !("craftKeyForBgID" in S)) return false;
        local k = S.craftKeyForBgID(this.bgIdOf(_bro));
        return k != null && _keys.find(k) != null;
    }

    function undeadBranchOf( _bro )
    {
        local S = this.ps();
        if (S == null || _bro == null || ::MSU.isNull(_bro) || !("getUndeadBackground" in S)) return "";
        local bg = S.getUndeadBackground(_bro);
        if (bg == null) return "";
        try { return typeof bg.m.PaleBranch == "string" ? bg.m.PaleBranch : ""; } catch (e) { return ""; }
    }

    function undeadTierOf( _bro )
    {
        local S = this.ps();
        if (S == null || _bro == null || ::MSU.isNull(_bro) || !("getUndeadBackground" in S)) return 0;
        local bg = S.getUndeadBackground(_bro);
        if (bg == null) return 0;
        try { return bg.m.PaleTier; } catch (e) { return 0; }
    }

    function isSkeletonBro( _bro )
    {
        local S = this.ps();
        if (S != null && "isSkeletonUnit" in S) return S.isSkeletonUnit(_bro);
        return false;
    }

    function isGhostBro( _bro )
    {
        local S = this.ps();
        if (S != null && "isGhost" in S) return S.isGhost(_bro);
        return false;
    }

    function isPermanentZombieBro( _bro )
    {
        local S = this.ps();
        if (S == null || _bro == null || ::MSU.isNull(_bro) || _bro.getFlags().has("PaleSoulbound")) return false;
        if (!("getUndeadBackground" in S)) return false;
        local bg = S.getUndeadBackground(_bro);
        return bg != null && !bg.m.PaleSkeleton && !bg.m.PaleGhost;
    }

    function collectOwnedMountRecords( _pred = null )
    {
        local M = this.mounts();
        local out = [];
        if (M == null) return out;
        foreach (bro in this.allBros())
        {
            local rec = M.getBoundRecord(bro);
            if (rec != null && M.isKnown(rec) && !rec.Wreck && rec.Dur > 0 && (_pred == null || _pred(rec, bro)))
                out.push({ Record = rec, Rider = bro, Item = null });
        }
        local stash = ::World.Assets.getStash();
        if (stash != null)
        {
            foreach (it in stash.getItems())
            {
                if (it == null || it.getID() != M.MountItemID) continue;
                local rec2 = it.getRecord();
                if (rec2 != null && M.isKnown(rec2) && !rec2.Wreck && rec2.Dur > 0 && (_pred == null || _pred(rec2, null)))
                    out.push({ Record = rec2, Rider = null, Item = it });
            }
        }
        return out;
    }

    function collectOwnedPets( _pred = null )
    {
        local S = this.ps();
        local out = [];
        local checkItem = function( _it, _holder )
        {
            if (_it == null) return;
            local isPet = false;
            try { if (S != null && "isCoffin" in S && S.isCoffin(_it)) isPet = true; } catch (e0) {}
            try { if (!isPet && ::isKindOf(_it, "accessory") && _it.getType() != null && _it.getLevel() >= 1) isPet = true; } catch (e1) {}
            if (!isPet) return;
            local flyer = (S != null && "inspectSoloFlyerPetItem" in S) ? S.inspectSoloFlyerPetItem(_it) : null;
            if (_pred == null || _pred(_it, _holder, flyer))
                out.push({ Item = _it, Holder = _holder, Flyer = flyer });
        };
        foreach (bro in this.allBros())
        {
            local items = bro.getItems();
            if (items == null) continue;
            local acc = null;
            try { acc = items.getItemAtSlot(::Const.ItemSlot.Accessory); } catch (e0) { acc = null; }
            if (acc != null) checkItem(acc, bro);
            try
            {
                foreach (bIt in items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
                    if (bIt != null) checkItem(bIt, bro);
            }
            catch (e1) {}
        }
        local stash = ::World.Assets.getStash();
        if (stash != null)
            foreach (sIt in stash.getItems())
                if (sIt != null) checkItem(sIt, null);
        return out;
    }

    function playerTileType()
    {
        try
        {
            local p = ::World.State.getPlayer();
            if (p != null && !::MSU.isNull(p))
                return p.getTile().Type;
        }
        catch (e) {}
        return -1;
    }

    function inTownOrBusy()
    {
        try { if (::World.State.getCurrentTown() != null) return true; } catch (e) {}
        return false;
    }

    function addStat( _bro, _key, _val )
    {
        if (_bro == null || ::MSU.isNull(_bro) || _val == 0) return;
        local icons = { Hitpoints = "health", Stamina = "fatigue", Bravery = "bravery", Initiative = "initiative",
            MeleeSkill = "melee_skill", RangedSkill = "ranged_skill", MeleeDefense = "melee_defense", RangedDefense = "ranged_defense" };
        local labels = { Hitpoints = "生命值", Stamina = "疲劳值上限", Bravery = "决心", Initiative = "主动值",
            MeleeSkill = "近战技能", RangedSkill = "远程技能", MeleeDefense = "近战防御", RangedDefense = "远程防御" };
        _bro.getBaseProperties()[_key] += _val;
        _bro.getSkills().update();
        local col = _val >= 0 ? ::Const.UI.Color.PositiveEventValue : ::Const.UI.Color.NegativeEventValue;
        this.m.Effects.push({
            id = 16,
            icon = "ui/icons/" + icons[_key] + ".png",
            text = _bro.getName() + " " + labels[_key] + " [color=" + col + "]" + (_val >= 0 ? "+" : "") + _val + "[/color]"
        });
    }

    function addXP( _bro, _amt )
    {
        if (_bro == null || ::MSU.isNull(_bro) || _amt <= 0) return;
        _bro.addXP(_amt, false);
        _bro.updateLevel();
        this.m.Effects.push({
            id = 16,
            icon = "ui/icons/xp_received.png",
            text = _bro.getName() + " 获得 [color=" + ::Const.UI.Color.PositiveEventValue + "]" + _amt + "[/color] 经验"
        });
    }

    function addMood( _bro, _amt, _reason )
    {
        if (_bro == null || ::MSU.isNull(_bro) || _bro.getFlags().has("undead")) return;
        local S = this.ps();
        if (S != null && ("isChief" in S) && S.isChief(_bro)) return;
        if (_amt > 0)
        {
            _bro.improveMood(_amt, _reason);
        }
        else if (_amt < 0)
        {
            if (S != null && ("isAcclimated" in S) && S.isAcclimated(_bro))
                return;
            _bro.worsenMood(-_amt, _reason);
        }
        else return;
        this.m.Effects.push({
            id = 10,
            icon = ::Const.MoodStateIcon[_bro.getMoodState()],
            text = _bro.getName() + ::Const.MoodStateEvent[_bro.getMoodState()]
        });
    }

    function addMoodAllLiving( _amt, _reason )
    {
        foreach (b in this.livingBros())
            this.addMood(b, _amt, _reason);
    }

    function addAsset( _kind, _amt )
    {
        if (_amt == 0) return;
        local assets = ::World.Assets;
        local S = this.ps();
        local icon = "asset_money", label = "克朗", realAmt = _amt;
        if (_kind == "money") { assets.addMoney(_amt); icon = "asset_money"; label = "克朗"; }
        else if (_kind == "tools") { assets.addArmorParts(_amt); icon = "asset_supplies"; label = "工具"; }
        else if (_kind == "ammo") { assets.addAmmo(_amt); icon = "asset_ammo"; label = "弹药"; }
        else if (_kind == "medicine") { assets.addMedicine(_amt); icon = "asset_medicine"; label = "医药"; }
        else if (_kind == "reserve" && S != null && "changeReserve" in S)
        {
            local before = S.get("Reserve");
            S.changeReserve(_amt);
            realAmt = S.get("Reserve") - before;
            icon = "pale_camp";
            label = "防腐尸骸";
        }
        if (realAmt == 0) return;
        local col = realAmt > 0 ? ::Const.UI.Color.PositiveEventValue : ::Const.UI.Color.NegativeEventValue;
        this.m.Effects.push({
            id = 10,
            icon = "ui/icons/" + icon + ".png",
            text = (realAmt > 0 ? "获得 " : "失去 ") + "[color=" + col + "]" + ::Math.abs(realAmt) + "[/color] " + label
        });
    }

    function takeFood( _amt )
    {
        local left = _amt;
        local stash = ::World.Assets.getStash();
        if (stash != null)
        {
            foreach (it in clone stash.getItems())
            {
                if (left <= 0) break;
                if (it == null || !it.isItemType(::Const.Items.ItemType.Food)) continue;
                local cur = it.getAmount();
                local take = ::Math.min(cur, left);
                left -= take;
                if (take >= cur) stash.remove(it);
                else it.setAmount(cur - take);
            }
        }
        try { ::World.Assets.updateFood(); } catch (e) {}
        local used = _amt - left;
        if (used > 0)
        {
            this.m.Effects.push({
                id = 10,
                icon = "ui/icons/asset_food.png",
                text = "失去 [color=" + ::Const.UI.Color.NegativeEventValue + "]" + used + "[/color] 食物"
            });
        }
    }

    function giveItem( _relScript )
    {
        local item = null;
        try { item = ::new("scripts/items/" + _relScript); } catch (e) { item = null; }
        if (item == null) return;
        local stash = ::World.Assets.getStash();
        local S = this.ps();
        if (stash != null && stash.hasEmptySlot())
        {
            stash.add(item);
            this.m.Effects.push({ id = 10, icon = "ui/items/" + item.getIcon(), text = "获得 " + item.getName() });
        }
        else if (S != null && "pendingItem" in S)
        {
            S.pendingItem(_relScript);
            this.m.Effects.push({ id = 10, icon = "ui/items/" + item.getIcon(), text = "仓库已满，" + item.getName() + " 将在腾出空位后入库" });
        }
    }

    function giveMount( _mountID, _durPct = 100 )
    {
        local M = this.mounts();
        if (M == null || !(_mountID in M.Mounts)) return;
        local rec = M.newRecord(_mountID, { Source = "event" });
        if (_durPct < 100)
            rec.Dur = ::Math.max(1, ::Math.floor(rec.DurMax * _durPct / 100.0).tointeger());
        M.storeRecord(rec, false);
        this.m.Effects.push({
            id = 10,
            icon = "ui/items/" + M.mountIconOf(rec),
            text = "获得坐骑【" + M.Mounts[_mountID].Name + "】"
        });
    }

    function repairAllMountArmors( _addVal = 999 )
    {
        local M = this.mounts();
        if (M == null) return 0;
        local cnt = 0;
        foreach (entry in this.collectOwnedMountRecords())
        {
            local rec = entry.Record;
            if (rec.Armor != "" && (rec.Armor in M.Armors))
            {
                local mx = M.Armors[rec.Armor].Armor;
                if (rec.ArmorVal < mx)
                {
                    rec.ArmorVal = ::Math.min(mx, rec.ArmorVal + _addVal);
                    if (entry.Rider != null) M.saveRecord(entry.Rider, rec);
                    else if (entry.Item != null) entry.Item.setRecord(rec);
                    ++cnt;
                }
            }
        }
        return cnt;
    }

    function repairSingleMountAndArmor( _entry, _durAdd = 999, _armAdd = 999 )
    {
        local M = this.mounts();
        if (M == null || _entry == null || _entry.Record == null) return;
        local rec = _entry.Record;
        rec.Dur = ::Math.min(rec.DurMax, rec.Dur + _durAdd);
        if (rec.Armor != "" && (rec.Armor in M.Armors))
        {
            local mx = M.Armors[rec.Armor].Armor;
            rec.ArmorVal = ::Math.min(mx, rec.ArmorVal + _armAdd);
        }
        if (_entry.Rider != null) M.saveRecord(_entry.Rider, rec);
        else if (_entry.Item != null) _entry.Item.setRecord(rec);
    }

    function giveAcclimated( _bro )
    {
        local S = this.ps();
        if (S == null || _bro == null || ::MSU.isNull(_bro) || !("giveLivingTrait" in S)) return false;
        return S.giveLivingTrait(this, _bro, "acclimated");
    }

    function tryRemoveNegTraits( _bro, _ids, _chancePct = 60 )
    {
        if (_bro == null || ::MSU.isNull(_bro) || ::Math.rand(1, 100) > _chancePct) return false;
        local skills = _bro.getSkills();
        local owned = _ids.filter(@(_, tid) skills.hasSkill(tid));
        if (owned.len() == 0) return false;
        local pick = ::MSU.Array.rand(owned);
        local tr = skills.getSkillByID(pick);
        this.m.Effects.push({ id = 10, icon = tr.getIcon(), text = _bro.getName() + " 克服了【" + tr.getName() + "】" });
        skills.removeByID(pick);
        skills.collectGarbage();
        skills.update();
        return true;
    }

    function lightScratch( _bro, _pct = 0.12 )
    {
        if (_bro == null || ::MSU.isNull(_bro)) return;
        local loss = ::Math.max(1, ::Math.floor(_bro.getHitpoints() * _pct).tointeger());
        _bro.setHitpoints(::Math.max(1, _bro.getHitpoints() - loss));
        this.m.Effects.push({
            id = 16,
            icon = "ui/icons/days_wounded.png",
            text = _bro.getName() + " 损失 [color=" + ::Const.UI.Color.NegativeEventValue + "]" + loss + "[/color] 点生命值"
        });
    }

    function create()
    {
        this.m.ID = "event.pale_evt_hellhound_wolf_howl";
        this.m.Title = "地狱犬与冥狼的夜半争嚎";
        this.m.Cooldown = 28.0 * ::World.getTime().SecondsPerDay;

        this.m.Screens.push({
            ID = "A",
            Text = "",
            Image = "",
            List = [],
            Characters = [],
            Options = [],
            function start( _event )
            {
                this.Text = "[img]gfx/ui/events/pale/evt_mount_hellhound_howl.jpg[/img]" + _event.getMainText();
                this.Characters = _event.buildCharacters();
                this.Options = [];
                if (true)
                {
                    this.Options.push({
                        Text = "冷声喝止争头恶习，将它们拆开重分东西警戒位。",
                        function getResult( _event )
                        {
                            _event.m.Effects = [];
                            if (_event.m.Bro1 != null) _event.addStat(_event.m.Bro1, "Bravery", 1);
                            foreach (b in _event.allBros())
                                if (b.getHitpoints() < b.getHitpointsMax())
                                    b.setHitpoints(::Math.min(b.getHitpointsMax(), b.getHitpoints() + 8));
                            _event.m.Message = "一道冷冽号令压下群兽喉间的低吼，%mountname%夹起燃着幽火的尾巴退归各自桩位。周围荒野早已百兽辟易，全团后半夜睡得格外踏实安稳。";
                            return "B";
                        }
                    });
                }
                if (::World.Assets.getFood() >= 5)
                {
                    this.Options.push({
                        Text = "让活人敲着铁盆分丢碎骨与杂肉，拿伙夫规矩镇场。（5 食物）",
                        function getResult( _event )
                        {
                            _event.m.Effects = [];
                            _event.takeFood(5);
                            _event.addMoodAllLiving(1.0, "拿铁盆碎肉把冥狼恶犬训得服服帖帖");
                            _event.m.Message = "伙夫拎着铁勺把行军锅敲得当当乱响，往雪地里抛下几块带血冻肉与碎骨。凶神恶煞的冥狼与地狱犬顿时顾不上争头，乖乖蹲下接食，看得活人弟兄啧啧称奇。";
                            return "B";
                        }
                    });
                }
                if (true)
                {
                    this.Options.push({
                        Text = "放任群兽沿外圈巡嚎一宿，替大营清场威慑宵小。",
                        function getResult( _event )
                        {
                            _event.m.Effects = [];
                            _event.addMoodAllLiving(-0.5, "被冥狼与地狱犬彻夜争嚎吵得睡眠不足");
                            _event.addAsset("money", ::Math.rand(190, 290));
                            _event.addAsset("tools", 10);
                            _event.m.Message = "群兽彻夜幽嚎把活人吵得眼圈发青，但次日拔营时，斥候在二里外的坡后捡到了整套丢弃的盗匪辎重与钱袋——显然有伙不开眼的毛贼被这阵势吓破了胆，连家当都不要便连夜逃了。";
                            return "B";
                        }
                    });
                }
            }
        });

        this.m.Screens.push({
            ID = "B",
            Text = "",
            Image = "",
            List = [],
            Characters = [],
            Options = [],
            function start( _event )
            {
                this.Text = "[img]gfx/ui/events/pale/evt_mount_hellhound_howl.jpg[/img]" + _event.m.Message;
                this.List = _event.m.Effects;
                this.Characters = _event.buildCharacters();
                this.Options = [
                    {
                        Text = "继续上路。",
                        function getResult( _event )
                        {
                            return 0;
                        }
                    }
                ];
            }
        });
    }

    function getMainText()
    {
        return "一轮惨白满月升上荒原脊线时，系兽区忽然爆发出两声截然不同却同样渗人的长嚎。鼻吻间缭绕着幽蓝冷焰的【%mountname%】弓起脊骨，冲着另一头不肯低头的凶恶狼犬亮出森白獠牙，低沉咆哮与凄厉狼嗥在空旷寒夜里层层回荡，分明是在按野兽的老规矩争抢整支狼群的领头席位。\n\n这阵挟着冥府寒意的争嚎穿透帐布，震得营地里的活人弟兄翻来覆去捂耳难眠；可方圆几里内的野狼与夜枭却被吓得鸦雀无声，连草丛里原本窥伺营火的绿眼睛都逃得干干净净。%bro1%揉着布满血丝的眼眶走出帐篷，苦着脸请示要不要去给这帮亡灵恶犬立立规矩，还是索性拿吃食压住它们，省得天亮行军时全团活人都顶着一对黑眼圈。";
    }

    function buildCharacters()
    {
        local out = [];
        if (this.m.Bro1 != null && !::MSU.isNull(this.m.Bro1))
            out.push(this.m.Bro1.getImagePath());
        if (this.m.Bro2 != null && !::MSU.isNull(this.m.Bro2) && (this.m.Bro1 == null || this.m.Bro2.getID() != this.m.Bro1.getID()))
            out.push(this.m.Bro2.getImagePath());
        return out;
    }

    function onUpdateScore()
    {
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            if (::World.getTime().IsDaytime) return;
            local t = this.playerTileType(), T = ::Const.World.TerrainType;
            if ([T.Plains, T.Steppe, T.Snow, T.Tundra, T.SnowyForest, T.Hills, T.Forest].find(t) == null) return;
            local M = this.mounts();
            if (M == null) return;
            local hounds = this.collectOwnedMountRecords(@(rec, b) ["hellhound", "hellwolf_king", "undead_direwolf", "frenzied_hellwolf"].find(rec.Mount) != null || (M.Mounts[rec.Mount].Undead && M.Mounts[rec.Mount].Family == "wolf"));
            if (hounds.len() == 0) return;
            this.m.Score = 11;
        }
        catch (e)
        {
            this.m.Score = 0;
        }
    }

    function onPrepare()
    {
        this.m.Effects = [];
        this.m.Message = "";
            local M = this.mounts();
            local hounds = M != null ? this.collectOwnedMountRecords(@(rec, b) ["hellhound", "hellwolf_king", "undead_direwolf", "frenzied_hellwolf"].find(rec.Mount) != null || (M.Mounts[rec.Mount].Undead && M.Mounts[rec.Mount].Family == "wolf")) : [];
            this.m.MountEntry = hounds.len() > 0 ? ::MSU.Array.rand(hounds) : null;
            local all = this.allBros();
            this.m.Bro1 = (this.m.MountEntry != null && this.m.MountEntry.Rider != null) ? this.m.MountEntry.Rider : (all.len() > 0 ? ::MSU.Array.rand(all) : null);
    }

    function onPrepareVariables( _vars )
    {
        local n1 = (this.m.Bro1 != null && !::MSU.isNull(this.m.Bro1)) ? this.m.Bro1.getName() : "队中老兵";
        local n2 = (this.m.Bro2 != null && !::MSU.isNull(this.m.Bro2)) ? this.m.Bro2.getName() : "身旁同袍";
        local mName = (this.m.MountEntry != null && this.m.MountEntry.Record != null && this.mounts() != null)
            ? this.mounts().Mounts[this.m.MountEntry.Record.Mount].Name : "坐骑";
        local pName = (this.m.PetEntry != null && this.m.PetEntry.Item != null) ? this.m.PetEntry.Item.getName() : "异兽";
        _vars.push(["bro1", n1]);
        _vars.push(["bro2", n2]);
        _vars.push(["mountname", mName]);
        _vars.push(["petname", pName]);

    }

    function onClear()
    {
        this.m.Bro1 = null;
        this.m.Bro2 = null;
        this.m.MountEntry = null;
        this.m.PetEntry = null;
        this.m.Message = "";
        this.m.Effects = [];
    }
});
