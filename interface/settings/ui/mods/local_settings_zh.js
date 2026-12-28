// Translate only the labels that MSU draws itself. Original key strings, enum values,
// callbacks, element IDs and persistence payloads must remain byte-for-byte identical.
(function () {
    'use strict';
    var popup = {
        'Change Keybind': '设置快捷键', 'Change Array': '编辑列表', 'Color Picker': '选择颜色',
        'Cancel': '取消', 'Add': '添加', 'OK': '确定', 'Delete': '删除',
        'Red': '红色', 'Green': '绿色', 'Blue': '蓝色', 'Alpha': '不透明度'
    };

    function after(obj, name, run) {
        if (!obj || typeof obj[name] !== 'function') return;
        var fn = obj[name];
        obj[name] = function () {
            var result = fn.apply(this, arguments);
            run.apply(this, arguments);
            return result;
        };
    }

    function translateText(node) {
        if (!node) return;
        if (node.nodeType === 3) {
            var key = node.nodeValue.trim();
            if (Object.prototype.hasOwnProperty.call(popup, key)) node.nodeValue = node.nodeValue.replace(key, popup[key]);
            return;
        }
        for (var child = node.firstChild; child; child = child.nextSibling) translateText(child);
    }

    function dialog() {
        if (this.popup) translateText(this.popup[0]);
    }

    function entry() {
        if (this.mButtonContainer) translateText(this.mButtonContainer.find('.delete-keybind-button').last()[0]);
    }

    function enumText() {
        var map = this.data.data && this.data.data.zhChoices;
        if (map && Object.prototype.hasOwnProperty.call(map, this.data.value)) this.button.changeButtonText(map[this.data.value]);
    }

    function hookSettings() {
        if (!window.ModSettingsScreen || !window.EnumSetting || !window.ArraySetting ||
            !window.ColorPickerSetting || !window.KeybindSetting) return false;
        var proto = ModSettingsScreen.prototype;
        if (proto.localChineseInstalled) return true;
        proto.localChineseInstalled = true;
        after(KeybindSetting.prototype, 'createPopup', dialog);
        after(KeybindSetting.prototype, 'createChangeKeybindRow', entry);
        after(ArraySetting.prototype, 'createPopup', dialog);
        after(ArraySetting.prototype, 'createEntryRow', entry);
        after(ColorPickerSetting.prototype, 'createColorPickerPopup', dialog);
        after(EnumSetting.prototype, 'cycle', enumText);
        after(EnumSetting.prototype, 'updateValue', enumText);
        after(proto, 'switchToPage', function () {
            this.mActiveSettings.forEach(function (entry) {
                if (entry instanceof EnumSetting) enumText.call(entry);
            });
        });
        after(proto, 'hide', function () {
            if (this.mDialogContainer) this.mDialogContainer.findDialogSubTitle().text('从列表中选择一个模组');
        });
        return true;
    }

    if (!hookSettings()) $(hookSettings);
}());
