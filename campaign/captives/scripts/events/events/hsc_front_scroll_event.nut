this.hsc_front_scroll_event <- ::inherit("scripts/events/hsc_front_event",{
    m={},
    function create()
    {
        this.m.Key="scroll";
        this.hsc_front_event.create();
    }
});
