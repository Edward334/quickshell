pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import Clavis.Niri 1.0
import qs.Common

Singleton {
    id: root

    component Notif: QtObject {
        id: wrapper

        required property int notificationId
        property int serverNotificationId: -1
        property Notification notification
        property list<var> actions: []
        property bool popup: false
        property bool isTransient: false
        property string appIcon: ""
        property string appName: ""
        property string body: ""
        property string desktopEntry: ""
        property string image: ""
        property string replaceKey: ""
        property string summary: ""
        property double time: Date.now()
        property string urgency: NotificationUrgency.Normal.toString()
        property Timer timer

        onNotificationChanged: {
            if (notification === null)
                root.detachNotification(notificationId);
        }
    }

    component NotifTimer: Timer {
        required property int notificationId
        interval: 7000
        running: true
        repeat: false

        onTriggered: {
            const index = root.list.findIndex((notif) => notif.notificationId === notificationId);
            const notifObject = root.list[index];
            if (!notifObject)
                return;

            if (notifObject.isTransient)
                root.discardNotification(notificationId);
            else
                root.timeoutNotification(notificationId);
            destroy();
        }
    }

    readonly property string notificationsDir: Quickshell.env("HOME") + "/.cache/quickshell/notifications"
    readonly property string filePath: notificationsDir + "/notifications.json"
    readonly property bool silent: UiPreferences.dndEnabled
    readonly property bool popupInhibited: silent || (WidgetState.leftSidebarOpen && WidgetState.leftSidebarView === "info")
    readonly property bool hasNotifs: popupList.length > 0

    property int unread: 0
    property int idOffset: 0
    property list<Notif> list: []
    property var popupList: list.filter((notif) => notif !== null && notif.popup).sort((a, b) => b.time - a.time)
    property var latestTimeForApp: ({})
    property var groupsByAppName: groupsForList(root.list)
    property var popupGroupsByAppName: groupsForList(root.popupList)
    property list<string> appNameList: appNameListForGroups(root.groupsByAppName)
    property list<string> popupAppNameList: appNameListForGroups(root.popupGroupsByAppName)

    signal notify(notification: var)
    signal discard(id: int)
    signal discardAll()
    signal timeout(id: var)
    signal initDone()

    function sanitizeNotificationIcon(appName, appIcon) {
        const name = String(appName || "").toLowerCase();
        const icon = String(appIcon || "");
        if ((name === "niri" || name === "screenshot")
                && /screenshot|screenshots/i.test(icon))
            return "";
        return icon;
    }

    Component { id: notifComponent; Notif {} }
    Component { id: notifTimerComponent; NotifTimer {} }

    Component.onCompleted: ensureStoreDir.running = true

    onListChanged: {
        const nextLatest = {};
        root.list.forEach((notif) => {
            if (!notif)
                return;
            if (!nextLatest[notif.appName] || notif.time > nextLatest[notif.appName])
                nextLatest[notif.appName] = notif.time;
        });
        root.latestTimeForApp = nextLatest;
    }

    Process {
        id: ensureStoreDir
        command: ["mkdir", "-p", root.notificationsDir]
        running: false
        onExited: root.refresh()
    }

    NotificationServer {
        id: notifServer
        actionsSupported: true
        bodyHyperlinksSupported: true
        bodyImagesSupported: true
        bodyMarkupSupported: true
        bodySupported: true
        imageSupported: true
        keepOnReload: false
        persistenceSupported: true

        onNotification: (notification) => {
            notification.tracked = true;

            const now = Date.now();
            const replaceKey = root.replaceKeyForNotification(notification);
            root.removeNotificationsByReplaceKey(replaceKey);
            root.idOffset++;
            const appName = notification.appName || notification.desktopEntry || qsTr("系统");
            const newNotifObject = notifComponent.createObject(root, {
                "notificationId": root.idOffset,
                "serverNotificationId": notification.id,
                "notification": notification,
                "actions": root.actionsForNotification(notification),
                "appIcon": root.sanitizeNotificationIcon(appName, notification.appIcon || notification.desktopEntry || ""),
                "appName": appName,
                "body": notification.body || "",
                "desktopEntry": notification.desktopEntry || "",
                "image": notification.image || "",
                "isTransient": notification.hints ? notification.hints.transient : false,
                "replaceKey": replaceKey,
                "summary": notification.summary || notification.appName || qsTr("通知"),
                "time": now,
                "urgency": notification.urgency ? notification.urgency.toString() : NotificationUrgency.Normal.toString(),
            });

            if (!root.popupInhibited) {
                newNotifObject.popup = true;
                if (notification.expireTimeout !== 0) {
                    newNotifObject.timer = notifTimerComponent.createObject(root, {
                        "notificationId": newNotifObject.notificationId,
                        "interval": notification.expireTimeout < 0 ? 7000 : notification.expireTimeout,
                    });
                }
                root.unread++;
            }

            root.list = [...root.list, newNotifObject];
            root.trimPopupList(3);
            root.saveNotifications();
            root.notify(newNotifObject);
        }
    }

    FileView {
        id: notifFileView
        path: root.filePath

        onLoaded: {
            try {
                const fileContents = notifFileView.text();
                const loaded = JSON.parse(fileContents && fileContents.trim() !== "" ? fileContents : "[]");
                if (!Array.isArray(loaded)) {
                    root.list = [];
                    root.initDone();
                    return;
                }

                let maxId = 0;
                root.list = loaded.map((notif) => {
                    const notificationId = Number(notif.notificationId || notif.id || 0);
                    maxId = Math.max(maxId, notificationId);
                    const appName = notif.appName || qsTr("系统");
                    return notifComponent.createObject(root, {
                        "notificationId": notificationId,
                        "actions": [],
                        "appIcon": root.sanitizeNotificationIcon(appName, notif.appIcon || ""),
                        "appName": appName,
                        "body": notif.body || "",
                        "desktopEntry": notif.desktopEntry || "",
                        "image": notif.image || "",
                        "replaceKey": notif.replaceKey || root.replaceKeyForValues(notif.appName || "System", notif.summary || notif.appName || "Notification"),
                        "summary": notif.summary || notif.appName || qsTr("通知"),
                        "time": Number(notif.time) || Date.now(),
                        "urgency": notif.urgency || NotificationUrgency.Normal.toString(),
                    });
                });
                root.idOffset = maxId;
                root.saveNotifications();
                root.initDone();
            } catch (error) {
                console.log("NotificationManager failed to load history:", error);
                root.list = [];
                root.idOffset = 0;
                root.initDone();
            }
        }

        onLoadFailed: (error) => {
            if (error === FileViewError.FileNotFound) {
                root.list = [];
                root.saveNotifications();
                root.initDone();
            } else {
                console.log("NotificationManager failed to load notification file:", error);
                root.initDone();
            }
        }
    }

    function notifToJSON(notif) {
        return {
            "notificationId": notif.notificationId,
            "actions": notif.actions,
            "appIcon": notif.appIcon,
            "appName": notif.appName,
            "body": notif.body,
            "desktopEntry": notif.desktopEntry,
            "image": notif.image,
            "replaceKey": notif.replaceKey,
            "summary": notif.summary,
            "time": notif.time,
            "urgency": notif.urgency,
        };
    }

    function stringifyList(notifications) {
        return JSON.stringify(notifications.map((notif) => root.notifToJSON(notif)), null, 2);
    }

    function actionsForNotification(notification) {
        if (!notification || !notification.actions)
            return [];
        return notification.actions.map((action) => ({
            "identifier": action.identifier,
            "text": action.text,
        }));
    }

    function replaceKeyForValues(appName, summary) {
        return `${appName || "System"}\u001f${summary || ""}`;
    }

    function replaceKeyForNotification(notification) {
        if (!notification)
            return root.replaceKeyForValues("System", "");
        const appName = notification.appName || notification.desktopEntry || "System";
        const summary = notification.summary || notification.appName || notification.desktopEntry || "";
        return root.replaceKeyForValues(appName, summary);
    }

    function refresh() {
        notifFileView.reload();
    }

    function saveNotifications() {
        notifFileView.setText(root.stringifyList(root.list));
    }

    function appNameListForGroups(groups) {
        return Object.keys(groups).sort((a, b) => groups[b].time - groups[a].time);
    }

    function groupsForList(notifications) {
        const groups = {};
        notifications.forEach((notif) => {
            if (!notif)
                return;
            const appName = notif.appName || qsTr("系统");
            if (!groups[appName]) {
                groups[appName] = {
                    appName,
                    appIcon: notif.appIcon,
                    notifications: [],
                    time: 0,
                };
            }
            groups[appName].notifications.push(notif);
            groups[appName].time = root.latestTimeForApp[appName] || notif.time;
            if (!groups[appName].appIcon && notif.appIcon)
                groups[appName].appIcon = notif.appIcon;
        });
        return groups;
    }

    function triggerListChange() {
        root.list = root.list.slice(0);
    }

    function trimPopupList(maxCount) {
        const popups = root.list.filter((notif) => notif !== null && notif.popup).sort((a, b) => b.time - a.time);
        for (let i = maxCount; i < popups.length; i++)
            popups[i].popup = false;
        if (popups.length > maxCount)
            root.triggerListChange();
    }

    function setSilent(value) {
        UiPreferences.setDndEnabled(value);
    }

    function markAllRead() {
        root.unread = 0;
    }

    function removeByNotifId(targetId) {
        root.timeoutNotification(targetId);
    }

    function detachNotification(id) {
        const index = root.list.findIndex((notif) => notif.notificationId === id);
        if (index === -1)
            return;

        const notif = root.list[index];
        if (notif.timer)
            notif.timer.stop();
        notif.popup = false;
        notif.actions = [];
        notif.serverNotificationId = -1;
        root.triggerListChange();
        root.saveNotifications();
    }

    function removeNotificationsByReplaceKey(replaceKey) {
        let changed = false;
        for (let i = root.list.length - 1; i >= 0; i--) {
            const notif = root.list[i];
            if (!notif || notif.replaceKey !== replaceKey)
                continue;
            if (notif.timer)
                notif.timer.stop();
            root.list.splice(i, 1);
            changed = true;
        }

        if (changed)
            root.triggerListChange();
    }

    function discardNotification(id) {
        const index = root.list.findIndex((notif) => notif.notificationId === id);
        const notifObject = index !== -1 ? root.list[index] : null;
        const serverNotificationId = notifObject ? notifObject.serverNotificationId : -1;
        const notifServerIndex = serverNotificationId !== -1
            ? notifServer.trackedNotifications.values.findIndex((notif) => notif.id === serverNotificationId)
            : -1;
        if (index !== -1) {
            const notif = root.list[index];
            if (notif.timer)
                notif.timer.stop();
            root.list.splice(index, 1);
            root.triggerListChange();
            root.saveNotifications();
        }
        if (notifServerIndex !== -1)
            notifServer.trackedNotifications.values[notifServerIndex].dismiss();
        root.discard(id);
    }

    function discardAllNotifications() {
        root.list.forEach((notif) => {
            if (notif.timer)
                notif.timer.stop();
        });
        root.list = [];
        notifServer.trackedNotifications.values.forEach((notif) => notif.dismiss());
        root.saveNotifications();
        root.discardAll();
    }

    function cancelTimeout(id) {
        const index = root.list.findIndex((notif) => notif.notificationId === id);
        if (index !== -1 && root.list[index].timer)
            root.list[index].timer.stop();
    }

    function timeoutNotification(id) {
        const index = root.list.findIndex((notif) => notif.notificationId === id);
        if (index !== -1) {
            if (root.list[index].timer)
                root.list[index].timer.stop();
            root.list[index].popup = false;
            root.triggerListChange();
        }
        root.timeout(id);
    }

    function timeoutAll() {
        root.popupList.forEach((notif) => {
            if (!notif)
                return;
            root.timeout(notif.notificationId);
            if (notif.timer)
                notif.timer.stop();
            notif.popup = false;
        });
        root.triggerListChange();
    }

    function normalizedAppKey(value) {
        return String(value || "")
            .toLowerCase()
            .replace(/\.desktop$/, "")
            .replace(/[^a-z0-9]/g, "");
    }

    function appKeyVariants(value) {
        const raw = String(value || "").toLowerCase();
        const basename = raw.split(/[\\/]/).pop().replace(/\.(png|svg|xpm|desktop)$/, "");
        const normalized = root.normalizedAppKey(basename);
        const variants = normalized.length > 0 ? [normalized] : [];
        const aliases = {
            "微信": ["wechat", "weixin"],
            "qq": ["qq"],
            "腾讯qq": ["qq"],
            "telegramdesktop": ["telegram", "orgtelegramdesktop"],
            "msteams": ["teams", "microsoftteams"],
            "microsoftteams": ["teams", "microsoftteams"],
            "discord": ["discord", "comdiscordappdiscord"],
        };
        if (aliases[raw])
            aliases[raw].forEach((alias) => variants.push(alias));
        return variants.filter((key, index, values) => values.indexOf(key) === index);
    }

    function trackedNotificationFor(notifObject) {
        if (!notifObject || notifObject.serverNotificationId === -1)
            return null;
        const index = notifServer.trackedNotifications.values.findIndex(
            (notif) => notif.id === notifObject.serverNotificationId);
        return index === -1 ? null : notifServer.trackedNotifications.values[index];
    }

    function focusNotificationWindow(notifObject) {
        const ignoredKeys = ["", "system", "notification", "notifications"];
        const keys = [];
        [notifObject.desktopEntry, notifObject.appName, notifObject.appIcon].forEach((value) => {
            root.appKeyVariants(value).forEach((key) => {
                if (!ignoredKeys.includes(key) && !keys.includes(key))
                    keys.push(key);
            });
        });
        if (keys.length === 0)
            return false;

        const windows = Niri.searchWindows("");
        let bestWindow = null;
        let bestScore = 0;
        windows.forEach((window) => {
            const appId = root.normalizedAppKey(window.appId);
            const appName = root.normalizedAppKey(window.appName);
            const title = root.normalizedAppKey(window.title);
            keys.forEach((key) => {
                let score = 0;
                if (appId === key || appName === key)
                    score = 100;
                else if ((appId !== "" && (appId.includes(key) || key.includes(appId)))
                         || (appName !== "" && (appName.includes(key) || key.includes(appName))))
                    score = 60;
                else if (key.length >= 3 && title.includes(key))
                    score = 20;
                if (score > bestScore) {
                    bestScore = score;
                    bestWindow = window;
                }
            });
        });
        return bestWindow !== null && Niri.focusWindow(bestWindow.id);
    }

    function activateNotification(id) {
        const index = root.list.findIndex((notif) => notif.notificationId === id);
        if (index === -1)
            return false;

        const notifObject = root.list[index];
        const tracked = root.trackedNotificationFor(notifObject);
        const defaultAction = tracked && tracked.actions
            ? tracked.actions.find((action) => action.identifier === "default")
            : null;
        let activated = false;
        if (defaultAction) {
            try {
                defaultAction.invoke();
                activated = true;
            } catch (error) {
                console.log("Notification default action failed:", error);
            }
        }

        // The notification action may open a new window asynchronously. Focus an
        // existing matching window immediately as a reliable fallback.
        activated = root.focusNotificationWindow(notifObject) || activated;

        if (activated)
            root.discardNotification(id);
        else
            root.timeoutNotification(id);
        return activated;
    }

    function attemptInvokeAction(id, notifIdentifier) {
        const index = root.list.findIndex((notif) => notif.notificationId === id);
        const notifObject = index !== -1 ? root.list[index] : null;
        const tracked = root.trackedNotificationFor(notifObject);
        if (tracked) {
            const action = tracked.actions.find((candidate) => candidate.identifier === notifIdentifier);
            if (action)
                action.invoke();
        }
        root.discardNotification(id);
    }
}
