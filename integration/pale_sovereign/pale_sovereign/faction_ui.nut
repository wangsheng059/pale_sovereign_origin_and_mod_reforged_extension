// Transient controller. Only observations, bookmarks and acknowledgements survive a save.
local S=::PaleSovereign, F=S.FH, C=::Conquest;
F.Window <- null;
F.WindowNumber <- 0;
F.WindowKeyTime <- -10.0;
F.WindowDeferred <- null;
F.WindowFeed <- [];
F.WindowTabs <- [
    ["news","当前威胁","threat"],["sites","据点与设施","sites"],["units","运输与军队","supply"],
    ["front","北境与冥界","mammoth_bones"],["jobs","合同与求援","contracts"],["local","附近行动","nearby"],["allies","占领与随军","available"],
    ["order","王庭议事厅","capital_court"],["games","比武与御苑","champions"],["history","战报与回执","pending"]
];
F.WindowBuilders <- {};
F.windowReady <- function()
{
    return this.Enabled && !this.Loading && !this.IsPreSim && this.D!=null && this.D.Stages[1];
};
F.clearUI <- function()
{
    this.Window=null;
    this.WindowDeferred=null;
    this.WindowKeyTime=-10.0;
    this.WindowFeed.clear();
    this.WindowToastTime=0.0;
    ++this.WindowNumber;
};
F.milPage <- function()
{
    if (!("Journal" in this.D)) this.D.Journal <- { Help=false, Follow="", Reports={}, Last=-1, Beacon=0 };
    return this.D.Journal;
};
F.uiKey <- function( id )
{
    local kb=(id=="assault"?C.Mod:S.MSU).Keybinds.getKeybind(id);
    if (kb!=null)
    {
        local label=kb.getKeyCombinationsCapitalized();
        if (label!="" && label!=null) return label;
    }
    return "未绑定 · 可点击";
};
F.uiConflict <- function()
{
    local kb=S.MSU.Keybinds.getKeybind("open_faction_intel");
    if (kb==null) return false;
    local byKey=::MSU.System.Keybinds.KeybindsByKey;
    foreach (key in kb.getRawKeyCombinations())
    {
        if (key=="" || !(key in byKey)) continue;
        foreach (other in byKey[key]) if (other!=kb && other.hasState(::MSU.Key.State.World)) return true;
    }
    return false;
};
F.notify <- function( message )
{
    if (!this.windowReady() || this.Creating) return;
    this.WindowFeed.push(message);
    if (this.WindowFeed.len()>8) this.WindowFeed.remove(0);
};
F.uiPush <- function( method, model )
{
    if (!("State" in ::World) || ::World.State==null || ::World.State.getEventScreen()==null) return false;
    local js=::World.State.getEventScreen().m.JSHandle;
    if (js==null) return false;
    js.asyncCall(method,model);
    return true;
};
F.uiFinish <- function( notify=true, native=false )
{
    local w=this.Window;
    if (w==null) return;
    this.Window=null;
    if (notify) this.uiPush("closeFactionMap",w.Token);
    local st=::World.State;
    if (w.Ledger)
    {
        if (native && S.inLedger()) S.closeLedger();
        return;
    }
    if (w.Locked && st.isInputLocked()) st.setInputLocked(false);
    if (w.Paused && st.m.IsGamePaused && st.m.CombatProperties==null && st.m.LastEnteredTown==null && !st.m.MenuStack.hasBacksteps() && ::World.Events.m.ActiveEvent==null)
        st.setPause(false);
};
F.windowPage <- function( page, label, object="", focus="", back=true )
{
    local w=this.Window;
    if (w==null || !(page in this.WindowBuilders)) return false;
    if (back && w.Page!="") w.Stack.push([w.Page,w.Label,w.Object,w.Focus]);
    w.Page=page;
    w.Label=label;
    w.Object=object;
    w.Focus=focus;
    w.Prompt=null;
    return true;
};
F.tabLabel <- function( name )
{
    foreach (item in this.WindowTabs) if (name==item[0]) return item[1];
    return "战区军情";
};
F.uiTabs <- function()
{
    local out=[];
    foreach (tab in this.WindowTabs)
    {
        if (tab[0]=="order" && !this.signed() && !this.canRequestAudience() && !(this.on("GoblinPaleDiplomacy") && "Invited" in this.D.Court && this.D.Court.Invited)
            && (this.getHub("court")==null || this.getHub("court").Route!="necropolis")) continue;
        if (tab[0]=="front" && !this.on("BarbarianHub") && !this.on("OrcHub") && !this.on("UndeadHub")) continue;
        if (tab[0]=="games" && !this.on("NobleCitadels") && !this.on("SouthernCities")) continue;
        if (tab[0]=="allies" && !S.isActive() && C.getOwnedSettlements().len()==0) continue;
        out.push(tab);
    }
    return out;
};
F.openPanel <- function( site=null, mode="news", source="", anchor="" )
{
    if (this.Window!=null || this.WindowDeferred!=null || !this.windowReady()) return false;
    local st=::World.State, ledger=source=="book";
    if (ledger ? !S.inLedger() : (!S.canOpenManualEvent() || st.isInputLocked() || st.m.LastEnteredTown!=null)) return false;
    if (this.D.Encounter!=null && this.D.Encounter.Started) return false;
    local page=(mode=="court" || mode=="audience")?"order":mode;
    local h=site==null?null:this.of(site);
    if (!(page in this.WindowBuilders)) return false;
    ::Tooltip.hide();
    local w={ Token=++this.WindowNumber, Version=0, Seq=0, Ops={}, Page="", Label="", Object="", Focus="", Stack=[], Prompt=null,
        Receipt="", Ledger=ledger, Source=source, Tabbed=false, Guide=false, Locked=false, Paused=false, Busy=false, Picks=[], Form="", Temp=null, Model=null };
    this.Window=w;
    this.windowPage(page,this.tabLabel(page),h==null?anchor:h.UID,anchor,false);
    if (!ledger)
    {
        if (!st.isPaused()) {st.setPause(true);w.Paused=true;}
        st.setInputLocked(true);
        w.Locked=true;
    }
    // The three-step tour opens once per campaign, over the threat page.
    local tour=mode=="news" && !this.milPage().Help && S.MSU.ModSettings.getSetting("PaleGuide_Enabled").getValue()==true;
    w.Guide=tour;
    try
    {
        if (this.uiPush("openFactionMap",this.displayWindow()))
        {
            if (tour) this.milPage().Help=true;
            return true;
        }
    }
    catch (e) { ::logError("[FactionHub] open "+page+": "+e); }
    this.uiFinish();
    return false;
};
F.openDirective <- function( job, v )
{
    return job!=null && v!=null && this.openPanel(null,"directive","job",job.UID);
};
F.uiLine <- function( model, id, name, note="", desc="", icon="", distance=9999, day=99999, side="" )
{
    local row={ id=id.tostring(), label=name, sub=note, body=desc, icon=icon==""?"unknown":icon, away=distance, due=day, group=side,
        cmds=[], bars=[], face="", highlight=false, tagged=this.milPage().Follow==id.tostring(), art="" };
    model.rows.push(row);
    return row;
};
F.uiCash <- function( amount, note="" )
{
    local money=::World.Assets.getMoney();
    return "战团克朗　"+money+" → "+(money-amount)+(note==""?"":"\n"+note);
};
F.uiButton <- function( row,label,apply,confirm="",reason="",h=null,leave=false,rate="" )
{
    local w=this.Window, id="op."+w.Token+"."+w.Version+"."+(++w.Seq), uid=h==null?"":h.UID;
    local epoch=h==null?-1:h.Epoch, rateID=rate==""?w.Version.tostring():rate.tostring();
    w.Ops[id] <- { Apply=apply, Row=row.id, Text=label, Desc=confirm, Title=row.label, Block=reason, Hub=uid, Epoch=epoch,
        Leave=leave, Day=this.D.Day, Price=rateID, Spent=false, Funds=::World.Assets.getMoney(), Reserve=S.isActive()?S.get("Reserve"):0 };
    row.cmds.push({ id=id, label=label, disabled=reason, ask=confirm!="", epoch=epoch, rate=rateID });
};
F.uiLink <- function( row, label, page, arg="", h=null, reason="" )
{
    this.uiButton(row,label,@() F.windowPage(page,label,arg),"",reason,h);
};
F.uiLocate <- function( row, tile, label="", track=true )
{
    local q=tile==null?null:tile.SquareCoords;
    if (q!=null)
    {
        local x=q.X,y=q.Y,text=label==""?row.label:label;
        this.uiButton(row,"地图定位",function()
        {
            local t=::World.getTileSquare(x,y), token=F.WindowNumber;
            ::World.getCamera().moveToPos(t.Pos);
            ::Time.scheduleEvent(::TimeUnit.Real,740,function(_)
            {
                if (token==F.WindowNumber && F.windowReady() && S.canOpenManualEvent()) F.uiPush("markPaleSite",text);
            },null);
            return true;
        },"","",null,true);
    }
    if (track)
    {
        local key=row.id;
        this.uiButton(row,row.tagged?"取消追踪":"追踪目标",function()
        {
            local m=F.milPage();
            m.Follow=m.Follow==key?"":key;
            return m.Follow==""?"已取消追踪。":"已标记。新的目击情报会在军情页置顶。";
        });
    }
};
F.uiVisible <- function( p )
{
    return p!=null && !::MSU.isNull(p) && p.isAlive() && ::World.State.getPlayer().isAbleToSee(p);
};
// Shown instead of an empty list: what the page is for, how to fill it and one place to go next.
F.uiBlank <- function( model, title, note, button, page, steps=null, numbered=false )
{
    model.empty=title+"\n"+note;
    model.blank <- { title=title, note=note, button=button, page=page, steps=steps==null?[]:steps, numbered=numbered, head="", body="", art="" };
    return model.blank;
};
F.uiKnown <- function( h )
{
    local s=this.site(h);
    return s!=null && (s.isDiscovered() || this.uiVisible(s) || h.Kind=="court" && this.signed());
};
F.uiWhen <- function( day )
{
    return day<=this.D.Day?"现在":"第 "+day+" 天（还剩 "+(day-this.D.Day)+" 天）";
};
F.uiArt <- function( name )
{
    local stem=S.isActive() && (name=="gardens" || name=="tournament" || name=="intel") ? name+"_pale" : name;
    return "ui/fh/"+stem+".jpg";
};
F.displayWindow <- function()
{
    local w=this.Window;
    if (w==null) return null;
    ++w.Version;
    w.Ops.clear();
    w.Seq=0;
    w.Prompt=null;
    local count=0;
    foreach (n in this.D.News) if (n.Until>=this.D.Day && (n.Key=="warning" || n.Key=="distress")) ++count;
    local m={ token=w.Token, version=w.Version, day=this.D.Day, page=w.Page, context=w.Object, title=w.Label, focus=w.Focus, level=w.Stack.len(),
        tabs=this.uiTabs(), rows=[], cash=::World.Assets.getMoney(), banner=this.uiArt("intel"), todo=count, status=w.Receipt,
        source=w.Source, hint="", empty="这一栏暂时没有新的情报。", ask=null, guide=w.Guide, keyHelp=this.uiKey("open_faction_intel") };
    w.Receipt="";
    w.Guide=false;
    this.WindowBuilders[w.Page](m,w);
    w.Model=m;
    return m;
};
F.backWindow <- function()
{
    local w=this.Window;
    if (w.Stack.len()==0) { this.uiFinish();return null; }
    local last=w.Stack.pop();
    this.windowPage(last[0],last[1],last[2],last[3],false);
    return this.displayWindow();
};
F.uiStale <- function( op )
{
    if (op.Hub!="")
    {
        local h=this.getHub(op.Hub);
        if (h==null || h.Destroyed || h.Epoch!=op.Epoch || this.site(h)==null)
            return "此城已易主，原报价已失效。";
    }
    if (op.Day!=this.D.Day) return "日期已变，已刷新时限与报价。";
    if (op.Desc!="" && (op.Funds!=::World.Assets.getMoney() || S.isActive() && op.Reserve!=S.get("Reserve")))
        return "战团库存已有变化，请复核本次花费。";
    return op.Block;
};
F.issueOperation <- function( op )
{
    local w=this.Window, error=this.uiStale(op);
    if (error!="")
    {
        w.Receipt=error;
        return this.displayWindow();
    }
    op.Spent=true;
    w.Busy=true;
    if (op.Leave)
    {
        local token=w.Token;
        this.uiFinish(true,true);
        this.WindowDeferred={ Token=token, Job=op, Deadline=::Time.getRealTimeF()+3.0 };
        return null;
    }
    local r=op.Apply();
    if (this.Window!=w) return null;
    if (typeof r=="string") w.Receipt=r;
    else if (r==false || r==null) w.Receipt="操作条件已变化，未能执行。";
    else if (op.Desc!="") w.Receipt=op.Text+"已完成。";
    w.Busy=false;
    return this.displayWindow();
};
F.windowInput <- function( a )
{
    local w=this.Window;
    if (w==null || w.Busy || typeof a!="array" || a.len()<4 || a[0]!=w.Token || a[1]!=w.Version) return null;
    local key=a[2], value=a[3];
    if (key=="close") { this.uiFinish(); return null; }
    if (w.Prompt!=null && (key=="cancel" || key=="back"))
    {
        w.Prompt=null;
        w.Model.ask=null;
        return w.Model;
    }
    if (w.Prompt==null)
    {
        if (key=="back") return this.backWindow();
        if (key=="refresh") return this.displayWindow();
        if (key=="focus") { w.Focus=value;return null; }
        if (key=="help" && w.Page!="help")
        {
            this.windowPage("help","操作帮助");
            return this.displayWindow();
        }
        if (key=="tab")
        {
            foreach (tab in this.uiTabs())
            {
                if (value!=tab[0]) continue;
                // Tabs are top-level pages. Only child pages leave a step for Esc.
                if (w.Page!=value || w.Stack.len()>0)
                {
                    w.Stack.clear();
                    w.Tabbed=true;
                    this.windowPage(value,tab[1],"","",false);
                }
                return this.displayWindow();
            }
            return null;
        }
    }
    if ((key!="act" && key!="yes") || a.len()!=7 || !(value in w.Ops)) return null;
    local op=w.Ops[value];
    if (op.Spent || op.Block!="" || a[4]!=op.Row || a[5]!=op.Epoch || a[6]!=op.Price) return null;
    w.Focus=op.Row;
    if (key=="yes" && w.Prompt!=value || key=="act" && w.Prompt!=null) return null;
    if (key=="act" && op.Desc!="")
    {
        local block=this.uiStale(op);
        if (block!="") { w.Receipt=block;return this.displayWindow(); }
        w.Prompt=value;
        w.Model.focus=op.Row;
        w.Model.ask={ text=op.Desc, action=op.Text, name=op.Title, id=value, row=op.Row, epoch=op.Epoch, rate=op.Price };
        return w.Model;
    }
    return this.issueOperation(op);
};
F.uiDispatch <- function( a )
{
    try { return this.windowInput(a); }
    catch (e)
    {
        ::logError("[FactionHub] window action: "+e);
        this.uiFinish();
    }
    return null;
};
F.uiUpdate <- function()
{
    if (!this.windowReady()) return;
    local w=this.Window, ws=::World.State;
    if (w!=null)
    {
        if (w.Busy) return;
        if (ws.m.CombatProperties!=null || ws.m.LastEnteredTown!=null || w.Ledger && !S.inLedger() ||
            !w.Ledger && (::World.Events.m.ActiveEvent!=null || ws.m.MenuStack.hasBacksteps() || ws.m.WorldScreen==null || !ws.m.WorldScreen.isVisible()))
            this.uiFinish();
        return;
    }
    local task=this.WindowDeferred;
    if (task!=null)
    {
        if (task.Token!=this.WindowNumber || ::Time.getRealTimeF()>task.Deadline)
        {
            this.WindowDeferred=null;
            this.notify("已取消过期的请求。");
            return;
        }
        if (!S.canOpenManualEvent() || ws.isInputLocked()) return;
        this.WindowDeferred=null;
        local error=this.uiStale(task.Job);
        if (error!="") { this.notify(error);return; }
        local ok=task.Job.Apply();
        if (ok==false) this.notify("目标或执行条件已变化。");
        return;
    }
    if (this.WindowFeed.len()>0 && ::Time.getRealTimeF()>=this.WindowToastTime && !ws.isInputLocked() && S.canOpenManualEvent())
    {
        this.WindowToastTime=::Time.getRealTimeF()+4.0;
        this.uiPush("factionToast",this.WindowFeed.remove(0));
    }
};
F.WindowToastTime <- 0.0;
F.Hooks.Update.insert(0,@() F.uiUpdate());
F.specialKey <- function( action )
{
    if (!this.windowReady()) return false;
    if (this.Window!=null || this.WindowDeferred!=null) return true;
    if (!S.canOpenManualEvent() || ::World.State.isInputLocked() || ::World.State.m.LastEnteredTown!=null) return false;
    local time=::Time.getRealTimeF();
    if (time-this.WindowKeyTime<0.3) return true;
    this.WindowKeyTime=time;
    if (action=="intel" && this.uiConflict())
    {
        this.notify("军情键与其他按键重复，请在 MSU 快捷键中调整。仍可点击地图按钮。");
        return false;
    }
    return this.uiPush("factionCheckFocus",[action,this.WindowNumber]);
};
F.useSpecialKey <- function( a )
{
    if (typeof a!="array" || a.len()!=2 || a[1]!=this.WindowNumber || !this.windowReady()) return false;
    if (a[0]=="intel") return this.openPanel();
    if (a[0]!="assault" && a[0]!="command_patrol") return false;
    local same=S.isActive() && S.patrolSharesConquestKey();
    return this.openPanel(null,"local",same?"both":a[0]);
};
S.MSU.Keybinds.addSQKeybind("open_faction_intel","",::MSU.Key.State.World,@() F.specialKey("intel"),"战区军情",null,"查看军情、据点、运输、合同和附近行动。默认不绑定，始终可点击大地图按钮。");
local prior=F.nearby;
F.nearby=function( action )
{
    if (!this.windowReady()) return prior.call(this,action);
    if (action=="command_patrol" && !S.isActive()) return false;
    return this.specialKey(action);
};
S.Mod.hook("scripts/ui/global/data_helper",function(q)
{
    q.convertAssetsInformationToUIData = @(__original) function()
    {
        local data=__original();
        if (data!=null) data.FHVisible <- F.windowReady();
        return data;
    };
});
S.Mod.hook("scripts/ui/screens/world/modules/topbar/world_screen_topbar_options_module",function(q)
{
    q.onFactionMapButton <- function( a=null ) {return F.openPanel();}
});
S.Mod.hook("scripts/ui/screens/world/world_event_screen",function(q)
{
    q.onFactionMapInput <- function( a ) {return F.uiDispatch(a);}
    q.onFactionMapKey <- function( a ) {return F.useSpecialKey(a);}
    q.onFactionFromBook <- function( a=null ) {return F.openPanel(null,"news","book");}
});
S.Mod.hook("scripts/states/world_state",function(q)
{
    q.onKeyInput = @(__original) function( key )
    {
        if (F.Window!=null) return true;
        return __original(key);
    };
    q.onMouseInput = @(__original) function( mouse )
    {
        if (F.Window!=null && mouse.getID()!=6) return true;
        return __original(mouse);
    };
});
