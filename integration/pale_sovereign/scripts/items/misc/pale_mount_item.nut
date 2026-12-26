// 坐骑（独立杂项物品，数据全在记录里）。不带武器/护甲类型，BBFusion 按 ID 排除。
// 右键或双击：给当前选中的兄弟绑定；已有坐骑时旧坐骑退回仓库（需要一个空位）。
this.pale_mount_item <- ::inherit("scripts/items/item", {
    m = {
        PaleMountRecord = null,
        PaleFixedStats = true   // 随机属性系统的排除标识
    },

    function create()
    {
        this.item.create();
        this.m.ID = ::PaleSovereign.Mounts.MountItemID;
        this.m.Name = "坐骑";
        this.m.SlotType = ::Const.ItemSlot.None;
        this.m.ItemType = ::Const.Items.ItemType.Misc | ::Const.Items.ItemType.Usable;
        this.m.IsUsable = true;
        this.m.IsAllowedInBag = false;
        this.m.IsDroppedAsLoot = true;
        this.m.Icon = "mounts/pale_mount_warhorse_70x70.png";
        this.m.IconLarge = this.m.Icon;
        this.m.PaleMountRecord = null;
    }

    function getRecord()
    {
        return this.m.PaleMountRecord;
    }

    function setRecord( _record )
    {
        this.m.PaleMountRecord = ::PaleSovereign.Mounts.normalize(_record);
        this.refresh();
    }

    // 固定属性：名称、价格、图标一律按定义重算
    function refresh()
    {
        local M = ::PaleSovereign.Mounts, record = this.m.PaleMountRecord;
        if (!M.isKnown(record))
        {
            this.m.Name = "未知坐骑";
            this.m.Description = "对应的坐骑模块没有载入，数据已原样保留。";
            this.m.Value = 0;
            return;
        }
        local def = M.Mounts[record.Mount];
        this.m.Name = M.nameOf(record);
        this.m.Description = def.Description;
        this.m.Icon = M.mountIconOf(record);
        this.m.IconLarge = this.m.Icon;
        this.m.Value = def.Value;
        if (record.Armor in M.Armors)
            this.m.Value += M.Armors[record.Armor].Value;
    }

    function getTooltip()
    {
        local M = ::PaleSovereign.Mounts, record = this.m.PaleMountRecord;
        local ret = [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 66, type = "text", text = this.getValueString() },
            { id = 3, type = "image", image = this.getIcon() }
        ];
        if (!M.isKnown(record))
            return ret;
        ret.extend(M.recordTooltip(record));
        if (!record.Wreck && record.Dur > 0 && "getSelectedCharacterScreenBro" in M)
        {
            local selectedBro = null;
            try { selectedBro = M.getSelectedCharacterScreenBro(); } catch (e) { selectedBro = null; }
            if (selectedBro != null && !::MSU.isNull(selectedBro))
            {
                local chk = null;
                try { chk = M.checkRide(selectedBro, record.Mount); } catch (e) { chk = null; }
                if (chk != null && !chk.OK)
                    ret.push({ id = 64, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("当前选中角色无法骑乘：" + chk.Reason) });
            }
        }
        ret.push({ id = 65, type = "text", icon = "ui/icons/special.png", text = "右键使用：配给当前选中的兄弟；已有的坐骑退回仓库" });
        ret.push({ id = 68, type = "text", icon = "ui/icons/special.png", text = "配给后获得战场「骑乘 / 骑兵冲锋」动作；特技树【骑术】在招募、升阶或古堡传授时先天决定，与装备坐骑无关" });
        if (!::PaleSovereign.isActive())
            ret.push({ id = 67, type = "text", icon = "ui/icons/special.png", text = "大地图顶栏「坐骑整备」（B 键）里可以改步战、卸马卸甲、领出仓库满时没放下的坐骑" });
        return ret;
    }

    function onUse( _actor, _item = null )
    {
        local M = ::PaleSovereign.Mounts, record = this.m.PaleMountRecord;
        if ((::Tactical != null && ::Tactical.isActive()) || !M.isKnown(record) || !M.checkRide(_actor, record.Mount).OK)
            return false;
        if (record.Wreck || record.Dur <= 0)
            return false;
        if (M.getBoundRecord(_actor) != null && !::World.Assets.getStash().hasEmptySlot())
            return false;
        local previous = M.unbind(_actor);
        if (!M.bind(_actor, record))
        {
            if (previous != null)
                M.bind(_actor, previous);
            return false;
        }
        if (previous != null)
            M.storeRecord(previous);
        ::Sound.play("sounds/inventory/wardog_inventory_0" + ::Math.rand(1, 3) + ".wav", ::Const.Sound.Volume.Inventory);
        return true;
    }

    function isSetForSale()
    {
        local M = ::PaleSovereign.Mounts;
        if ("Pets" in M && M.Pets != null && M.Pets.isPetMountRecord(this.m.PaleMountRecord))
            return false;
        try { return this.item.isSetForSale(); } catch (e) { return false; }
    }

    function setForSale( _f )
    {
        local M = ::PaleSovereign.Mounts;
        if (_f && "Pets" in M && M.Pets != null && M.Pets.isPetMountRecord(this.m.PaleMountRecord))
            _f = false;
        try { this.item.setForSale(_f); } catch (e) {}
    }

    function onSerialize( _out )
    {
        this.item.onSerialize(_out);
        _out.writeString(this.m.PaleMountRecord == null ? "" : ::PaleSovereign.Mounts.pack(this.m.PaleMountRecord));
    }

    function onDeserialize( _in )
    {
        this.item.onDeserialize(_in);
        this.m.PaleMountRecord = ::PaleSovereign.Mounts.unpack(_in.readString());
        this.refresh();
    }
});
