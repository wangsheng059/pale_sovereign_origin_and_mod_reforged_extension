// Mounted enemy candidate subclass: bandit_raider (warhorse).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_bandit_raider_warhorse <- ::inherit("scripts/entity/tactical/enemies/bandit_raider", {
    m = {
        PaleMountCandidateUnit = "bandit_raider",
        PaleMountCandidateMount = "warhorse"
    },
    function create()
    {
        this.bandit_raider.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "bandit_raider", "warhorse");
    }
});
