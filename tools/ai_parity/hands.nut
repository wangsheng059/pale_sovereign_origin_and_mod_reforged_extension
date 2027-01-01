// Candidate-only AI parity diagnostics. No persistent campaign changes.
local mod = ::Hooks.register("z_tmp_cavalry_test_g63hands", "1.0.0", "AI parity: weapon mastery");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});

mod.queue([">mod_msu", ">mod_local_rules", ">mod_modular_vanilla", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, M = S.Mounts;
    /*OFFLINE_SERIALIZERS*/
    local PF=::BGP.Autopilot.Frontline, E=::Elemental, enemy=::Const.Faction.Enemy, player=::Const.Faction.Player;
    local emit=null;
    local function dump(c,name,a)
    {
        local wire=PF.serializePublicLiveJsonStr(a,a.getAIAgent(),false,63);
        c.ok(wire!=null && wire.len()>0,name+" produced an offline board");
        if (wire==null) return;
        emit(name,wire);
    }
    emit=function(name,wire)
    {
        local chunk="", index=0;
        for (local i=0;i<wire.len();++i)
        {
            local ch=wire.slice(i,i+1);
            chunk += ch==" " ? "%20" : ch=="%" ? "%25" : ch;
            if (chunk.len()>=350 || i+1==wire.len())
            {
                T.logPair(name,{seq=index++,wire=chunk});
                chunk="";
            }
        }
    };
    local function ready(u,hero=false)
    {
        u.getSkills().onCombatStarted();
        u.getSkills().update();
        u.setHitpoints(u.getHitpointsMax());
        u.setActionPoints(u.getActionPointsMax());
        u.setFatigue(0);
        if (hero)
        {
            u.m.IsControlledByPlayer=true;
            u.enableAIControl();
        }
        local ag=u.getAIAgent();
        if (ag!=null) { M.AI.ensureAgentBehavior(ag,true); ag.onTurnStarted(); }
    }
    T.registerGroup(mod, "g63hands", {
        Title = "AI parity: weapon mastery",
        Kind = "tactical",
        Scenario = "scenario.pale_sovereign",
        Seed = "AIVSIXTREE",
        Affixes = /*AFFIXES*/false,
        ArenaW = 14,
        ArenaH = 12,
        OnTactical = function( _ts, _arena, _done )
        {
            local x = _arena.X + 4, y = _arena.Y + 3, c = T.newChecker();
            local foe=T.spawnUnit("scripts/entity/tactical/humans/barbarian_chosen",enemy,x+1,y);
            T.equipLoadout(foe,"scripts/items/weapons/arming_sword");
            M.attach(foe,M.newRecord("knight_warhorse",{SkipTraits=true,Traits=""}),{Unit="",IsEnemyMount=true});
            ready(foe);
            M.Battle.HasRiders=true;
            local function recruit()
            {
                local h=T.spawnUnit("scripts/entity/tactical/player",player,x,y);
                h.setStartValuesEx(["sellsword_background"],false);
                T.equipLoadout(h);
                local ammo=h.getItems().getItemAtSlot(::Const.ItemSlot.Ammo);
                if (ammo!=null && ammo!=-1) h.getItems().unequip(ammo);
                foreach (it in clone h.getItems().getAllItemsAtSlot(::Const.ItemSlot.Bag))
                    if (it!=null && it!=-1) h.getItems().removeFromBag(it);
                if (h.getSkills().hasSkill("trait.tiny")) h.getSkills().removeByID("trait.tiny");
                T.givePerk(h,"scripts/skills/traits/huge_trait");
                T.givePerk(h,"scripts/skills/perks/perk_bp_aug_two_weapon_fighter");
                return h;
            }
            // Preserve the other random rolls but guarantee a non-zero weapon FAT
            // modifier on both sides of the regression. These items are disposable.
            local function exerciseDiscount(item)
            {
                if (!::BBFusion.Diablo.MSU.EnableRandomStats) return;
                local stats=::BBFusion.EnsureBakedOnce(item);
                c.ok(stats!=null,"weapon accepts BBFusion modifiers");
                if (stats!=null) stats.FAT <- 1;
            }
            local function equip(h,path)
            {
                local it=::new("scripts/items/weapons/"+path);
                c.ok(h.getItems().equip(it),"equipped "+path);
                h.getSkills().update();
                return it;
            }
            local function close(h)
            {
                h.cancelAIControl();
                T.despawnUnit(h);
            }
            local h=recruit();
            T.givePerk(h,"scripts/skills/perks/perk_mastery_axe");
            T.givePerk(h,"scripts/skills/perks/perk_mastery_hammer");
            local a=equip(h,"greataxe"), skills=h.getSkills();
            c.ok(skills.hasSkill("actives.rf_hook_shield") && skills.hasSkill("actives.rf_bearded_blade"),"learned axe actives");
            local o=equip(h,"two_handed_hammer");
            c.ok(skills.hasSkill("actives.rf_pummel"),"offhand two handed hammer grants pummel");
            ready(h,true);
            dump(c,"dual",h);
            h.getItems().unequip(o);
            skills.update();
            c.ok(!skills.hasSkill("actives.rf_pummel") && skills.hasSkill("perk.mastery.hammer"),"removed hammer action, retained trained hammer");
            c.ok(skills.hasSkill("actives.rf_hook_shield"),"main hand preserved");
            h.getItems().unequip(a);
            skills.update();
            c.ok(skills.hasSkill("perk.mastery.axe") && !skills.hasSkill("actives.rf_hook_shield"),"permanent axe survives unequip");
            close(h);
            foreach (i,path in ["named/named_rf_battle_axe","woodcutters_axe","named/fathers_axe","legendary/pale_fh_mirefang_axe"])
            {
                h=recruit();
                T.givePerk(h,"scripts/skills/perks/perk_mastery_axe");
                local sword=equip(h,"arming_sword");
                local axe=::new("scripts/items/weapons/"+path);
                if (i==3) exerciseDiscount(axe);
                h.getItems().addToBag(axe);
                ready(h,true);
                dump(c,"axe"+i+"_bag",h);
                h.getItems().unequip(sword);
                h.getItems().removeFromBag(axe);
                c.ok(h.getItems().equip(axe),"equip slay axe");
                h.getSkills().update();
                local slay=h.getSkills().getSkillByID(M.SlayID);
                c.ok(slay!=null && ::MSU.isEqual(slay.getItem(),axe) && !slay.isHidden(),"slay belongs to "+path);
                if (slay!=null) T.logPair("slay"+i,{ap=slay.getActionPointCost(),fat=slay.getFatigueCost(),id=axe.getID(),r=slay.getMaxRange(),own=axe.m.FatigueOnSkillUse,hidden=slay.isHidden()?1:0,match=::MSU.isEqual(slay.getItem(),axe)?1:0});
                dump(c,"axe"+i+"_held",h);
                close(h);
            }
            foreach (probe in [
                ["bow","hunting_bow","quiver_of_arrows","bow","actives.rf_arrow_to_the_knee"],
                ["xbow","crossbow","quiver_of_bolts","crossbow","actives.rf_take_aim"],
                ["gun","oriental/handgonne","powder_bag","crossbow","actives.rf_take_aim"]
            ])
            {
                h=recruit();
                T.givePerk(h,"scripts/skills/perks/perk_mastery_"+probe[3]);
                local sword=equip(h,"arming_sword"), it=::new("scripts/items/weapons/"+probe[1]);
                c.ok(h.getItems().equip(::new("scripts/items/ammo/"+probe[2])),"ammo for "+probe[0]);
                h.getItems().addToBag(it);
                ready(h,true);
                dump(c,probe[0]+"_bag",h);
                h.getItems().unequip(sword);
                h.getItems().removeFromBag(it);
                c.ok(h.getItems().equip(it),"equip "+probe[0]);
                h.getSkills().update();
                c.ok(h.getSkills().hasSkill(probe[4]),"granted "+probe[4]);
                dump(c,probe[0]+"_held",h);
                h.getItems().unequip(it);
                h.getSkills().update();
                c.ok(!h.getSkills().hasSkill(probe[4]) && h.getSkills().hasSkill("perk.mastery."+probe[3]),"retained trained "+probe[3]);
                close(h);
            }
            h=recruit();
            local tree=h.getPerkTree();
            foreach (g in ["pg.rf_axe","pg.rf_sword","pg.rf_hammer"])
                if (!tree.hasPerkGroup(g)) tree.addPerkGroup(g);
            T.givePerk(h,"scripts/skills/perks/perk_mastery_sword");
            T.givePerk(h,"scripts/skills/perks/perk_rf_weapon_master");
            local axe=equip(h,"greataxe");
            local hammer=::new("scripts/items/weapons/two_handed_hammer");
            exerciseDiscount(hammer);
            h.getItems().addToBag(hammer);
            skills=h.getSkills();
            c.ok(skills.hasSkill("perk.mastery.axe"),"mainhand temporary axe mastery");
            T.logPair("before_offhand",{hook=skills.hasSkill("actives.rf_hook_shield")?1:0});
            local secondary=equip(h,"arming_sword");
            T.logPair("equipped_offhand",{hook=skills.hasSkill("actives.rf_hook_shield")?1:0,blade=skills.hasSkill("actives.rf_bearded_blade")?1:0});
            c.ok(skills.hasSkill("perk.mastery.axe"),"offhand cannot replace mainhand perks");
            h.getItems().unequip(secondary);
            skills.update();
            c.ok(skills.hasSkill("perk.mastery.axe"),"offhand removal cannot clear mainhand perks");
            c.ok(skills.hasSkill("actives.rf_hook_shield") && skills.hasSkill("actives.rf_bearded_blade"),"offhand removal preserves both main axe actions");
            T.logPair("removed_offhand",{hook=skills.hasSkill("actives.rf_hook_shield")?1:0,blade=skills.hasSkill("actives.rf_bearded_blade")?1:0});
            ready(h,true);
            T.logPair("after_offhand",{hook=skills.hasSkill("actives.rf_hook_shield")?1:0});
            dump(c,"master_axe",h);
            h.getItems().unequip(axe);
            h.getItems().removeFromBag(hammer);
            c.ok(h.getItems().equip(hammer),"swap to hammer");
            skills.getSkillByID("perk.rf_weapon_master").onPayForItemAction(null,[axe,hammer]);
            skills.update();
            c.ok(skills.hasSkill("perk.mastery.sword"),"learned sword mastery persists");
            c.ok(!skills.hasSkill("perk.mastery.axe") && !skills.hasSkill("actives.rf_hook_shield"),"old grant removed at payment");
            c.ok(skills.hasSkill("perk.mastery.hammer") && skills.hasSkill("actives.rf_pummel"),"hammer grant and action");
            dump(c,"master_hammer",h);
            close(h);
            T.despawnUnit(foe);
            T.finishCase(642,"weapon_mastery",c);
            _done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
