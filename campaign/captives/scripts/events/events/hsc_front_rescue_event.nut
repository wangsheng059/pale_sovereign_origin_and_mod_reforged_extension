this.hsc_front_rescue_event <- ::inherit("scripts/events/hsc_front_event",{
    m={},
    function create()
    {
        this.m.Key="rescue";
        this.hsc_front_event.create();
    }
});
