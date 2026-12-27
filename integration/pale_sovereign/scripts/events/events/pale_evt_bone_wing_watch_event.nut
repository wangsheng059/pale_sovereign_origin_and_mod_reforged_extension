// P5 World-Map Random Event (event.pale_evt_bone_wing_watch, Section 5.4).
this.pale_evt_bone_wing_watch_event <- ::inherit("scripts/events/event", {
    m = {
        Bro1 = null,
        Bro2 = null,
        MountEntry = null,
        PetEntry = null,
        Message = "",
        Effects = [],
        Banner = "evt_flight_bone_watch.jpg"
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
        this.m.ID = "event.pale_evt_bone_wing_watch";
        this.m.Title = "不眠的骨翼守夜";
        this.m.Cooldown = 25.0 * ::World.getTime().SecondsPerDay;

        this.m.Screens.push({
            ID = "A",
            Text = "",
            Image = "",
            List = [],
            Characters = [],
            Options = [],
            function start( _event )
            {
                this.Text = "[img]gfx/ui/events/pale/evt_flight_bone_watch.jpg[/img]" + _event.getMainText();
                this.Characters = _event.buildCharacters();
                this.Options = [];
                if (_event.m.Bro1 != null)
                {
                    this.Options.push({
                        Text = "让惊魂甫定的%bro1%替骨翼拂去寒露与枯枝，破除惧意。",
                        function getResult( _event )
                        {
                            _event.m.Effects = [];
                            local cured = _event.tryRemoveNegTraits(_event.m.Bro1, ["trait.dastard", "trait.craven", "trait.fainthearted", "trait.superstitious", "trait.insecure"], 55);
                            if (!cured) _event.giveAcclimated(_event.m.Bro1);
                            _event.addStat(_event.m.Bro1, "Bravery", 2);
                            _event.addMood(_event.m.Bro1, 1.0, "得骨翼暗哨救下一命");
                            _event.m.Message = "%bro1%咽了口唾沫，壮着胆子伸手替那具冰冷的骨翼摘去挂在羽架上的枯刺。发觉这头亡灵飞兽只是安静地偏过骨颅任他拾掇，他心底对死物的最后一丝寒意也随之烟消云散。";
                            return "B";
                        }
                    });
                }
                if (true)
                {
                    this.Options.push({
                        Text = "趁骨翼锁死敌踪，率轻骑顺藤摸瓜端掉匪徒前哨。",
                        function getResult( _event )
                        {
                            _event.m.Effects = [];
                            local loot = ::Math.rand(180, 320);
                            _event.addAsset("money", loot);
                            _event.addAsset("tools", 8);
                            if (_event.m.Bro1 != null) _event.addXP(_event.m.Bro1, 140);
                            _event.m.Message = "亡灵飞兽悄无声息地滑入树冠高处引路，你们没费多少工夫便摸到匪探歇脚的林间暗窝。几名毛贼连鞋都顾不上穿便四散奔逃，把抢来的钱袋和工具箱全留在了火堆旁。";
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
                this.Text = "[img]gfx/ui/events/pale/evt_flight_bone_watch.jpg[/img]" + _event.m.Message;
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
        return "连日冒雨急行把活人弟兄的精力榨得一干二净。三更天寒露一下，轮到盯防林道暗哨的%bro1%抱着长矛靠在老树根上，沉重的眼皮不知不觉便粘在了一处，连黑林荆棘丛里悄无声息摸近的三道弯腰黑影都没能察觉半分。\n\n就在领头摸营匪探咬住短匕、准备割断警戒绳的刹那，高枝浓影里忽然滑下一片毫无风声的惨白骨翼——营中的亡灵飞兽不知何时立在了哨位上方，冰冷坚硬的骨喙咔嚓、咔嚓连叩三下%bro1%的铁盔顶，眼窝里两点幽青微光死死钉在十步外的灌木丛上。猛然惊醒的%bro1%浑身汗毛倒竖，翻身挺矛大喝，那伙匪探见行迹败露，仓皇丢下探路行囊钻回夜林深处。闻声赶来的巡营弟兄举起火把，只见那具骨翼仍静静立在枯枝上望着匪徒逃窜的方向。";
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
            if (!this.isPaleActive() || !this.flightEnabled() || ::World.getTime().IsDaytime) return;
            local M = this.mounts();
            local udFly = M != null ? this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Undead && ("Flight" in ::PaleSovereign) && ::PaleSovereign.Flight.isFlyingMount(rec.Mount)) : [];
            local crowPets = this.collectOwnedPets(@(it, h, f) f != null && (f.key == "pale_barrow_crows" || f.key == "rf_draugr_frost_raven" || f.key == "vampiric_bat"));
            local liv = this.livingBros();
            if ((udFly.len() == 0 && crowPets.len() == 0) || liv.len() == 0) return;
            this.m.Score = 12;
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
            local liv = this.livingBros();
            local timid = liv.filter(@(_, b) b.getSkills().hasSkill("trait.dastard") || b.getSkills().hasSkill("trait.craven") || b.getSkills().hasSkill("trait.fainthearted") || b.getSkills().hasSkill("trait.superstitious") || b.getSkills().hasSkill("trait.insecure"));
            this.m.Bro1 = timid.len() > 0 ? ::MSU.Array.rand(timid) : (liv.len() > 0 ? ::MSU.Array.rand(liv) : (this.allBros().len() > 0 ? this.allBros()[0] : null));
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
