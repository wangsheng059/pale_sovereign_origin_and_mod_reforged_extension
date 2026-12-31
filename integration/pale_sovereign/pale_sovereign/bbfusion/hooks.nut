local B = ::BBFusion, mod = ::BBFusionFW.HooksMod;
local bindContainer = function(path, methods)
{
    mod.rawHook(path,function(p)
    {
        foreach (name in methods)
        {
            local old = p[name];
            p[name] = function(...)
            {
                if (vargv.len() && vargv[0] != null && typeof vargv[0] != "integer") B.EnsureBakedOnce(vargv[0]);
                local args = [this]; args.extend(vargv);
                return old.acall(args);
            };
        }
    });
};
bindContainer("scripts/items/stash_container",["add","insert"]);
bindContainer("scripts/items/item_container",["equip","addToBag"]);
mod.hook("scripts/entity/world/settlements/buildings/building",function(q)
{
    q.fillStash = @(__original) function(...)
    {
        local args = [this], res = null; args.extend(vargv);
        ++B.ShopDepth;
        try { res = __original.acall(args); } catch (e) { --B.ShopDepth; throw e; }
        --B.ShopDepth;
        return res;
    };
});
mod.hook("scripts/ui/global/data_helper",function(q)
{
    q.convertItemToUIData = @(__original) function(...)
    {
        local args = [this]; args.extend(vargv);
        local it = vargv[0];
        B.EnsureBakedOnce(it);
        local out = __original.acall(args), r = B.field(it,"BBF",null);
        if (out != null && r != null && r.Stats.TierID > 0) out.bbfTier <- r.Stats.TierName.tolower();
        return out;
    };
});
mod.hook("scripts/items/item",function(q)
{
    q.getBuyPrice = @(__original) function(...)
    {
        local args = [this]; args.extend(vargv);
        local r = B.field(this,"BBF",null), price = __original.acall(args);
        return r == null || !B.Diablo.MSU.EnablePriceScaling ? price : ::Math.round(price * [1.0,1.25,1.5,2.0,4.0][r.Stats.TierID]).tointeger();
    };
});
mod.hook("scripts/items/armor/armor",function(q)
{
    q.setUpgrade = @(__original) function(up)
    {
        local r = B.field(this,"BBF",null);
        if (B.Reading || r == null) return __original(up);
        local missing = this.m.ConditionMax - this.m.Condition;
        local old = B.upgrade(this), orig = r.Original;
        if (old != null)
        {
            old.m.PreviousCondition <- orig.ConditionMax;
            old.m.PreviousStamina <- orig.StaminaModifier;
        }
        this.m.ConditionMax = orig.ConditionMax + this.m.BBF_UpgCondDelta + B.field(this,"PaleGildedBonus");
        this.m.Condition = ::Math.max(0,this.m.ConditionMax-missing);
        local res = null;
        try { res = __original(up); } catch (e) { B.apply(this,r); throw e; }
        B.apply(this,r);
        this.m.Condition = ::Math.max(0,this.m.ConditionMax-missing);
        return res;
    };
});
// Each class writes its record after the complete native payload (including the armor attachment).
foreach (path in ["weapons/weapon","armor/armor","helmets/helmet","shields/shield"])
{
    mod.hook("scripts/items/" + path,function(q)
    {
        q.getTooltip = @(__original) function(...)
        {
            B.EnsureBakedOnce(this);
            local args = [this]; args.extend(vargv);
            local tt = __original.acall(args);
            B.tooltip(this, tt);
            return tt;
        };
        q.onSerialize = @(__original) function(out)
        {
            __original(out);
            local r = B.field(this,"BBF",null);
            out.writeBool(r != null);
            if (r != null)
            {
                ::MSU.Serialization.serialize(r,out);
                out.writeF32(this.m.Condition);
                out.writeI32(B.field(this,"Ammo",-1));
            }
        };
        q.onDeserialize = @(__original) function(input)
        {
            ++B.Reading;
            try { __original(input); } catch (e) { --B.Reading; throw e; }
            --B.Reading;
            if (!input.readBool())
            {
                if ("PaleSovereign" in ::getroottable() && "FH" in ::PaleSovereign && "applyIron" in ::PaleSovereign.FH)
                    ::PaleSovereign.FH.applyIron(this);
                return;
            }
            local r = ::MSU.Serialization.deserialize(input), health = input.readF32(), ammo = input.readI32();
            B.apply(this,r,health);
            if (ammo >= 0) this.m.Ammo <- ammo;
        };
    });
}
mod.hook("scripts/skills/skill",function(q)
{
    q.getFatigueCost = @(__original) function(...)
    {
        local args = [this]; args.extend(vargv);
        local cost = __original.acall(args), it = null;
        try { it = this.getItem(); } catch (e) {}
        if (it == null || ::MSU.isNull(it)) return cost;
        local r = B.field(it,"BBF",null);
        if (r == null || cost <= 0) return cost;
        if (r.Kind == "weapon") return ::Math.max(0,cost-(r.Version >= 3 ? B.value(r.Stats,"FAT") : B.change(cost,B.value(r.Stats,"FAT"))));
        return cost;
    };
});
mod.hook("scripts/items/weapons/weapon",function(q)
{
    q.onUpdateProperties = @(__original) function(p)
    {
        __original(p);
        local r = B.field(this,"BBF",null);
        if (r == null) return;
        local accuracy="AdditionalAccuracy" in r.Original?r.Original.AdditionalAccuracy:0;
        local rawAcc=B.value(r.Stats,"ACC");
        local v=r.Version >= 3 ? rawAcc : B.change(accuracy>0?accuracy:10,rawAcc);
        if (this.isItemType(::Const.Items.ItemType.MeleeWeapon)) p.MeleeSkill += v;
        else p.RangedSkill += v;
    };
});
