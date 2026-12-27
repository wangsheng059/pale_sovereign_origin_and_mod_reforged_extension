this.crisis_undead_siphon_obelisk_contract <- ::inherit("scripts/contracts/fh_commission", {
    m={},
    function create()
    {
        this.m.FH_Key="C9";
        this.fh_commission.create();
    }
});
