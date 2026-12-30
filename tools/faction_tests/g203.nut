// North camp captive return. Never save the campaign.
local mod = ::Hooks.register("z_tmp_cavalry_test_g203", "1.0.0", "North camp captive return");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_local_rules", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T=::CavTest, S=::PaleSovereign, F=S.FH, M=S.Mounts, AI=M.AI;
    local N=::BGP.Necro, NP=::BGP.NecroPet, root="scripts/entity/tactical/";
    local player=::Const.Faction.Player, enemy=::Const.Faction.Enemy, pet=::Const.Faction.PlayerAnimals;
    local ids=::Const.AI.Behavior.ID, types=::Const.SkillType;
    T.registerGroup(mod,"g203",{
        Title="North camp captive return",Kind="world",Scenario="scenario.pale_sovereign",Seed="CAVTESTG15",Affixes=false,
        OnWorld=function(world,done)
        {
            local camp=F.site(F.getHub("barbarian")), id=camp.getID().tostring(), z=F.frontierState(), user=world.getPlayer();
            local H=::HumanSlaveCapture, stash=::World.Assets.getStash(), flags=::World.Flags, money=::World.Assets.getMoney();
            local function approach(site)
            {
                local t=F.departure(site);user.setPos(t==null?site.getPos():t.Pos);
            }
            local function add(uid,faction,name,champ=false)
            {
                local it=::new("scripts/items/misc/hsc_captive_item");
                local b={__origin_script="barbarian_chosen",__origin_uid=uid,__origin_faction=faction};
                it.HSC_setup("militia_background",name,7,1,champ,b,413);
                stash.add(it);
                return it;
            }
            local function open()
            {
                if (F.Window==null && !F.openPanel(null,"front")) throw "open";
                if (!F.windowPage("northCamp","部族营地",id,"",false)) throw "missing camp";
                return F.displayWindow();
            }
            local function find(m,row,label)
            {
                foreach (r in m.rows) if (r.id==row) foreach (cmd in r.cmds) if (cmd.label==label)
                    return [m.token,m.version,"act",cmd.id,r.id,cmd.epoch,cmd.rate];
                throw "no command "+row+" "+label;
            }
            local function list(){return F.windowInput(find(open(),"relation","交还俘虏"));}
            local function select(m,uid)
            {
                local a=find(m,"return."+uid,"交还");
                local prompt=F.windowInput(a);
                if (prompt==null || prompt.ask==null) throw "prompt";
                a[2]="yes";
                return a;
            }
            T.caseRun(2030,"north_camp_return",function(c)
            {
                approach(camp);
                F.milPage().Help=true;
                z.NorthRelation=10;z.War=false;F.syncNorth();
                local no=add("other","north","贵族士兵"), unknown=add("","barbarian","无来源");
                local m=open(), link=find(m,"relation","交还俘虏");
                c.ok(F.Window.Ops[link[3]].Block!="" && F.windowInput(link)==null,"visible disabled without any eligible captive");
                local first=add("bar.1","barbarian","甲"), second=add("bar.2","barbarian","乙",true);
                local next=H.getDayCount()+17;flags.set("HSC.SnowNext",next);
                m=list();
                c.eq(m.page,"northCaptives","camp service");
                c.eq(m.rows.len(),2,"exact origins only");
                local a=select(m,"bar.2");
                c.ok(F.Window.Model.ask.text.find("乙")!=null && F.Window.Model.ask.text.find("冠军")!=null,"champion warning");
                F.windowInput([m.token,m.version,"cancel",""]);
                c.ok(F.windowInput(a)==null && !second.m.HSC_Used && z.NorthRelation==10,"cancel");
                a=select(m,"bar.2");stash.remove(second);
                local changed=F.windowInput(a);
                c.ok(changed!=null && !first.m.HSC_Used && z.NorthRelation==10,"missing captive never falls back");
                stash.add(second);
                a=select(list(),"bar.2");approach(F.site(F.getHub("court")));
                F.windowInput(a);c.ok(!second.m.HSC_Used && z.NorthRelation==10,"moved away");
                approach(camp);
                a=select(list(),"bar.2");z.War=true;
                F.windowInput(a);c.ok(!second.m.HSC_Used && z.NorthRelation==10,"war during confirmation");z.War=false;
                a=select(list(),"bar.2");z.NorthRelation=12;
                F.windowInput(a);c.ok(!second.m.HSC_Used && z.NorthRelation==12,"stale preview");z.NorthRelation=10;
                a=select(list(),"bar.2");
                m=F.windowInput(a);
                c.ok(m!=null && m.status.find("乙")!=null && m.rows.len()==1,"receipt and refresh");
                c.eq(z.NorthRelation,15,"feud lifted");
                c.eq(flags.getAsInt("NorthRelation"),15,"ledger synchronised");
                c.ok(first.m.HSC_Used==false && second.m.HSC_Used && H.frontPrisoner("bar.2")==null,"only chosen captive");
                c.ok(F.windowInput(a)==null && z.NorthRelation==15,"no replay");
                c.eq(flags.getAsInt("HSC.SnowNext"),next,"independent event clock");
                c.eq(::World.Assets.getMoney(),money,"no cash cost");
                c.ok(!no.m.HSC_Used && !unknown.m.HSC_Used,"no noble or unknown");
                local dupe=add("bar.2","barbarian","伪");
                z.NorthRelation=99;
                m=list();
                c.eq(m.rows.len(),1,"ledger duplicate excluded");
                a=select(m,"bar.1");
                c.ok(F.Window.Model.ask.text.find("99 → 100")!=null,"actual cap displayed");
                F.windowInput(a);
                c.ok(z.NorthRelation==100 && first.m.HSC_Used && !dupe.m.HSC_Used,"one point at cap");
                local extra=add("bar.3","barbarian","丙");
                link=find(open(),"relation","交还俘虏");
                c.ok(F.Window.Ops[link[3]].Block!="" && F.windowInput(link)==null && !extra.m.HSC_Used,"max relation no consumption");
                T.logPair("north_return",{first=first.m.HSC_Used?1:0,second=second.m.HSC_Used?1:0,relation=z.NorthRelation,available=H.countCaptives()});
            });
            if (F.Window!=null) F.uiFinish();
            done();
        }
    });
},::Hooks.QueueBucket.VeryLate);
