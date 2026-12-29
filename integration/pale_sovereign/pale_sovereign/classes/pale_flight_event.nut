// Common state, screens and payouts for the flight and mount encounters.
// Keep the concrete script paths and event IDs stable for existing campaigns.
this.pale_flight_event <- ::inherit("scripts/events/event", {
    m = {
        Bro1 = null,
        Bro2 = null,
        MountEntry = null,
        PetEntry = null,
        Message = "",
        Effects = [],
        Banner = ""
    },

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

    function entryTraits(entry)
    {
        return entry!=null && entry.Record!=null ? this.mounts().Traits.index(entry.Record).Keys : [];
    }

    function matchingMount(entry, keys)
    {
        foreach (id in this.entryTraits(entry)) if (keys.find(id)!=null) return true;
        return false;
    }

    function regularMountTraits(entry)
    {
        local n=0;
        foreach (id in this.entryTraits(entry)) if (id!="acq_veteran") ++n;
        return n;
    }

    function combineMounts(first,second)
    {
        local group=clone first;
        group.extend(second);
        return group;
    }

    function canMountGrow(entry)
    {
        if (entry==null || entry.Record==null) return false;
        local G=::PaleSovereign.EventGrowth;
        return this.regularMountTraits(entry)<2 && G.day()-entry.Record.LastTraitDay>=G.MountInterval;
    }

    function preferredMount(entries,keys)
    {
        if (!entries.len()) return null;
        local ev=this, picks=entries.filter(@(_,e) ev.matchingMount(e,keys));
        if (picks.len()) return ::MSU.Array.rand(picks);
        local grow=entries.filter(@(_,e) ev.canMountGrow(e));
        return ::MSU.Array.rand(grow.len()?grow:entries);
    }

    function mountTraitWeight(entries,keys,score,mult=1.3)
    {
        if (!entries.len()) return 0;
        local first=null, grow=null;
        foreach (e in entries)
        {
            if (first==null && this.matchingMount(e,keys)) first=e;
            if (grow==null && this.canMountGrow(e)) grow=e;
        }
        if (first!=null)
        {
            this.m.MountEntry=first;
            return score*mult;
        }
        this.m.MountEntry=grow!=null?grow:entries[0];
        return grow!=null?score:score*0.5;
    }

    function growthWeight(units,negative,score)
    {
        local G=::PaleSovereign.EventGrowth;
        if (units.len()==0) return 0;
        if (G.negativeMatches(units,negative).len()>0) return score*1.5;
        if (G.allFull(units,G.key(this))) return score*0.5;
        return score;
    }

    function preferredBro(units,negative)
    {
        if (!units.len()) return null;
        local G=::PaleSovereign.EventGrowth;
        local pref=G.negativeMatches(units,negative);
        if (pref.len()) return ::MSU.Array.rand(pref);
        local key=G.key(this);
        local grow=units.filter(@(_,a) G.canUnitGrow(a,key));
        return ::MSU.Array.rand(grow.len()?grow:units);
    }

    function commitMountTrait(entry,keys,chance,clear)
    {
        if (entry==null || entry.Record==null || keys.len()==0) return false;
        local M=this.mounts(), T=M.Traits, G=::PaleSovereign.EventGrowth;
        local owner=T.owned(entry.Record.UID);
        if (owner==null || owner.Slot!="" || owner.Record.Mount!=entry.Record.Mount || owner.Record.Wreck || owner.Record.Dur<=0) return false;
        local r=owner.Record, options=[], current=T.index(r).Keys;
        if (!clear && (this.regularMountTraits(owner)>=2 || G.day()-r.LastTraitDay<G.MountInterval)) return false;
        foreach (key in keys)
        {
            if (!(key in T.Registry)) continue;
            if (clear)
            {
                if (current.find(key)!=null && T.Registry[key].Polarity==2) {options.push(key);break;}
            }
            else if (T.Registry[key].Polarity!=2 && T.canAdd(M.Mounts[r.Mount],current,key)) options.push(key);
        }
        if (!options.len() || (!clear && !G.rollMount(chance))) return false;
        local pick=::MSU.Array.rand(options);
        if (clear)
        {
            if (!T.remove(r,pick)) return false;
        }
        else
        {
            if (!T.learn(r,pick)) return false;
            r.LastTraitDay=G.day();
        }
        T.writeOwned(owner,r);
        entry.Record=r;
        this.m.Effects.push({id=10,icon="ui/items/"+M.mountIconOf(r),
            text=M.Mounts[r.Mount].Name+(clear?" 克服了【":" 领悟了【")+T.name(r,pick)+"】"});
        return true;
    }

    function removeMountTrait(entry,keys)
    {
        return this.commitMountTrait(entry,keys,0,true);
    }

    function giveMountTrait(entry,keys,chance)
    {
        return this.commitMountTrait(entry,keys,chance,false);
    }

    function trainMount(negative,keys,chance,entry=null)
    {
        if (entry==null) entry=this.m.MountEntry;
        if (entry==null) return false;
        if (this.removeMountTrait(entry,negative)) return true;
        return this.giveMountTrait(entry,keys,chance);
    }

    function prepareGift(rec,preferred,exclude)
    {
        local M=this.mounts(), T=M.Traits, G=::PaleSovereign.EventGrowth, def=M.Mounts[rec.Mount];
        local original=T.index(rec).Keys, kept=[];
        if (preferred.len() && G.rollMount(50))
        {
            local candidates=preferred.filter(@(_,k) T.canAdd(def,[],k));
            if (candidates.len())
            {
                kept.push(::MSU.Array.rand(candidates));
                rec.LastTraitDay=G.day();
            }
        }
        foreach (key in original)
        {
            if (kept.len()>=2 || exclude.find(key)!=null || (exclude.find("negative")!=null && T.Registry[key].Polarity==2)) continue;
            if (T.canAdd(def,kept,key)) kept.push(key);
        }
        T.replaceKeys(rec,kept);
    }

    function wrapGrowthOption(option)
    {
        local raw=clone option;
        option.getResult=function(event)
        {
            return ::PaleSovereign.EventGrowth.resolve(event,@(arg) raw.getResult(arg));
        };
    }

    function addStat( _bro, _key, _val )
    {
        ::PaleSovereign.uevtStat(this,_bro,_key,_val);
    }

    function addXP( _bro, _amt )
    {
        if (_bro == null || ::MSU.isNull(_bro) || _amt <= 0) return;
        ::PaleSovereign.EventGrowth.entry(this,_bro);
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
        local icon, label, realAmt;
        if (_kind == "money")
        {
            local before = assets.getMoney();
            assets.addMoney(_amt);
            realAmt = assets.getMoney() - before;
            icon = "asset_money"; label = "克朗";
        }
        else if (_kind == "tools")
        {
            local before = assets.getArmorParts();
            assets.addArmorParts(_amt);
            realAmt = assets.getArmorParts() - before;
            icon = "asset_supplies"; label = "工具";
        }
        else if (_kind == "ammo")
        {
            local before = assets.getAmmo();
            assets.addAmmo(_amt);
            realAmt = assets.getAmmo() - before;
            icon = "asset_ammo"; label = "弹药";
        }
        else if (_kind == "medicine")
        {
            local before = assets.getMedicine();
            assets.addMedicine(_amt);
            realAmt = assets.getMedicine() - before;
            icon = "asset_medicine"; label = "医药";
        }
        else if (_kind == "reserve" && S != null && "changeReserve" in S)
        {
            local before = S.get("Reserve");
            S.changeReserve(_amt);
            realAmt = S.get("Reserve") - before;
            icon = "pale_camp"; label = "防腐尸骸";
        }
        else return;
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

    function giveMount( _mountID, _durPct = 100, preferred=null, exclude=null )
    {
        local M = this.mounts();
        if (M == null || !(_mountID in M.Mounts)) return;
        local rec = M.newRecord(_mountID, { Source = "event" });
        if (preferred!=null) this.prepareGift(rec,preferred,exclude==null?[]:exclude);
        if (_durPct < 100)
            rec.Dur = ::Math.max(1, ::Math.floor(rec.DurMax * _durPct / 100.0).tointeger());
        local received = M.storeRecord(rec, false);
        this.m.Effects.push({
            id = 10,
            icon = "ui/items/" + M.mountIconOf(rec),
            text = (received ? "获得坐骑【" : "仓库已满，坐骑暂存待领取【") + M.Mounts[_mountID].Name + "】"
        });
    }

    function repairTrainingMounts(flying,value)
    {
        local F=::PaleSovereign.Flight, n=0;
        foreach (entry in this.collectOwnedMountRecords(@(r,b) F.isFlyingMount(r.Mount)==flying))
        {
            if (entry.Record.Dur>=entry.Record.DurMax) continue;
            this.repairSingleMountAndArmor(entry,value,0);
            ++n;
        }
        this.m.Effects.push({id=10,icon="ui/icons/health.png",
            text=(flying?"飞行":"地面")+"坐骑休整，"+n+" 匹各恢复至多 "+value+" 点耐久"});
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
                    if (entry.Rider != null) M.updateBoundRecord(entry.Rider, rec);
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
        if (_entry.Rider != null) M.updateBoundRecord(_entry.Rider, rec);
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
        local hp = _bro.getHitpoints();
        if (hp <= 1) return;
        local loss = ::Math.min(hp - 1, ::Math.max(1, ::Math.floor(hp * _pct).tointeger()));
        _bro.setHitpoints(hp - loss);
        this.m.Effects.push({
            id = 16,
            icon = "ui/icons/days_wounded.png",
            text = _bro.getName() + " 损失 [color=" + ::Const.UI.Color.NegativeEventValue + "]" + loss + "[/color] 点生命值"
        });
    }

    function encounterBanner()
    {
        local S=this.ps();
        if (S!=null && S.isActive() && [
            "evt_mount_gryphon_pride.jpg",
            "evt_mount_hyena_bones.jpg",
            "evt_flight_high_wind.jpg",
            "evt_mount_tilt_drill.jpg",
            "evt_mount_camel_horse.jpg",
            "evt_mount_grooming_bones.jpg",
            "evt_mount_hellhound_howl.jpg",
            "evt_mount_serpent_shed.jpg",
            "evt_mount_spider_silk.jpg",
            "evt_mount_stubborn_boar.jpg",
            "evt_flight_eagle_eyrie.jpg",
            "evt_flight_night_scavengers.jpg",
            "evt_flight_raptor_vulture.jpg",
            "evt_flight_sand_vulture.jpg",
            "evt_flight_wounded_pegasus.jpg",
            "evt_flight_wyvern_molt.jpg"
        ].find(this.m.Banner)!=null) return "fh_pale_"+this.m.Banner;
        return this.m.Banner;
    }

    function initFlightScreens()
    {
        this.m.Screens.push({
            ID = "A",
            Text = "",
            Image = "",
            List = [],
            Characters = [],
            Options = [],
            function start( _event )
            {
                this.Text = "[img]gfx/ui/events/pale/" + _event.encounterBanner() + "[/img]" + _event.getMainText();
                this.Characters = _event.buildCharacters();
                this.Options = [];
                _event.addFlightOptions(this.Options);
                foreach (choice in this.Options) _event.wrapGrowthOption(choice);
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
                this.Text = "[img]gfx/ui/events/pale/" + _event.encounterBanner() + "[/img]" + _event.m.Message;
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

    function buildCharacters()
    {
        local out = [];
        if (this.m.Bro1 != null && !::MSU.isNull(this.m.Bro1))
            out.push(this.m.Bro1.getImagePath());
        if (this.m.Bro2 != null && !::MSU.isNull(this.m.Bro2) && (this.m.Bro1 == null || this.m.Bro2.getID() != this.m.Bro1.getID()))
            out.push(this.m.Bro2.getImagePath());
        return out;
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
        this.m.PaleGrowth <- null;
        this.m.MountEntry = null;
        this.m.PetEntry = null;
        this.m.Message = "";
        this.m.Effects = [];
    }
});
