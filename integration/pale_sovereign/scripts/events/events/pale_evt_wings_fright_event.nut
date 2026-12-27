// P5 World-Map Random Event (event.pale_evt_wings_fright, Section 5.4).
this.pale_evt_wings_fright_event <- ::inherit("scripts/events/event", {
    m = {
        Bro1 = null,
        Bro2 = null,
        MountEntry = null,
        PetEntry = null,
        Message = "",
        Effects = [],
        Banner = "evt_flight_wings_fright.jpg"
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
        this.m.ID = "event.pale_evt_wings_fright";
        this.m.Title = "腐息惊翼";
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
                this.Text = "[img]gfx/ui/events/pale/evt_flight_wings_fright.jpg[/img]" + _event.getMainText();
                this.Characters = _event.buildCharacters();
                this.Options = [];
                if (_event.m.Bro1 != null)
                {
                    this.Options.push({
                        Text = "以松脂与艾草掩去腐味，由%bro1%慢慢顺毛安抚。",
                        function getResult( _event )
                        {
                            _event.m.Effects = [];
                            local bonus = _event.hasBgIn(_event.m.Bro1, ["background.hunter", "background.houndmaster", "background.beast_slayer", "background.nomad", "background.poacher"]) ? 2 : 1;
                            _event.addStat(_event.m.Bro1, "Bravery", bonus);
                            _event.addMood(_event.m.Bro1, 1.0, "稳妥安抚了受惊的飞行坐骑");
                            _event.m.Message = "%bro1%点燃混着松脂的干草堆在鞍棚上风处，等浓烈的松香压过尸臭，才一点点贴近%mountname%颤抖的颈侧低声安抚。半刻钟后，高扬的巨翼终于缓缓收拢贴回脊背。";
                            return "B";
                        }
                    });
                }
                if (_event.chief() != null)
                {
                    this.Options.push({
                        Text = "亲自上前，以死灵低语强行压服飞兽本能。",
                        function getResult( _event )
                        {
                            _event.m.Effects = [];
                            if (_event.m.Bro2 != null) _event.addStat(_event.m.Bro2, "Bravery", 1);
                            else _event.addStat(_event.chief(), "Bravery", 1);
                            _event.addMoodAllLiving(-0.5, "被死灵低语散发的寒意震慑");
                            _event.m.Message = "你提杖走到飞兽鼻尖前，喉间吐出一串冰冷晦涩的古墓音节。%mountname%瞳孔骤缩，喉咙里卡着半声悲鸣僵在原地，连周遭活人弟兄也忍不住打了个寒噤。";
                            return "B";
                        }
                    });
                }
                if (true)
                {
                    this.Options.push({
                        Text = "把活兽鞍棚迁到上风口百步外分营系绳。",
                        function getResult( _event )
                        {
                            _event.m.Effects = [];
                            if (_event.m.Bro1 != null) _event.addXP(_event.m.Bro1, 100);
                            _event.m.Message = "你命人拔起木桩，将活体飞兽统统牵去上风口的坡地上单独扎棚，与亡灵哨位隔开一段安全距离。营地后半夜总算重归安宁。";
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
                this.Text = "[img]gfx/ui/events/pale/evt_flight_wings_fright.jpg[/img]" + _event.m.Message;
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
        return "入夜扎营后没过多久，系兽桩那边忽然炸开一阵凄厉的嘶鸣与铁链绷响。山谷里的夜风打了个旋儿，把外圈值守行尸与骸骨身上的陈腐冷气直直灌进了下风口的鞍棚。嗅到死气的【%mountname%】猛地扬起前躯疯狂扑翼，掀起的气浪把半堆篝火吹得火星乱窜，手臂粗的木桩在泥土里被拽得寸寸松动，皮笼头勒出了道道白印。\n\n几名负责巡夜的常驻亡灵毫无知觉地驻足在十步开外，空洞眼窝里映着跳动的红炭火光，反倒叫受惊的活体飞兽愈发狂躁。%bro1%死死攥着勒进掌心的铁环皮缰，脚后跟在泥地里犁出两道深沟，冲着主帐方向急喊着再不想个法子压住它，今晚不是拴链崩断就是翼骨扭折。帐外几名刚睡下的活人也被扑翼风声惊醒，提着刀剑站在火光边不知所措。";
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
            if (!this.isPaleActive() || !this.flightEnabled()) return;
            local M = this.mounts();
            if (M == null) return;
            local liveFly = this.collectOwnedMountRecords(@(rec, b) !M.Mounts[rec.Mount].Undead && ("Flight" in ::PaleSovereign) && ::PaleSovereign.Flight.isFlyingMount(rec.Mount));
            local uds = this.undeadBros();
            local liv = this.livingBros();
            if (liveFly.len() == 0 || uds.len() == 0 || liv.len() == 0) return;
            this.m.Score = 11;
        }
        catch (e)
        {
            this.m.Score = 0;
        }
    }

    function onPrepare()
    {
        local self = this;
        this.m.Effects = [];
        this.m.Message = "";
            local M = this.mounts();
            local liveFly = M != null ? this.collectOwnedMountRecords(@(rec, b) !M.Mounts[rec.Mount].Undead && ("Flight" in ::PaleSovereign) && ::PaleSovereign.Flight.isFlyingMount(rec.Mount)) : [];
            this.m.MountEntry = liveFly.len() > 0 ? ::MSU.Array.rand(liveFly) : null;
            local liv = this.livingBros();
            local tamers = liv.filter(@(_, b) self.hasBgIn(b, ["background.hunter", "background.houndmaster", "background.beast_slayer", "background.nomad", "background.caravan_hand", "background.poacher"]));
            this.m.Bro1 = (this.m.MountEntry != null && this.m.MountEntry.Rider != null && !this.m.MountEntry.Rider.getFlags().has("undead"))
                ? this.m.MountEntry.Rider
                : (tamers.len() > 0 ? ::MSU.Array.rand(tamers) : (liv.len() > 0 ? ::MSU.Array.rand(liv) : null));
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
