// The plugin's server part. OpenCode serves a plugin's ./gui-experimental
// bundle (gui.cjs, the Flux theme) only while the plugin is active, and a
// plugin without a server part never is. Plugin.define is the identity, so a
// plain object needs no node_modules.
export default {
  id: "flux-theme",
  async setup() {},
}
