"use strict";
// Flux colors for OpenCode Desktop: a GUI plugin that adds the "Flux" theme.
// Rendered by Flux on every color change; edits are overwritten. The host
// provides @opencode/plugin/gui, so this bundle needs no node_modules.
Object.defineProperty(exports, "__esModule", { value: true });
const { Plugin, Theme } = require("@opencode/plugin/gui");
exports.default = Plugin.define({
  setup(ctx) {
    ctx.add(Theme, {
      id: "flux",
      name: "Flux",
      dark: { palette: {
        "neutral": "{{colors.surface_container.dark.hex}}",
        "ink": "{{colors.on_surface.dark.hex}}",
        "primary": "{{colors.primary.dark.hex}}",
        "accent": "{{colors.primary.dark.hex}}",
        "interactive": "{{colors.secondary.dark.hex}}",
        "success": "{{colors.secondary.dark.hex}}",
        "warning": "{{colors.tertiary.dark.hex}}",
        "error": "{{colors.error.dark.hex}}",
        "info": "{{colors.primary.dark.hex}}",
        "diffAdd": "{{colors.secondary.dark.hex}}",
        "diffDelete": "{{colors.error.dark.hex}}"
      } },
      light: { palette: {
        "neutral": "{{colors.surface_container.light.hex}}",
        "ink": "{{colors.on_surface.light.hex}}",
        "primary": "{{colors.primary.light.hex}}",
        "accent": "{{colors.primary.light.hex}}",
        "interactive": "{{colors.secondary.light.hex}}",
        "success": "{{colors.secondary.light.hex}}",
        "warning": "{{colors.tertiary.light.hex}}",
        "error": "{{colors.error.light.hex}}",
        "info": "{{colors.primary.light.hex}}",
        "diffAdd": "{{colors.secondary.light.hex}}",
        "diffDelete": "{{colors.error.light.hex}}"
      } },
    });
  },
});
