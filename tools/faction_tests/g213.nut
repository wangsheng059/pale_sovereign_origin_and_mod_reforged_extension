// Field decisions and winter noble contracts. Never save the campaign.
local mod = ::Hooks.register("z_tmp_cavalry_test_g213", "1.0.0", "Field decisions and winter noble contracts");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_local_rules", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T=::CavTest, S=::PaleSovereign, F=S.FH, M=S.Mounts, AI=M.AI;
    local N=::BGP.Necro, NP=::BGP.NecroPet, root="scripts/entity/tactical/";
    local player=::Const.Faction.Player, enemy=::Const.Faction.Enemy, pet=::Const.Faction.PlayerAnimals;
    local ids=::Const.AI.Behavior.ID, types=::Const.SkillType;
    T.registerGroup(mod,"g213",{
        Title="Field decisions and winter noble contracts",Kind="world",Scenario="scenario.pale_sovereign",Seed="CAVTESTG15",Affixes=false,
        OnWorld=function(world,done)
        {
            local D=F.D, h=F.hubs("north")[0], v=F.getHub("barbarian"), fac=::World.FactionManager.getFaction(h.Owner);
            world.setPause(true);
            S.set("IntroPending",0);
            D.Day=200;D.Crises.Live <- "barbarian";D.Crises.Epoch <- 908;
            ::World.FactionManager.getGreaterEvil().Strength=80;
            foreach (home in [h,v]) {home.Siege=false;home.Suspended=0;foreach (k,value in home.Cap) F.credit(home,k,value,"Delivered",false);}
            T.caseRun(2130,"fixed_nonboss_champions",function(c)
            {
                local wanted={north=6,south=6,court=9,holy=7,barbarian=4,orc_bloodfang=4,orc_mirefang=4,orc_skullsplitter=4,undead=6};
                foreach (key,num in wanted)
                {
                    local x=F.hubs(key)[0], actual=0, seen={};
                    foreach (u in x.Roster)
                    {
                        if (u.Boss || !u.Champion) continue;
                        ++actual;
                        local t=F.troop(x,u,x.Owner);
                        c.ok(t.Variant!=0 && t.FH_Profile.Champion,"champion "+key+" "+u.Role);
                        c.ok(!(u.UID in seen),"unique seat");
                        seen[u.UID] <- true;
                    }
                    c.eq(actual,num,key+" ordinary champions");
                    T.logPair("garrison",{kind=key,size=x.Roster.len(),champions=actual});
                }
                local court=F.getHub("court"), one=null;
                foreach (u in court.Roster) if (u.Champion && u.Facility>=0) {one=u;break;}
                local old=one.HP;
                one.HP=511;one.Champion=false;delete court.GuardGrade;
                F.upgradeGuard(court);F.upgradeGuard(court);
                c.ok(one.Champion && one.HP==511,"legacy fixed seat promoted exactly once");
                one.HP=old;
            });
            T.caseRun(2131,"winter_contract_manager",function(c)
            {
                local count=0;
                foreach (a in fac.m.Deck) if (F.nobleClass(a)>=0) ++count;
                c.ok(count>0,"noble deck recognized");
                local pools=[[0],[1],[2],[3]], hist=[0,0,0,0];
                for (local r=0;r<100;++r) ++hist[F.noblePick(pools,true,r)];
                c.ok(hist[0]==25 && hist[1]==20 && hist[2]==15 && hist[3]==40,"crisis distribution");
                pools[3].clear();
                for (local r=0;r<100;++r) c.ok(F.noblePick(pools,true,r)!=3,"unused category redistributed");
                local api=::World.Contracts;
                foreach (old in clone api.getOpenContracts()) if (old.getFaction()==h.Owner) api.removeContract(old);
                fac.setLastContractTime(0);
                local party=F.newParty(v,F.site(v),F.site(h),"raid","北境掠夺者",F.makeFoot(v,8));
                if (party==null) throw "test raid";
                ::World.Ambitions.getAmbition("ambition.make_nobles_aware").setDone(true);
                fac.setPlayerRelation(75.0);
                local opts=F.winterChoices(fac);
                c.ok(opts.len()>0,"natural offer candidates");
                local hero=F.unit(v,"chosen","tundra_mammoth",true);
                party.Members.push(hero);
                c.ok(F.winterFits(h,party,4),"living mammoth rider");
                hero.Durability=0;
                c.ok(!F.winterFits(h,party,4),"dead mount excluded");
                party.Members.pop();
                local k=0, cash=::World.Assets.getMoney();
                c.ok(F.issueWinter(fac,{Key=k,Home=h,Target=party}),"native issue");
                local m=api.getOpenContracts().top();
                c.ok(m.isValid() && m.getType()=="contract.fh_winter_noble" && m.getSkulls()==1,"valid offer");
                m.start();
                c.ok(m.getActiveScreen().ID=="Offer","native offer");
                m.processInput(0);
                c.ok(m.isActive() && api.getActiveContract()==m,"accepted");
                local pay=m.m.Flags.getAsInt("Pay");
                F.winterLoss(party,"field");F.partyLost(party,false);
                F.winterTick();F.winterTick();
                c.eq(::World.Assets.getMoney()-cash,pay/4,"early closure only once");
                c.ok(api.getActiveContract()==null,"native closed");
                fac.setLastContractTime(0);
                local gross=::World.Assets.getMoney();
                local escort=F.newParty(h,F.site(h),F.site(v),"supply","军粮",F.makeFoot(h,4));
                local ledger=F.next("qa");
                c.ok(F.debit(h,ledger,{Armory=4}),"paid load");
                local shipment=F.shipment(h,h,{Armory=4},escort);
                c.ok(F.issueWinter(fac,{Key=1,Home=h,Target=escort}),"escort offer");
                m=api.getOpenContracts().top();m.start();m.processInput(0);
                local user=world.getPlayer(), pos=user.getPos();
                user.setPos(F.entity(escort.ID).getPos());
                F.winterTick();
                user.setPos(F.site(h).getPos());
                F.resolveShipment(shipment,"delivered");
                F.winterTick();
                c.eq(::World.Assets.getMoney()-gross,m.m.Flags.getAsInt("Pay"),"escorted and delivered");
                user.setPos(pos);
            });
            T.caseRun(2132,"field_orders_and_receipts",function(c)
            {
                local x=F.site(h), y=F.site(v);
                c.ok(F.strategicTarget(v,999,"north")!=null,"strategic target");
                local aim={Kind="raid",UID="aim",TargetEpoch=0,Target=h.Children[0].ID};
                F.bindRaid(aim,F.entity(aim.Target));
                c.ok("Aim" in aim && F.checkRaid(v,aim,false),"bound facility");
                local old=h.Children[0].Active;h.Children[0].Active=false;
                c.ok(F.checkRaid(v,aim,false) && aim.Target!=h.Children[0].ID,"retarget damaged facility");
                h.Children[0].Active=old;
                local g=F.newParty(v,y,x,"patrol","霜鬃战团",F.makeFoot(v,20)), t=F.newParty(h,x,y,"patrol","守卫",F.makeFoot(h,3));
                local p=F.entity(g.ID), q=F.entity(t.ID), now=F.fieldHour();
                p.setPos(q.getPos());
                now-=(now+g.ID)%3;
                F.fieldSnapshot(now);
                local r=null;
                foreach (a in F.Nearby) if (a.G==t) r=a;
                if (r==null) throw "missing enemy "+F.Nearby.len()+"/"+F.fieldBound(t)+"/"+q.getFlags().get("IsContractParty")+"/"+q.getFlags().get("IsQuestParty")+"/"+q.getFaction()+"/"+h.Owner+"/"+q.getFlags().get("FH_Group")+"/"+t.UID+"/"+t.State+"/"+h.Frozen+"/"+q.isInCombat();
                c.ok(F.fieldSeen(p,q,8),"visible");
                local tribe=::World.FactionManager.getFaction(v.Owner);
                F.directAlliance(tribe,::Const.Faction.Player,false);
                tribe.setPlayerRelation(0.0);
                g.Mission="challenge";
                F.trackCompany(v,g,p,world.getPlayer(),true);
                c.ok(g.Chase!=null && g.Chase.Until-F.fieldHour()>=192 && g.Chase.Until-F.fieldHour()<=288,"independent hunt");
                g.Chase=null;
                local step=F.fieldStep(p,q.getTile(),true,4);
                local goals=F.fieldTactics(v,g,p,x);
                c.ok(!goals,"dedicated hunts skip opportunistic combat");
                g.Mission="patrol";
                local support=F.newParty(h,x,y,"patrol","增援",F.makeFoot(h,8));
                F.entity(support.ID).setPos(q.getPos());
                F.fieldSnapshot(now);
                F.fieldAid(h,t,q,g,now,true);
                c.ok("Aid" in support && g.CallAfter==now+24,"reinforcement cooldown");
                support.FoughtUntil <- now+1;
                c.ok(F.fieldTactics(v,g,p,x),"automatic field encounter");
                c.ok("FoughtUntil" in t && "FoughtUntil" in g,"both parties accounted");
                c.ok(!F.fieldClash(v,g,p,r,now),"no replay");
                c.ok(F.reconcile(h) && F.reconcile(v),"balance");
                F.Nearby.clear();
            });
            T.caseRun(2133,"winter_outpost_and_native_selection",function(c)
            {
                local user=world.getPlayer(), api=::World.Contracts, z=D.Front;
                F.frontCrisis(D.Crises);
                local winter=z.Campaign, village=F.frontTarget(v,"north",true);
                if (village==null || !F.occupyWinterVillage(village)) throw "no village";
                local g=F.newParty(v,F.site(v),village,"expedition","先锋",F.makeFoot(v,18));
                if (g==null) throw "no vanguard";
                local p=F.entity(g.ID), key="t"+village.getID();
                p.setPos(village.getPos());
                F.splitOutpost(winter,v,g,p,village);
                local guard=D.Parties[winter.Occupied[key].Guard];
                c.eq(g.Members.len()+guard.Members.len(),18,"real detachment");
                c.ok(F.winterFits(h,guard,3),"outpost available");
                F.goHome(g,p);
                c.ok(F.winterFits(h,g,2),"prisoner escort");
                local expedition=F.newParty(v,F.site(v),F.site(h),"expedition","领地威胁",F.makeFoot(v,16));
                c.ok(F.winterFits(h,expedition,5),"house under attack");
                F.partyLost(guard,false);
                c.ok(!(key in winter.Occupied) && !village.getFlags().has("FH_WinterOccupation"),"village freed");
                local patrol=null;
                foreach (a in fac.m.Deck)
                {
                    if (F.nobleClass(a)<0) continue;
                    if (a.ClassName=="patrol_action") patrol=a;
                    a.m.Score=0;
                }
                if (patrol==null) throw "no patrol action";
                fac.setLastContractTime(0);
                local ge=::World.FactionManager.getGreaterEvil();
                local phase=ge.Phase, type=ge.Type, strength=ge.Strength;
                ge.Phase=::Const.World.GreaterEvilPhase.Live;ge.Type=5;
                local count=api.getOpenContracts().len();
                patrol.execute(false);
                c.eq(api.getOpenContracts().len(),count+1,"eligible fallback");
                local m=api.getOpenContracts().top();
                c.eq(m.getType(),"contract.fh_winter_noble","native contract action routed");
                m.start();m.processInput(0);
                local f=m.m.Flags;
                local from=::World.Assets.getMoney();
                f.set("Defeated",true);
                ge.Strength=0;
                F.winterTick();
                c.eq(::World.Assets.getMoney()-from,f.getAsInt("Pay"),"completed before crisis ended");
                c.ok(api.getActiveContract()==null,"no crisis deadlock");
                ge.Phase=phase;ge.Type=type;ge.Strength=strength;
                F.retireFront(D.Crises.Epoch);
                D.Crises.Live="none";
            });
            done();
        }
    });
},::Hooks.QueueBucket.VeryLate);
