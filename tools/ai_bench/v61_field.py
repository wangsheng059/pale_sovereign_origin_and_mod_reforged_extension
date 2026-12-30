"""Run additional fixed-budget, two-sided AI matches in the existing test mirror.

Reuse G17's battle clock and turn-queue cleanup without changing its release gate.
The comparison side uses Reforged actors, with an optional faction/position swap.
The recorded 'foes' always denotes the evaluated group and 'taken' damage to its opponents.
"""
import argparse
import json
import re
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
import deploy

suite = deploy.run_suite
OUT = ROOT / "dist" / "v61_ai"
# Cost, excluding the separate Strength figure. Use stock live troop templates for the reference side.
BATTLES = {
    "north": (165, 164, ["unhold_frost", "humans/barbarian_chosen", "humans/barbarian_champion", "humans/barbarian_marauder"],
              ["barbarian_tundra_mammoth", "barbarian_firstborn", "humans/barbarian_wolf_marauder", "wildman_skald"]),
    "scar": (155, 148, ["orc_warlord", "orc_warrior", "orc_berserker", "orc_warrior"],
             ["orc_ironscar_ravager", "orc_bone_flayer", "orc_scar_snatcher", "orc_crimson_chanter"]),
    "beasts": (180, 186, ["unhold_frost"] * 3, ["wild_tundra_mammoth", "wild_rock_unhold", "orc_bog_unhold"]),
    "khan": (165, 163, ["humans/barbarian_chosen", "unhold_frost", "humans/barbarian_champion", "humans/barbarian_marauder"],
             ["barbarian_firstborn", "barbarian_khan_boss:war_mammoth", "wildman_skald"]),
    "blood": (200, 198, ["orc_warlord", "orc_warrior", "orc_warlord", "unhold_frost"],
              ["orc_rock_unhold", "orc_bloodfang_boss:ironmane_boar", "orc_berserker"]),
    "mire": (220, 215, ["unhold_frost", "orc_warlord", "unhold_frost", "orc_warlord"],
             ["orc_bog_unhold", "orc_mirefang_boss:wyvern_tamed", "orc_shaman"]),
    "skull": (200, 194, ["orc_warlord", "unhold_frost", "orc_warlord", "orc_warrior"],
              ["orc_ironscar_ravager", "orc_skullsplitter_boss", "orc_crimson_chanter"]),
    "boar": (150, 146, ["orc_warlord", "unhold_frost", "orc_warrior"],
             ["orc_feral_boar_reaver:war_boar", "orc_bone_flayer", "orc_feral_boar_reaver:war_boar"]),
}

TRACE = """
    mod.hook("scripts/ai/tactical/agent", function(q)
    {
        q.sortBehaviors = @(__original) function()
        {
            local result=__original();
            if (!bench.Active) return result;
            local a=AI.unwrap(this.getActor());
            if (!AI.isEntityValid(a) || !(a.getID() in bench.Units) || bench.Units[a.getID()]) return result;
            local t=a.getTile(), field="trace_"+a.ClassName, best=null, points=0;
            if (!(field in bench.Score)) bench.Score[field] <- "";
            if (bench.Score[field].len()>1200) return result;
            foreach(b in this.m.Behaviors) if (b.m.Score>points) {points=b.m.Score;best=b;}
            local name=best==null?"idle":best.ClassName;
            if (name=="ai_pale_mounted_charge") name="mount."+best.m.Mode+"."+best.m.SkillID;
            if (name=="ai_fh_special" && best.m.Plan!=null) name="fh."+("Swap" in best.m.Plan?"swap":best.m.Plan.Skill.getID());
            local near=99;
            foreach (r in this.getKnownOpponents())
            {
                local e=AI.unwrap(r.Actor);
                if (AI.isEntityValid(e)) near=::Math.min(near,t.getDistanceTo(e.getTile()));
            }
            local ret=::Tactical.Entities.isEnemyRetreating()?"R":"";
            foreach (key,value in this.m)
                if (key.find("Retreat")!=null && typeof value=="bool" && value) ret+="A";
            bench.Score[field]+=ret+::Time.getRound()+"."+t.SquareCoords.X+"."+t.SquareCoords.Y+".d"+near+".a"+
                a.getActionPoints()+".f"+a.getFatigue()+".m"+a.getMoraleState()+"."+name+":"+points.tointeger()+",";
            return result;
        };
    });
"""

SETUP = """
    local function fieldUnit(entry, side, x, y)
    {
        local spec=::split(entry,":"), name=spec[0], path=name.find("/")==null?"enemies/"+name:name;
        local fac=::World.FactionManager.getFactionOfType(::Const.FactionType.NobleHouse).getID();
        local a=T.spawnUnit("scripts/entity/tactical/"+path,fac,x,y);
        quiet(a);
        a.assignRandomEquipment();
        a.setFaction(enemy);
        a.onSpawned();
        if (side!=enemy) a.setFaction(side);
        if (M.isMounted(a)) M.detach(a);
        if (spec.len()>1)
        {
            local armor={war_mammoth="mammoth_iron_spiked_barding",ironmane_boar="ironmane_boar_armor",
                         war_boar="bone_spike_boar_saddle",wyvern_tamed="crude_wyvern_barding"};
            local boss=a.getFlags().has("FH_Boss"), f=S.FH;
            if (name=="barbarian_khan_boss") a.getFlags().set("FH_KinActions",true);
            a.m.PaleApprovedMountID=null;
            f.approveActor(a,{Mount=spec[1],Armor=spec[1] in armor?armor[spec[1]]:"",SourceHubUID="bench",
                UnitUID="bench."+a.getID(),Role=name,Champion=false,Boss=boss,Bloodline=boss});
            if (spec[1] in armor && M.getState(a).Record.Armor!=armor[spec[1]]) throw "Missing campaign barding";
            if (boss && !M.getState(a).Record.Champ) throw "Missing boss bloodline";
        }
        a.getSkills().onCombatStarted();
        if (spec.len()>1 && F.isFlyingRider(a) && !F.isAirborne(a)) fly(a);
        return ready(a);
    }

"""
TEAMS = """
            local us=[], them=[], flip=job.Flip;
            foreach(i,key in job.Form.Peers)
                us.push(fieldUnit(key,flip?enemy:pet,flip?sx+5+i/3:sx-i/3,sy+1+i%3));
            local initialKey=lineup(us);
            foreach(i,key in job.Form.Foes)
                them.push(fieldUnit(key,flip?pet:enemy,flip?sx-i/3:sx+5+i/3,sy+1+i%3));
            foreach(u in us) bench.Units[u.getID()]=true;
            foreach(u in them) bench.Units[u.getID()]=false;
            local st=status(us), opp=status(them);
            c.eq(st.alive,job.Form.Peers.len(),"reference roster");
            c.eq(opp.alive,job.Form.Foes.len(),"new roster");
            foreach(i,u in them)
            {
                if (job.Form.Foes[i].find(":")!=null) c.ok(M.isMounted(u),"mounted "+job.Form.Foes[i]);
                c.ok(AI.isPlayerAlliedFaction(u)==flip,"controller side");
                if (u.ClassName in S.FH.Training)
                    c.ok(u.getFlags().getAsInt("FH_TrainingGrade")>=1,"trained before side swap");
            }
"""


def common_opponent(cost):
    # Check the rolled lineup before adding the opposing units, then record the live lineup too.
    units = ["orc_warrior", "humans/barbarian_champion", "orc_berserker", "humans/barbarian_marauder"]
    return units + (["orc_young"] if cost <= 165 else ["unhold_frost"])


def source(cases, seeds, side="original", control=None, trace=False):
    src = (ROOT / "tools/cavalry_tests/g17_plan_a_undead.nut").read_text(encoding="utf8")
    def splice(left, right, body):
        nonlocal src
        start = src.index(left)
        src = src[:start] + body + src[src.index(right, start):]
    forms = []
    arms = ["reference", "new"] if control == "paired" else [control]
    for index, (key, (cost, _, peers, foes)) in enumerate(BATTLES.items()):
        if key not in cases:
            continue
        for arm in arms:
            label = (arm + "_" if arm else "") + key
            group = peers if arm == "reference" else foes
            hosts = common_opponent(cost) if arm else peers
            forms.append("{ID=" + json.dumps(label) + ",Peers=" + json.dumps(hosts)
                         + ",Foes=" + json.dumps(group) + ",Offset=" + str(100 * index) + "}")
    splice("    local formations =", "    mod.hook(", "    local formations=[" + ",".join(forms) + "];"
           + " foreach(form in formations) for(local sd=1;sd<=" + str(seeds) + ";++sd) "
           + "foreach (flip in " + json.dumps({"original": [False], "swapped": [True], "both": [False, True]}[side])
           + ") jobs.push({Form=form,Seed=48000+form.Offset+sd,Flip=flip});\n")
    splice("    local function brother(", '    F.on("crash"', (TRACE if trace else "") + SETUP)
    splice("            local us = [", "            // A shaman may take", TEAMS)
    old = "else if (bolted && airborne)"
    src = src.replace(old, """else
                {
                    ++s.enemyUses;
                    local name="cast_"+(id.find("actives.")==0?id.slice(8):id);
                    if (!(name in s)) s[name] <- 0;
                    ++s[name];
                    if (id==M.ChargeID) ++s.enemyCharges;
                }
                if (!own && bolted && airborne)""")
    src = freeze_rounds(src)
    src = src.replace("seed = job.Seed, lateActions",
                      "initialKey=initialKey,flipped=job.Flip?1:0,enemyUses=0,enemyCharges=0,seed = job.Seed, lateActions")
    src = src.replace("Controlled Plan A mixed formations", "Fixed-budget AI battles")
    src = src.replace("Plan A: mounted undead, walking guards and coffin riders versus air and ground formations", "Experimental peer battles")
    src = src.replace("plan_a_", "field_").replace("g17", "g186").replace("G17", "G186")
    src = src.replace("stats.decisions > 0 && stats.actions > 0", "stats.enemyUses > 0 && stats.actions > 0")
    return src


def freeze_rounds(src):
    # Freeze the six-round snapshot before the next actor starts. Very short AI turns
    # may otherwise finish between two real-time watchdog polls.
    src = src.replace("if (current <= 6) bench.Played[current] <- true;",
                      """if (current <= 6) bench.Played[current] <- true;
                else if (bench.Active)
                {
                    bench.Cut <- bench.Snapshot();
                    bench.Active=false;
                    ::Tactical.TurnSequenceBar.m.IsOnAI=false;
                }""")
    src = src.replace("            bench.Played = {};", """            stats.retiring <- ::Tactical.Entities.isEnemyRetreating()?1:0;
            T.beginMirrorLeg();
            bench.Played = {};""")
    src = src.replace("bench.Score = stats;", """bench.Score = stats;
            bench.Cut <- null;
            bench.Snapshot <- function() { return {Us=status(us),Them=status(them)}; };""")
    src = src.replace("local actor = tsb.getActiveEntity();", """if (bench.Cut!=null)
                {
                    p=bench.Cut.Us; e=bench.Cut.Them;
                }
                local actor = tsb.getActiveEntity();""")
    src = src.replace("bench.Active = false;\n                tsb.m.IsOnAI", "bench.Active = false;\n                bench.Snapshot=null;\n                tsb.m.IsOnAI")
    src = src.replace("hp = 0, alive = 0", "armor = 0, hp = 0, alive = 0")
    src = src.replace("st.hp += u.getHitpoints();", "st.hp += u.getHitpoints(); st.armor+=u.getArmor(0)+u.getArmor(1);")
    src = src.replace("stats.foes <- e.alive;", """stats.foes <- e.alive;
                stats.armor <- p.armor; stats.armorMax <- st.armor;
                stats.foeArmor <- e.armor; stats.foeArmorMax <- opp.armor;""")
    return src


CASTER_CASES = {
    "wolf_mage": ["goblin_fighter", "goblin_shaman:dire_mount_wolf", "goblin_fighter", "goblin_ambusher", "goblin_leader"],
    "boar_mage": ["orc_warrior", "orc_shaman:war_boar", "orc_young", "orc_berserker", "orc_scar_snatcher"],
    "raven_mage": ["rf_draugr_warrior", "rf_draugr_shaman:bone_eagle", "rf_draugr_thrall", "rf_draugr_huskarl", "rf_draugr_warrior"],
    "wing_mage": ["orc_warrior", "orc_shaman:wyvern_tamed", "orc_young", "orc_berserker", "orc_scar_snatcher"],
    "bat_mage": ["goblin_fighter", "goblin_arch_shaman_boss:sky_hunter_bat", "goblin_fighter", "goblin_ambusher", "goblin_leader"],
    "boar_knight": ["orc_warrior", "orc_ironscar_ravager:war_boar", "orc_young", "orc_berserker", "orc_scar_snatcher"],
}
PLAYER = ("hunter", "lances", "flame", "tundra", "crimson")
EXTRA = """
        { ID = "tundra", Mount = "undead_gryphon", PetMount = "bone_warhorse", Rides = 2,
          Foes = ["barbarian_tundra_mammoth", "barbarian_firstborn", "humans/barbarian_wolf_marauder:tamed_direwolf",
                  "barbarian_frost_eagle_rider:frost_eagle_mount", "wildman_skald"] },
        { ID = "crimson", Mount = "bone_dragon", PetMount = "bone_warhorse", Rides = 1,
          Foes = ["orc_feral_boar_reaver:war_boar", "orc_ironscar_ravager", "orc_bone_flayer",
                  "orc_scar_snatcher", "orc_crimson_chanter"] },
        { ID = "giants", Mount = "undead_gryphon", PetMount = "bone_warhorse", Rides = 0,
          Foes = ["wild_tundra_mammoth", "wild_rock_unhold", "humans/barbarian_marauder",
                  "humans/barbarian_thrall", "wildman_skald"] }
"""


# Optional loadout swaps only the company's archer. No roster or mod setting is persisted.
MENTOR = """
    local liveChief=S.chief;
    S.chief=function()
    {
        if ("Mentor" in bench && T.isOnField(bench.Mentor)) return bench.Mentor;
        return liveChief.call(S);
    };
    S.oath=@() S.Oath.ROUTE;
    local function mentor(x,y)
    {
        local u=T.spawnUnit("scripts/entity/tactical/player",player,x,y);
        quiet(u);
        u.setStartValuesEx(["pale_necromancer_background"],false);
        u.m.Level=11;
        u.getFlags().set("PaleChief",true);
        bench.Mentor <- u;
        local bp=u.getBaseProperties();
        bp.Hitpoints=92;bp.Bravery=108;bp.Stamina=135;bp.Initiative=108;bp.ActionPoints=9;
        bp.MeleeSkill=75;bp.RangedSkill=48;bp.MeleeDefense=21;bp.RangedDefense=13;
        local scourge=S.oath()==S.Oath.Scourge;
        T.equipLoadout(u,"scripts/items/weapons/pale_staff_"+(scourge?"scourge":"champion"),
            null,"scripts/items/armor/padded_leather","scripts/items/helmets/aketon_cap");
        local perks=["recover","nimble","bgp_necro_mastery","bgp_necro_summon_mastery","bgp_necro_possess"];
        perks.extend(scourge?["bgp_necro_curse_of_ages","bgp_corpse_explosion"]:["bgp_necro_flesh_reforge","bgp_necro_infusion"]);
        foreach (key in perks) T.givePerk(u,"scripts/skills/perks/perk_"+key);
        u.getSkills().onCombatStarted();
        return ready(u,true);
    }

"""

def player_source(cases, seeds, trace, mentor=None):
    """Keep the original formations and seeds stable when adding a giant rush trial."""
    src = (ROOT / "tools/cavalry_tests/g17_plan_a_undead.nut").read_text(encoding="utf8")
    extra = EXTRA + "".join(
        ',\n        { ID = "' + label + '", Mount = "bone_warhorse", PetMount = "bone_warhorse", Rides = 1, Caster = true, Foes = ' +
        json.dumps(roster) + " }" for label, roster in CASTER_CASES.items())
    src = src.replace("\n    ];\n    foreach (i, form in formations)",
                      "," + extra + "\n    ];\n    foreach (i, form in formations)\n        if (" +
                      json.dumps(list(cases)) + ".find(form.ID)!=null)")
    src = src.replace("sd <= 3;", f"sd <= {seeds};")
    src = src.replace('job.Form.ID == "hunter" ? 4 :', '"Rides" in job.Form ? job.Form.Rides : job.Form.ID == "hunter" ? 4 :')
    src = src.replace("them.push(opponent(foe, sx", """if ("Rides" in job.Form)
                    them.push(fieldUnit(foe,enemy,sx+6+j/3,sy+1+j%3));
                else them.push(opponent(foe, sx""")
    log = ""
    if trace:
        log = TRACE.replace("|| bench.Units[a.getID()])", "|| !bench.Units[a.getID()])")
        log = log.replace('field="trace_"+a.ClassName', 'field="trace_"+a.getFlags().get("BenchRole")')
        if any(label in CASTER_CASES for label in cases):
            log = log.replace("|| !bench.Units[a.getID()])", '|| !a.getFlags().has("MeasuredCaster"))')
        src = src.replace("            local result = __original(_attacker, _skill, _hitInfo);",
                          """            local role=ourTarget?this.getFlags().get("BenchRole"):null;
            local from=T.isOnField(_attacker)?_attacker.ClassName:"field";
            local how=_skill==null || ::MSU.isNull(_skill)?"none":_skill.getID();
            local pos=this.isPlacedOnMap()?this.getTile():null;
            local result = __original(_attacker, _skill, _hitInfo);""")
        src = src.replace("            if (ourTarget) bench.Score.taken += loss;",
                          """            if (ourTarget && role!=null && loss>0 && pos!=null)
            {
                local key="wounds_"+role;
                if (!(key in bench.Score)) bench.Score[key] <- "";
                bench.Score[key]+=::Time.getRound()+"."+pos.SquareCoords.X+"."+pos.SquareCoords.Y+"."+
                    from+"."+how+":"+loss+"."+::Math.max(0,this.getHitpoints())+",";
            }
            if (ourTarget) bench.Score.taken += loss;""")
        src = src.replace("local st = status(us)", """foreach(i,u in us) u.getFlags().set("BenchRole",["rider","guard","bow","pet","hunter"][i]);
            local st = status(us)""")
    src = src.replace("    local function opponent(", log + SETUP + "    local function opponent(")
    src = src.replace("++s.actions;", """++s.actions;
                    local cast="cast_"+(id.find("actives.")==0?id.slice(8):id);
                    if (!(cast in s)) s[cast] <- 0;
                    ++s[cast];""")
    if any(label in CASTER_CASES for label in cases):
        src = src.replace("local st = status(us)", """if ("Caster" in job.Form)
            {
                them[1].getFlags().set("MeasuredCaster",true);
                them[1].getFlags().set("BenchRole","caster");
                c.ok(M.isMounted(them[1]),"mounted focus actor");
            }
            local st = status(us)""")
        src = src.replace("seed = job.Seed, lateActions = 0,", """casterUses="-",casterCharges=0,casterClass=them[1].ClassName,
                seed = job.Seed, lateActions = 0,""")
        src = src.replace("                if (own)\n", """                if (!own && T.isOnField(actor) && actor.getFlags().has("MeasuredCaster"))
                {
                    s.casterUses+=::Time.getRound()+"."+id.slice(8)+"."+before+"."+actor.getActionPoints()+",";
                    if (id==M.ChargeID) ++s.casterCharges;
                }
                if (own)
""")
        src = src.replace("stats.hp <- p.hp;", """stats.hp <- p.hp;
                stats.casterHP <- T.isOnField(them[1])?them[1].getHitpoints():0;""")
    src = freeze_rounds(src)
    if mentor:
        src = src.replace("    local function brother(", MENTOR.replace("ROUTE", mentor.capitalize()) +
                          "    local function brother(")
        src = src.replace('brother("bow", null, sx - 1, sy + 2)', 'mentor(sx - 1, sy + 2)')
        src = src.replace('"guard","bow","pet"', '"guard","mentor","pet"')
        src = src.replace("            local hunter = us[4];", """            local caster=us[2], book=caster.getSkills();
            c.ok(S.isChief(caster) && caster.getAIAgent().getBehavior(::Const.AI.Behavior.ID.BGP_Tactics)!=null,
                "autopilot for the Mentor");
            c.ok(book.hasSkill("actives.bgp_necro_raise") && book.hasSkill("actives.pale_summon_skeleton")
                && book.hasSkill(S.oath()==S.Oath.Scourge?"actives.bgp_corpse_explosion":"actives.bgp_necro_infusion"),
                "mentor spellbook");
            local hunter = us[4];""")
        src = src.replace("stats.hp <- p.hp;", """stats.hp <- p.hp;
                stats.mentorHP <- T.isOnField(us[2])?us[2].getHitpoints():0;""")
    return src.replace("g17", "g190").replace("CavPlanA_G17", "CavPlanA_G190")


# A living company puts the core local planner under load without any undead bonuses.
INFANTRY = """
    local function soldier(role,x,y)
    {
        local u=T.spawnUnit("scripts/entity/tactical/player",player,x,y);
        quiet(u);
        u.setStartValuesEx(["militia_background"],false);
        u.m.Level=9;
        u.getFlags().set("BenchRole",role);
        local ranged=role=="bow" || role=="crossbow";
        local shield=role=="guard" || role=="net";
        local bp=u.getBaseProperties();
        bp.Hitpoints=ranged?75:90;
        bp.Bravery=64;bp.Stamina=132;bp.Initiative=112;bp.ActionPoints=9;
        bp.MeleeSkill=ranged?62:85;bp.RangedSkill=ranged?86:53;
        bp.MeleeDefense=ranged?10:(shield?29:23);bp.RangedDefense=14;
        local names={guard="arming_sword",net="fighting_spear",axe="greataxe",hammer="two_handed_hammer",
                     reach="billhook",bow="war_bow",crossbow="crossbow"};
        local off={guard="shields/heater_shield",net="tools/throwing_net",bow="ammo/quiver_of_arrows",crossbow="ammo/quiver_of_bolts"};
        local armor=ranged?"padded_leather":(role=="reach"?"mail_hauberk":"coat_of_scales");
        local helm=ranged?"aketon_cap":(role=="reach"?"nasal_helmet_with_mail":"full_helm");
        T.equipLoadout(u,"scripts/items/weapons/"+names[role],role in off?"scripts/items/"+off[role]:null,
            "scripts/items/armor/"+armor,"scripts/items/helmets/"+helm);
        local perks=["perk_recover","perk_quick_hands","perk_underdog",ranged?"perk_nimble":"perk_battle_forged"];
        if (ranged || role=="reach") u.getItems().addToBag(::new("scripts/items/weapons/arming_sword"));
        if (role=="net") u.getItems().addToBag(::new("scripts/items/shields/heater_shield"));
        if (ranged) perks.push("perk_bullseye");
        if (shield) perks.push("perk_shield_expert");
        if (role=="net") perks.push("perk_mastery_spear");
        if (role=="reach") perks.push("perk_mastery_polearm");
        if (role=="axe") perks.push("perk_mastery_axe");
        if (role=="hammer") perks.push("perk_mastery_hammer");
        foreach (p in perks) T.givePerk(u,"scripts/skills/perks/"+p);
        u.getSkills().onCombatStarted();
        return ready(u,true);
    }

"""

GUARDIAN = """
    local function guardian(kind,x,y)
    {
        local owner=bench.Mentor, bag=owner.getItems(), slot=::Const.ItemSlot.Accessory;
        local old=bag.getItemAtSlot(slot);
        if (old!=null && old!=-1) bag.unequip(old);
        local it=S.makeGuard(true);
        it.m.Wounds=0;
        if (kind!="guard") S.promoteGuard(it);
        if (kind=="rider")
        {
            local d=M.Coffins.readData(it);
            d.Mode="lich";d.Rides=true;d.BrokenLock=false;
            d.LichRec=M.pack(M.newRecord("bone_warhorse",{Source="lich_steed",Locked=true,FactoryGiven=true,
                ArmorLocked=false,Rides=true,SkipTraits=true}));
            M.Coffins.writeData(it,d);
        }
        bag.equip(it);
        owner.getSkills().update();
        if (!::MSU.isEqual(S.mainPet(),it)) throw "missing mentor coffin";
        bench.Pets.push(it);
        local u=T.spawnUnit(::BGP.NecroPet.TypeDefs[it.getType()].Pet,pet,x,y);
        quiet(u);
        u.m.IsControlledByPlayer=false;
        u.setItem(it);it.setEntity(u);
        u.applyCompanionScaling();
        u.getSkills().onCombatStarted();u.getSkills().update();
        if (M.isMounted(u)!=(kind=="rider") || S.isLich(it)!=(kind!="guard") || !S.isChampionAI(u))
            throw "incorrect guardian state "+kind;
        return ready(u);
    }

"""


GUARDIAN_OPENING = """
        if (targets!=null)
        {
            T.revealArena(x+2,y-1,12);
            local ag=owner.getAIAgent(), b=ag.getBehavior(::Const.AI.Behavior.ID.BGP_Tactics);
            local enemies=ag.getKnownOpponents();enemies.clear();T.lightArena();
            foreach(e in targets)
            {
                T.ensureVisible(owner,e.getTile());
                enemies.push({Actor=::MSU.asWeakTableRef(e),Tile=e.getTile(),TTL=6});
            }
            local ctx=b.makeContext(owner), release=owner.getSkills().getSkillByID("actives.unleash_companion");
            local rule=::BGP.Autopilot.Actions[release.getID()];
            local best=null, value=0.0, choices=0;
            foreach(t in ::std.Tile.iterAdjacent(owner.getTile()))
            {
                if(!t.IsEmpty || !release.isUsableOn(t)) continue;
                ++choices;
                local sc=rule.Score(ctx,release,t);
                if(sc>value) {best=t;value=sc;}
            }
            if(best==null || !release.onUse(owner,best)) throw "guardian deployment failed "+kind+" candidates "+choices;
            local u=best.getEntity();
            quiet(u);u.m.IsControlledByPlayer=false;
            bench.Placement <- {X=best.SquareCoords.X-x,Y=best.SquareCoords.Y-y,Score=value};
            if (M.isMounted(u)!=(kind=="rider") || S.isLich(it)!=(kind!="guard") || !S.isChampionAI(u))
                throw "unexpected deployed guardian "+kind;
            return ready(u);
        }
"""


def opening_source(src):
    # Score all legal adjacent tiles, then call the same release implementation
    # that players use. Both sides start the next round with full AP.
    src = src.replace("local function guardian(kind,x,y)", "local function guardian(kind,x,y,targets=null)")
    src = src.replace('        local u=T.spawnUnit(::BGP.NecroPet.TypeDefs[it.getType()].Pet,pet,x,y);',
                      GUARDIAN_OPENING + '        local u=T.spawnUnit(::BGP.NecroPet.TypeDefs[it.getType()].Pet,pet,x,y);')
    src = src.replace('guardian(job.Stage, sx, sy + 3),', 'null,')
    marker = 'foreach(i,u in us) u.getFlags().set("BenchRole"' if 'foreach(i,u in us)' in src else 'us[3].getFlags().set("MeasuredPet",true);'
    src = src.replace(marker, 'us[3]=guardian(job.Stage,sx,sy+3,them);\n            ' + marker, 1)
    src = src.replace('stage=job.Stage,slotRides=', '''dropX=bench.Placement.X,dropY=bench.Placement.Y,dropScore=bench.Placement.Score,
                stage=job.Stage,slotRides=''')
    return src


def guardian_source(src, stage, lich_lance=False):
    """Use the origin's real starting coffin and its actual promotion and mount paths."""
    profiles = ["guard", "foot", "rider"] if stage == "all" else [stage]
    marker = "jobs.push({ Form = form, Seed = 37000 + 100 * i + sd });"
    if marker not in src:
        raise ValueError("Missing job queue")
    src = src.replace(marker, "foreach(stage in " + json.dumps(profiles) +
                      ") jobs.push({ Form = form, Stage = stage, Seed = 37000 + 100 * i + sd });")
    setup = GUARDIAN
    if lich_lance:
        # Mirror the weapon grant made by the Tomb King ritual, retaining the shield and backup spear.
        setup = setup.replace("            M.Coffins.writeData(it,d);", """            M.Coffins.writeData(it,d);
            S.setCoffinWeapons(it,"scripts/items/weapons/pale_heavy_lance",true,"scripts/items/weapons/fighting_spear");
            it.updateCompanion();
            S.petSet(it,"LichSteedClaimed",1);""")
    src = src.replace("    local function companion(", setup + "    local function companion(")
    src = src.replace('companion("skeleton_medium", job.Form.PetMount,', "guardian(job.Stage,")
    src = src.replace("M.Battle = M.newBattle();", "S.beginBattle(false); M.Battle = M.newBattle();")
    src = src.replace('c.eq(st.rides, 3, "three mounted allies");', '''c.eq(st.rides, job.Stage=="rider"?3:2, "expected mounts");
            c.ok(S.isChampionAI(us[3]) && S.isDeployed(S.mainPet(),us[3]),"deployed guardian");
            c.ok(us[3].getSkills().hasSkill("effects.pale_barrow_dread")==(job.Stage!="guard"),"promotion");
            c.ok(!us[3].getSkills().hasSkill("effects.bgp_bound_restraint"),"origin guardian is not wild");
            c.ok(us[3].getMainhandItem()!=null,"equipped primary weapon");''')
    if lich_lance:
        marker = 'c.ok(us[3].getMainhandItem()!=null,"equipped primary weapon");'
        if marker not in src:
            raise ValueError("Missing guardian loadout check")
        src = src.replace(marker, marker + '\n            c.ok(M.isLance(us[3].getMainhandItem()),"ritual lance equipped");')
    src = src.replace('foreach (k in [3, 4])', 'foreach (k in (job.Stage=="rider"?[3,4]:[4]))')
    src = src.replace('T.logPair("plan_a_" + job.Form.ID, stats);',
                      'T.logPair("plan_a_" + job.Stage + "_" + job.Form.ID, stats);')
    src = track_slot(src)
    src = src.replace('slotUses="-",', '''stage=job.Stage,slotRides=0,slotDismounted=0,slotCharges=0,slotRounds=0,
                slotGuard=0,slotOut=0,slotHPStart=us[3].getHitpoints(),slotAtk=us[3].getCurrentProperties().getMeleeSkill(),
                slotWeapon=us[3].getMainhandItem().getID(),mentorStart=us[2].getHitpoints(),
                slotUses="-",''')
    src = src.replace('++s.slotActions;', '''++s.slotActions;
                        if (id==M.ChargeID) ++s.slotCharges;
                        if (M.isMounted(actor)) ++s.slotRides;
                        else if (s.stage=="rider") ++s.slotDismounted;''')
    src = src.replace('if (!(field in bench.Score)) bench.Score[field] <- "";', '''if (!(field in bench.Score)) bench.Score[field] <- "";
            if (field=="trace_pet" && bench.Score.slotRounds<::Time.getRound())
            {
                bench.Score.slotRounds=::Time.getRound();
                if (T.isOnField(bench.Mentor))
                {
                    local gap=t.getDistanceTo(bench.Mentor.getTile());
                    if (gap<=3) ++bench.Score.slotGuard;
                    if (gap>5) ++bench.Score.slotOut;
                }
            }''')
    src = src.replace('a.getMoraleState()+"."+name+', 'a.getMoraleState()+(M.isMounted(a)?".r.":".w.")+name+')
    return src


def pet_source(src, kind, mounted=False):
    """Replace only slot four. Keep the two wings and five enemies intact."""
    mount = '"bone_warhorse"' if mounted else 'null'
    src = src.replace('companion("skeleton_medium", job.Form.PetMount,',
                      f'companion("{kind}", {mount},')
    src = src.replace('        local data = M.Coffins.readData(it);', '''        if (mid != null)
        {
            local data = M.Coffins.readData(it);''')
    for assignment in ["data.Mode", "data.Rides", "data.SelfRec"]:
        src = src.replace("        " + assignment, "            " + assignment)
    src = src.replace('        M.Coffins.writeData(it, data);', '            M.Coffins.writeData(it, data);\n        }')
    src = src.replace('        if (!M.isMounted(u))\n            throw "coffin attach failed',
                      '        if (mid==null) return ready(u);\n        if (!M.isMounted(u))\n            throw "coffin attach failed')
    if not mounted:
        src = src.replace('c.eq(st.rides, 3, "three mounted allies");',
                          'c.eq(st.rides, 2, "one foot companion");')
        src = src.replace('foreach (k in [3, 4])', 'foreach (k in [4])')
    return track_slot(src)


def track_slot(src):
    """Record actual uses, damage and survivability on the tested actor."""
    src = src.replace('local st = status(us)', '''us[3].getFlags().set("MeasuredPet",true);
            local st = status(us)''')
    src = src.replace('            if (ourTarget) bench.Score.taken += loss;',
                      '''            if (ourTarget && this.getFlags().has("MeasuredPet")) bench.Score.slotTaken+=loss;
            if (!ourTarget && _attacker!=null && !::MSU.isNull(_attacker) && _attacker.getFlags().has("MeasuredPet"))
                bench.Score.slotDealt+=loss;
            if (ourTarget) bench.Score.taken += loss;''')
    src = src.replace('                    ++s.actions;', '''                    ++s.actions;
                    if (T.isOnField(actor) && actor.getFlags().has("MeasuredPet"))
                    {
                        s.slotUses+=::Time.getRound()+"."+id.slice(8)+"."+before+"."+actor.getActionPoints()+",";
                        ++s.slotActions;
                        if (id=="actives.darkflight") ++s.slotFlights;
                        if (this.isAttack() && id!="actives.darkflight") ++s.slotStrikes;
                    }''')
    src = src.replace('seed = job.Seed, lateActions = 0,', '''slotUses="-",slotDealt=0,slotTaken=0,slotActions=0,slotFlights=0,slotStrikes=0,
                slotClass=us[3].ClassName,slotHPMax=us[3].getHitpointsMax(),slotAP=us[3].getActionPointsMax(),
                seed = job.Seed, lateActions = 0,''')
    return src.replace("stats.hp <- p.hp;", """stats.hp <- p.hp;
                stats.slotHP <- T.isOnField(us[3])?us[3].getHitpoints():0;""")


def infantry_source(src):
    src = src.replace('Scenario = "scenario.pale_sovereign"', 'Scenario = "scenario.early_access"')
    src = src.replace("    local function brother(", INFANTRY + "    local function brother(")
    i = src.index("            local us = [")
    j = src.index("            foreach (j, foe", i)
    src = src[:i] + """            local us=[], them=[];
            foreach(i,role in ["guard","axe","net","hammer","bow","reach","crossbow"])
                us.push(soldier(role,sx-i/4,sy+1+i%4));
""" + src[j:]
    i = src.index("            foreach (j, foe")
    j = src.index("            // A shaman may take", i)
    src = src[:i] + """            foreach(j,foe in job.Form.Foes)
            {
                if ("Rides" in job.Form) them.push(fieldUnit(foe,enemy,sx+6+j/4,sy+1+j%4));
                else them.push(opponent(foe,sx+6+j/4,sy+1+j%4));
            }
            local extra=job.Form.ID=="crimson"?["orc_berserker","orc_warrior"]:
                (job.Form.ID=="tundra"?["humans/barbarian_marauder","humans/barbarian_champion"]:
                ["bandit_raider","bandit_marksman"]);
            foreach (j,k in extra) them.push(fieldUnit(k,enemy,sx+7,sy+2+j));
            local st=status(us), opp=status(them);
            c.eq(st.alive,7,"seven living mercenaries");
            c.eq(st.rides,0,"ordinary foot company");
            c.eq(opp.alive,7,"seven enemies");
            foreach (u in us)
            {
                c.ok(!u.getFlags().has("undead") && AI.isUnderAutopilot(u),"living mercenary under local control");
                c.ok(u.getMainhandItem()!=null,"equipped");
            }
            foreach (u in them) c.ok(!AI.isPlayerAlliedFaction(u),"hostile controller");

""" + src[j:]
    return src


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--cases", nargs="+")
    p.add_argument("--arrival", action="store_true", help="Evaluate the real coffin release and the selected starting tile")
    p.add_argument("--lich-lance", action="store_true", help="Use the ritual heavy lance and pocket spear with --guardian rider")
    p.add_argument("--guardian", choices=["guard", "foot", "rider", "all"], help="Mentor's actual Barrow Guard or Lich King")
    p.add_argument("--pet", choices=["rf_vampire_lord", "vampire", "orc_shaman", "goblin_shaman",
                                       "skeleton_priest", "zombie_knight", "rf_zombie_orc_warlord", "skeleton_heavy"])
    p.add_argument("--mounted", action="store_true", help="Put the selected companion on a bone warhorse")
    p.add_argument("--infantry", action="store_true", help="Seven ordinary living mercenaries in a separate origin")
    p.add_argument("--mentor", choices=["scourge", "champion"], help="Use a level 11 Mentor in place of the archer")
    p.add_argument("--player", action="store_true", help="Run the five Plan A formations")
    p.add_argument("--seeds", type=int, choices=range(1, 11), default=2)
    p.add_argument("--stand", action="store_true", help="Suppress voluntary retreat on both sides of a peer battle, preserving morale breaks")
    p.add_argument("--first", type=int, default=1, help="First seed in the formation's sequence")
    p.add_argument("--side", choices=["original", "swapped", "both"], default="original")
    p.add_argument("--control", choices=["reference", "new", "paired"], help="Compare either team against a common opponent")
    p.add_argument("--trace", action="store_true", help="Record leading behavior, position, AP and nearest enemy")
    p.add_argument("--label", required=True)
    args = p.parse_args()
    allowed = (*PLAYER, "giants", *CASTER_CASES) if args.player else BATTLES
    args.cases = args.cases or list(PLAYER if args.player else BATTLES)
    if any(k not in allowed for k in args.cases):
        p.error("Available cases: " + ", ".join(allowed))
    if args.first < 1 or args.first + args.seeds > 100:
        p.error("Seeds must stay within one formation")
    if args.player and (args.side != "original" or args.control or args.stand):
        p.error("Player factions are fixed")
    if args.infantry and (not args.player or args.mentor):
        p.error("Use --infantry with --player and without --mentor")
    if args.lich_lance and args.guardian != "rider":
        p.error("--lich-lance requires --guardian rider")
    if args.arrival and not args.guardian:
        p.error("--arrival requires --guardian")
    if args.guardian:
        if not args.player or args.infantry or args.pet or any(k in CASTER_CASES for k in args.cases):
            p.error("Use --guardian with a regular --player formation")
        args.mentor = args.mentor or "champion"
    if args.pet and (not args.player or args.infantry):
        p.error("Select --pet in a --player formation with coffins")
    if args.mounted and not args.pet:
        p.error("Use --mounted with --pet")
    if args.mentor and not args.player:
        p.error("Use --mentor with --player")
    if not re.fullmatch("[A-Za-z0-9_-]+", args.label):
        p.error("Invalid label")
    OUT.mkdir(parents=True, exist_ok=True)
    with deploy.candidate_guard(), tempfile.TemporaryDirectory(dir=OUT) as temp:
        suite.use_game(deploy.candidate.GAME, ROOT / "tools/cavalry_tests")
        manifest = deploy.read_json(deploy.MANIFEST)
        desired = deploy.desired_files(manifest, ROOT.parent / manifest["snapshot"], "modular", None)
        packages = {name: digest for name, (_, digest) in desired.items()}
        if suite.package_hashes() != packages:
            raise ValueError("Not the current candidate")
        group = "g190" if args.player else "g186"
        path = Path(temp) / (group + ".nut")
        code = (player_source(args.cases, args.seeds, args.trace, args.mentor) if args.player else
                source(args.cases, args.seeds, args.side, args.control, args.trace))
        if args.infantry:
            code = infantry_source(code)
        if args.guardian:
            code = guardian_source(code, args.guardian, args.lich_lance)
            if args.arrival:
                code = opening_source(code)
        if args.pet:
            code = pet_source(code, args.pet, args.mounted)
        if args.stand:
            key = "        return ready(a);"
            if code.count(key) != 1:
                raise ValueError("Missing unique field unit setup")
            code = code.replace(key, """        local agent=a.getAIAgent();
        if (agent!=null && agent.getBehavior(::Const.AI.Behavior.ID.Retreat)!=null)
        {
            agent.removeBehavior(::Const.AI.Behavior.ID.Retreat);
            agent.finalizeBehaviors();
        }
        return ready(a);""")
        if args.first != 1:
            marker = "37000 + 100 * i + sd" if args.player else "48000+form.Offset+sd"
            if marker not in code:
                raise ValueError("Seed expression missing")
            code = code.replace(marker, marker + "+" + str(args.first - 1))
        path.write_text(code, encoding="utf8")
        total = len(args.cases) * args.seeds * (2 if args.side == "both" else 1)
        if args.guardian == "all":
            total *= 3
        suite.GROUPS[group] = {"file": str(path), "title": "Plan A live battles" if args.player else "Fixed-cost reference battles"}
        if args.control == "paired":
            total *= 2
        result = suite.run_live_once(group, 180 + 125 * total, 180)
        if suite.package_hashes() != packages:
            raise RuntimeError("Candidate package drift")
        rows = result.get("pairs", [])
        formations = args.cases if args.player else {k: BATTLES[k] for k in args.cases}
        result.update(packages=packages, side=args.side, control=args.control, formations=formations,
                      first=args.first, seeds=args.seeds, stand=args.stand, mentor=args.mentor, infantry=args.infantry,
                      pet=args.pet, mounted=args.mounted, guardian=args.guardian, arrival=args.arrival, lich_lance=args.lich_lance)
        if args.control:
            result["opponents"] = {k: common_opponent(BATTLES[k][0]) for k in args.cases}
        if args.control == "paired":
            roles, active = {}, {}
            for r in rows:
                _, side, kind = r["scenario"].split("_", 2)
                key = (kind, r["seed"], r["flipped"])
                roles.setdefault(key, {})[side] = (r["initialKey"], r["hpMax"], r["armorMax"])
                active.setdefault(key, {})[side] = r["teamKey"]
            # Some active abilities depend on the presence of a mounted opponent.
            # Keep this separate from the equipment and attribute roll before combat.
            result["different_active"] = [key for key, row in active.items()
                                          if row.get("reference") != row.get("new")]
            result["unmatched"] = [key for key, row in roles.items()
                                   if not row.get("reference") or row["reference"] != row.get("new")]
            if result["unmatched"]:
                print("Different opponent roll", result["unmatched"])
                result["rc"] = 1
        (OUT / (args.label + ".json")).write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding="utf8")
        return result["rc"] or int(len(rows) != total)


if __name__ == "__main__":
    sys.exit(main())
