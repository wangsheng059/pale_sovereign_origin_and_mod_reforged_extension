// Candidate-only AI parity diagnostics. No persistent campaign changes.
local mod = ::Hooks.register("z_tmp_cavalry_test_g63vials", "1.0.0", "AI parity: vials");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});

mod.queue([">mod_msu", ">mod_local_rules", ">mod_modular_vanilla", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, M = S.Mounts;

    T.registerGroup(mod, "g63vials", {
        Title = "AI parity: vials",
        Kind = "tactical",
        Scenario = "scenario.pale_sovereign",
        Seed = "AIVSIXTREE",
        Affixes = /*AFFIXES*/false,
        ArenaW = 12,
        ArenaH = 10,
        OnTactical = function( _ts, _arena, _done )
        {
            local c=T.newChecker(),x=_arena.X+2,y=_arena.Y+3;
            local rawRound=::Time.getRound, turn=rawRound();
            local a=T.spawnUnit("scripts/entity/tactical/enemies/bandit_thug",::Const.Faction.Player,x,y);
            foreach (holy in [false,true])
            {
                local path=holy?"throw_holy_water":"throw_acid_flask";
                local sk=::new("scripts/skills/actives/"+path);
                a.getSkills().add(sk);
                foreach (equipped in [false,true])
                {
                    local t=T.spawnUnit("scripts/entity/tactical/enemies/"+(holy?"zombie":"bandit_thug"),::Const.Faction.Enemy,x+3,y);
                    if (equipped) T.equipLoadout(t,"scripts/items/weapons/arming_sword",null,"scripts/items/armor/mail_hauberk","scripts/items/helmets/nasal_helmet");
                    t.getBaseProperties().Hitpoints=800;
                    t.getSkills().update();
                    t.setHitpoints(t.getHitpointsMax());
                    local record={n=0,hits="."};
                    local old=t.onDamageReceived;
                    t.onDamageReceived <- function(user,source,h)
                    {
                        record.hits+=""+record.n+":"+h.BodyPart+":"+h.DamageRegular+":"+h.DamageArmor+",";
                        return old.call(this,user,source,h);
                    };
                    local key=path+(equipped?"_armor":"_bare"), id=holy?"effects.holy_water":"effects.acid";
                    ::Time.getRound=@() turn;
                    ::Math.seedRandom(61063);
                    if (holy) sk.applyEffect(t); else sk.applyAcid(t);
                    for (local i=0;i<=6;++i)
                    {
                        record.n=i;
                        ::Time.getRound=@() turn+i;
                        local eff=t.getSkills().getSkillByID(id);
                        if (i==0 && eff!=null && !eff.isGarbage())
                        {
                            local raw={};
                            foreach (id in ["TurnsLeft","Turns","LastRound","LastTurn","LastApplied","LastRoundApplied","LastRoundUsed","LastTurnApplied","LastTickRound","Round","Duration","AppliedThisRound","Damage","DamagePerTurn","DamageMult"])
                            {
                                try {local v=eff.m[id]; if (typeof v=="integer" || typeof v=="float" || typeof v=="bool") raw[id]<-v;}catch(ignore){}
                            }
                            if (raw.len()>0) T.logPair(key+"_metadata",raw);
                        }
                        if (eff!=null && !eff.isGarbage() && i>0)
                        {
                            eff.onTurnEnd();
                            t.getSkills().update();
                        }
                        T.logPair(key,{step=i,hp=t.getHitpoints(),body=t.getArmor(::Const.BodyPart.Body),head=t.getArmor(::Const.BodyPart.Head),present=t.getSkills().hasSkill(id)?1:0,raw=record.hits});
                        record.hits=".";
                    }
                    ::Time.getRound=rawRound;
                    c.ok(!t.getSkills().hasSkill(id),key+" status expires");
                    if (!holy && equipped)
                    {
                        c.eq(t.getArmor(::Const.BodyPart.Body),76,key+" three pulses against remaining armor");
                        c.eq(t.getArmor(::Const.BodyPart.Head),53,key+" separate head channel");
                    }
                    if (holy && !equipped) c.eq(t.getHitpoints(),725,"three holy water pulses against undead");
                    if (holy && equipped) c.eq(t.getHitpoints(),746,"holy water shares damage with remaining armor");
                    if (!holy) c.eq(t.getHitpoints(),800,key+" acid is armor only");
                    T.despawnUnit(t);
                }
            }
            T.despawnUnit(a);
            T.finishCase(634,"vial_timing",c);
            _done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
