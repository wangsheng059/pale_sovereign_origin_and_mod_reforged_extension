// Mounted enemy candidate subclass: hedge_knight (knight_warhorse).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_hedge_knight_knight_warhorse <- ::inherit("scripts/entity/tactical/humans/hedge_knight", {
    m = {
        PaleMountCandidateUnit = "hedge_knight",
        PaleMountCandidateMount = "knight_warhorse"
    },
    function create()
    {
        this.hedge_knight.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "hedge_knight", "knight_warhorse");
    }
});
