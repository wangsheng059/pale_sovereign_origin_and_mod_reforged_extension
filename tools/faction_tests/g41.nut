local mod = ::Hooks.register("z_tmp_cavalry_test_g41", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g41",{
        Title="Faction world 41", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local W=::World, D=F.D, h=F.getHub("court"), pc=W.getPlayerRoster();
            T.caseRun(411,"test_411_brothers",function(c)
            {
                W.Assets.addMoney(15000);
                D.Court.Invited=true; D.Court.Proof="首领";
                c.ok(F.signPact(),"pact");
                c.eq(F.rollHires(),null,"credit too low");
                F.opinion("quest","dangerous");
                local human=pc.getAll()[0], n=S.humans().len(), pool=F.rollHires(), total=pool.getSize();
                c.ok(total>=4 && total<=6,"size");
                c.eq(total,D.Court.Recruits.len(),"rows");
                c.ok(S.isHumanBrother(human) && !S.isGoblinBrother(human),"human");
                foreach (i,row in D.Court.Recruits)
                {
                    if (i>=3) break;
                    local a=F.offeredBro(row.Token), def=F.Hires[row.Key], flags=a.getFlags();
                    c.ok(a!=null && a.getBackground().getID()=="background."+row.Key,"background");
                    c.ok(flags.has("goblin") && a.getSkills().hasSkill("racial.rf_goblin"),"racial");
                    c.ok(S.isGoblinBrother(a) && !S.isHumanBrother(a) && !S.isUndead(a),"species");
                    c.eq(S.Flight.getRiderSelfWeight(a),3,"weight");
                    c.eq(a.getDailyFood(),2,"food");
                    c.ok(a.getDailyCost()>0,"wage");
                    c.eq(a.getPerkTree().hasPerkGroup(M.PerkGroupID),def.Mounted,"tree");
                    c.eq(a.getSkills().hasSkill("racial.goblin_ambusher"),!def.Mounted,"poison");
                    c.ok(a.getTalents().filter(@(_,v) v>0).len()==3 && a.m.Attributes.len()>0,"stars");
                    c.ok(a.getSprite("head").getBrush().Name=="bust_fh_face_"+def.Face,"custom face");
                    local items=a.getItems(), coat=items.getItemAtSlot(::Const.ItemSlot.Body), helm=items.getItemAtSlot(::Const.ItemSlot.Head);
                    c.ok(coat!=null && helm!=null && F.goblinsAllowed(coat) && F.goblinsAllowed(helm),"fit");
                    c.ok(::BBFusion.IsEligible(coat) && ::BBFusion.IsEligible(helm),"fusion");
                    local heavy=::new("scripts/items/armor/coat_of_plates");
                    c.ok(!F.goblinsAllowed(heavy) && F.goblinBlocked(a,heavy),"blocked");
                    c.ok(!items.swap(coat,heavy) && items.getItemAtSlot(::Const.ItemSlot.Body)==coat,"no loss on swap");
                    items.unequip(coat);
                    c.ok(!items.equip(heavy) && items.equip(coat),"no heavy");
                    local money=W.Assets.getMoney();
                    c.ok(F.signBrother(row.Token),"sign");
                    c.eq(money-W.Assets.getMoney(),row.Price,"once");
                    c.ok(!F.signBrother(row.Token) && F.offeredBro(row.Token)==null,"one entity");
                    c.ok(!::BGP.Necro.makeDeathInfo(a).IsHuman,"no human raise");
                    a.setHitpoints(10);
                    a.onUpdateInjuryLayer();
                    c.eq(a.getSprite("injury").getBrush().Name,"bust_fh_face_"+def.Face+"_injured","injury");
                    a.setHitpointsPct(1.0);
                }
                c.eq(S.humans().len(),n+3,"living");
                c.eq(F.rollHires().getSize(),total-3,"no reroll");
                D.Day+=7;
                local refreshed=F.rollHires();
                c.ok(refreshed.getSize()>=4 && refreshed.getSize()<=6,"weekly");
                F.breakPact();
                c.eq(S.humans().len(),n+3,"keep hired");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
