-- Written by Flux from the shell palette: a 2 px border around the active window.
-- Turn it off in Settings > Theme > App theming > Window borders.
hl.config({
  general = {
    border_size = 2,
    col = {
      active_border = "rgb({{colors.primary.default.hex_stripped}})",
      inactive_border = "rgba(00000000)",
    },
  },
})
