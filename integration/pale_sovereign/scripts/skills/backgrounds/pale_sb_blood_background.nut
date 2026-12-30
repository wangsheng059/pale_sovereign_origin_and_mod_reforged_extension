this.pale_sb_blood_background <- ::inherit("pale_sovereign/classes/pale_soulbound_background", {
    m = { PaleSoulClass = "blood" },

    function onUpdate( _properties )
    {
        this.pale_soulbound_background.onUpdate(_properties);
        _properties.MeleeSkill=::PaleSovereign.bloodMeleeSkill(_properties.MeleeSkill);
    }
});
