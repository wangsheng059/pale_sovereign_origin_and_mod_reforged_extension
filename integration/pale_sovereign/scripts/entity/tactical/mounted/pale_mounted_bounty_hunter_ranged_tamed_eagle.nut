// Mounted enemy candidate subclass: bounty_hunter_ranged (tamed_eagle).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_bounty_hunter_ranged_tamed_eagle <- ::inherit("scripts/entity/tactical/humans/bounty_hunter_ranged", {
    m = {
        PaleMountCandidateUnit = "bounty_hunter_ranged",
        PaleMountCandidateMount = "tamed_eagle"
    },
    function create()
    {
        this.bounty_hunter_ranged.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "bounty_hunter_ranged", "tamed_eagle");
    }
});
