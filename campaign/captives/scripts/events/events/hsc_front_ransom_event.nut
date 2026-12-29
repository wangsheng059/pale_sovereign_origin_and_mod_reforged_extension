this.hsc_front_ransom_event <- ::inherit("scripts/events/hsc_front_event",{
    m={},
    function create()
    {
        this.m.Key="ransom";
        this.hsc_front_event.create();
    }
});
