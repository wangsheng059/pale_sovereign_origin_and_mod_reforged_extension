local mod = ::Hooks.register("z_tmp_cavalry_test_g103", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g103",{
        Title="Faction world 103", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            T.caseRun(1031,"test_1031_msu_catalog",function(c)
            {
                local fmt = function(v)
                {
                    if (v==null || v=="") return "-";
                    local s=v.tostring(), t="";
                    for(local j=0;j<s.len();++j)
                        t+=s[j]==32?"~":s[j]==10?"^":s[j]==13?"":s[j]==9?"~":s.slice(j,j+1);
                    return t;
                };
                local n=0;
                foreach(panel in ::MSU.System.ModSettings.getPanels()) foreach(page in panel.getPages())
                {
                    local prefix=" p="+fmt(panel.getID())+" g="+fmt(page.getID());
                    ::logInfo("[CAV_PAIR] scenario=category"+prefix+" mod="+fmt(panel.getName())+" page="+fmt(page.getName()));
                    foreach (item in page.getAllElementsAsArray())
                    {
                        local t=item.getType();
                        if (t=="Divider" || t=="Spacer") continue;
                        local o=item.getUIData(null), options="";
                        local raw="";
                        if ("array" in o && o.array!=null) foreach(v in o.array)
                        {
                            raw+=fmt(v)+"|";
                            local display=("zhChoices" in o.data && v in o.data.zhChoices) ? o.data.zhChoices[v] : v;
                            options+=fmt(display)+"|";
                        }
                        if ("labels" in o && o.labels!=null) foreach(v in o.labels) options+=fmt(v)+"|";
                        ::logInfo("[CAV_PAIR] scenario=option"+prefix+" i="+fmt(item.getID())+" t="+t+" n="+fmt(item.getName())+" d="+fmt(item.getDescription())+" a="+fmt(options)+" raw="+fmt(raw));
                        ++n;
                    }
                }
                c.ok(n>90,"all options reported");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
