// Mounted enemy candidate subclass: officer (war_camel).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_officer_war_camel <- ::inherit("scripts/entity/tactical/humans/officer", {
    m = {
        PaleMountCandidateUnit = "officer",
        PaleMountCandidateMount = "war_camel"
    },
    function create()
    {
        this.officer.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "officer", "war_camel");
    }
});
