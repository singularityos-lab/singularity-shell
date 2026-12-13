[CCode (cheader_filename = "motion_hints.h")]
namespace Singularity.MotionHints {
    [CCode (cname = "singularity_motion_hints_set_icon_rect")]
    public void set_icon_rect(Sit.Widget window, string app_id, int x, int y, int width, int height);
    [CCode (cname = "singularity_motion_hints_clear")]
    public void clear(Sit.Widget window);
    [CCode (cname = "singularity_motion_hints_launch")]
    public void launch(Sit.Widget window, string app_id);
    [CCode (cname = "singularity_motion_hints_fade_windows")]
    public bool fade_windows(Sit.Widget window, bool faded, uint duration_ms);
    [CCode (cname = "singularity_motion_hints_available")]
    public bool available(Sit.Widget window);
}
