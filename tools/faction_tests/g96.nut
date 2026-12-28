local mod = ::Hooks.register("z_tmp_cavalry_test_g96", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g96",{
        Title="Faction world 96", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F="FH" in S?S.FH:null, M=S.Mounts;
            local co=M.Coffins, U=M.UI, stash=::World.Assets.getStash(), pet=S.mainPet(), key="", uid="";
            local iron=M.newArmorRecord("mail_barding",{Val=41}), bone=M.newArmorRecord("bone_barding",{Val=37});
            local holy=M.newArmorRecord("blessed_barding");
            local tx=function(edit)
            {
                edit.CoffinKey <- key;
                return {Epoch=U.TxEpoch, Bros=[],StashMounts=[],Coffins=[edit]};
            };
            local have=function(id)
            {
                local n=0;
                foreach (it in stash.getItems()) if (it!=null && it.getID()==M.ArmorItemID && it.getRecord().UID==id) ++n;
                return n;
            };
            local getSteed=@() co.getMountSummary(pet).LichSteedRecord;
            T.caseRun(961,"test_961_lich_steed",function(c)
            {
                c.ok(pet!=null && !S.isLich(pet),"starter");
                S.promoteGuard(pet);
                c.ok(S.isLich(pet),"promoted");
                stash.add(::new("scripts/items/loot/ancient_gold_coins_item"));
                local z=co.claimLichSteed(pet,"ancient_gold_coins",false);
                c.ok(z.OK && !z.Parked,"summoned "+z.Reason);
                if (!z.OK) return;
                local rec=getSteed();
                key=U.coffinStableKey(pet,0);
                uid=rec.UID;
                c.ok(rec.Mount=="bone_warhorse" && !rec.ArmorLocked,"steed eligible");
                foreach (a in [iron,bone,holy]) stash.add(M.makeArmorItem(a));
                local fmt=U.formatRecordSummary(rec);
                c.ok(!fmt.armorLocked && fmt.armorID=="","bare steed is not armor locked");
                local valid=tx({ArmorUID=bone.UID,Slot="lich"});
                local result=U.applyTransaction(valid);
                c.ok(result.ok,result.ok?"active armor":result.error);
                c.eq(getSteed().ArmorUID,bone.UID,"exact armor");
                c.eq(getSteed().ArmorVal,37,"condition intact");
                c.eq(have(bone.UID),0,"one owner");
                c.ok(!U.applyTransaction(valid).ok,"stale replay refused");
                c.ok(!U.validateTransaction(tx({ArmorUID=holy.UID,Slot="lich"})).OK,"blessing excluded");
                local off=U.applyTransaction(tx({Action="unequip_armor",Slot="lich"}));
                c.ok(off.ok && have(bone.UID)==1 && getSteed().Armor=="","returned unlocked armor");
                c.ok(co.parkMount(pet).OK,"park");
            });
            T.caseRun(962,"test_962_parked_steed",function(c)
            {
                local s=U.buildSnapshot(), parked=null;
                foreach (r in s.coffins) if (r.coffinKey==key) parked=r.parkedMount;
                c.ok(parked!=null && parked.uid==uid && !parked.armorLocked,"parked steed in snapshot");
                c.ok(U.previewRide("cof:"+key,uid,bone.UID,false)!=null,"parked armor preview");
                c.ok(!U.validateTransaction(tx({ArmorUID=holy.UID,Slot="lich"})).OK,"parked check");
                local put=U.applyTransaction(tx({ArmorUID=iron.UID,Slot="lich"}));
                c.ok(put.ok && getSteed().ArmorUID==iron.UID && co.readData(pet).Mode=="none","parked equipment without reactivation");
                local z=U.applyTransaction(tx({Action="activate_lich",Slot="lich",ArmorUID=bone.UID}));
                local rec=getSteed();
                c.ok(z.ok && co.readData(pet).Mode=="lich","reactivate");
                c.ok(rec.UID==uid && rec.ArmorUID==bone.UID && rec.ArmorVal==37,"activation plus armor change");
                c.ok(have(bone.UID)==0 && have(iron.UID)==1 && have(holy.UID)==1,"no duplicate or lost armor");
                T.logPair("lich_barding",{mode=co.readData(pet).Mode,armor=rec.Armor,returned=have(iron.UID),owned=have(bone.UID)});
                c.ok(pet.getTooltip().len()>0,"coffin tooltip with affixes");
            });
            if (F!=null) T.caseRun(963,"test_963_handoffs_and_capacity",function(c)
            {
                local test=M.newRecord("bone_warhorse", { SkipTraits = true });
                local loose=M.makeMountItem(test);
                stash.add(loose);
                local dup=tx({Action="armor",TargetUID=uid,Slot="active",ArmorUID=iron.UID});
                dup.StashMounts.push({MountUID=test.UID,ArmorUID=iron.UID});
                c.ok(!U.validateTransaction(dup).OK,"two claims denied");
                local forged=tx({Action="armor",TargetUID=test.UID,Slot="active",ArmorUID=iron.UID});
                c.ok(!U.validateTransaction(forged).OK,"unrelated steed denied");
                local fake=tx({MountUID=uid});
                c.ok(!U.validateTransaction(fake).OK,"cannot take a locked mount");
                local fillers=[];
                while (stash.hasEmptySlot() && fillers.len()<600)
                {
                    local item=::new("scripts/items/loot/ancient_gold_coins_item");
                    stash.add(item);
                    fillers.push(item);
                }
                c.ok(!stash.hasEmptySlot(),"warehouse full");
                c.ok(!U.validateTransaction(tx({Action="unequip_armor",Slot="lich"})).OK,"no space to return armor");
                local swap=tx({Action="armor",TargetUID=uid,Slot="active",ArmorUID=iron.UID});
                swap.StashMounts.push({MountUID=test.UID,ArmorUID=bone.UID});
                local receipt=U.applyTransaction(swap);
                c.ok(receipt.ok && getSteed().ArmorUID==iron.UID && loose.getRecord().ArmorUID==bone.UID,"swap without staging space");
                c.ok(have(bone.UID)==0 && have(iron.UID)==0 && have(holy.UID)==1,"exact balance");
                foreach (item in fillers) stash.remove(item);
                local newly=tx({Action="armor",TargetUID=uid,Slot="active",ArmorUID=bone.UID});
                c.ok(U.applyTransaction(newly).ok && getSteed().ArmorUID==bone.UID && loose.getRecord().ArmorUID=="" && have(iron.UID)==1,"implicit detach");
                c.ok(co.parkMount(pet).OK,"park again");
                local pair=tx({Action="activate_lich"});
                pair.Coffins.push({CoffinKey=key,Action="armor",TargetUID=uid,Slot="lich",ArmorUID=iron.UID});
                c.ok(U.applyTransaction(pair).ok && co.readData(pet).Mode=="lich" && getSteed().ArmorUID==iron.UID && have(bone.UID)==1,"combined UI request");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
