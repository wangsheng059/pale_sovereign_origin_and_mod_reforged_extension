// Mounted enemy candidate subclass: desert_devil (tamed_hyena).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_desert_devil_tamed_hyena <- ::inherit("scripts/entity/tactical/humans/desert_devil", {
    m = {
        PaleMountCandidateUnit = "desert_devil",
        PaleMountCandidateMount = "tamed_hyena"
    },
    function create()
    {
        this.desert_devil.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "desert_devil", "tamed_hyena");
    }
});
