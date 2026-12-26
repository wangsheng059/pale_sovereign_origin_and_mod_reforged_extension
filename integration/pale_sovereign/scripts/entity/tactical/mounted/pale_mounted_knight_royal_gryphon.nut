// Mounted enemy candidate subclass: knight (royal_gryphon).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_knight_royal_gryphon <- ::inherit("scripts/entity/tactical/humans/knight", {
    m = {
        PaleMountCandidateUnit = "knight",
        PaleMountCandidateMount = "royal_gryphon"
    },
    function create()
    {
        this.knight.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "knight", "royal_gryphon");
    }
});
