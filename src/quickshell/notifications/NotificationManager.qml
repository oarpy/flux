pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.Notifications
import "../"

Item {
    id: root

    property var liveNotifs: ({})
    property int popupCounter: 0
    property bool isStartup: true
    property bool sysPanelOpen: false
    property real lastNotifTime: 0
    property bool _isBatchUpdating: false
    readonly property int maxHistory: 150

    ListModel { id: historyModel }
    ListModel { id: popupsModel }
    ListModel { id: groupedHistoryModel }

    property alias globalNotificationHistory: historyModel
    property alias activePopupsModel: popupsModel
    property alias groupedHistory: groupedHistoryModel

    property var _resolveCache: ({})
    property var manualAliasTable: ({
        "telegram": "org.telegram.desktop",
        "discord": "discord",
        "slack": "slack",
        "spotify": "spotify"
    })

    readonly property var notificationTypes: [
        { id: "weather", file: "Weather.qml", minTimeoutMs: 0, persistent: false, appNames: ["weather"], imagePattern: /weather-kind-/ },
        { id: "battery", file: "Battery.qml", minTimeoutMs: 10000, persistent: false, appNames: [], imagePattern: /battery-kind-/ },
        { id: "screenshot", file: "Screenshot.qml", minTimeoutMs: 0, persistent: false, appNames: ["screenshot", "screen recorder"], imagePattern: null },
        { id: "update", file: "Update.qml", minTimeoutMs: 0, persistent: true, persistentImagePattern: /software-update-available/, appNames: ["update", "updater", "flux updater"], appNameKey: "updater.notification.app_name", imagePattern: null },
        { id: "bluetooth", file: "Bluetooth.qml", minTimeoutMs: 0, persistent: false, appNames: ["bluetooth"], imagePattern: null }
    ]

    function resolveType(notif, basePrefix) {
        let prefix = (basePrefix !== undefined && basePrefix !== null) ? String(basePrefix) : "types/";
        let app = notif ? String(notif.appName || notif.displayName || "").toLowerCase().trim() : "";
        let img = notif ? String(notif.image || notif.imagePath || "") : "";
        for (let i = 0; i < root.notificationTypes.length; i++) {
            let desc = root.notificationTypes[i];
            let appMatch = desc.appNames.indexOf(app) !== -1
                || (desc.appNameKey !== undefined && app !== "" && app === root.translatedAppName(desc.appNameKey));
            let imgMatch = desc.imagePattern ? desc.imagePattern.test(img) : false;
            if (appMatch || imgMatch) {
                return {
                    id: desc.id,
                    componentUrl: prefix + desc.file,
                    minTimeoutMs: desc.minTimeoutMs,
                    persistent: desc.persistent === true && (!desc.persistentImagePattern || desc.persistentImagePattern.test(img))
                };
            }
        }
        return {
            id: "default",
            componentUrl: prefix + "Default.qml",
            minTimeoutMs: 0,
            persistent: false
        };
    }

    function translatedAppName(key) {
        if (typeof I18n === "undefined") return "";
        let name = I18n.t(key);
        return name && name !== key ? String(name).toLowerCase().trim() : "";
    }

    signal popupAdded(int uid, var notif)

    onSysPanelOpenChanged: {
        if (sysPanelOpen) {
            popupsModel.clear();
            _resolveCache = {};
        }
    }

    Timer {
        id: startupGraceTimer
        interval: 500
        running: true
        onTriggered: root.isStartup = false
    }

    function resolveApp(n) {
        if (!n) return { groupKey: "system", displayName: "System", icon: "", desktopEntry: null };

        let rawAppName = n.appName || "";
        let appName = rawAppName.toLowerCase().trim();
        appName = appName.replace(/\s*(canary|beta|nightly|-git|git|dev|development)\s*$/g, "");

        let desktopEntry = (n.desktopEntry || "").trim();
        let key = (desktopEntry + "|" + appName);
        if (_resolveCache[key] !== undefined) return _resolveCache[key];

        let entry = null;
        if (desktopEntry) {
            entry = DesktopEntries.byId(desktopEntry);
        }
        if (!entry && appName) {
            let alias = manualAliasTable[appName];
            if (alias) {
                entry = DesktopEntries.byId(alias);
            } else {
                entry = DesktopEntries.heuristicLookup(rawAppName);
            }
        }

        let resolved = {
            groupKey: entry ? entry.id : (appName || "system"),
            displayName: entry ? entry.name : (rawAppName || "System"),
            icon: n.appIcon || (entry ? entry.icon : ""),
            desktopEntry: entry
        };
        _resolveCache[key] = resolved;
        return resolved;
    }

    function markGroupRead(groupKey) {
        let changed = false;
        for (let i = 0; i < historyModel.count; i++) {
            let nData = historyModel.get(i);
            if (!nData) continue;
            let resolved = resolveApp(nData);
            let gKey = resolved.groupKey;
            if (nData.urgency === 2) {
                gKey += "_crit_" + nData.uid;
            }
            if (gKey === groupKey && !nData.read) {
                historyModel.setProperty(i, "read", true);
                changed = true;
            }
        }
        if (changed) rebuildGroups();
    }

    function markAsRead(uid) {
        let changed = false;
        for (let i = 0; i < historyModel.count; i++) {
            let nData = historyModel.get(i);
            if (nData && nData.uid === uid && !nData.read) {
                historyModel.setProperty(i, "read", true);
                changed = true;
                break;
            }
        }
        if (changed) rebuildGroups();
    }

    function rebuildGroups() {
        let groupedMap = {};
        let newOrder = [];

        for (let i = 0; i < historyModel.count; i++) {
            let nData = historyModel.get(i);
            if (!nData) continue;
            let n = root.liveNotifs[nData.uid] || nData.notif;
            let resolved = resolveApp(n || nData);
            let gKey = resolved.groupKey;

            if (nData.urgency === 2) {
                gKey += "_crit_" + nData.uid;
            }

            if (!groupedMap[gKey]) {
                groupedMap[gKey] = {
                    groupKey: gKey,
                    displayName: resolved.displayName,
                    icon: resolved.icon,
                    members: [],
                    count: 0,
                    unreadCount: 0,
                    latestSummary: nData.summary,
                    latestBody: nData.body,
                    latestTimestamp: (n && n.timestamp) ? n.timestamp : (nData.timestamp || Date.now())
                };
                newOrder.push(gKey);
            }

            let ts = (n && n.timestamp) ? n.timestamp : (nData.timestamp || Date.now());
            if (ts >= groupedMap[gKey].latestTimestamp) {
                groupedMap[gKey].latestTimestamp = ts;
                groupedMap[gKey].latestSummary = nData.summary;
                groupedMap[gKey].latestBody = nData.body;
            }

            groupedMap[gKey].members.push({
                "appName": nData.appName,
                "summary": nData.summary,
                "body": nData.body,
                "iconPath": nData.iconPath,
                "image": nData.image,
                "imagePath": nData.imagePath,
                "actionsJson": nData.actionsJson,
                "hasActions": nData.hasActions,
                "uid": nData.uid,
                "timestamp": ts,
                "urgency": nData.urgency,
                "read": nData.read
            });
            groupedMap[gKey].count = groupedMap[gKey].members.length;
            if (!nData.read) {
                groupedMap[gKey].unreadCount++;
            }
        }

        for (let i = groupedHistoryModel.count - 1; i >= 0; i--) {
            let item = groupedHistoryModel.get(i);
            if (!item || !groupedMap[item.groupKey]) {
                groupedHistoryModel.remove(i, 1);
            }
        }

        for (let i = 0; i < newOrder.length; i++) {
            let gKey = newOrder[i];
            let gData = groupedMap[gKey];
            let itemsJsonStr = JSON.stringify(gData.members);

            let existingIndex = -1;
            for (let j = 0; j < groupedHistoryModel.count; j++) {
                let item = groupedHistoryModel.get(j);
                if (item && item.groupKey === gKey) {
                    existingIndex = j;
                    break;
                }
            }

            let modelEntry = {
                "groupKey": gKey,
                "displayName": gData.displayName,
                "icon": gData.icon,
                "count": gData.count,
                "unreadCount": gData.unreadCount,
                "latestSummary": gData.latestSummary,
                "latestBody": gData.latestBody,
                "latestTimestamp": gData.latestTimestamp,
                "itemsJson": itemsJsonStr
            };

            if (existingIndex === -1) {
                groupedHistoryModel.insert(i, modelEntry);
            } else {
                if (existingIndex !== i && existingIndex < groupedHistoryModel.count && i < groupedHistoryModel.count) {
                    groupedHistoryModel.move(existingIndex, i, 1);
                }
                let item = groupedHistoryModel.get(i);
                if (item) {
                    if (item.displayName !== modelEntry.displayName) item.displayName = modelEntry.displayName;
                    if (item.icon !== modelEntry.icon) item.icon = modelEntry.icon;
                    if (item.count !== modelEntry.count) item.count = modelEntry.count;
                    if (item.unreadCount !== modelEntry.unreadCount) item.unreadCount = modelEntry.unreadCount;
                    if (item.latestSummary !== modelEntry.latestSummary) item.latestSummary = modelEntry.latestSummary;
                    if (item.latestBody !== modelEntry.latestBody) item.latestBody = modelEntry.latestBody;
                    if (item.latestTimestamp !== modelEntry.latestTimestamp) item.latestTimestamp = modelEntry.latestTimestamp;
                    if (item.itemsJson !== modelEntry.itemsJson) item.itemsJson = modelEntry.itemsJson;
                }
            }
        }
    }

    Connections {
        target: historyModel
        function onCountChanged() {
            if (!root._isBatchUpdating) {
                root.rebuildGroups();
            }
        }
    }

    function trimHistory() {
        while (historyModel.count > root.maxHistory) {
            let uid = historyModel.get(historyModel.count - 1).uid;
            let n = root.liveNotifs[uid];
            delete root.liveNotifs[uid];
            historyModel.remove(historyModel.count - 1, 1);
            if (n) n.expire();
        }
    }

    function clearNotifications(): void {
        root._isBatchUpdating = true;
        for (let key in root.liveNotifs) {
            let n = root.liveNotifs[key];
            if (n) {
                if (typeof n.dismiss === "function") {
                    n.dismiss();
                } else if (typeof n.close === "function") {
                    n.close();
                }
            }
        }
        root.liveNotifs = {};
        historyModel.clear();
        popupsModel.clear();
        groupedHistoryModel.clear();
        root._isBatchUpdating = false;
    }

    function dismissNotification(uid) {
        if (!historyModel || historyModel.count === 0) return;
        let n = root.liveNotifs[uid];
        delete root.liveNotifs[uid];

        if (n) {
            if (typeof n.dismiss === "function") n.dismiss();
            else if (typeof n.close === "function") n.close();
        }

        for (let i = 0; i < historyModel.count; i++) {
            let nData = historyModel.get(i);
            if (nData && nData.uid === uid) {
                historyModel.remove(i, 1);
                break;
            }
        }
    }

    function dismissGroup(groupKey) {
        if (!historyModel || historyModel.count === 0) return;
        root._isBatchUpdating = true;
        for (let i = historyModel.count - 1; i >= 0; i--) {
            let nData = historyModel.get(i);
            if (!nData) continue;
            let n = root.liveNotifs[nData.uid] || nData.notif;
            let resolved = resolveApp(n || nData);
            let gKey = resolved.groupKey;
            
            if (nData.urgency === 2) {
                gKey += "_crit_" + nData.uid;
            }

            if (gKey === groupKey) {
                delete root.liveNotifs[nData.uid];
                if (n) {
                    if (typeof n.dismiss === "function") n.dismiss();
                    else if (typeof n.close === "function") n.close();
                }
                if (i < historyModel.count) {
                    historyModel.remove(i, 1);
                }
            }
        }
        root._isBatchUpdating = false;
        rebuildGroups();
    }

    function invokeAction(n, identifier) {
        if (!n || !n.actions) return;
        let id = String(identifier || "");
        for (let i = 0; i < n.actions.length; i++) {
            if (n.actions[i].identifier === id) {
                n.actions[i].invoke();
                break;
            }
        }
        if (id.startsWith("open-folder:")) {
            let dir = "";
            try {
                dir = decodeURIComponent(id.substring(12));
            } catch (e) {}
            if (dir !== "") {
                AppMatcher.execDetached(["sh", "-c", "if command -v fily >/dev/null 2>&1; then exec fily \"$1\"; else exec xdg-open \"$1\"; fi", "sh", dir + "/"]);
            }
        } else if (id.startsWith("open-settings:")) {
            Quickshell.execDetached(["bash", Caching.fluxDir + "/scripts/settings.sh", "open", id.substring(14)]);
        }
    }

    property var _pendingFocus: null
    property bool _focusSubscribed: false

    function _windowKeysFor(source) {
        let keys = [];
        let add = function(k) {
            let c = AppMatcher.canonicalId(k);
            if (c !== "" && c !== "system" && keys.indexOf(c) === -1) keys.push(c);
        };
        if (!source) return keys;
        let resolved = resolveApp(source);
        if (resolved.desktopEntry && resolved.desktopEntry.id) add(resolved.desktopEntry.id);
        let de = String(source.desktopEntry || "").trim();
        if (de !== "") {
            add(de);
            add(AppMatcher.resolve(de));
        }
        let appName = String(source.appName || "").trim();
        if (appName !== "") {
            add(AppMatcher.resolve(appName));
            add(appName);
        }
        return keys;
    }

    function _windowMatches(win, keys) {
        if (!win) return false;
        let ids = [win.canonicalId, win.appKey, win.desktopId];
        for (let i = 0; i < ids.length; i++) {
            let c = AppMatcher.canonicalId(ids[i]);
            if (c !== "" && keys.indexOf(c) !== -1) return true;
        }
        return false;
    }

    function _pickWindow(req) {
        let wins = WindowTracker.windows || [];
        let matches = [];
        for (let i = 0; i < wins.length; i++) {
            if (root._windowMatches(wins[i], req.keys)) matches.push(wins[i]);
        }
        if (matches.length === 0) return null;
        let summary = String(req.summary || "").toLowerCase().trim();
        if (summary.length >= 3) {
            let byTitle = matches.filter(w => String(w.title || "").toLowerCase().indexOf(summary) !== -1);
            if (byTitle.length > 0) matches = byTitle;
        }
        matches.sort(function(a, b) {
            if (a.focused !== b.focused) return a.focused ? -1 : 1;
            return (b.lastFocus || 0) - (a.lastFocus || 0);
        });
        return matches[0];
    }

    function _tryPendingFocus() {
        let req = root._pendingFocus;
        if (!req || !req.ready || !req.delayElapsed) return;
        let win = root._pickWindow(req);
        if (!win) return;
        if (!win.focused) WindowTracker.focusWindow(win);
        let cb = req.onFocused;
        root._finishPendingFocus();
        if (typeof cb === "function") cb();
    }

    function _finishPendingFocus() {
        root._pendingFocus = null;
        focusDelayTimer.stop();
        focusTimeoutTimer.stop();
        if (root._focusSubscribed) {
            root._focusSubscribed = false;
            WindowTracker.unsubscribe();
        }
    }

    // Raises the window of the app that sent a notification. Apps cannot
    // raise themselves from a notification action on Wayland without an
    // activation token, so the shell does it. delayMs gives an invoked
    // action time to open or focus a window of its own first.
    function focusAppWindow(source, delayMs, onFocused) {
        let keys = root._windowKeysFor(source);
        if (keys.length === 0) return;
        let wasActive = WindowTracker.active;
        if (!root._focusSubscribed) {
            root._focusSubscribed = true;
            WindowTracker.subscribe();
        }
        let summary = source && source.summary !== "No Title" ? source.summary : "";
        root._pendingFocus = {
            keys: keys,
            summary: summary || "",
            onFocused: onFocused,
            ready: wasActive,
            delayElapsed: false
        };
        focusTimeoutTimer.restart();
        focusDelayTimer.interval = Math.max(1, delayMs || 0);
        focusDelayTimer.restart();
    }

    Timer {
        id: focusDelayTimer
        repeat: false
        onTriggered: {
            if (!root._pendingFocus) return;
            root._pendingFocus.delayElapsed = true;
            root._tryPendingFocus();
        }
    }

    Timer {
        id: focusTimeoutTimer
        interval: 1500
        repeat: false
        onTriggered: root._finishPendingFocus()
    }

    Connections {
        target: WindowTracker
        enabled: root._pendingFocus !== null
        function onUpdated() {
            if (!root._pendingFocus) return;
            root._pendingFocus.ready = true;
            root._tryPendingFocus();
        }
    }

    function removePopup(uid) {
        if (!popupsModel || popupsModel.count === 0) return;
        for (let i = popupsModel.count - 1; i >= 0; i--) {
            let p = popupsModel.get(i);
            if (!p) continue;
            let matches = (p.uid === uid || p.latestUid === uid);
            if (!matches && p.uidsJson) {
                try {
                    let uList = JSON.parse(p.uidsJson);
                    if (Array.isArray(uList) && uList.indexOf(uid) !== -1) {
                        matches = true;
                    }
                } catch (e) {}
            }
            if (matches) {
                if (i < popupsModel.count) {
                    popupsModel.remove(i, 1);
                }
                break;
            }
        }
    }

    NotificationServer {
        id: globalNotificationServer
        bodySupported: true
        actionsSupported: true
        imageSupported: true

        onNotification: (n) => {
            let now = Date.now();
            if (n.urgency !== 2 && now - root.lastNotifTime < 100) {
                return;
            }
            root.lastNotifTime = now;

            n.tracked = true;

            let extractedActions = [];
            if (n.actions) {
                for (let i = 0; i < n.actions.length; i++) {
                    extractedActions.push({
                        "id": n.actions[i].identifier || "",
                        "text": n.actions[i].text || n.actions[i].name || "Action"
                    });
                }
            }

            root.popupCounter++;
            let currentUid = root.popupCounter;
            root.liveNotifs[currentUid] = n;

            if (n.closed) {
                n.closed.connect(() => {
                    if (root.liveNotifs[currentUid]) {
                        delete root.liveNotifs[currentUid];
                        for (let i = 0; i < historyModel.count; i++) {
                            let item = historyModel.get(i);
                            if (item && item.uid === currentUid) {
                                historyModel.remove(i, 1);
                                break;
                            }
                        }
                    }
                });
            }

            let hasAct = extractedActions.length > 0;
            let resolved = resolveApp(n);

            let summaryText = n.summary !== "" ? n.summary : "No Title";
            let bodyText = n.body !== "" ? n.body : "";
            let imageVal = (n.image ? n.image.toString() : "") || (n.imagePath ? n.imagePath.toString() : "") || (n.appIcon ? n.appIcon.toString() : "");

            let notifData = {
                "appName":     n.appName !== "" ? n.appName : "System",
                "summary":     summaryText,
                "body":        bodyText,
                "iconPath":    n.appIcon !== "" ? n.appIcon : "",
                "image":       imageVal,
                "imagePath":   imageVal,
                "actionsJson": JSON.stringify(extractedActions),
                "hasActions":  hasAct,
                "uid":         currentUid,
                "desktopEntry": n.desktopEntry || "",
                "notif":       n,
                "timestamp":   now,
                "urgency":     n.urgency,
                "read":        false
            };

            root._isBatchUpdating = true;
            historyModel.insert(0, notifData);
            root.trimHistory();
            root._isBatchUpdating = false;
            root.rebuildGroups();

            if (!root.isStartup && !root.sysPanelOpen) {
                let newPopup = {
                    "uid":           currentUid,
                    "latestUid":     currentUid,
                    "uidsJson":      JSON.stringify([currentUid]),
                    "groupKey":      resolved.groupKey,
                    "appName":       resolved.displayName,
                    "displayName":   resolved.displayName,
                    "icon":          resolved.icon || notifData.iconPath,
                    "image":         imageVal,
                    "imagePath":     imageVal,
                    "summary":       summaryText,
                    "body":          bodyText,
                    "combinedBody":  bodyText,
                    "messagesJson":  JSON.stringify(bodyText !== "" ? [bodyText] : []),
                    "messagesCount": 1,
                    "iconPath":      notifData.iconPath,
                    "actionsJson":   JSON.stringify(extractedActions),
                    "hasActions":    hasAct,
                    "desktopEntry":  n.desktopEntry || "",
                    "notif":         n,
                    "urgency":       n.urgency,
                    "timestamp":     now
                };
                let newType = root.resolveType(newPopup);
                if (newType.persistent) {
                    for (let i = popupsModel.count - 1; i >= 0; i--) {
                        let old = popupsModel.get(i);
                        if (old && root.resolveType(old).id === newType.id) root.removePopup(old.uid);
                    }
                }
                popupsModel.insert(0, newPopup);
                root.popupAdded(currentUid, n);
            }
        }
    }
}
