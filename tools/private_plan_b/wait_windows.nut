            // Controlled opening positions. Limit AP only on the first
            // activation specified below. Leave all AI choices untouched.
            local probe = "DUEL_CASE", us = [], them = [];
            local reach = probe == "reach_done" || probe == "reach_live";
            local early = probe != "reach_live";
            local x = sx + sx % 2, y = sy + 2;
            local lead = soldier(reach ? "reach" : "guard",x,y);
            us.push(lead);
            if (reach) {
                us.push(soldier("net",x+1,y-2));
                us.push(soldier("guard",x+1,y));
                us.push(soldier("guard",x+1,y+1));
            } else {
                if (probe == "wind_last") T.givePerk(lead,"scripts/skills/perks/perk_rf_second_wind");
                lead.getFlags().set("WaitBenchLast",true);
                c.eq(lead.getSkills().hasSkill("perk.rf_second_wind"),probe == "wind_last","Second Wind control");
            }
            local foe = T.spawnUnit("scripts/entity/tactical/humans/noble_footman",enemy,x+(reach ? 4 : 1),y);
            quiet(foe);
            T.equipLoadout(foe,"scripts/items/weapons/greatsword",null,
                "scripts/items/armor/coat_of_scales","scripts/items/helmets/full_helm");
            foe.getBaseProperties().Hitpoints = 155;
            foe.getBaseProperties().ActionPoints = 9;
            foe.getBaseProperties().Stamina = 170;
            foe.getSkills().onCombatStarted();
            them.push(ready(foe));
            local function speed(u,v) {
                u.getBaseProperties().Initiative += v - u.getInitiative();
                u.getSkills().update();
            }
            speed(lead,185);
            speed(foe,early ? 225 : 80);
            if (early) foe.getFlags().set("WaitBenchDone",true);
            // A lone human can leave the map before a four-man line closes.
            // Keep the formation balanced without changing the lead matchup.
            if (reach) {
                for (local j=0; j<3; ++j) {
                    local reserve = T.spawnUnit("scripts/entity/tactical/humans/noble_footman",enemy,x+6,y-1+j);
                    quiet(reserve);
                    T.equipLoadout(reserve,"scripts/items/weapons/arming_sword",null,
                        "scripts/items/armor/mail_hauberk","scripts/items/helmets/nasal_helmet_with_mail");
                    reserve.getBaseProperties().Hitpoints = 95;
                    reserve.getBaseProperties().ActionPoints = 9;
                    reserve.getBaseProperties().Stamina = 155;
                    reserve.getSkills().onCombatStarted();
                    them.push(ready(reserve));
                    speed(reserve,65+j);
                    T.ensureVisible(lead,reserve.getTile());
                }
            }
            for (local n = 1; n < us.len(); ++n) speed(us[n],40+n*6);
            T.ensureVisible(lead,foe.getTile());
            T.lightArena();
            c.eq(lead.getTile().getDistanceTo(foe.getTile()),reach ? 4 : 1,"controlled opening distance");
            c.eq(foe.getTurnOrderInitiative() > lead.getTurnOrderInitiative(),early,"controlled opening order");
            if (reach) {
                c.ok(us[1].getSkills().hasSkill("actives.spearwall"),"pending wall");
                local hit = lead.getSkills().getSkillByID("actives.strike");
                c.ok(hit != null && hit.getMaxRange()==2 && hit.getActionPointCost()==5,"two tiles plus strike");
            }
            local st=status(us), opp=status(them);
            c.eq(st.alive,reach ? 4 : 1,"expected company");
            c.eq(opp.alive,reach ? 4 : 1,"expected foe count");
