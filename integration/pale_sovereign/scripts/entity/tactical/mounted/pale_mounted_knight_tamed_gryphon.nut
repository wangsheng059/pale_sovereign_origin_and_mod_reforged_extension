// Mounted enemy candidate subclass: knight (tamed_gryphon).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_knight_tamed_gryphon <- ::inherit("scripts/entity/tactical/humans/knight", {
    m = {
        PaleMountCandidateUnit = "knight",
        PaleMountCandidateMount = "tamed_gryphon"
    },
    function create()
    {
        this.knight.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "knight", "tamed_gryphon");
    }
});
