// Mounted enemy candidate subclass: officer (warhorse).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_officer_warhorse <- ::inherit("scripts/entity/tactical/humans/officer", {
    m = {
        PaleMountCandidateUnit = "officer",
        PaleMountCandidateMount = "warhorse"
    },
    function create()
    {
        this.officer.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "officer", "warhorse");
    }
});
