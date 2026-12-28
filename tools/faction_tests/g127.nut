local mod=::Hooks.register("z_tmp_cavalry_test_g127","1.0.0","Reinforced companies and field density");
mod.hook("scripts/states/world_state",function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu",">mod_reforged",">mod_pale_sovereign",">mod_conquest",">mod_stronghold"],function()
{
    ::include("cavalry_tests/common");
    local T=::CavTest, S=::PaleSovereign, F=S.FH, D=S.Difficulty;
    T.registerGroup(mod,"g127",{
        Title="Reinforced companies and field density", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local d0=F.D.Day;
            T.caseRun(1270,"test_1270_day100_budgets",function(c)
            {
                c.eq(F.fieldTarget(49),0,"no early supplements");
                c.eq(F.fieldTarget(100),126,"day 100 population");
                foreach (category in ["camp","contract","roamer"]) foreach (value in [180,300,450,600,800,950,1200])
                {
                    local old=value*(category=="contract"?1.225:1.30);
                    old=::Math.maxf(value,::Math.minf(category=="camp"?1500:1100,old<=900?old:900+0.4*(old-900)));
                    local grown=D.applySoftCap(value,value*D.getExtraMult(category,100),category,100);
                    c.ok(grown.Effective>=value && grown.Effective<=grown.Raw+0.01,"bounded "+category+" "+value);
                    if (value<=600) c.approx(grown.Effective/old,category=="contract"?1.7125/1.225:1.50,0.001,"anchor "+category+" "+value);
                    local prior=value*(category=="contract"?1.9075:2.21);
                    prior=::Math.maxf(value,::Math.minf(category=="camp"?2250:1650,prior<=1350?prior:1350+0.4*(prior-1350)));
                    c.ok(grown.Effective>=prior*0.80 && grown.Effective<=prior*0.901,"10 to 20 percent below first candidate "+category+" "+value);
                    T.logPair("power_curve",{family=category,raw=value,before=old,after=grown.Effective,overflow=grown.Overflow});
                }
                foreach (kind in ["north","south","court","holy"])
                {
                    local h=F.hubs(kind)[0];
                    foreach (day in [49,65,100,125,150,200,350])
                    foreach (role in ["patrol","raid","expedition"])
                    {
                        F.D.Day=day;
                        local limits=F.period(day)[F.missionClass(role)], n=0, sum=0.0, power=0.0, total=0, oldCount=0;
                        if (limits[0]<=0) continue;
                        for (local slots=limits[0];slots<=limits[1];++slots)
                        {
                            local q=F.template(h,role,slots,0);
                            if (q==null) continue;
                            local start=q.Power, mounted=q.Riders;
                            ++n;
                            sum+=q.Raw;
                            oldCount+=slots;
                            F.reinforceLine(h,role,q);
                            power+=q.Power;
                            total+=q.Count;
                            c.ok(q.Power+0.01>=start && q.Power<=q.Budget+0.01,"within budget");
                            c.ok(q.Count==q.Members.len() && q.Riders==mounted && F.quote(h,q.Cost),"paid and no new mounts");
                            if (day==49) c.eq(q.Count,slots,"early exemption");
                            local verify=F.listCost(q.Members,h);
                            foreach (pool,v in verify) c.eq(q.Cost[pool],v,"pool "+pool);
                            if (day==100 && slots==limits[0])
                            {
                                local roster="";
                                foreach (u in q.Members) roster+=u.Role+",";
                                T.logPair("power_roster",{kind=kind,mission=role,before=start,after=q.Power,units=roster});
                            }
                        }
                        if (n>0) T.logPair("power_line",{kind=kind,day=day,mission=role,count=n,before=sum,after=power,ratio=power/sum,oldSize=oldCount,size=total});
                        if (day==100 && role=="patrol") c.ok(n>0 && power>=sum && power<=sum*S.Difficulty.getExtraMult("party",day)+0.1,"single scaled formation budget "+kind);
                    }
                }
                F.D.Day=d0;
            });
            T.caseRun(1271,"test_1271_extra_real_patrols",function(c)
            {
                local get=::World.getTime;
                ::World.getTime=function()
                {
                    local t=get.call(::World), copy={};
                    foreach (k in ["Days","Hours","Minutes","Seconds","TimeOfDay","IsDaytime","Time","SecondsPerDay","SecondsPerHour"])
                        try { copy[k] <- t[k]; } catch (ignored) {}
                    copy.Days <- 100;
                    return copy;
                };
                F.D.Day=100;
                foreach(def in F.Outriders)
                {
                    local list="";
                    foreach (key in def[1]) if (key in ::Const.World.Spawn) list+=key+",";
                    T.logPair("field_source",{fac=def[0],lists=list!=""?list:"none",brush=::doesBrushExist(def[3])?1:0});
                }
                local created=0,seen={};
                for (local tick=0;tick<39;++tick) F.fieldWatch(100+tick/4,(tick%4)*6+2);
                foreach (fac in ::World.FactionManager.getFactions())
                {
                    if (fac==null || ::MSU.isNull(fac)) continue;
                    local made=0;
                    foreach (p in fac.getUnits())
                    {
                        if (p==null || ::MSU.isNull(p) || !p.isAlive() || !p.isParty() || p.getID() in seen) continue;
                        seen[p.getID()] <- true;
                        if (!p.getFlags().has("FH_FieldHome")) continue;
                        ++created;
                        ++made;
                        c.ok(!p.getTile().HasRoad && p.getTile().getDistanceTo(world.getPlayer().getTile())>=16,"safe radius");
                        c.ok(p.getTroops().len()>0 && p.getController().getOrders().len()>0,"real group");
                    }
                    if (made) T.logPair("field_faction",{kind=fac.getType(),made=made});
                }
                T.logPair("field_count",{added=created,active=seen.len()});
                c.ok(created>=42 && created<=92 && seen.len()<=126,"bounded supplements");
                F.D.Day=d0;
                ::World.getTime=get;
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
