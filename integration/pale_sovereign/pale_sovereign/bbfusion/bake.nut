local B = ::BBFusion, E = ::Elemental;
B.capture <- function(it, kind)
{
    local orig = {};
    foreach (k in ["ConditionMax","StaminaModifier","RegularDamage","RegularDamageMax","DirectDamageMult","DirectDamageAdd","ArmorDamageMult",
        "ChanceToHitHead","ShieldDamage","AmmoMax","MeleeDefense","RangedDefense","Reach","FatigueOnSkillUse","AdditionalAccuracy"])
    {
        local v = this.field(it, k, null);
        if (typeof v == "integer" || typeof v == "float") orig[k] <- v;
    }
    if (!("StaminaModifier" in orig)) orig.StaminaModifier <- 0;
    if ("ConditionMax" in orig) orig.ConditionMax-=this.field(it,"PaleGildedBonus");
    local rec = {Version=3, Kind=kind, Original=orig, Stats=null, FromShop=this.ShopDepth > 0 && !this.OutdoorDepth};
    if (kind == "armor")
    {
        local up = this.upgrade(it);
        if (up != null)
        {
            local delta = this.deltas(up, orig.StaminaModifier);
            orig.ConditionMax = this.field(up, "PreviousCondition", orig.ConditionMax - delta.Cond);
            orig.StaminaModifier = this.field(up, "PreviousStamina", orig.StaminaModifier - delta.Stam);
            if (orig.ConditionMax <= 0) orig.ConditionMax = it.m.ConditionMax - delta.Cond;
        }
    }
    return rec;
};
B.upgrade <- function(it)
{
    try { return it.getUpgrade(); } catch (e) {}
    return this.field(it, "Upgrade", null);
};
B.deltas <- function(up, stamina)
{
    if (up == null) return { Cond=0, Stam=0 };
    local mod = -this.field(up,"StaminaModifier"), id = up.getID();
    if (!mod && (id == "armor_upgrade.light_padding_replacement" || id == "armor_upgrade.ph_named_light_padding_replacement"))
        mod = -::Math.floor(stamina * this.field(up,"SpecialModifier",20) * 0.01).tointeger();
    return {Cond=this.field(up,"ConditionModifier"), Stam=mod};
};
B.change <- function(value, percent)
{
    if (!percent || !value) return 0;
    return (percent < 0 ? -1 : 1) * ::Math.max(1, ::Math.round(::Math.abs(value * percent) * 0.01).tointeger());
};
B.value <- function(s,key) { return key in s ? s[key] : 0; };
B.apply <- function(it, r, current = null, first = false)
{
    local s = r.Stats, o = r.Original, m = it.m;
    local body = r.Kind == "armor", head = r.Kind == "helmet", weapon = r.Kind == "weapon";
    it.BBFusionStats <- s;
    m.BBF <- r;
    m.BBF_BakedKey <- r.Version + "." + r.Kind + "." + s.TierID;
    m.BBF_BaseStaminaModifier <- o.StaminaModifier;
    local up = body ? this.upgrade(it) : null, delta = this.deltas(up, o.StaminaModifier);
    m.BBF_UpgCondDelta <- delta.Cond;
    m.BBF_UpgStamDelta <- delta.Stam;
    if (up != null)
    {
        up.m.PreviousCondition <- o.ConditionMax;
        up.m.PreviousStamina <- o.StaminaModifier;
    }
    m.StaminaModifier = o.StaminaModifier + delta.Stam;
    if ("ConditionMax" in o)
    {
        local old = m.ConditionMax, v = current == null ? m.Condition : current;
        m.BBF_BaseConditionMax <- o.ConditionMax;
        local bonus = (body || head) ? this.value(s, body ? "ARM" : "HEAD") : this.change(o.ConditionMax,this.value(s,"DUR"));
        m.ConditionMax = ::Math.max(1,o.ConditionMax + bonus + delta.Cond + this.field(it,"PaleGildedBonus"));
        if (first && old > 0) v = ::Math.round(v.tofloat() * m.ConditionMax / old).tointeger();
        m.Condition = ::Math.max(0,::Math.min(m.ConditionMax,v));
    }
    if (weapon)
    {
        local dmgVal = this.value(s,"DMG");
        local flatDmg = r.Version >= 2;
        foreach (f in ["RegularDamage","RegularDamageMax"])
            if (f in o) m[f] = ::Math.max(o[f] > 0 ? 1 : 0, o[f] + (flatDmg ? dmgVal : this.change(o[f], dmgVal)));
        if ("ArmorDamageMult" in o) m.ArmorDamageMult = ::Math.maxf(0.0,o.ArmorDamageMult+0.01*this.value(s,"ARM"));
        if ("DirectDamageAdd" in o) m.DirectDamageAdd = o.DirectDamageAdd+0.01*this.value(s,"IGN");
        if ("ChanceToHitHead" in o) m.ChanceToHitHead = o.ChanceToHitHead + this.value(s,"HEAD");
        if ("Reach" in o) m.Reach = ::Math.max(1, o.Reach + this.value(s,"RNG"));
        if ("ShieldDamage" in o) m.ShieldDamage = ::Math.max(0, o.ShieldDamage + (r.Version >= 3 ? this.value(s,"SHD") : this.change(o.ShieldDamage,this.value(s,"SHD"))));
        if ("AmmoMax" in o && "AMMO" in s)
        {
            local before = m.AmmoMax;
            m.AmmoMax = ::Math.max(1,o.AmmoMax + (r.Version >= 3 ? s.AMMO : this.change(o.AmmoMax,s.AMMO)));
            m.Ammo = ::Math.max(0, ::Math.min(m.AmmoMax, m.Ammo + (first ? m.AmmoMax - before : 0)));
        }
    }
    if (weapon && "PaleSovereign" in ::getroottable() && "FH" in ::PaleSovereign && "applyIron" in ::PaleSovereign.FH) ::PaleSovereign.FH.applyIron(it);
    if (r.Kind == "shield")
    {
        m.StaminaModifier=::Math.min(0,o.StaminaModifier+this.value(s,"FAT"));
        if ("FatigueOnSkillUse" in o) m.FatigueOnSkillUse=o.FatigueOnSkillUse-this.value(s,"SHD");
        if ("MeleeDefense" in o) m.MeleeDefense=o.MeleeDefense+this.change(o.MeleeDefense,this.value(s,"MDEF"));
        if ("RangedDefense" in o) m.RangedDefense=o.RangedDefense+this.change(o.RangedDefense,this.value(s,"RDEF"));
    }
};
B.Armor.GetShieldDefBonus <- function(it,ranged)
{
    local r = B.field(it,"BBF",null);
    if (r == null || r.Kind != "shield") return 0;
    local k = ranged ? "RangedDefense" : "MeleeDefense";
    return k in r.Original ? B.change(r.Original[k],B.value(r.Stats,ranged ? "RDEF" : "MDEF")) : 0;
};
B.ApplyFusionArmorItem <- function(it,stats,owner)
{
    local r = this.field(it,"BBF",null);
    if (r == null) return;
    local full = it.m.Condition >= it.m.ConditionMax;
    r.Stats = stats;
    this.apply(it,r);
    if (full) it.m.Condition = it.m.ConditionMax;
};
B.EnsureBakedOnce <- function(it,kind=null)
{
    if (it == null || this.Reading > 0 || typeof it!="table" && typeof it!="instance" || !this.Diablo.MSU.EnableRandomStats) return null;
    local r = this.field(it,"BBF",null);
    if (r != null) return r.Stats;
    if (!this.IsEligible(it)) return null;
    kind = this.kind(it);
    r = this.capture(it,kind);
    if ("rollNamed" in E && kind == "weapon") E.rollNamed(it);
    local named = this.isNamed(it);
    local tier = this.quality(r.FromShop,::Math.rand(this.qualityFloor(r.FromShop,named),1000),named);
    local s = this.roll(it,r,tier,this.slots(kind,tier,::Math.rand(1,100)));
    if (kind == "armor" || kind == "helmet")
    {
        local k = kind == "armor" ? "ARM" : "HEAD";
        if (k in s) s[k] = this.change(r.Original.ConditionMax,s[k]);
    }
    r.Stats = s;
    this.apply(it,r,null,true);
    return s;
};
B.labels <- { DMG="伤害", IGN="穿甲伤害比例", ARM="护甲伤害", HEAD="爆头概率", FAT="疲劳减免", DUR="耐久", ACC="命中修正", AMMO="投掷弹药", SHD="破盾伤害", RNG="触及", MDEF="近战防御", RDEF="远程防御" };
// Match slot_tier.css frame hues while keeping contrast legible on parchment tooltips.
B.TierColors <- ["", "#1e9c37", "#2568d8", "#8f2cd6", "#c47a00"];
B.tooltip <- function(it, tt)
{
    if (tt == null) return;
    local r = this.field(it,"BBF",null);
    if (r != null && r.Stats.TierID > 0)
    {
        local s = r.Stats;
        local tierColor = s.TierID < this.TierColors.len() ? this.TierColors[s.TierID] : "";
        local tierText = tierColor != "" ? ::MSU.Text.color(tierColor, this.Quality[s.TierID]) : this.Quality[s.TierID];
        tt.push({id=6220,type="text",text=tierText});
        local idx = 1;
        foreach (key in s.Keys)
        {
            if (key.find("ELEM_") == 0 || key.find("RES_") == 0) continue;
            if (!(key in this.labels)) continue;
            local label = this.labels[key], pct = key != "RNG" && !(key == "DMG" && r.Version >= 2) && !((key == "AMMO" || key == "SHD" || key == "FAT" || key == "ACC") && r.Version >= 3);
            if (s.Kind == "armor" || s.Kind == "helmet") { label = "耐久"; pct = false; }
            if (s.Kind == "shield" && (key == "FAT" || key == "SHD")) { label = key == "FAT" ? "负重减免" : "盾技疲劳减免"; pct = false; }
            local valText = (s[key] >= 0 ? "+" : "") + s[key] + (pct ? "%" : "");
            tt.push({id=6220 + idx++,type="text",text=label + " " + ::MSU.Text.colorNegative(valText)});
        }
    }
    if ("itemTooltip" in E) E.itemTooltip(it,tt);
};
