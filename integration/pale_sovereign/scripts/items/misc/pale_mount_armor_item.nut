// 坐骑护甲（独立杂项物品）。固定属性：上限、档位、特效、价格只来自定义表，读档只裁剪当前甲值。
// 右键或双击：装到当前选中兄弟的坐骑上；换下的鞍甲退回仓库（需要一个空位）。
this.pale_mount_armor_item <- ::inherit("scripts/items/item", {
    m = {
        PaleArmorRecord = null,
        PaleFixedStats = true
    },

    function create()
    {
        this.item.create();
        this.m.ID = ::PaleSovereign.Mounts.ArmorItemID;
        this.m.Name = "坐骑护甲";
        this.m.SlotType = ::Const.ItemSlot.None;
        this.m.ItemType = ::Const.Items.ItemType.Misc | ::Const.Items.ItemType.Usable;
        this.m.IsUsable = true;
        this.m.IsAllowedInBag = false;
        this.m.IsDroppedAsLoot = true;
        this.m.Icon = "mounts/armor/pale_marmor_mail_barding.png";
        this.m.IconLarge = this.m.Icon;
        this.m.PaleArmorRecord = null;
    }

    function getRecord()
    {
        return this.m.PaleArmorRecord;
    }

    function setRecord( _record )
    {
        this.m.PaleArmorRecord = ::PaleSovereign.Mounts.normalizeArmor(_record);
        this.refresh();
    }

    function refresh()
    {
        local M = ::PaleSovereign.Mounts, record = this.m.PaleArmorRecord;
        if (record == null || !(record.Armor in M.Armors))
        {
            this.m.Name = "未知坐骑护甲";
            this.m.Description = "对应的模块没有载入，数据已原样保留。";
            this.m.Value = 0;
            this.m.Condition = 1.0;
            this.m.ConditionMax = 1.0;
            return;
        }
        local def = M.Armors[record.Armor];
        this.m.Name = def.Name;
        this.m.Description = def.Description;
        this.m.Icon = def.Icon;
        this.m.IconLarge = def.Icon;
        this.m.Value = def.Value;
        // 骨修甲不走工具：对外显示满耐久，避免被工具修理队列选中
        this.m.ConditionMax = def.BoneRepair ? 1.0 : def.Armor * 1.0;
        this.m.Condition = def.BoneRepair ? 1.0 : record.Val * 1.0;
    }

    // 原版工具修理与其他系统写入当前值时同步回记录，且不超过固定上限
    function setCondition( _a )
    {
        local record = this.m.PaleArmorRecord, M = ::PaleSovereign.Mounts;
        if (record == null || !(record.Armor in M.Armors) || M.Armors[record.Armor].BoneRepair)
            return;
        record.Val = ::Math.max(0, ::Math.min(::Math.floor(_a), M.Armors[record.Armor].Armor));
        this.m.Condition = ::Math.minf(_a, this.m.ConditionMax);
    }

    function getArmor()
    {
        return this.m.PaleArmorRecord == null ? 0 : this.m.PaleArmorRecord.Val;
    }

    function getArmorMax()
    {
        local M = ::PaleSovereign.Mounts, record = this.m.PaleArmorRecord;
        return record != null && record.Armor in M.Armors ? M.Armors[record.Armor].Armor : 0;
    }

    function getTooltip()
    {
        local M = ::PaleSovereign.Mounts, record = this.m.PaleArmorRecord;
        local ret = [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 66, type = "text", text = this.getValueString() },
            { id = 3, type = "image", image = this.getIcon() }
        ];
        if (record == null || !(record.Armor in M.Armors))
            return ret;
        ret.extend(M.armorTooltip(record.Armor, record.Val));
        ret.push({ id = 65, type = "text", icon = "ui/icons/special.png", text = "右键使用：装到当前选中兄弟的坐骑上；换下的鞍甲退回仓库" });
        if (!::PaleSovereign.isActive())
            ret.push({ id = 67, type = "text", icon = "ui/icons/special.png", text = "大地图顶栏「坐骑整备」（B 键）里可以改步战、卸马卸甲、领出仓库满时没放下的坐骑" });
        return ret;
    }

    function onUse( _actor, _item = null )
    {
        local M = ::PaleSovereign.Mounts, record = this.m.PaleArmorRecord;
        if ((::Tactical != null && ::Tactical.isActive()) || record == null)
            return false;
        local mount = M.getBoundRecord(_actor);
        if (mount == null || M.checkArmor(mount.Mount, record.Armor) != null)
            return false;
        if (mount.Armor != "" && !::World.Assets.getStash().hasEmptySlot())
            return false;
        local previous = M.takeArmor(mount);
        M.putArmor(mount, record);
        M.saveRecord(_actor, mount);
        M.syncRider(_actor);
        if (previous != null)
            M.storeRecord(previous, true);
        ::Sound.play("sounds/inventory/armor_upgrade_use_01.wav", ::Const.Sound.Volume.Inventory);
        return true;
    }

    function onSerialize( _out )
    {
        this.item.onSerialize(_out);
        _out.writeString(this.m.PaleArmorRecord == null ? "" : ::PaleSovereign.Mounts.pack(this.m.PaleArmorRecord));
    }

    function onDeserialize( _in )
    {
        this.item.onDeserialize(_in);
        this.m.PaleArmorRecord = ::PaleSovereign.Mounts.unpackArmor(_in.readString());
        this.refresh();
    }
});
