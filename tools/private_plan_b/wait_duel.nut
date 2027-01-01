            // Real turn bar, deliberately small roster. Change only the
            // initiative, distance, weapon or ally specified by the fixture.
            local probe = "DUEL_CASE";
            local us = [], them = [];
            local linkCase = probe == "fangs" || probe == "no_fangs";
            local pinned = probe == "pinned", pair = probe == "pair" || probe == "shred" || probe == "surround" || linkCase;
            local adjacent = probe == "contact" || pinned || pair || probe == "riposte" || probe.find("order_rip") == 0;
            local lead = soldier(pinned ? "bow" : (pair ? "guard" : "axe"), sx, sy + 2);
            us.push(lead);
            local foe = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", enemy, sx+(adjacent?1:4), sy+2);
            quiet(foe);
            T.equipLoadout(foe, "scripts/items/weapons/" + (probe == "riposte" ? "arming_sword" : "greatsword"),
                null, "scripts/items/armor/coat_of_scales", "scripts/items/helmets/full_helm");
            foe.getBaseProperties().Hitpoints = 155;
            foe.getBaseProperties().ActionPoints = 9;
            foe.getBaseProperties().Stamina = 170;
            foe.getSkills().onCombatStarted();
            them.push(ready(foe));
            if (linkCase) {
                local leader = soldier("guard",sx-2,sy+5);
                us.push(leader);
                if (!lead.getSkills().hasSkill("trait.craven")) lead.getSkills().add(::new("scripts/skills/traits/craven_trait"));
                if (probe == "fangs") T.givePerk(leader,"scripts/skills/perks/perk_bgp_flaws_to_fangs");
                lead.getFlags().set("TestFangs",true);
            } else if (pair) us.push(soldier("hammer",sx+(probe == "shred" ? 1 : 0),sy+(probe == "surround" ? 5 : 3)));
            if (probe == "riposte") foe.getSkills().add(::new("scripts/skills/effects/riposte_effect"));
            local function speed(u, expected) {
                u.getBaseProperties().Initiative += expected - u.getInitiative();
                u.getSkills().update();
            }
            speed(foe,80);
            speed(lead,probe == "slow" ? 89 : 185);
            if (probe.find("order_") == 0) {
                local waited = probe.find("order_wait") == 0;
                bench.Order <- {
                    Us=lead, Them=foe, Started={}, Seen={}, Waited=waited, Applied=false,
                    Base=waited ? (probe == "order_wait80" ? 80 : 90) : 100,
                    Fat=waited ? 10 : 25, Foe=waited ? 55 : (probe == "order_rip80" ? 80 : 70)
                };
            }
            if (pair) speed(us[1],120);
            if (probe == "shred" || probe == "surround" || linkCase) {
                speed(foe,220);
                lead.getBaseProperties().MeleeSkill = 65;
                lead.getSkills().update();
            }
            if (probe == "stagger") lead.getFlags().set("TestStaggerAfterWait",true);
            if (probe == "extra") {
                lead.getBaseProperties().InitiativeForTurnOrderAdditional += 40;
                lead.getSkills().update();
            }
            if (probe == "relentless") {
                T.givePerk(lead,"scripts/skills/perks/perk_relentless");
                speed(lead,105);
            }
            T.ensureVisible(lead,foe.getTile());
            T.lightArena();
            c.eq(lead.getTile().getDistanceTo(foe.getTile()),adjacent?1:4,"duel distance");
            c.eq(lead.getTurnOrderInitiative() > foe.getTurnOrderInitiative(),
                probe != "shred" && probe != "surround" && !linkCase,"ordered fixture");
            if (pinned && job.Mode == 2 && PF.Rollout.ServerOnline && "privateBoundSidearm" in PF) {
                local sword = null;
                foreach (item in lead.getItems().getAllItemsAtSlot(::Const.ItemSlot.Bag))
                    if (item != null && item != -1 && item.getID() == "weapon.arming_sword") sword = item;
                c.ok(sword != null,"sidearm carried");
                local cmd = { Kind="qh_swap", DestX=-8, ActorID=lead.getID(), Round=::Time.getRound(),
                    SkillID="bag:melee/"+sword.getInstanceID() };
                c.ok(PF.privateBoundSidearm(lead,cmd,sword),"matching free sidearm");
                cmd.SkillID += "0";
                c.ok(!PF.privateBoundSidearm(lead,cmd,sword),"wrong sidearm identity vetoed");
            }
            local st=status(us), opp=status(them);
            c.eq(st.alive,pair?2:1,"expected live company");
            c.eq(opp.alive,1,"expected live foe");
