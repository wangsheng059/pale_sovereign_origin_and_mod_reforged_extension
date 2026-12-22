// Mounted enemy candidate subclass: pale_crusader_oathbringer (knight_warhorse).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_pale_crusader_oathbringer_knight_warhorse <- ::inherit("scripts/entity/tactical/humans/pale_crusader_oathbringer", {
    m = {
        PaleMountCandidateUnit = "pale_crusader_oathbringer",
        PaleMountCandidateMount = "knight_warhorse"
    },
    function create()
    {
        this.pale_crusader_oathbringer.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "pale_crusader_oathbringer", "knight_warhorse");
    }
});
