// Mounted enemy candidate subclass: master_archer (tamed_eagle).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_master_archer_tamed_eagle <- ::inherit("scripts/entity/tactical/humans/master_archer", {
    m = {
        PaleMountCandidateUnit = "master_archer",
        PaleMountCandidateMount = "tamed_eagle"
    },
    function create()
    {
        this.master_archer.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "master_archer", "tamed_eagle");
    }
});
