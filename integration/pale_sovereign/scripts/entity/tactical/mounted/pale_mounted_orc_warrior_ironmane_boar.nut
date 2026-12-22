// Mounted enemy candidate subclass: orc_warrior (ironmane_boar).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_orc_warrior_ironmane_boar <- ::inherit("scripts/entity/tactical/enemies/orc_warrior", {
    m = {
        PaleMountCandidateUnit = "orc_warrior",
        PaleMountCandidateMount = "ironmane_boar"
    },
    function create()
    {
        this.orc_warrior.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "orc_warrior", "ironmane_boar");
    }
});
