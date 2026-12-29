this.hsc_front_snow_event <- ::inherit("scripts/events/hsc_front_event",{
    m={},
    function create()
    {
        this.m.Key="snow";
        this.hsc_front_event.create();
    }
});
