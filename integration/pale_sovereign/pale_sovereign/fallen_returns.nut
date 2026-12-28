// One campaign identity and a separate one-use ticket for each actual death.
// An unconscious player still receives onDeath, but has never left the company.
local S = ::PaleSovereign;

S.isReturnedComrade <- function( bro )
{
    return this.isUndead(bro) && !this.isChief(bro) && !this.isGhost(bro)
        && bro.getFlags().has("PaleFormerLiving");
};

S.nextFallenToken <- function()
{
    local serial = this.get("FallenSerial") + 1;
    this.set("FallenSerial", serial);
    return "fallen_" + serial;
};

S.onLivingDeath = function( bro, fatality )
{
    if (this.Battle == null || fatality == ::Const.FatalityType.Unconscious
        || fatality == ::Const.FatalityType.Decapitated || fatality == ::Const.FatalityType.Smashed
        || bro == null || ::MSU.isNull(bro) || bro.isGuest() || this.isChief(bro)) return;
    local former = this.isReturnedComrade(bro);
    if (!former && !this.isLivingBro(bro)) return;
    local indenture = !former && bro.getSkills().hasSkill("trait.pale_death_indenture");
    if (!former && bro.getLevel() < this.ConvertLevel && !indenture) return;
    local flags = bro.getFlags();
    if (!flags.has("PaleFallenSoul")) flags.set("PaleFallenSoul", this.nextFallenToken());
    local soul = flags.get("PaleFallenSoul");
    if (!("FallenLiving" in this.Battle)) this.Battle.FallenLiving <- [];
    foreach (existing in this.Battle.FallenLiving)
        if (existing.FallenSoul == soul) return;
    local rec = this.snapshotBro(bro);
    rec.Name = bro.getNameOnly();
    rec.FallenID <- bro.getID();
    rec.FallenSoul <- soul;
    rec.DeathTicket <- this.nextFallenToken();
    rec.FallenStage <- former ? ::Math.max(1, flags.getAsInt("PaleFallenStage")) : 0;
    rec.FallenTier <- former ? this.getUndeadTier(bro) : 0;
    if (indenture)
        rec.Flags += (rec.Flags.len() ? ";" : "") + "Indenture=1";
    this.Battle.FallenLiving.push(rec);
};

// A name is never authority for removing a brother. Old, unattested offers
// are withheld if the original could still be present under the same name.
S.fallenSourcePresent <- function( rec )
{
    local known = "FallenSoul" in rec && typeof rec.FallenSoul == "string" && rec.FallenSoul != "";
    foreach (bro in ::World.getPlayerRoster().getAll())
    {
        if (bro == null || ::MSU.isNull(bro) || !bro.isAlive()) continue;
        local flags = bro.getFlags();
        if (known)
        {
            if (flags.has("PaleFallenSoul") && flags.get("PaleFallenSoul") == rec.FallenSoul) return true;
            if (!flags.has("PaleFallenSoul") && "FallenID" in rec && bro.getID() == rec.FallenID) return true;
        }
        else if (bro.getName() == rec.Name || bro.getNameOnly() == rec.Name) return true;
    }
    return false;
};

S.queueFallenComrades <- function()
{
    if (!("FallenLiving" in this.Battle) || this.Battle.FallenLiving.len() == 0) return;
    local list = this.pendingList("Convert"), seen = {};
    foreach (rec in list) if (rec.FallenSoul != "") seen[rec.FallenSoul] <- true;
    foreach (rec in this.Battle.FallenLiving)
    {
        if (rec.FallenSoul in seen || this.fallenSourcePresent(rec)) continue;
        list.push(rec);
        seen[rec.FallenSoul] <- true;
    }
    this.savePendingList("Convert", list);
    this.Battle.FallenLiving.clear();
    this.set("ConvertNotice", list.len() > 0 ? 1 : 0);
};

S.VictoryHooks.push(function() { this.queueFallenComrades(); });

S.returnedSkeleton <- function( source, roster )
{
    // Keep the learned perks, XP, talents and kills. Do not apply the living
    // conversion's level reduction for every new skeleton body.
    local rec = clone source;
    if (rec.Kind != "skeleton")
    {
        local tier = rec.FallenTier == "" ? 1 : rec.FallenTier.tointeger();
        rec.Kind = "skeleton";
        rec.Background = tier >= 3 ? "pale_skeleton_king_background"
            : (tier >= 2 ? "pale_grave_guard_background" : this.UndeadKinds.skeleton.Background);
        local keep = ["PaleUndeadKind=skeleton"];
        if (tier >= 2) keep.push("PaleMiddleBranch=grave_guard");
        foreach (entry in this.splitList(rec.Flags, ";"))
        {
            local eq = entry.find("=");
            if (eq == null) continue;
            if (["PaleUndeadKind", "PaleMiddleBranch", "PaleHeadVariant", "PaleBodyVariant", "PaleDetailVariant",
                "PaleLoreBranch", "PaleLoreForm"].find(entry.slice(0, eq)) == null) keep.push(entry);
        }
        rec.Flags = this.joinList(keep, ";");
        rec.PerkTree = "";
    }
    local bro = this.rebuildUndead(rec, roster);
    bro.setHitpointsPct(1.0);
    return bro;
};

S.convertPanel <- function( event, screen )
{
    local list = this.pendingList("Convert"), room = [{ text = "名册空位", short = "名册已满", ok = ::World.getPlayerRoster().getSize() < ::World.Assets.getBrothersMax() }];
    this.craftPage(screen, "战死的同袍先转为行尸，再次阵亡后转为骷髅。", list.len() == 0 ? "没有等待转化的同袍。" : "");
    foreach (i, rec in list)
    {
        if (this.fallenSourcePresent(rec)) continue;
        local index = i, ticket = rec.DeathTicket, first = rec.FallenStage == "" || rec.FallenStage.tointeger() == 0, form = first ? "行尸" : "骷髅";
        local traits = first ? [{ name = "旧日同袍", desc = "继承 1 个生前特质，清除永久伤，等级约为生前的 70%", bad = false }] : [{ name = "旧日同袍", desc = "保留等级与已学特技", bad = false }];
        local row = function( _pay, _cost, _sub )
        {
            this.craftRow(screen, { verb = "转化", name = rec.Name, icon = "ui/backgrounds/pale_" + (first ? "zombie" : "skeleton") + ".png", sub = rec.Level + " 级 → " + form + " · " + _sub, kind = rec.Level + " 级 · 转为" + form, traits = traits, cost = _cost, need = room },
                @() S.convertPending(index, _pay, ticket));
        }.bindenv(this);
        if (this.splitList(rec.Flags, ";").find("Indenture=1") != null || rec.Flags.find(",Indenture=1") != null)
            row("indenture", this.craftCost(this.ConvertCost.Indenture), "生前死契");
        else
        {
            local chain = this.craftCost(this.ConvertCost.Reserve);
            chain.push(this.craftChain(1));
            row("jade", this.craftCost(this.ConvertCost.Reserve, 0, 1), "用古代魂玉");
            row("chain", chain, "用缚魂锁链");
        }
    }
    if (list.len() > 0)
        this.option(screen, "让他们入土为安", function() { S.savePendingList("Convert", []); S.set("ConvertNotice", 0); return "你合上了他们的眼睛。这一回，死人就留在土里。"; });
};

S.convertPending <- function( index, pay, ticket = null )
{
    local list = this.pendingList("Convert"), roster = ::World.getPlayerRoster();
    if (index < 0 || index >= list.len() || (ticket != null && ticket != list[index].DeathTicket)) return "这份转化记录已失效。";
    local rec = list[index];
    if (this.fallenSourcePresent(rec)) return "这名同袍仍在名册中，不能重复转化。未消耗材料。";
    if (roster.getSize() >= ::World.Assets.getBrothersMax()) return "名册已满。";
    local indenture = rec.Flags.find("Indenture=1") != null;
    if (indenture ? pay != "indenture" : (pay != "jade" && pay != "chain")) return "转化材料选择已失效。";
    local reserve = indenture ? this.ConvertCost.Indenture : this.ConvertCost.Reserve;
    if (this.get("Reserve") < reserve || (!indenture && this.countItems("misc.pale_" + pay) < 1)) return "材料不够。";
    local stage = rec.FallenStage == "" ? 0 : rec.FallenStage.tointeger();
    local temp = ::World.getTemporaryRoster(), before = clone temp.getAll(), bro = null;
    try
    {
        bro = stage == 0 ? this.convertToUndead(rec, this.canUseTierSystem(), temp, "zombie") : this.returnedSkeleton(rec, temp);
        local flags = bro.getFlags();
        flags.set("PaleFallenSoul", rec.FallenSoul == "" ? this.nextFallenToken() : rec.FallenSoul);
        flags.set("PaleFallenStage", stage + 1);
        if (this.fallenSourcePresent(rec)) throw "a surviving source joined during preparation";
        roster.add(bro);
        temp.remove(bro);
    }
    catch (err)
    {
        foreach (pending in temp.getAll())
            if (before.find(pending) == null && pending != null && !::MSU.isNull(pending)) temp.remove(pending);
        if (bro != null && !::MSU.isNull(bro) && roster.getAll().find(bro) != null) roster.remove(bro);
        ::logError("[PaleSovereign] fallen conversion preparation: " + err);
        return "转化未完成。原记录和材料已保留。";
    }
    if (!indenture && !this.removeMaterial(pay))
    {
        roster.remove(bro);
        return "材料不够。";
    }
    this.changeReserve(-reserve);
    list.remove(index);
    this.savePendingList("Convert", list);
    if (!list.len()) this.set("ConvertNotice", 0);
    ::World.Assets.updateFormation(true);
    this.moodWave(rec.Name);
    return bro.getName() + " 睁开了眼，重新站回了队列。\n\n（转为【" + bro.getBackground().getNameOnly() + "】，" + bro.getLevel() + " 级）";
};
