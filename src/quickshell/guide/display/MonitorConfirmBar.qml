import QtQuick
import QtQuick.Layouts
import "../../"
import "../../reusables"

// "Keep these display settings?" with a countdown, shown while a live change
// waits for confirmation. It reverts on its own when the countdown runs out.
Rectangle {
    id: root
    required property var rootObj

    readonly property bool shown: MonitorSession.active

    radius: ThemeBackend.borderRadius
    color: Qt.alpha(ThemeBackend.mantle, 0.96)
    border.width: rootObj.s(1)
    border.color: Qt.alpha(ThemeBackend.mauve, 0.5)
    implicitHeight: row.implicitHeight + rootObj.s(20)

    opacity: shown ? 1.0 : 0.0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

    // Swallow clicks so they do not reach the cards underneath.
    MouseArea { anchors.fill: parent }

    Rectangle {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.margins: rootObj.s(1)
        height: rootObj.s(3)
        radius: height / 2
        color: ThemeBackend.mauve
        width: (parent.width - rootObj.s(2)) * (MonitorSession.secondsLeft / MonitorSession.timeoutSeconds)
        Behavior on width { NumberAnimation { duration: 1000; easing.type: Easing.Linear } }
    }

    RowLayout {
        id: row
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: rootObj.s(14)
        anchors.rightMargin: rootObj.s(10)
        spacing: rootObj.s(10)

        Text {
            text: "󰍹"
            font.family: ThemeBackend.iconFont
            font.pixelSize: rootObj.s(20)
            color: ThemeBackend.mauve
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: rootObj.s(2)

            Text {
                Layout.fillWidth: true
                text: I18n.t("guide.display.confirm.title", "Keep these display settings?")
                elide: Text.ElideRight
                font.family: ThemeBackend.fontFamily
                font.pixelSize: rootObj.s(13)
                font.bold: true
                color: ThemeBackend.text
            }
            Text {
                Layout.fillWidth: true
                text: MonitorSession.lastError !== ""
                    ? MonitorSession.lastError
                    : I18n.t("guide.display.confirm.desc", { "seconds": MonitorSession.secondsLeft.toString() })
                elide: Text.ElideRight
                font.family: ThemeBackend.fontFamily
                font.pixelSize: rootObj.s(11)
                color: MonitorSession.lastError !== "" ? ThemeBackend.red : ThemeBackend.subtext0
            }
        }

        ClickButton {
            Layout.alignment: Qt.AlignVCenter
            implicitHeight: rootObj.s(32)
            cornerRadius: ThemeBackend.borderRadius
            buttonText: I18n.t("guide.display.confirm.revert", "Revert")
            buttonIcon: "󰕌"
            iconFontSize: rootObj.s(14)
            accentColor: ThemeBackend.surface1
            textColor: ThemeBackend.text
            onClicked: MonitorSession.revert()
        }

        ClickButton {
            Layout.alignment: Qt.AlignVCenter
            implicitHeight: rootObj.s(32)
            cornerRadius: ThemeBackend.borderRadius
            buttonText: I18n.t("guide.display.confirm.keep", "Keep")
            buttonIcon: "󰄬"
            iconFontSize: rootObj.s(14)
            accentColor: ThemeBackend.mauve
            textColor: ThemeBackend.crust
            onClicked: MonitorSession.keep()
        }
    }
}
