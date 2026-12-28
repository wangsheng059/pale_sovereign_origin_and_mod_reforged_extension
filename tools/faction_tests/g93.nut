local mod = ::Hooks.register("z_tmp_cavalry_test_g93", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g93",{
        Title="Faction world 93", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local player=world.getPlayer(), W=::World, D=F.D, w=W.Assets, castle=null, hamlet=null, noble=F.hubs("north")[0], fort=F.site(noble), seat=null;
            D.Day=100;
            w.addMoney(140000); w.addBusinessReputation(7000); S.changeReserve(100);
            local center=fort.getTile().SquareCoords;
            for (local i=-8;i<=8 && seat==null;++i)
                for (local j=-7;j<=7 && seat==null;++j)
                {
                    if (center.X+i<1 || center.Y+j<1 || center.X+i>=W.getMapSize().X-1 || center.Y+j>=W.getMapSize().Y-1) continue;
                    local plot=W.getTileSquare(center.X+i,center.Y+j);
                    if (!F.land(plot) || plot.HasRiver || plot.getDistanceTo(fort.getTile())<5 || plot.Type!=::Const.World.TerrainType.Plains) continue;
                    local n=0;
                    for (local dir=0;dir<6;++dir)
                        if (plot.hasNextTile(dir) && F.land(plot.getNextTile(dir))) ++n;
                    if (n>=5) seat=plot;
                }
            if (seat==null) seat=F.departure(fort);
            player.setPos(seat.Pos);
            T.caseRun(930,"test_930_real_stronghold",function(c)
            {
                local old=w.getMoney();
                H.buildMainBase();
                castle=H.getPlayerBase();
                c.ok(castle!=null && castle.isMainBase() && castle.isUpgrading(),"site");
                c.ok(w.getMoney()<old && H.listBases(true).len()==1,"paid");
                c.eq(H.describeSite(castle).SiteKind,S.isActive()?"pale_castle":"stronghold","origin");
                c.ok(!C.canTarget(castle) && C.makeRequest(castle,"ConquestAssault")==null && F.of(castle)==null,"excluded");
                castle.finishUpgrading(true);
                local item=::new("scripts/items/weapons/dagger"), stash=castle.getStash();
                c.ok(stash!=null && castle.getWarehouse()!=null,"inventory");
                stash.add(item);
                c.ok(stash.getItems().find(item)!=null,"stored");
                foreach (level in [1,2,3,4])
                {
                    if (level>1)
                    {
                        castle.startUpgrading();
                        c.eq(S.effectiveCastleTier(castle),level-1,"keep lower tier");
                        castle.finishUpgrading(true);
                    }
                    c.eq(castle.getSize(),level,"actual tier");
                    c.eq(S.effectiveCastleTier(castle),level,"tier");
                    if (!S.isActive()) continue;
                    foreach (role in ["guard","patrol","mercenaries","caravan"])
                    {
                        local slots=S.buildCastleUndeadSlots(castle,role), champions=0, elite=0;
                        local bonus=S.castleHasActiveLocation(castle,"attached_location.militia_trainingcamp")?1:0;
                        if (role=="caravan") c.ok(slots.len()>=4 && slots.len()<=7,"caravan");
                        else c.eq(slots.len(),level*2+4+bonus,"roster A");
                        foreach (s in slots)
                        {
                            if (s.Tier==5) ++elite;
                            else if (s.IsChampion) ++champions;
                        }
                        c.ok(elite<=(level==4 && role!="caravan"?1:0) && champions<=S.CastleChampionRules[level].MaxNonT5,"elite limits");
                    }
                }
                hamlet=castle.getHamlet();
                c.ok(hamlet!=null && !hamlet.isMainBase(),"hamlet");
                local child=H.describeSite(hamlet);
                c.eq(child.SiteKind,"hamlet","identity");
                c.ok(!child.Capabilities.Support && !child.Capabilities.Warehouse && !child.Capabilities.Garrison && hamlet.getStash()==null,"no shared inventory");
                c.ok(!C.canTarget(hamlet) && F.of(hamlet)==null && H.listBases(false).len()==1,"not a capital");
                c.ok(castle.getStash().getItems().find(item)!=null,"kept through upgrades");
                local em=W.EntityManager.get(),visible=em.getSettlements().len(),clean=H.withoutBases(em,function(){return em.getSettlements().len();},[this]);
                c.eq(visible-clean,2,"both hidden during RF simulation");
                c.eq(em.getSettlements().len(),visible,"restored");
                T.logPair("stronghold",{sites=H.listBases().len(),kind=H.describeSite(castle).SiteKind,tier=castle.getSize()});
            });
            if (S.isActive() && castle!=null)
            {
                T.caseRun(931,"test_931_realm_and_wages",function(c)
                {
                    foreach (lvl in [0,1,2,3,4])
                        foreach (band,day in [59,60,110])
                        {
                            local n=S.buildConquestGarrisonSlots(fort,lvl,day);
                            local expected=[[0,5,7,9,10],[0,5,7,9,11],[0,6,8,10,11]][band][lvl];
                            if (fort.isMilitary() && lvl>0) ++expected;
                            c.eq(n.len(),expected,"roster B");
                        }
                    local house=H.getPlayerFaction(), number=0;
                    house.m.Flags.set("Mercenaries",true);
                    local panel=::new("scripts/ui/screens/stronghold/modules/stronghold_screen_misc_module");
                    local shell={getTown=function(){return castle;}, updateData=function(which){++number;}};
                    panel.m.Parent=shell;
                    local data=panel.getMercenariesUIData(),gold=w.getMoney();
                    c.ok(data.Requirements.Unlocked && !data.PaleHireBlocked && data.Duration==15,"available");
                    panel.onHireMercenaries();
                    local group=S.getActiveRetinueParties(), after=w.getMoney();
                    c.ok(after<gold && group.len()==1 && number>0,"payment");
                    local first=group[0];
                    c.eq(first.getFlags().getAsInt("PalePaidRetinueEnd"),115,"term");
                    c.ok(first.getFlags().get("Stronghold_Mercenaries") && first.getTroops().len()>=12,"undead");
                    D.Day=109;
                    c.ok(panel.getMercenariesUIData().PaleHireBlocked,"metadata");
                    panel.onHireMercenaries();
                    c.eq(w.getMoney(),after,"no double");
                    D.Day=110;
                    c.ok(!panel.getMercenariesUIData().PaleHireBlocked && panel.getMercenariesUIData().PaleReplace,"window");
                    local old=first.getID();
                    panel.onHireMercenaries();
                    local fresh=S.getActiveRetinueParties();
                    c.ok(fresh.len()==1 && fresh[0].getID()!=old && !S.isPaleRetinueParty(first),"automatic return");
                    c.eq(w.getMoney(),after-(gold-after),"charged once");
                    local keep=fresh[0];
                    c.ok(!S.expireRetinue(keep,124) && S.expireRetinue(keep,125),"15 nights");
                    c.ok(!S.isPaleRetinueParty(keep),"ends");
                    T.logPair("wages",{price=gold-after,initial=100,swap=110,end=125,defaultDays=H.Misc.MercenaryFollowDays,service=data.Duration});
                });
            }
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
