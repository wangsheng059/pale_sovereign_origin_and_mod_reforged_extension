// Mounted enemy candidate subclass: desert_devil (war_camel).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_desert_devil_war_camel <- ::inherit("scripts/entity/tactical/humans/desert_devil", {
    m = {
        PaleMountCandidateUnit = "desert_devil",
        PaleMountCandidateMount = "war_camel"
    },
    function create()
    {
        this.desert_devil.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "desert_devil", "war_camel");
    }
});
