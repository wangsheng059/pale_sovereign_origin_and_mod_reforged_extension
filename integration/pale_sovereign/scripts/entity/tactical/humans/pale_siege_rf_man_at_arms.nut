// Reuse the regular man-at-arms profile, including weapon masteries and loot.
// The siege detachment carries greataxes so it can actually split shields.
this.pale_siege_rf_man_at_arms <- ::inherit("scripts/entity/tactical/humans/rf_man_at_arms", {
    m = {},
    function assignRandomEquipment()
    {
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
            this.m.Items.equip(::new("scripts/items/weapons/greataxe"));
        this.rf_man_at_arms.assignRandomEquipment();
    }
});
