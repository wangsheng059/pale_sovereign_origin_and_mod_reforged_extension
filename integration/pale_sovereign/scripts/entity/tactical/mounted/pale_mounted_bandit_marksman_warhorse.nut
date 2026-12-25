// Mounted enemy candidate subclass: bandit_marksman (warhorse).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_bandit_marksman_warhorse <- ::inherit("scripts/entity/tactical/enemies/bandit_marksman", {
    m = {
        PaleMountCandidateUnit = "bandit_marksman",
        PaleMountCandidateMount = "warhorse"
    },
    function create()
    {
        this.bandit_marksman.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "bandit_marksman", "warhorse");
    }
});
