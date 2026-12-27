local mod = ::Hooks.register("z_tmp_cavalry_test_g33", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g33",{
        Title="Faction world 33", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local D=F.D, h=F.getHub("court"), c0=D.Court, s=F.site(h), W=::World;
            local claim={ Valid=true, Outcome="victory", SourceEpoch=h.Epoch, BattleUID="trial1" };
            T.caseRun(331,"test_331_pact",function(c)
            {
                c.ok(s.isAttackable() && s.m.OnEnter==null && s.getOnEnterCallback()==null,"immediate assault");
                c.ok(!W.Flags.has("IsGoblinCityVisited"),"no early chain");
                W.Assets.addBusinessReputation(1200);
                c.ok(F.inviteReady(false),"threshold");
                c.ok(!F.signPact(),"no heads");
                c.ok(F.invitation(true),"accept");
                c.ok(!F.signPact(),"waiting");
                c0.Proof="审判官";
                local jade=S.countItems("misc.pale_jade");
                c.ok(F.signPact(),"pact");
                c.eq(S.countItems("misc.pale_jade"),jade+3,"legend");
                c.ok(c0.EverPacted && F.signed(),"ever");
                c.eq(c0.Trust,40,"trust");
                c.eq(c0.Dread,30,"dread");
                c.ok(s.isAlliedWithPlayer() && !s.isAttackable() && s.getOnEnterCallback()!=null,"locked");
                c.eq(s.getFaction(),h.Original,"no takeover");
                c.ok(F.canCourt("order") && !F.canCourt("brother") && !F.canCourt("joint"),"at 40");
                c.ok(F.opinion("job","dangerous") && !F.opinion("job","mission"),"one result");
                c.ok(F.canCourt("brother") && !F.canCourt("stock"),"at 50");
                c.ok(F.opinion("rise","dragon"),"coup");
                c.ok(F.canCourt("tribute") && !F.canCourt("brood"),"at 70");
                F.opinion("aid","rescue");
                c.ok(F.canCourt("brood") && !F.hasAdvisor(),"at 82");
                F.opinion("aid2","rescue");
                c.ok(F.hasAdvisor() && F.canCourt("joint"),"at 94");
                c.ok(F.requestProtection(h.Children[0],"duty",1),"request");
                c.ok(F.resolveDuty("duty","purge_rescue") && !F.resolveDuty("duty","rescue"),"E10 once");
                c.eq(c0.Trust,100,"cap");
                F.opinion("reduce","ordinary",[-70,40]);
                c.ok(F.submission() && F.hasAdvisor() && !F.canCourt("joint") && !F.canCourt("tribute"),"subjection");
                local before=h.Roster[10];
                before.Alive=false;
                local rem=c0.Trust;
                c.ok(F.breakPact(),"breach");
                c.eq(c0.AlertUntil,D.Day+10,"10 days");
                c.ok(!F.signed() && !F.hasAdvisor() && s.isAttackable() && s.getOnEnterCallback()==null,"reset");
                c.ok(!before.Alive && !F.inviteReady(false),"no restore");
                D.Day+=11;
                c.ok(F.invitation(true),"again");
                c0.Proof="猎巫人";
                c.ok(F.signPact(),"resign");
                c.eq(c0.Trust,rem,"no laundering");
                c.eq(S.countItems("misc.pale_jade"),jade+3,"one legend");
                F.opinion("last","ordinary",[-30,-100]);
                c.ok(!F.signed() && c0.EverPacted && s.isAttackable(),"final");
            });
            T.caseRun(332,"test_332_conversion",function(c)
            {
                c.ok(F.onLocationVictory(h,claim),"finish");
                c.ok(h.Frozen && c0.Pending && !s.isAttackable(),"hold location");
                c.ok(!F.onLocationVictory(h,claim),"no second conclusion");
                W.Assets.addMoney(5000);
                S.changeReserve(50);
                if (S.countItems("misc.pale_jade")<2) S.pendingItem("misc/pale_jade_item",2);
                local jade=S.countItems("misc.pale_jade"), reserve=S.get("Reserve"), crowns=W.Assets.getMoney();
                c.eq(F.neededForCourt(),"","affordable");
                c.ok(!F.decideCourt(true,"stale"),"stale");
                c.ok(F.decideCourt(true,claim.BattleUID),"transfer");
                c.ok(!F.decideCourt(false,claim.BattleUID),"exclusive");
                c.eq(S.countItems("misc.pale_jade"),jade-2,"jade");
                c.eq(S.get("Reserve"),reserve-30,"reserve");
                c.eq(W.Assets.getMoney(),crowns-4000,"cash");
                c.ok(W.Flags.get("IsGoblinCityDestroyed") && !s.isAttackable() && s.isAlive(),"ruled");
                c.eq(h.Epoch,1,"ownership");
                c.eq(S.conquestSpec(s),S.ConquestSpecs.goblin_necropolis,"managed");
                c.ok(F.setUpgrade(s,"spider") && !F.setUpgrade(s,"spider"),"branch");
                c.ok(S.hasCapitalUpgrade("spider"),"discount");
                c.eq(c0.Fallen,"B","story");
                F.rebind();
                c.ok(!s.isAttackable() && s.getOnEnterCallback()!=null && s.getTroops().len()==0,"rebound");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
