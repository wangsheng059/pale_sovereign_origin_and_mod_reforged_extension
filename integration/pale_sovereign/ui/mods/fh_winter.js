(function () {
    'use strict';
    var p = NewCampaignMenuModule.prototype, create = p.buildCompanyCrisisSelectionPanel;
    p.buildCompanyCrisisSelectionPanel = function (container) {
        create.call(this, container);
        var self = this, node = $('<div class="control fh-winter-crisis"></div>');
        node.insertAfter(this.mEvilCrusadeControl);
        this.mFHWinterCrisis = node.hide();
        this.mFHWinterCheckbox = $('<input type="radio" id="cb-evil-frostmane" name="evil"/>').appendTo(node);
        $('<label class="text-font-normal font-color-subtitle" for="cb-evil-frostmane">野蛮人入侵</label>').appendTo(node);
        this.mFHWinterCheckbox.iCheck({checkboxClass: 'icheckbox_flat-orange', radioClass: 'iradio_flat-orange', increaseArea: '30%'});
        this.mFHWinterCheckbox.on('ifChecked', function () { self.mEvil = 5; });
    };
    p.fhSetWinterCrisis = function (enabled) {
        if (!this.mFHWinterCrisis) return;
        if (!enabled && this.mEvil === 5) this.mEvilRandomCheckbox.iCheck('check');
        this.mFHWinterCrisis.toggle(!!enabled);
        this.mFHWinterCheckbox.iCheck(enabled ? 'enable' : 'disable');
    };
}());
