-- Keep Zen's picture-in-picture video floating in a corner and on every workspace.
-- pin only applies to floating windows, so the rule floats it too.
hl.window_rule({
    name  = "zen-pip",
    match = { class = "^zen$", title = "^Picture-in-Picture$" },

    float             = true,
    pin               = true,
    keep_aspect_ratio = true,
    size              = "480 270",
    move              = "monitor_w-500 monitor_h-290",
})
