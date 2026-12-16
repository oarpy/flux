import QtQuick
import QtQuick.Layouts
import "../../"
import "../../reusables"

DisplayMainState {
    id: displayTabRoot

    GuideScrollView {
        rootObj: displayTabRoot.rootObj
        spacing: rootObj.s(12)
        bottomPadding: confirmBar.shown ? confirmBar.height + rootObj.s(28) : rootObj.s(16)

        Repeater {
            model: displayTabRoot.monitorsList
            delegate: DisplayMonitorCard { tab: displayTabRoot }
        }
    }

    MonitorConfirmBar {
        id: confirmBar
        rootObj: displayTabRoot.rootObj
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: rootObj.s(8)
    }
}
