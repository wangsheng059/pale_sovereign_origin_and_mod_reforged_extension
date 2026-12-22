// Mounted enemy candidate subclass: rr_bandit_captain (nag).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rr_bandit_captain_nag <- ::inherit("scripts/entity/tactical/enemies/rr_bandit_captain", {
    m = {
        PaleMountCandidateUnit = "rr_bandit_captain",
        PaleMountCandidateMount = "nag"
    },
    function create()
    {
        this.rr_bandit_captain.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rr_bandit_captain", "nag");
    }
});
