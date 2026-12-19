import QtQuick
import "../../../"
import "../../../reusables"

Item {
    id: el

    property string variant: "round"
    property var ctx: null

    readonly property real side: Math.min(width, height)
    readonly property bool christmasRunning: Festive.decorations && el.visible
    readonly property real avatarRadius: el.variant === "rounded"
        ? (ThemeBackend.bento ? Math.round(el.side * 0.32) : Math.round(ThemeBackend.borderRadius * 1.5))
        : Math.round(el.side / 2)
    readonly property string userName: el.ctx && el.ctx.currentUser !== undefined ? el.ctx.currentUser : SystemInfo.username
    // Bento: with no picture, the user's initial on an accent block.
    readonly property bool bentoInitial: ThemeBackend.bento && !Festive.decorations && el.userName !== ""
    readonly property string avatarSource: {
        if (el.ctx && el.ctx.faceIconPath !== undefined) return el.ctx.faceIconPath;
        if (SystemInfo.avatarPath === "") return "";
        return SystemInfo.avatarPath.startsWith("file://") ? SystemInfo.avatarPath : "file://" + SystemInfo.avatarPath;
    }

    ImageBox {
        anchors.centerIn: parent
        size: Math.round(el.side)
        cornerRadius: el.avatarRadius
        imageRadius: cornerRadius
        source: el.avatarSource
        backgroundColor: el.avatarSource === ""
            ? (Festive.decorations ? Qt.tint(ThemeBackend.surface1, Qt.rgba(Festive.green.r, Festive.green.g, Festive.green.b, 0.16)) : (ThemeBackend.bento ? ThemeBackend.accentBlock : ThemeBackend.surface1))
            : "transparent"

        Text {
            anchors.centerIn: parent
            visible: el.avatarSource === ""
            text: el.bentoInitial ? el.userName.charAt(0).toUpperCase() : "󰀉"
            font.family: el.bentoInitial ? ThemeBackend.fontFamily : ThemeBackend.iconFont
            font.pixelSize: el.bentoInitial ? el.side * 0.42 : el.side / 2
            font.weight: el.bentoInitial ? Font.DemiBold : Font.Normal
            color: Festive.decorations ? Festive.cream : ThemeBackend.text
        }
    }

    Loader {
        active: Festive.decorations
        anchors.centerIn: parent
        width: Math.round(el.side)
        height: Math.round(el.side)
        z: 10
        sourceComponent: LockAvatarChristmasDecor {
            shape: el.variant
            cornerRadius: el.avatarRadius
            running: el.christmasRunning
        }
    }
}
