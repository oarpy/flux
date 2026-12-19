import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import "../"
import "../reusables"
import "../reusables/buttons"

Item {
    id: contentArea
    required property var popup
    property alias searchInput: searchField
    property alias searchResults: resultsList
    function currentActiveItem() {
        let w = contentRepeater.itemAt(popup.currentTab);
        return w ? w.currentItem() : null;
    }

    function slotItemAtOrder(order) {
        let n = 0;
        for (let i = 0; i < contentRepeater.count; i++) {
            let w = contentRepeater.itemAt(i);
            if (!w) continue;
            if (w.hasSubtabs) {
                let count = w.subLoadersRepeater.count;
                if (order >= n && order < n + count) {
                    let sub = w.subLoadersRepeater.itemAt(order - n);
                    return sub ? sub.item : null;
                }
                n += count;
            } else {
                if (order === n) return w.singleLoader.item;
                n += 1;
            }
        }
        return null;
    }

    readonly property real searchHeaderHeight: popup.s(64)

    component TabSlotLoader: Loader {
        id: slotLoader
        property int slotTabIndex: -1
        property int slotSubTabIndex: -1
        property string slotFile: ""
        property bool slotEnabled: true
        property bool slotCurrent: true
        property var slotHost: null
        property bool pendingRelease: false
        property bool _keepAliveCounted: false
        readonly property bool itemKeepAlive: !!(item && item.keepAlive === true)

        property int tabIndex: slotTabIndex
        property int subTabIndex: slotSubTabIndex
        readonly property int order: popup.tabLoadOrder(slotTabIndex, slotSubTabIndex)

        anchors.fill: parent
        asynchronous: false
        active: slotEnabled
        enabled: slotEnabled && slotCurrent
        visible: slotEnabled && (slotCurrent || opacity > 0.001 || itemKeepAlive)
        opacity: slotCurrent && status === Loader.Ready ? 1.0 : 0.0

        function syncKeepAliveCount() {
            let want = slotLoader.itemKeepAlive;
            if (want === slotLoader._keepAliveCounted) return;
            slotLoader._keepAliveCounted = want;
            if (slotLoader.slotHost) {
                slotLoader.slotHost.keepAliveCount += want ? 1 : -1;
            }
        }

        onSlotCurrentChanged: {
            if (slotCurrent) pendingRelease = false;
        }

        onItemKeepAliveChanged: {
            syncKeepAliveCount();
            if (!itemKeepAlive && pendingRelease && !slotCurrent) {
                pendingRelease = false;
                release();
            }
        }

        Component.onDestruction: {
            if (_keepAliveCounted && slotHost) {
                _keepAliveCounted = false;
                slotHost.keepAliveCount = Math.max(0, slotHost.keepAliveCount - 1);
            }
        }

        Behavior on opacity {
            NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
        }

        function ensureLoaded() {
            if (status === Loader.Null && slotFile !== "") {
                let props = {
                    "rootObj": popup,
                    "tabIndex": slotTabIndex
                };
                if (slotSubTabIndex >= 0) {
                    props["subTabIndex"] = slotSubTabIndex;
                }
                setSource(Qt.resolvedUrl(slotFile), props);
            }
        }

        function release() {
            if (status === Loader.Null) return;
            popup.setSlotLoaded(order, false);
            source = "";
        }

        onStatusChanged: {
            if (status === Loader.Ready) popup.setSlotLoaded(order, true);
            if (status === Loader.Error) {
                console.warn("Guide tab failed to load:", source);
            }
        }

        Connections {
            target: popup
            enabled: slotLoader.slotEnabled
            function onRequestLoad(order) {
                if (order === slotLoader.order) slotLoader.ensureLoaded();
            }
            function onReleaseTab(order) {
                if (order !== slotLoader.order || (popup.visible && order === popup.currentSlot)) return;
                if (slotLoader.itemKeepAlive) {
                    slotLoader.pendingRelease = true;
                    return;
                }
                slotLoader.release();
            }
        }
    }

    opacity: popup.introContent
    scale: 0.95 + (0.05 * popup.introContent)
    transform: Translate { y: popup.s(20) * (1.0 - popup.introContent) }

    // Bento: the page title in big type above the page. Pages with their own hero
    // (welcome, about) go without it.
    readonly property var currentTabData: popup.tabsModel[popup.currentTab] || null
    readonly property var currentSubData: {
        let t = contentArea.currentTabData;
        return (t && t.subtabs && t.subtabs.length > 0) ? (t.subtabs[popup.currentSubTab] || null) : null;
    }
    readonly property bool showPageHeader: ThemeBackend.bento && currentTabData !== null
        && currentTabData.key !== "welcome" && currentTabData.key !== "about"

    function entryTitle(entry) {
        if (!entry) return "";
        return I18n.t("guide.tabs." + (entry.key || entry.id).toLowerCase(), entry.name || entry.id);
    }

    Item {
        id: pageHeader
        visible: contentArea.showPageHeader
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: popup.s(28)
        anchors.rightMargin: popup.s(28)
        height: visible ? headerCol.implicitHeight + popup.s(26) + popup.s(14) : 0

        ColumnLayout {
            id: headerCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.topMargin: popup.s(26)
            spacing: popup.s(2)

            Text {
                Layout.fillWidth: true
                visible: contentArea.currentSubData !== null
                horizontalAlignment: I18n.textAlignment
                text: contentArea.entryTitle(contentArea.currentTabData)
                elide: Text.ElideRight
                font.family: ThemeBackend.fontFamily
                font.pixelSize: popup.s(13)
                font.weight: Font.Medium
                color: ThemeBackend.subtext0
            }

            Text {
                Layout.fillWidth: true
                horizontalAlignment: I18n.textAlignment
                text: contentArea.entryTitle(contentArea.currentSubData || contentArea.currentTabData)
                elide: Text.ElideRight
                font.family: ThemeBackend.fontFamily
                font.pixelSize: popup.s(30)
                font.weight: Font.DemiBold
                color: ThemeBackend.text
            }
        }
    }

    Item {
        id: body
        anchors.top: contentArea.showPageHeader ? pageHeader.bottom : parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: ThemeBackend.bento ? popup.s(20) : 0
        anchors.rightMargin: ThemeBackend.bento ? popup.s(20) : 0
        anchors.bottomMargin: ThemeBackend.bento ? popup.s(12) : 0
    Repeater {
        id: contentRepeater
        model: popup.tabsModel
        delegate: Item {
            id: tabContentWrapper
            x: 0
            y: 0

            property int parentTabIndex: index
            property int tabIndex: parentTabIndex
            property var tabData: modelData
            property bool hasSubtabs: Boolean(tabData.subtabs && tabData.subtabs.length > 0)
            property alias singleLoader: singleTabLoader
            property alias subLoadersRepeater: subRepeat
            function currentItem() {
                if (hasSubtabs) {
                    let sub = subRepeat.itemAt(popup.currentSubTab);
                    return sub ? sub.item : null;
                }
                return singleTabLoader.item;
            }

            property bool isCurrent: popup.currentTab === parentTabIndex
            property int keepAliveCount: 0
            enabled: isCurrent
            visible: isCurrent || opacity > 0.001 || keepAliveCount > 0
            opacity: isCurrent ? 1.0 : 0.0

            Behavior on opacity {
                NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
            }

            Binding {
                target: tabContentWrapper
                property: "width"
                value: body.width
                when: tabContentWrapper.visible
            }

            Binding {
                target: tabContentWrapper
                property: "height"
                value: body.height
                when: tabContentWrapper.visible
            }

            TabSlotLoader {
                id: singleTabLoader
                slotHost: tabContentWrapper
                slotTabIndex: tabContentWrapper.parentTabIndex
                slotSubTabIndex: -1
                slotFile: tabContentWrapper.tabData.file || ""
                slotEnabled: !tabContentWrapper.hasSubtabs
                slotCurrent: tabContentWrapper.visible
            }

            Repeater {
                id: subRepeat
                model: tabContentWrapper.hasSubtabs ? tabData.subtabs : []

                delegate: TabSlotLoader {
                    id: subTabLoader
                    slotHost: tabContentWrapper
                    required property int index
                    required property var modelData
                    property int subIndex: index
                    property var subData: modelData
                    slotTabIndex: tabContentWrapper.parentTabIndex
                    slotSubTabIndex: index
                    slotFile: modelData.file || ""
                    slotEnabled: true
                    slotCurrent: popup.currentTab === tabContentWrapper.parentTabIndex && popup.currentSubTab === index
                }
            }
        }
    }
    }

    Rectangle {
        id: searchOverlay
        anchors.fill: parent
        color: ThemeBackend.bento ? ThemeBackend.ground : Qt.alpha(ThemeBackend.base, ThemeBackend.elementOpacity)
        topRightRadius: !I18n.rtl ? popup.frameRadius : 0
        bottomRightRadius: !I18n.rtl ? popup.frameRadius : 0
        topLeftRadius: I18n.rtl ? popup.frameRadius : 0
        bottomLeftRadius: I18n.rtl ? popup.frameRadius : 0
        property real reveal: popup.searchActive ? 1.0 : 0.0
        Behavior on reveal { NumberAnimation { duration: 250; easing.type: Easing.OutQuint } }
        visible: popup.searchActive || reveal > 0.001
        opacity: reveal
        z: 10

        WallpaperBlur {
            z: -1
            anchors.fill: parent
            standalone: true
            surfaceEnabled: searchOverlay.visible
            topLeftRadius: parent.topLeftRadius
            topRightRadius: parent.topRightRadius
            bottomLeftRadius: parent.bottomLeftRadius
            bottomRightRadius: parent.bottomRightRadius
        }

        Item {
            id: header
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: contentArea.searchHeaderHeight
            transform: Translate { y: popup.s(-10) * (1.0 - searchOverlay.reveal) }

            Input {
                id: searchField
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: popup.s(12)
                anchors.rightMargin: popup.s(12)
                implicitHeight: popup.s(40)
                height: popup.s(40)
                leadingIcon: "󰍉"
                placeholderText: I18n.t("guide.search.placeholder", "Search settings...")
                showClearButton: true
                fontPixelSize: popup.s(12)
                baseColor: ThemeBackend.bento ? ThemeBackend.tile : Qt.alpha(ThemeBackend.surface0, 0.6)
                accentColor: ThemeBackend.mauve
                textColor: ThemeBackend.text
                subTextColor: ThemeBackend.subtext0
                borderColor: Qt.alpha(ThemeBackend.surface2, 0.4)
                cornerRadius: ThemeBackend.borderRadius

                onTextEdited: (txt) => {
                    popup.searchQuery = txt;
                    popup.searchSelectedIndex = 0;
                }
                onCleared: {
                    popup.searchQuery = "";
                    popup.searchSelectedIndex = 0;
                }

                Keys.onEscapePressed: (event) => {
                    if (popup.searchQuery !== "") {
                        searchField.text = "";
                        popup.searchQuery = "";
                    } else {
                        popup.closeSearch();
                    }
                    event.accepted = true;
                }
                Keys.onDownPressed: (event) => { popup.navigateSearch(1); event.accepted = true; }
                Keys.onUpPressed: (event) => { popup.navigateSearch(-1); event.accepted = true; }
                Keys.onReturnPressed: (event) => { popup.activateSelectedSearch(); event.accepted = true; }
                Keys.onEnterPressed: (event) => { popup.activateSelectedSearch(); event.accepted = true; }
            }
        }

        GuideSearchResults {
            id: resultsList
            popup: contentArea.popup
            anchors.top: header.bottom
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: popup.s(12)
            anchors.rightMargin: popup.s(12)
            anchors.bottomMargin: popup.s(8)
            transform: Translate { y: popup.s(12) * (1.0 - searchOverlay.reveal) }
        }
    }
}
