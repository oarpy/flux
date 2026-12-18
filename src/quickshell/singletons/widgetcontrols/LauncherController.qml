pragma Singleton
import QtQuick
import "../../"

ScreenToggleController {
    property var usageRanks: null
    // Tab the launcher switches to the next time it is shown, or right away
    // when it is already open: the sub-target of `fluxsh msg toggle launcher
    // packages`. The launcher clears it once applied.
    property string requestedTab: ""
    // Id of the tab the launcher shows, so a request for another tab switches
    // to it instead of closing the launcher.
    property string currentTab: ""
}
