// Mounted enemy candidate subclass: conscript (war_camel).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_conscript_war_camel <- ::inherit("scripts/entity/tactical/humans/conscript", {
    m = {
        PaleMountCandidateUnit = "conscript",
        PaleMountCandidateMount = "war_camel"
    },
    function create()
    {
        this.conscript.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "conscript", "war_camel");
    }
});
