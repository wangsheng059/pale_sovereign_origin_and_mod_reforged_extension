local mod=::Hooks.register("z_tmp_cavalry_test_g129","1.0.0","Field army composition by origin and day");
mod.hook("scripts/states/world_state",function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu",">mod_reforged",">mod_pale_sovereign",">mod_conquest",">mod_stronghold"],function()
{
    ::include("cavalry_tests/common");
    local T=::CavTest, S=::PaleSovereign, F=S.FH, D=S.Difficulty;
    T.registerGroup(mod,"g129",{
        Title="Field army composition by origin and day", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            T.caseRun(1290,"test_1290_field_rosters",function(c)
            {
                local seed=F.D.Serial,dawn=F.D.Day;
                foreach (house in ["north","south","court","holy"])
                {
                    local h=F.hubs(house)[0], load=clone h.Balance;
                    if (house=="north")
                    {
                        c.eq(h.Roster.filter(@(_,u) u.Role=="scout").len(),0,"no scouts among castle defenders");
                        c.eq(h.Roster.filter(@(_,u) u.Role=="pegasus" && u.Facility==0).len(),5,"fixed tower seats");
                        c.eq(h.Roster.filter(@(_,u) u.Role=="gryphon" && u.Champion).len(),1,"fixed royal champion");
                        c.ok([F.LineID.Gate,F.LineID.Wing,F.LineID.Outpost].find(h.DefenseLine)!=null,"persistent defense");
                    }
                    foreach (d in [100,125,150,151,201])
                    foreach (kind in ["patrol","raid","expedition"])
                    {
                        if (kind=="expedition" && d==100) continue;
                        F.D.Day=d;
                        local cls=F.missionClass(kind), band=F.period(d)[cls], highest=F.tier(h,d,cls>=3);
                        local stats={day=d,home=house,mission=kind,eligible=0,trials=24,people=0,ground=0,air=0,withAir=0,knight=0,scout=0,
                            royal=0,gold=0,bats=0,hunters=0,champ=0,maxAir=0};
                        for(local sample=0;sample<stats.trials;++sample)
                        {
                            local q=null;
                            for (local n=band[0]+sample%(band[1]-band[0]+1); n>=band[0] && q==null;--n)
                                for (local tier=highest;tier>=0 && q==null;--tier) q=F.template(h,kind,n,tier);
                            if (q==null) continue;
                            F.reinforceLine(h,kind,q);
                            ++stats.eligible;
                            stats.people+=q.Count;
                            stats.air+=q.Air;
                            stats.ground+=q.Ground;
                            stats.maxAir=::Math.max(stats.maxAir,q.Air);
                            if (q.Air) ++stats.withAir;
                            foreach (u in q.Members)
                            {
                                if (u.Champion) ++stats.champ;
                                if (u.Mount=="pegasus") ++stats.scout;
                                if (u.Mount=="royal_pegasus") ++stats.knight;
                                if (u.Mount=="royal_gryphon") ++stats.royal;
                                if (u.Mount=="golden_eagle") ++stats.gold;
                                if (u.Mount=="sky_hunter_bat") ++stats.hunters;
                                if (u.Mount=="cave_bat") ++stats.bats;
                            }
                            c.ok(F.quote(h,q.Cost) && q.Count==q.Members.len(),"real inventory "+house+" "+d);
                        }
                        if (kind=="patrol" && (house=="north" || house=="south"))
                        {
                            c.eq(stats.eligible,stats.trials,"late patrols use available stores");
                            c.ok(stats.withAir>0,"air slot available");
                        }
                        T.logPair("companies",stats);
                    }
                    foreach (key,n in load) c.eq(h.Balance[key],n,"quotes leave stock unchanged");
                }
                F.D.Serial=seed;
                F.D.Day=dawn;
            });
            T.caseRun(1291,"test_1291_same_curve_every_origin",function(c)
            {
                local dawn=F.D.Day, real=S.isActive, name=function(q)
                {
                    if (q==null) return "none";
                    local n={}, keys=[], text=q.Members.len()+" "+q.Budget.tointeger();
                    foreach (u in q.Members)
                    {
                        local k=u.Role+"/"+u.Mount;
                        if (k in n) n[k]+=1;
                        else { n[k] <- 1;keys.push(k); }
                    }
                    keys.sort();
                    foreach (k in keys) text+=" "+k+"="+n[k];
                    return text;
                };
                foreach (house in ["north","south","court","holy"])
                {
                    local h=F.hubs(house)[0], load=clone h.Balance, formed=0;
                    foreach (pool,n in h.Balance) h.Balance[pool]=h.Cap[pool];
                    foreach (d in [120,160]) foreach (line in [0,1,2,3]) for (local s=1;s<=4;++s)
                    {
                        F.D.Day=d;
                        local choice={Index=line,Seed=s*97}, mine=name(F.template(h,"expedition",34,0,100,choice));
                        S.isActive=@() false;
                        local q=null, err=null;
                        try { q=F.template(h,"expedition",34,0,100,choice); } catch (e) { err=e; }
                        S.isActive=real;
                        if (err!=null) throw err;
                        c.eq(name(q),mine,"same army in every origin "+house+" "+d+" line "+line);
                        if (line==2 && q!=null && "Line" in q && q.Line==2) ++formed;
                        if (s==1 && d==120) T.logPair("origin_line",{home=house,line=line,got=q!=null && "Line" in q?q.Line:-1,army=name(q)});
                    }
                    c.ok(formed>0,"elite line forms outside the origin "+house);
                    foreach (pool,n in load) h.Balance[pool]=n;
                }
                F.D.Day=dawn;
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
