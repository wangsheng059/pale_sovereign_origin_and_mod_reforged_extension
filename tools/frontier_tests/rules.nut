// Boundary cases independent of the engine's actors, navigation and serialization.
local checks=0;
local function requireThat(ok,label)
{
    ++checks;
    if (!ok) throw "Failed: "+label;
}
local function sum(xs)
{
    local n=0;
    foreach(x in xs) n+=x;
    return n;
}
local function residual(id,col,amount=100)
{
    local s=E.finalize(E.newSheet(id,E.innate(id)));
    return E.round(amount*(100-E.percent(s,col))*0.01);
}
foreach(pair in [["wild_giant_spider",2,125],["pale_barrow_crows",2,130],["schrat",2,135],["rf_draugr_thrall",2,120],
    ["lindwurm",5,50],["unhold_frost",3,55],["goblin_shaman",4,75],["lindwurm",1,95],["unhold_frost",1,100],
    ["goblin_shaman",1,80],["fh_ascended_emperor",2,115],["skeleton_boss",0,90],["fh_ascended_emperor",0,70]])
    requireThat(residual(pair[0],pair[1])==pair[2],pair[0]+" "+pair[1]);
requireThat(E.PermanentGhosts.len()==8 && E.MountRows.len()==70 && E.Riders.len()==223,"coverage");
local caps=0;
foreach(k,v in E.Innate)
{
    local s=E.newSheet(k,E.innate(k));
    requireThat(v.len()==8 && s.Key==k,"identity "+k);
    foreach(i,n in v) requireThat(n>=-50 && n<=60 && typeof n=="integer","bounded innate "+k);
    if (E.PermanentGhosts.find(k)!=null)
    {
        ++caps;
        requireThat(v[0]==50 && s.Cap==60,"ghost cap "+k);
        E.add(s,"test",0,5);
        requireThat(E.finalize(s).Values[0]==55,"ghost bonus "+k);
        E.add(s,"plate",0,10);
        requireThat(E.finalize(s).Values[0]==60,"ghost clamped "+k);
        s.Break=8;
        requireThat(E.percent(E.finalize(s),0,8)==44,"fracture and pierce "+k);
    }
    else requireThat(s.Cap==(E.ScarBodies.find(k)!=null?40:50),"no cap spill "+k);
    local baseValue=v[1];
    E.add(s,"magic",1,15);
    foreach(i,n in v) if (i>1) requireThat(s.Raw[i]==n+15,"magic counted once "+k);
    requireThat(E.Innate[k][1]==baseValue,"immutable table");
}
requireThat(caps==8,"ghost aliases");
foreach(k,v in E.MountRows) requireThat(v.len()==8 && v[0]==0,"mount physical "+k);
foreach(k,r in E.Riders) requireThat(r in E.Innate,"rider innate "+k);
requireThat(E.physical(47.5,15)==40,"single round");
requireThat(E.fracture(29,false)==0 && E.fracture(30,false)==8 && E.fracture(19,true)==0 && E.fracture(20,true)==12,"fracture");
foreach(armor in [0,1,17,25,26,50,73,100,300]) foreach(pct in [0,20,25,30,35,75,85,100])
{
    local d=E.distribute(100,armor,pct,pct==100);
    requireThat(d.Wear==::Math.min(armor,pct),"wear");
    requireThat(d.HP==(pct==100?0:100-d.Wear),"overflow");
}
foreach(k in ["elite","champion","caster"])
{
    local a=[0,0,0];
    for (local i=1;i<=100;++i) ++a[E.enemyPerks(k,i)];
    requireThat(a[2]==(k=="elite"?0:k=="champion"?15:20),"two perks "+k);
    requireThat(a[1]==(k=="elite"?15:k=="champion"?20:30),"one perk "+k);
}
foreach(shop in [false,true])
{
    local a=[0,0,0,0,0], expect=shop?[800,150,35,10,5]:[760,170,45,15,10];
    for(local i=1;i<=1000;++i) ++a[B.quality(shop,i)];
    foreach(i,n in expect) requireThat(n==a[i],"quality "+i);
}
local count=0;
local function checkLine(row)
{
    local total=0;
    for(local i=2;i<row.len();i+=2) total+=row[i];
    requireThat(total==100,"share "+row[0]);
    for(local n=1;n<=57;++n) requireThat(F.seats(row,n).len()==n,"seat count "+row[0]);
    ++count;
}
foreach(k,sets in F.Lines)
    foreach(kind,rows in sets)
        foreach(i,row in rows) checkLine(row);
foreach(k,rows in F.FrontierLines) foreach(row in rows) checkLine(row);
for(local n=1;n<=57;++n)
{
    local a=F.tribalSplit(n);
    requireThat(sum(a)==n,"coalition size "+n);
    foreach(i,v in [40,35,25]) requireThat(abs(a[i]*100-v*n)<100,"allocation "+n);
}
foreach(i,v in [30,31,60,61,100,101,150,151,200,201])
{
    requireThat(F.lineEra(v)==(i+1)/2,"day "+v);
    requireThat(sum(F.LineWeights[F.lineEra(v)])==100,"weight "+v);
    foreach(k,limit in F.WeakLimit)
    {
        local plain=F.weakMaximum(k,100,v),elite=F.weakMaximum(k,100,v,true);
        requireThat(plain==limit[F.lineEra(v)] && elite<=plain,"weak budget "+k);
        if (v>150) requireThat(elite==0,"elite cleanup");
    }
    foreach(enabled in [false,true])
    {
        local u=F.overseerSlots(v,400,enabled);
        requireThat(sum(u)==12 && u[0]==(v<=100?5:v<=150?1:0),"C2 "+v);
        requireThat(u[3]+u[4]==(enabled && v>=50?4:0),"air "+v);
    }
}
foreach(slots in [14,15,29,30])
{
    local top=0;
    for(local j=0;j<300;++j)
    {
        local n=F.shamanSlots(slots,60,250,true,j);
        top=::Math.max(n,top);
        requireThat(F.shamanSlots(slots,44,300,true,j)==0 && F.shamanSlots(slots,80,249,true,j)==0 &&
            F.shamanSlots(slots,80,280,false,j)==0,"shaman guards");
    }
    requireThat(top==(slots<15?0:slots<30?1:2),"shaman cap "+slots);
}
foreach(i,v in [60,100,125,140,150,150,150]) requireThat(F.slotCapacity(i+1)==v,"capital "+i);
foreach(d in [0,19,20,39,40,59,60,79,80,99,100])
    if (d>0) requireThat((F.tribeMood(d)!=F.tribeMood(d-1))==(d%20==0),"tribal mood "+d);
requireThat(F.decayScore(100,10,31).Score==94 && F.decayScore(100,10,31).Since==30,"inactivity");
requireThat(F.pushDistance(5,false,false,false,false)==3 && F.pushDistance(7,false,false,false,false)==1 &&
    F.pushDistance(9,false,false,false,false)==0 && F.pushDistance(3,true,false,false,false)==1,"push sizes");
for(local mask=0;mask<32;++mask) for(local prev=0;prev<=5;++prev)
foreach(off in [false,true])
{
    local p=F.crisisCandidates(mask,prev,true,true,!off);
    requireThat(p.Pool.len()>0 && p.Pool.find(prev)==null,"no immediate repeat");
    requireThat(!off || p.Pool.find(5)==null,"winter disabled");
    foreach(k in p.Pool) requireThat(p.Reset || !(mask & (1<<(k-1))),"no repeats until exhausted");
}
for(local live=0;live<=57;++live)
foreach(r in [0,1,3,8,13]) foreach(w in [0,1,4,8,16,27]) foreach(open in [0,1,6,12,32]) foreach(empty in [false,true])
{
    local n=F.waveSeats(live,r,w,open,empty);
    requireThat(n>=0 && n<=w && n<=12 && n<=open,"seat limit");
    requireThat(n==0 || live+n+r<=57,"57 active slots");
    if (!empty && live>=46) requireThat(n==0,"hold at 46");
}
print("FRONTIER PASS checks="+checks+" rows="+E.Innate.len()+" formations="+count+"\n");
