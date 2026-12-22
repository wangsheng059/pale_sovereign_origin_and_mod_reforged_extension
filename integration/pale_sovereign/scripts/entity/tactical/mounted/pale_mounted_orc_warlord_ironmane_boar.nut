// Mounted enemy candidate subclass: orc_warlord (ironmane_boar).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_orc_warlord_ironmane_boar <- ::inherit("scripts/entity/tactical/enemies/orc_warlord", {
    m = {
        PaleMountCandidateUnit = "orc_warlord",
        PaleMountCandidateMount = "ironmane_boar"
    },
    function create()
    {
        this.orc_warlord.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "orc_warlord", "ironmane_boar");
    }
});
