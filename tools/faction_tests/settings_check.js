// Standalone probe. Switch actual Coherent pages, cycle each visible enum in memory
// and close the dialogs without applying changes to MSU or writing preferences.
(function () {
    function init() {
        if (!window.ModSettingsScreen) return;
        var popup = null;
        ModSettingsScreen.prototype.zhInspect = function (id) {
            var ui=this, result={id:id,err:"",pages:0,enums:0,total:0};
            function check(test,msg) {
                if(!test && result.err.length<300) result.err += msg+"|";
            }
            function select(mod, pageId) {
                var panel=ui.getPanel(mod), page=ui.getPage(panel,pageId);
                ui.switchToPage(panel,page);
            }
            function get(key) {
                var match;
                ui.mActiveSettings.forEach(function (s) { if(s.data && s.data.id===key) match=s; });
                return match;
            }
            try {
                if (MSU.Popup && MSU.Popup.mState && MSU.Popup.mCurrentState === MSU.Popup.mState.Full) MSU.Popup.setState(MSU.Popup.mState.Small);
                if (popup) { ui.destroyPopupDialog(); popup=null; }
                if (id==="audit") {
                    check(ui.localChineseInstalled,"install");
                    ui.mOrderedPanels.forEach(function (panel) {
                        if(panel.hidden) return;
                        check(/[\u4e00-\u9fff]/.test(panel.name),panel.id);
                        panel.pages.forEach(function (page) {
                            if(page.hidden) return;
                            ui.switchToPage(panel,page);
                            result.pages++;
                            check(/[\u4e00-\u9fff]/.test(page.name),page.id);
                            ui.mActiveSettings.forEach(function (s) {
                                if(!s.data || !s.data.id || !s.data.type || /Spacer|Divider/.test(s.data.type)) return;
                                result.total++;
                                check(/[\u4e00-\u9fff]/.test(s.data.name), s.data.id);
                                if(!(s instanceof EnumSetting)) return;
                                var initial=s.data.value;
                                s.data.array.forEach(function(raw) {
                                    check(/[\u4e00-\u9fff]/.test(s.button.text()),s.data.id+":"+s.button.text());
                                    s.cycle(true);
                                    result.enums++;
                                });
                                check(s.data.value===initial, s.data.id+" roundtrip");
                                s.updateValue();
                                check(/[\u4e00-\u9fff]/.test(s.button.text()),s.data.id+" reset");
                            });
                        });
                    });
                    check(result.enums>70 && result.pages>30 && result.total>350, "counts");
                } else if (id==="stats") {
                    select("bbfusion_framework","BBFusion - Random Stats");
                    check(get("StatCountMode").button.text().indexOf("数量")>=0 || get("StatCountMode").button.text().indexOf("掷骰")>=0,"mode");
                } else if (id==="tips") {
                    select("mod_maxi_tooltips","Settings");
                } else if (id==="keys") {
                    select("mod_conquest","快捷键");
                    popup=get("assault");
                    popup.createPopup();
                    var a=popup.popup.text();
                    ["设置快捷键","确定","取消","添加","删除"].forEach(function (label) {check(a.indexOf(label)>=0, label);});
                    check(!/Change Keybind|Delete|Cancel|Add/.test(a), "keys");
                } else if (id==="colors") {
                    select("mod_bbforge_console","常规");
                    popup=get("message");
                    popup.createColorPickerPopup();
                    var b=popup.popup.text();
                    ["选择颜色","红色","绿色","蓝色","不透明度"].forEach(function (label) {check(b.indexOf(label)>=0, label);});
                    check(!/Color Picker|Alpha|Green|Blue|Red|Cancel/.test(b), "color");
                } else if(id==="roster") {
                    select("mod_pale_sovereign","FactionRework");
                }
            } catch(e) {result.err+=" exception "+e;}
            SQ.call(ui.mSQHandle,"zhChecked",result);
        };
    }
    if(window.ModSettingsScreen) init();
    else $(init);
}());
