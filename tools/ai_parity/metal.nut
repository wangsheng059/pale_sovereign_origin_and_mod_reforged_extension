// Candidate-only AI parity diagnostics. No persistent campaign changes.
local mod = ::Hooks.register("z_tmp_cavalry_test_g63metal", "1.0.0", "AI parity: metal");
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
    T.registerGroup(mod, "g63metal", {
        Title = "AI parity: metal",
        Kind = "tactical",
        Scenario = "scenario.pale_sovereign",
        Seed = "AIVSIXTREE",
        Affixes = /*AFFIXES*/false,
        ArenaW = 12,
        ArenaH = 10,
        OnTactical = function( _ts, _arena, _done )
        {
            local c=T.newChecker(), hero=T.spawnUnit("scripts/entity/tactical/player",player,_arena.X+3,_arena.Y+3);
            hero.setStartValuesEx(["sellsword_background"],false);
            local cases=[["coat_of_plates",true],["mail_hauberk",false]];
            foreach (k in ["buried_king","black_thread","fallen_realm"])
            {
                local name="named_pale_fh_scale_"+k;
                if (name in E.MetalBodies) cases.push(["named/"+name,true]);
            }
            foreach (pair in cases)
            {
                local name=pair[0], metal=pair[1];
                T.equipLoadout(hero,"scripts/items/weapons/arming_sword",null,"scripts/items/armor/"+name);
                local armor=E.equipped(hero,::Const.ItemSlot.Body);
                c.ok(E.valid(armor) && armor.getCondition()>0,name+" is intact");
                local intact=E.sheet(hero), wire=PF.channelSnapshotJson(hero);
                c.eq(E.metalArmor(armor),metal,name+" uses the expected armor class");
                c.eq(wire.find("\"bodyMetal\"")!=null,metal,name+" exports only an active penalty");
                local amount=armor.getCondition();
                armor.setCondition(0);
                hero.getSkills().update();
                local broken=E.sheet(hero);
                c.eq(broken.Raw[4]-intact.Raw[4],metal?15:0,name+" lightning after armor loss");
                c.eq(broken.Raw[3],intact.Raw[3],name+" ice unchanged");
                c.eq(broken.Raw[7],intact.Raw[7],name+" necrotic unchanged");
                if (name.find("named/")==0)
                {
                    local cold=false, death=false;
                    foreach (s in broken.Sources)
                    {
                        if (s.Name!=armor.getName()) continue;
                        if (s.Col==3 && s.Value==10) cold=true;
                        if (s.Col==7 && s.Value==15) death=true;
                    }
                    c.ok(cold && death,name+" named resistances remain after breakage");
                }
                c.ok(PF.channelSnapshotJson(hero).find("\"bodyMetal\"")==null,name+" no stale penalty");
                T.logPair(armor.ClassName,{condition=amount,before=intact.Raw[4],after=broken.Raw[4],
                    ice=broken.Raw[3],necro=broken.Raw[7],metal=metal?1:0});
            }
            T.despawnUnit(hero);
            T.finishCase(641,"metal_lightning",c);
            _done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
