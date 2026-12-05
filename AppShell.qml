import QtQuick
import Quickshell
import Quickshell.Io
import Clavis.WeatherMap 1.0
import qs.Common
import qs.Modules.Bar
import qs.Modules.Keystone
import qs.Modules.Launcher
import qs.Modules.Lock
import qs.Modules.RegionSelector
import qs.Modules.Sidebars
import qs.Modules.Wallpaper
import qs.Services

Item {
    id: root

    Component.onCompleted: {
        I18nService.initialize();
        WallpaperService.primaryInstance = true;
        AwwwWallpaperService.primaryInstance = true;
    }

    WallpaperBackground {}

    Bar {
        onAssistantRequested: screenName => root.toggleAssistant(screenName)
    }

    function closeAssistant(): string {
        if (WidgetState.assistantOpen)
            WidgetState.qsOpen = false;
        return "CLOSED";
    }

    function openAssistant(screenName: string): string {
        if (lockLoader.item && lockLoader.item.isLocked())
            return "LOCKED";
        WidgetState.qsScreenName = screenName || (Brightness.activeScreen
            ? Brightness.activeScreen.name : "");
        WidgetState.qsView = "assistant";
        WidgetState.qsOpen = true;
        return "OPEN";
    }

    function toggleAssistant(screenName: string): string {
        return WidgetState.assistantOpen ? root.closeAssistant() : root.openAssistant(screenName);
    }

    IpcHandler {
        target: "assistant"

        function toggle(): string { return root.toggleAssistant(""); }
        function open(): string { return root.openAssistant(""); }
        function close(): string { return root.closeAssistant(); }
    }

    Keystone {}

    RegionSelector {}

    SidebarHostWindow {}

    // Keep lock and launcher trees out of the first render. They are loaded
    // synchronously only when a lock or launcher action actually needs them.
    Loader {
        id: lockWarmupLoader
        active: false
        sourceComponent: LockWarmup {}
    }

    Timer {
        interval: 1500
        running: true
        repeat: false
        onTriggered: lockWarmupLoader.active = true
    }

    Loader {
        id: lockLoader
        active: false
        sourceComponent: Lock {}
    }

    function ensureLock() {
        if (!lockLoader.active)
            lockLoader.active = true;
        if (!lockWarmupLoader.active)
            lockWarmupLoader.active = true;
        return lockLoader.item;
    }

    Connections {
        target: IdleService

        function onLockRequested() {
            root.closeAssistant();
            const locker = root.ensureLock();
            IdleService.reportLockResult(locker
                ? locker.open() : "LOCK_UNAVAILABLE");
        }
    }

    IpcHandler {
        target: "lock"

        function open() {
            root.closeAssistant();
            const locker = root.ensureLock();
            return locker ? locker.open() : "LOCK_UNAVAILABLE";
        }

        function isLocked() {
            const locker = root.ensureLock();
            return locker ? locker.isLocked() : false;
        }
    }

    Loader {
        id: launcherLoader
        active: false
        sourceComponent: LauncherWindow {}
    }

    function ensureLauncher() {
        if (!launcherLoader.active)
            launcherLoader.active = true;
        return launcherLoader.item;
    }

    IpcHandler {
        target: "spotlight"

        function toggle(): string {
            const launcher = root.ensureLauncher();
            if (!launcher)
                return "LOADING";
            launcher.toggleWindow();
            return launcher.windowPhase.toUpperCase();
        }

        function open(): string {
            const launcher = root.ensureLauncher();
            if (!launcher)
                return "LOADING";
            launcher.openSpotlight();
            return launcher.windowPhase.toUpperCase();
        }

        function close(): string {
            const launcher = root.ensureLauncher();
            if (!launcher)
                return "LOADING";
            launcher.requestClose();
            return launcher.windowPhase.toUpperCase();
        }

        function web(): string {
            const launcher = root.ensureLauncher();
            if (!launcher)
                return "LOADING";
            launcher.openSpotlight();
            launcher.enterWeb();
            return "WEB";
        }

        function openMode(mode: string): string {
            const launcher = root.ensureLauncher();
            if (!launcher)
                return "LOADING";
            if (launcher.normalizedMode(mode || "") === "")
                return "INVALID_MODE";
            launcher.openSpotlight(mode);
            return String(mode).toUpperCase();
        }
    }

    IpcHandler {
        target: "wallpaper"

        function set(path: string): string {
            return WallpaperService.setWallpaper(path || "", "", true)
                ? "OK" : "INVALID";
        }

        function setForScreen(path: string, screenName: string): string {
            return WallpaperService.setWallpaper(
                path || "", screenName || "", true)
                ? "OK" : "INVALID";
        }

        function clear(): string {
            return WallpaperService.clearWallpaper("", true)
                ? "OK" : "INVALID";
        }

        function clearForScreen(screenName: string): string {
            return WallpaperService.clearWallpaper(screenName || "", true)
                ? "OK" : "INVALID";
        }

        function previous(): string {
            return WallpaperService.cyclePrevious(true) ? "OK" : "PENDING";
        }

        function next(): string {
            return WallpaperService.cycleNext(true) ? "OK" : "PENDING";
        }

        function random(): string {
            return WallpaperService.cycleRandom(true) ? "OK" : "PENDING";
        }

        function setFolder(path: string): string {
            return WallpaperService.setWallpaperFolder(path || "", true)
                ? "OK" : "INVALID";
        }
    }

    IpcHandler {
        target: "weather-map"

        function reloadCredentials(): string {
            WeatherMapPlugin.reloadCredentials()
            return "RELOADING"
        }

        function mapTilerStatus(): string {
            return WeatherMapPlugin.mapTilerStatus
        }
    }
}
