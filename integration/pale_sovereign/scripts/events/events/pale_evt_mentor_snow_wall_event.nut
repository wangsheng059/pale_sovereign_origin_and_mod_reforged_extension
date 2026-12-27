// P5 World-Map Random Event (event.pale_evt_mentor_snow_wall, Section 5.4).
this.pale_evt_mentor_snow_wall_event <- ::inherit("scripts/events/event", {
    m = {
        Bro1 = null,
        Bro2 = null,
        MountEntry = null,
        PetEntry = null,
        Message = "",
        Effects = [],
        Banner = "evt_mentor_snow_wall.jpg"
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
        this.m.ID = "event.pale_evt_mentor_snow_wall";
        this.m.Title = "暴雪中的无声盾墙";
        this.m.Cooldown = 32.0 * ::World.getTime().SecondsPerDay;

        this.m.Screens.push({
            ID = "A",
            Text = "",
            Image = "",
            List = [],
            Characters = [],
            Options = [],
            function start( _event )
            {
                this.Text = "[img]gfx/ui/events/pale/evt_mentor_snow_wall.jpg[/img]" + _event.getMainText();
                this.Characters = _event.buildCharacters();
                this.Options = [];
                if (_event.m.Bro2 != null)
                {
                    this.Options.push({
                        Text = "迈进风雪，亲手替前排的%bro2%拂去积雪并扣紧松脱的肩甲。",
                        function getResult( _event )
                        {
                            _event.m.Effects = [];
                            _event.addStat(_event.m.Bro2, "MeleeDefense", 1);
                            _event.addXP(_event.m.Bro2, 180);
                            _event.addMoodAllLiving(1.0, "风雪夜目睹主帅亲手为挡风亡灵整理甲胄");
                            _event.m.Message = "你拂落%bro2%盔顶厚雪，将冻硬的皮扣重新勒紧在它锁骨之上。亡灵卫士纹丝不动地稳擎重盾，帐边旁观的活人弟兄望向这排死人同袍的眼神却悄然多了几分敬重。";
                            return "B";
                        }
                    });
                }
                if (::World.Assets.getArmorParts() >= 5)
                {
                    this.Options.push({
                        Text = "趁它们列阵不动，取工具逐一检修冻僵的骨节与甲片缝线。（5 工具）",
                        function getResult( _event )
                        {
                            _event.m.Effects = [];
                            _event.addAsset("tools", -5);
                            _event.repairAllMountArmors(25);
                            foreach (u in _event.undeadBros()) _event.addXP(u, 90);
                            _event.m.Message = "你领着匠人提灯走过无声盾墙，用铁钳与蜡线把几处被冰霜撑裂的甲扣与骨缝逐一锁固。待天明雪停，整排亡灵前卫的披挂反而比战前更为严整。";
                            return "B";
                        }
                    });
                }
                if (true)
                {
                    this.Options.push({
                        Text = "传令活人全员退入背风内帐烤火歇息，外圈防务尽交亡灵。",
                        function getResult( _event )
                        {
                            _event.m.Effects = [];
                            _event.addMoodAllLiving(1.0, "暴雪寒夜有亡灵盾墙挡风值守，得以安稳熟睡");
                            foreach (b in _event.livingBros())
                                if (b.getHitpoints() < b.getHitpointsMax())
                                    b.setHitpoints(::Math.min(b.getHitpointsMax(), b.getHitpoints() + 10));
                            _event.m.Message = "活人弟兄感激地抱紧毛毯缩回暖帐酣睡，只留一圈不畏严寒的苍白卫士在暴风雪中静立到天明，次日全队伤疲尽消。";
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
                this.Text = "[img]gfx/ui/events/pale/evt_mentor_snow_wall.jpg[/img]" + _event.m.Message;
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
        return "入夜后北风骤紧，鹅毛大雪裹着冰碴横扫荒原，吹得行军帐篷的牛皮拉绳吱呀乱响。连打了几场硬仗的活人佣兵们蜷在火堆旁瑟瑟发抖，连抬头添柴都嫌刮脸生疼。半夜风势稍歇，你掀开主帐门帘外出巡看，眼前的景象却叫跟在身后的活人老兵顿时屏住了呼吸。\n\n无人下达过半句口令，营中以【%bro2%】为首的数具常驻骷髅与行尸竟在主帐迎风一侧齐齐列成半弧，双手死死擎着残缺斑驳的旧木盾与铁盾，用不知寒冷的僵硬躯干替主帐与内圈篝火挡住了刺骨暴风。积雪早已没过它们的护胫、堆满肩甲与头盔，一排排沉默的灰白身影宛如雪夜里铸就的铁石城垣，看得火堆边几名活人佣兵神色复杂，一时竟无人说话。";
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
            if (!this.isPaleActive()) return;
            local t = this.playerTileType(), T = ::Const.World.TerrainType;
            if ([T.Snow, T.SnowyForest, T.Tundra, T.Mountains, T.Hills].find(t) == null && ::World.getTime().IsDaytime) return;
            if (this.undeadBros().len() < 3 || this.livingBros().len() == 0) return;
            this.m.Score = 13;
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
            this.m.Bro1 = this.chief();
            local uds = this.undeadBros();
            this.m.Bro2 = uds.len() > 0 ? ::MSU.Array.rand(uds) : null;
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
