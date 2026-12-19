pragma Singleton
import QtQuick
import "../../../"

// Bento look of the desktop widgets: each one a flat, opaque tile with big corners.
QtObject {
    // 24 on a tile of ~140 px, up to 28 on the big ones.
    function radius(w, h) {
        return Math.round(Math.min(28, Math.max(16, Math.min(w, h) * 0.17)));
    }

    // role: "tile", "accent" (accentBlock), "block2" or "block3".
    function fill(role, opacity) {
        let c = role === "accent" ? ThemeBackend.accentBlock
            : role === "block2" ? ThemeBackend.block2
            : role === "block3" ? ThemeBackend.block3
            : ThemeBackend.tile;
        return Qt.alpha(c, opacity === undefined ? 1.0 : opacity);
    }
}
