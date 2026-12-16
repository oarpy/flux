// ==UserScript==
// @name           flux-zen
// @description    Loads each new copy of Flux's colours (chrome/flux.css) while Zen runs
// ==/UserScript==

// Zen reads userChrome.css, and the flux.css it imports, only at startup.
// This module checks flux.css once a second and registers each new copy as
// an agent sheet, whose !important rules outrank the copy loaded at startup.
// Flux replaces the file in one rename, so a copy is never read half written.
// When the file goes away (Zen theming turned off) the live copy is dropped;
// the copy loaded at startup stays until Zen restarts.

import { setInterval } from "resource://gre/modules/Timer.sys.mjs";

const FILE = PathUtils.join(Services.dirsvc.get("UChrm", Ci.nsIFile).path, "flux.css");
const POLL_MS = 1000;

const sss = Cc["@mozilla.org/content/style-sheet-service;1"].getService(Ci.nsIStyleSheetService);

let sheet = null;
let seen = "";
let busy = false;

function drop() {
  if (sheet && sss.sheetRegistered(sheet, sss.AGENT_SHEET)) {
    sss.unregisterSheet(sheet, sss.AGENT_SHEET);
  }
  sheet = null;
}

function apply(css) {
  // agent sheets also reach web pages; keep this one to Zen's own windows
  const wrapped = `@-moz-document url-prefix("chrome:") {\n${css}\n}\n`;
  const uri = Services.io.newURI("data:text/css;charset=utf-8," + encodeURIComponent(wrapped));
  try {
    sss.loadAndRegisterSheet(uri, sss.AGENT_SHEET);
  } catch (e) {
    console.error("flux-zen: could not load flux.css", e);
    return;
  }
  // the new sheet is in before the old one leaves, so nothing flashes
  drop();
  sheet = uri;
}

async function tick() {
  if (busy) {
    return;
  }
  busy = true;
  try {
    let info;
    try {
      info = await IOUtils.stat(FILE);
    } catch {
      drop();
      seen = "";
      return;
    }
    const key = `${info.lastModified}:${info.size}`;
    if (key !== seen) {
      seen = key;
      apply(await IOUtils.readUTF8(FILE));
    }
  } catch (e) {
    console.error("flux-zen", e);
  } finally {
    busy = false;
  }
}

tick();
setInterval(tick, POLL_MS);
