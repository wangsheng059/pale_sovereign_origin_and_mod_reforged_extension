// Mounted enemy candidate subclass: bounty_hunter (knight_warhorse).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_bounty_hunter_knight_warhorse <- ::inherit("scripts/entity/tactical/humans/bounty_hunter", {
    m = {
        PaleMountCandidateUnit = "bounty_hunter",
        PaleMountCandidateMount = "knight_warhorse"
    },
    function create()
    {
        this.bounty_hunter.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "bounty_hunter", "knight_warhorse");
    }
});
