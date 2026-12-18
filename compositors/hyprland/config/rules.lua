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

-- The terminal opens floating in the middle of the screen, at half its width and height.
hl.window_rule({
    name  = "kitty-float",
    match = { class = "^kitty$" },

    float  = true,
    center = true,
    size   = "monitor_w*0.5 monitor_h*0.5",
})
