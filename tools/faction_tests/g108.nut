local mod = ::Hooks.register("z_tmp_cavalry_test_g108", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g108",{
        Title="Faction world 108", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local A=M.Traits,U=M.UI,w=::World.Assets,stash=w.getStash(),crown=F.site(F.hubs("north")[0]), P=M.Pets;
            world.getPlayer().setPos(crown.getPos());
            w.addMoney(50000);S.changeReserve(75);
            T.caseRun(1081,"test_1081_training",function(c)
            {
                local r=M.newRecord("warhorse",{Traits="horse_spear_shy,living_skittish",Victories=11}), fee=M.Mounts.warhorse.Tier*300;
                stash.add(M.makeMountItem(r));
                local money=w.getMoney(), request={uid=r.UID,key="horse_spear_shy",epoch=U.TxEpoch};
                c.eq(A.trainingBlock(false),"","friendly citadel");
                local result=U.trainAction(request);
                c.ok(result.ok,result.ok?"success":result.error);
                local after=A.owned(r.UID).Record;
                c.ok(after.Trained && after.Traits=="living_skittish" && after.Victories==11,"one selected, no positive");
                c.eq(w.getMoney(),money-fee,"300 per tier");
                c.ok(!U.trainAction(request).ok,"stale");
                request.epoch=U.TxEpoch;request.key="living_skittish";
                c.ok(!U.trainAction(request).ok && w.getMoney()==money-fee,"once");
                c.ok(!A.train("no_uid","living_skittish").ok,"unknown");
                local other=M.newRecord("warhorse",{Traits="living_longwind,living_old_wound"});
                stash.add(M.makeMountItem(other));
                c.ok(!A.train(other.UID,"living_longwind").ok && !A.train(other.UID,"living_old_wound").ok,"restricted pool");
                c.eq(w.getMoney(),money-fee,"no loss");
                local food=M.getLivingDailyFoodCost();
                stash.add(M.makeMountItem(M.newRecord("warhorse",{Traits="living_glutton"})));
                c.eq(M.getLivingDailyFoodCost(),food+M.livingMountDailyFood(M.Mounts.warhorse)+1,"glutton");
            });
            T.caseRun(1082,"test_1082_recast_and_rollback",function(c)
            {
                local r=M.newRecord("bone_warhorse",{Traits="undead_loose_joints",Victories=5});
                r.Dur=r.DurMax/2;
                stash.add(M.makeMountItem(r));
                local request={uid=r.UID,key="undead_loose_joints",epoch=U.TxEpoch};
                local money=w.getMoney(), before=S.get("Reserve"), tier=M.Mounts[r.Mount].Tier;
                c.ok(!U.trainAction(request).ok,"no castle or embalmer");
                local old=S.followerLevel;
                S.followerLevel=function(name) { return name=="embalmer"?3:old.call(S,name); };
                local origin=A.writeOwned, first=true;
                A.writeOwned=function(o,v) { origin.call(A,o,v); if (first) {first=false; throw "injected";} };
                local fail=U.trainAction(request);
                A.writeOwned=origin;
                c.ok(!fail.ok && !first && w.getMoney()==money && S.get("Reserve")==before,"failure refunded");
                c.eq(A.owned(r.UID).Record.Traits,"undead_loose_joints","rolled back");
                local result=U.trainAction(request);
                S.followerLevel=old;
                c.ok(result.ok,result.ok?"forge":result.error);
                c.eq(w.getMoney(),money-250*tier,"recast money");
                c.eq(S.get("Reserve"),before-2*tier,"recast reserve");
                local after=A.owned(r.UID).Record;
                c.ok(after.Trained && after.Traits=="" && after.DurMax==M.Mounts[r.Mount].Durability && ::Math.abs(after.Dur*2-after.DurMax)<=2,"hp ratio");
                c.eq(::Math.round(A.healRatio(M.newRecord("undead_pegasus",{Traits="undead_salted,pegasus_delicate"}),0.30)*1000),336,"salt and delicate");
            });
            T.caseRun(1083,"test_1083_pet_history",function(c)
            {
                local pet=::new("scripts/items/accessory/wardog_item");
                foreach (idx,td in ::BGP.NecroPet.TypeDefs) if (td!=null && "Short" in td && td.Short=="wolf") {pet.setType(idx);break;}
                pet.m.Quirks=["scripts/companions/quirks/companions_good_boy","scripts/companions/quirks/companions_healthy"];
                local mapping=P.getSaddleMapping(pet), r=P.packPetItem(pet,mapping.MountID,1);
                c.eq(r.Traits,"wolf_pack_bond,undead_salted","two mapped");
                c.eq(P.getPetMetaField(pet,"tr",""),r.Traits,"written at first saddle");
                r.Traits="";r.Trained=true;r.Victories=11;r.LastTraitDay=10;
                r.GivenName <- "追风"; r.Charges <- 9;
                local copy=P.unpackPetItem(r);
                local after=P.packPetItem(copy,mapping.MountID,1);
                c.ok(after.UID==r.UID && after.Trained && after.Victories==11 && after.LastTraitDay==10 && after.Traits=="","no reroll");
                c.ok(after.GivenName=="追风" && after.Charges==9,"pet career");
                c.eq(after.PetQuirks,r.PetQuirks,"quirks not consumed");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
