local mod = ::Hooks.register("z_tmp_cavalry_test_g72", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g72",{
        Title="Faction world 72", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local D=F.D,h=F.getHub("court"),w=::World.Assets,api=::World.Contracts;
            D.Day=160;
            w.addMoney(9000);
            w.addBusinessReputation(2000);
            D.Court.Proof="头目";D.Court.Invited=true;
            F.signPact();
            F.opinion("fixture","trust",[50,10]);
            local court=F.site(h),user=world.getPlayer(), d=D.Court;
            user.setPos(court.getPos());
            court.setDiscovered(true);
            F.selectHost();
            local n=F.getHub(D.Tourney.Host),s=F.hubs("south")[0];
            foreach (u in [n,s])
            {
                ::World.FactionManager.getFaction(u.Owner).setPlayerRelation(90.0);
                F.site(u).setDiscovered(true);
                foreach (a in u.Children) F.entity(a.ID).setDiscovered(true);
            }
            w.addMoney(100000);S.changeReserve(50);
            local gold=w.getMoney(),mem=F.milPage(),state="";
            mem.Help=true;
            local function open(page,object="")
            {
                state=page;
                if (F.Window==null && !F.openPanel()) throw "open";
                if (!F.windowPage(page,page,object)) throw "no builder "+page;
                local data=F.displayWindow();
                foreach (row in data.rows)
                {
                    if (row.label==null || row.body==null || row.cmds==null) throw "empty row "+row.id;
                    foreach (c in row.cmds) if (!(c.id in F.Window.Ops)) throw "missing command";
                }
                return data;
            }
            local function click(m,idx,k,go=false)
            {
                local r=m.rows[idx], cmd=r.cmds[k], a=[m.token,m.version,"act",cmd.id,r.id,cmd.epoch,cmd.rate];
                if (cmd.disabled!="") throw r.label+" blocked: "+cmd.disabled;
                local out=F.windowInput(a);
                if (cmd.ask && go) {a[2]="yes";out=F.windowInput(a);}
                return out;
            }
            T.caseRun(720,"test_720_all_service_models_and_exchanges",function(c)
            {
                try
                {
                    foreach (key in ["order","store","bazaar","tribute","hires","trade","hireArmy","jobs","houseService","marks"])
                    {
                        local data=open(key,h.UID);
                        c.ok(data.rows.len()>0 || key=="marks",key+" services");
                        if (key=="order") c.eq(data.rows[0].bars.len(),2,"two meters");
                        if (key=="hires")
                        {
                            local token=data.rows[0].id;
                            c.eq(open("hires",h.UID).rows[0].id,token,"no reroll");
                        }
                    }
                    d.Captives=2;d.NextAuction=0;
                    c.ok(F.openAuction(h),"auction");
                    local m=open("auction",h.UID);
                    c.eq(m.rows.len(),3,"lots");
                    local lot=D.AuctionLots[m.rows[0].id];
                    c.ok(lot.Next>0 && lot.State=="open","identity");
                    local paid=lot.Next;
                    click(m,0,0,true);
                    c.eq(lot.Paid,paid,"one bid");
                    c.eq(w.getMoney(),gold-paid,"increment only");
                    local issuer=open("jobs",h.UID), found=-1;
                    foreach (i,r in issuer.rows) if (r.id.find("offer.G6.")==0) found=i;
                    c.ok(found!=-1,"coup available");
                    click(issuer,found,0,true);
                    local j=F.jobActive();
                    local choices=open("directive",j.UID);
                    c.eq(choices.rows.len(),2,"two eligible houses");
                    c.ok(choices.rows[0].label!=choices.rows[1].label,"houses distinct");
                    c.ok(F.cancelAgreement(j.UID),"release job");
                    user.setPos(F.site(n).getPos());
                    D.Tourney.Marks=21;
                    foreach (key in ["tickets","jobs","store","sites","facilities"])
                    {
                        local model=open(key,n.UID);
                        c.ok(model.rows.len()>0,key);
                    }
                    local g=open("jobs"), duel=-1;
                    foreach (i,r in g.rows) if (r.id=="duel") duel=i;
                    c.ok(duel>=0 && g.rows[duel].group=="皇家比武","duel listed");
                    local reg=click(g,duel,0);
                    c.ok(reg.rows.len()>1 && reg.page=="lineup","roster");
                    reg=click(reg,1,0);
                    c.eq(F.Window.Picks.len(),1,"one pick");
                    c.eq(reg.rows[0].cmds[0].disabled,"","entry open");
                    c.ok(F.windowInput([reg.token,reg.version,"back",""]).page=="jobs","back");
                    user.setPos(F.site(s).getPos());
                    s.NightTrade <- s.Epoch;
                    c.ok(open("store",s.UID).rows.len()>1,"gardens");
                    c.ok(F.reconcile(s) && F.reconcile(n) && F.reconcile(h),"ledger");
                }
                catch(e) {c.ok(false,state+" : "+e);}
                if (F.Window!=null) F.uiFinish();
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
