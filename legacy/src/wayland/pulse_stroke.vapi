[CCode (cheader_filename = "pulse_stroke.h")]
namespace Singularity.PulseStroke {
    [CCode (cname = "SingularityPulseBeginCallback", has_target = false)]
    public delegate void BeginCallback(uint32 source, void* data);
    [CCode (cname = "SingularityPulseMotionCallback", has_target = false)]
    public delegate void MotionCallback(double dx, double dy, void* data);
    [CCode (cname = "SingularityPulseEndCallback", has_target = false)]
    public delegate void EndCallback(uint32 reason, void* data);

    [CCode (cname = "singularity_pulse_stroke_init")]
    public bool init(BeginCallback begin, MotionCallback motion, EndCallback end, void* data);
    [CCode (cname = "singularity_pulse_stroke_supported")]
    public bool supported();
    [CCode (cname = "singularity_pulse_stroke_configure")]
    public void configure(bool enabled, uint32 trigger, uint32 sources);
}
