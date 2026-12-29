this.fr_north_burn_aerie_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="n9";
        this.fh_frontier_commission.create();
    }
});
