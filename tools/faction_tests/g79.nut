// One isolated save with a random, preflighted name. The runner recycles only that file.
local mod=::Hooks.register("z_tmp_cavalry_test_g79","1.0.0","New campaign save audit");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
local fname="FHQA_UNSET", route="pact";
mod.queue([">mod_msu",">mod_reforged",">mod_pale_sovereign",">mod_conquest",">mod_stronghold"],function()
{
    ::include("cavalry_tests/common");
    local T=::CavTest, S=::PaleSovereign, F="FH" in S?S.FH:null, launched=false, before={};
    if (route=="off" && F!=null)
    {
        F.normalize=function(raw,pale){local r=clone raw;foreach(k in this.Switches) r[k]=false;return r;};
    }
    mod.hook("scripts/states/main_menu_state",function(q)
    {
        q.campaign_menu_module_onStartPressed = @(__original) function( settings )
        {
            if (!launched) return __original(settings);
            if (!::World.canLoad(fname)) throw "missing isolated campaign";
            this.campaign_menu_module_onLoadPressed(fname);
        };
    });
    local start=T.logGroupStart,finish=T.logGroupDone;
    T.logGroupStart=function(id,title){ if (T.PlanIndex==0) start.call(T,id,title); };
    T.logGroupDone=function(id){ if (T.PlanIndex==1 || T.Failed!=0) finish.call(T,id); };
    T.registerGroup(mod,"g79",{
        Title="World save and load", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15",Affixes=true,
        OnWorld=function(world,done)
        {
            local D=F==null?null:F.D,W=::World,assets=W.Assets;
            if (!launched)
            {
                T.caseRun(790,"test_790_build_real_save",function(c)
                {
                    if (fname=="FHQA_UNSET" || W.canLoad(fname)) throw "name unavailable";
                    if (route=="off" || route=="base")
                    {
                        c.ok(route=="off"?F==null || !F.Enabled:F!=null && F.Enabled,"activation");
                        before.Cash <- assets.getMoney();
                        W.Flags.set("FHQA_Check",fname);
                        W.save(fname,fname);
                        launched=true;
                        return;
                    }
                    local court=F.getHub("court"),n=F.hubs("north")[0],n2=F.hubs("north")[1],n3=F.hubs("north")[2];
                    assets.addMoney(26000);assets.addBusinessReputation(2700);
                    S.changeReserve(55);
                    S.set("IntroPending",0);
                    D.Day=151;
                    foreach (h in [n,n2,n3]) foreach (pool,cap in h.Cap) F.credit(h,pool,cap-h.Balance[pool]);
                    if (route=="pact")
                    {
                        D.Court.Invited=true;D.Court.Proof="头目";
                        c.ok(F.signPact(),"pact");
                        W.State.getPlayer().setPos(F.site(court).getPos());
                        F.opinion("save.hire","test",[55,55]);
                        local escort=F.hireEscort("wolf");
                        c.ok(escort!=null,"paid force");
                        before.Hire <- [escort.UID,W.Flags.getAsInt("PaleNextRetinueHireDay"),D.Retinue[escort.UID].Until,S.get("Reserve")];
                    }
                    if (route=="necropolis")
                    {
                        local claim={ Valid=true, Outcome="victory", SourceEpoch=court.Epoch, BattleUID="cap_disk" };
                        c.ok(F.onLocationVictory(court,claim),"won");
                        S.pendingItem("misc/pale_jade_item",2);
                        c.ok(F.decideCourt(true,claim.BattleUID),"transfer");
                        c.ok(F.setUpgrade(F.site(court),"spider"),"branch");
                    }
                    before.Epoch <- court.Epoch;
                    before.ChampionNames <- {};
                    before.Lineages <- {};
                    foreach (fort in F.hubs()) foreach (u in fort.Roster)
                    {
                        if (u.Champion && !u.Boss) before.ChampionNames[u.UID] <- F.troop(fort,u,::Const.Faction.Enemy).Name;
                        if (u.Mount!="" && (u.Champion || u.Boss)) before.Lineages[u.UID] <- u.Bloodline;
                    }
                    before.Seal <- D.Court.EverPacted;
                    before.Jobs <- {};
                    foreach (state in ["outbound","returning","delivered","returned","captured","lost"])
                    {
                        local sh=F.sendCargo(n,n2,{ Armory=4 },"随队军械");
                        if (sh==null) throw "no cargo "+state;
                        if (state=="returning")
                        {
                            local p=F.entity(D.Parties[sh.PartyUID].ID);
                            p.setPos(F.site(n2).getPos());
                        }
                        if (state=="returned") c.ok(F.resolveShipment(sh,"returning"),"prepare return");
                        if (state!="outbound") c.ok(F.resolveShipment(sh,state),"transition "+state);
                        before.Jobs[sh.ShipmentID] <- state;
                    }
                    local a=n3.Children[2];
                    c.ok(F.damageManagedFacility(a.UID,"test"),"damage");
                    a.Retry=D.Day;
                    c.ok(F.sendRepair(n3,a),"engineer");
                    c.ok(F.arriveRepair(D.Parties[a.Job.Party],n3),"construction");
                    c.ok(a.Job.Due>=D.Day+2 && a.Job.Due<=D.Day+5,"engineer build time");
                    before.Job <- [n3.UID,a.UID,a.Job.ID,a.Job.Due,a.Damage];
                    local lot=F.orderGoods(n2,"knight_warhorse");
                    if (lot==null) throw F.orderBlock(n2,"knight_warhorse");
                    local rec=F.goodObject(lot).getRecord();
                    before.Stock <- [n2.UID,lot.UID,rec.UID,rec.Mount,rec.Variant,("Traits" in rec?rec.Traits:"")];
                    local item=::new("scripts/items/weapons/named/named_pale_crusader_sword");
                    c.ok(F.holdItem("save.weapon",[item],false),"physical lot");
                    before.Weapon <- item.getName();
                    before.Cash <- assets.getMoney();
                    before.North <- [n.UID,n.Balance.Armory,n.Balance.Manpower,n.Name];
                    before.Gold <- F.getHub("court").Balance.StrategicCrowns;
                    local legion=F.getHub("undead");
                    if (legion!=null)
                    {
                        local column=F.newParty(legion,F.site(legion),F.site(n),"expedition","古帝军团",F.makeFoot(legion,4));
                        if (column==null) throw "missing column";
                        before.Black <- column.UID;
                        F.entity(column.ID).getSprite("body").setBrush("figure_noble_01");
                    }
                    local g=F.newParty(n,F.site(n),F.site(n2),"supply","围城军甲",F.makeFoot(n,9));
                    local enemy=F.newParty(n2,F.site(n2),F.site(n),"supply","围城军乙",F.makeFoot(n2,7));
                    local p=F.entity(g.ID),q=F.entity(enemy.ID);
                    W.Combat.startCombat(p,q);
                    c.ok(p.isInCombat() && q.isInCombat(),"live combat");
                    p.getTroops()[0].Strength-=0.5;
                    before.Battle <- [g.UID,p.getTroops()[0].Strength,p.getTroops()[0].FH_UnitUID];
                    before.Groups <- D.Parties.len();
                    D.LastHour=D.Day*24+W.getTime().Hours;
                    before.Endpoints <- {};
                    foreach (uid,g in D.Parties)
                    {
                        if (!("Trip" in g)) continue;
                        local t=F.entity(g.Destination).getTile();
                        before.Endpoints[uid] <- [g.Trip.To,F.worldTileKey(t),t.SquareCoords.X,t.SquareCoords.Y];
                    }
                    foreach(h in F.hubs()) c.ok(F.reconcile(h),"pre "+h.UID);
                    W.save(fname,fname);
                    launched=true;
                    ::logInfo("[FH_DISK] new isolated campaign saved");
                });
                if (!launched || T.Failed>0) { T.Plans.resize(1);done();return; }
                ::Time.scheduleEvent(::TimeUnit.Real,1600,function(_){done();},null);
                return;
            }
            T.caseRun(791,"test_791_real_disk_recovery",function(c)
            {
                if (route=="off" || route=="base")
                {
                    c.eq(assets.getMoney(),before.Cash,"cash");
                    c.eq(W.Flags.get("FHQA_Check"),fname,"save tag");
                    T.logPair("save_disk",{route=route,enabled=F!=null && F.Enabled?1:0});
                    return;
                }
                if (D==null) throw "missing state";
                local court=F.getHub("court"),n=F.getHub(before.North[0]);
                c.eq(court.Route,route,"route");
                if (route=="pact")
                {
                    local q=before.Hire, r=D.Retinue[q[0]], p=F.entity(r.ID);
                    c.eq(W.Flags.getAsInt("PaleNextRetinueHireDay"),q[1],"same hire cooldown");
                    c.ok(p!=null && r.Until==q[2] && p.getFlags().getAsInt("PalePaidRetinueEnd")==q[2],"same term");
                    c.ok(S.retinueHireWait()>0 && F.hireEscort("spider")==null,"cooldown after reload");
                    c.eq(S.get("Reserve"),q[3],"not paid twice");
                }
                c.eq(court.Epoch,before.Epoch,"epoch");
                local same=0;
                foreach (fort in F.hubs()) foreach (u in fort.Roster)
                    if (u.UID in before.ChampionNames)
                    {
                        c.ok("ChampionName" in u && u.ChampionName!="" && u.ChampionName==before.ChampionNames[u.UID],"name on disk");
                        c.eq(F.troop(fort,u,::Const.Faction.Enemy).Name,u.ChampionName,"name after reload");
                        ++same;
                    }
                c.eq(same,before.ChampionNames.len(),"all names restored");
                local stored=0;
                foreach (fort in F.hubs()) foreach (u in fort.Roster)
                    if (u.UID in before.Lineages)
                    {
                        c.eq(u.Bloodline,before.Lineages[u.UID],"lineage on disk "+u.Role);
                        ++stored;
                    }
                c.ok(stored>=8 && stored==before.Lineages.len(),"all mounted bosses and champions restored");
                if ("Black" in before)
                {
                    local column=F.entity(D.Parties[before.Black].ID), body=column.getSprite("body");
                    c.ok(body.Visible && body.HasBrush,"legion visible");
                    c.eq(body.getBrush().Name,"figure_rf_skeleton_legatus","repair old human figure");
                    T.logPair("legion_disk",{route=route,figure=body.getBrush().Name});
                }
                c.eq(D.Court.EverPacted,before.Seal,"sign");
                c.eq(F.site(court).isAttackable(),route=="hostile","attackability");
                if (route=="necropolis") c.ok(S.hasCapitalUpgrade("spider"),"upgrade preserved");
                c.eq(assets.getMoney(),before.Cash,"no extra debit");
                c.eq(n.Balance.Armory,before.North[1],"armory");
                c.eq(n.Balance.Manpower,before.North[2],"manpower");
                c.eq(n.Name,before.North[3],"name");
                c.eq(F.site(n).getLabel("name").Text,n.Name,"label");
                c.eq(court.Balance.StrategicCrowns,before.Gold,"funds");
                foreach(k in F.Switches) c.eq(W.Flags.get("FH.Locked."+k),D.Locked[k],k);
                foreach(id,state in before.Jobs)
                {
                    local sh=D.Shipments[id];
                    c.eq(sh.State,state,"restored "+state);
                    if (state=="outbound" || state=="returning")
                    {
                        local g=D.Parties[sh.PartyUID],p=F.entity(g.ID);
                        c.eq(p.getFlags().get("FH_Cargo"),id,"party");
                        local old=before.Endpoints[g.UID],t=F.entity(g.Destination).getTile();
                        c.ok("Trip" in g && g.Trip.To==F.worldTileKey(t) && g.Trip.To==old[0],"route "+g.UID+" "+old[0]+"/"+old[1]+" -> "+g.Trip.To+"/"+F.worldTileKey(t)+" "+t.SquareCoords.X+"x"+t.SquareCoords.Y);
                        c.ok(old[2]==t.SquareCoords.X && old[3]==t.SquareCoords.Y,"target position");
                    }
                    else c.ok(!F.resolveShipment(sh,state),"no duplicate "+state);
                }
                local a=F.findChild(F.getHub(before.Job[0]),before.Job[1]);
                c.ok(!a.Active && !F.entity(a.ID).isActive() && a.Job.ID==before.Job[2] && a.Job.Due==before.Job[3] && a.Damage==before.Job[4],"job");
                local stock=F.findGoods(F.getHub(before.Stock[0]),"knight_warhorse");
                c.eq(stock.UID,before.Stock[1],"same lot");
                local rec=F.goodObject(stock).getRecord();
                c.ok(rec.UID==before.Stock[2] && rec.Mount==before.Stock[3] && rec.Variant==before.Stock[4] && (!("Traits" in rec) || rec.Traits==before.Stock[5]),"same mount");
                local r=D.Rewards["save.weapon"],obj=F.Physical[r.Parts[0].UID];
                c.eq(obj.getName(),before.Weapon,"physical weapon");
                c.eq(F.claimItems(r),0,"still withheld");
                r.Released=true;
                c.eq(F.claimItems(r),1,"release");
                c.eq(F.claimItems(r),0,"no duplicate release");
                c.eq(D.Parties.len(),before.Groups,"group count");
                local p=F.liveGroup(before.Battle[0]);
                c.ok(p!=null && p.isInCombat(),"still fighting");
                local t=p.getTroops()[0];
                c.eq(t.Strength,before.Battle[1],"still hurt");
                c.eq(t.FH_UnitUID,before.Battle[2],"uid");
                local found=false;
                foreach (fight in W.Combat.m.Combats) if (fight.Combatants.find(t)!=null) found=true;
                c.ok(found,"reference valid");
                foreach (h in F.hubs()) c.ok(F.reconcile(h),"post "+h.UID);
                T.logPair("save_disk",{groups=D.Parties.len(),states=before.Jobs.len(),route=route,epoch=court.Epoch});
            });
            done();
        }
    });
    T.Plans.push(clone T.Plans[0]);
},::Hooks.QueueBucket.VeryLate);
