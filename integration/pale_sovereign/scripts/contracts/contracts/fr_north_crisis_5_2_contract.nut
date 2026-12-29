this.fr_north_crisis_5_2_contract <- ::inherit("scripts/contracts/fh_frontier_commission",{
    m={},
    function create()
    {
        this.m.FH_Key="tr52";
        this.fh_frontier_commission.create();
    }
});
