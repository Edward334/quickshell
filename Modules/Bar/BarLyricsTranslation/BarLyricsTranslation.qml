import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import qs.Common
import qs.Services

Item {
    id: root

    implicitWidth: lyricContainer.visible ? lyricContainer.implicitWidth : 0
    implicitHeight: Sizes.barHeight - 8

    readonly property var player: MediaManager.active
    readonly property string trackTitle: player ? player.trackTitle : ""
    readonly property string trackArtist: player ? player.trackArtist : ""
    readonly property string playerName: player ? (player.identity || player.busName || "") : ""

    property var lyricsModel: []
    property int currentLineIndex: 0
    property string currentLoadedTitle: ""

    // Lyrics fetcher
    Process {
        id: lyricsFetcher
        command: ["python3", Paths.scriptPath("media", "lyrics_fetcher.py"), root.trackTitle, root.trackArtist, root.playerName]
        stdout: SplitParser {
            onRead: data => {
                try {
                    var json = JSON.parse(data)
                    if (json.length > 0) {
                        root.lyricsModel = json
                        root.currentLineIndex = 0
                        root.currentLoadedTitle = root.trackTitle
                    } else {
                        root.lyricsModel = []
                    }
                } catch (e) {
                    root.lyricsModel = []
                }
            }
        }
    }

    onTrackTitleChanged: triggerReload()

    function triggerReload() {
        if (lyricsFetcher.running) lyricsFetcher.running = false
        debounceTimer.restart()
    }

    Timer {
        id: debounceTimer
        interval: 300
        repeat: false
        onTriggered: {
            if (root.trackTitle !== "" && root.trackTitle !== root.currentLoadedTitle) {
                root.lyricsModel = []
                root.currentLineIndex = 0
                lyricsFetcher.running = true
            }
        }
    }

    // Sync timer
    Timer {
        interval: 100
        running: root.lyricsModel.length > 1 && root.player
        repeat: true
        onTriggered: {
            if (!root.player) return
            var rawPos = root.player.position
            var currentSec = (rawPos > 100000) ? (rawPos / 1000000) : rawPos
            var activeIdx = -1
            for (var i = 0; i < root.lyricsModel.length; i++) {
                if (root.lyricsModel[i].time <= (currentSec + 0.5)) activeIdx = i
                else break
            }
            if (activeIdx === -1) activeIdx = 0
            if (activeIdx !== root.currentLineIndex) {
                root.currentLineIndex = activeIdx
            }
        }
    }

    // UI - 只显示翻译
    Rectangle {
        id: lyricContainer
        anchors.fill: parent
        visible: root.lyricsModel.length > 0 && root.player && hasTranslation

        property bool hasTranslation: root.lyricsModel.length > 0 &&
                                      root.lyricsModel[root.currentLineIndex].translation !== ""

        color: Appearance.applyAlpha(Appearance.colors.colLayer0, 0.75)
        radius: 8

        implicitWidth: translationText.visible ? (translationText.implicitWidth + 24) : 0

        Text {
            id: translationText
            anchors.centerIn: parent
            visible: text !== ""
            text: root.lyricsModel.length > 0 ? (root.lyricsModel[root.currentLineIndex].translation || "") : ""
            color: Appearance.colors.colOnLayer0
            font.family: Sizes.fontFamily
            font.pixelSize: 13
            font.weight: Font.Medium
            opacity: 0.85

            Behavior on text {
                SequentialAnimation {
                    NumberAnimation {
                        target: translationText
                        property: "opacity"
                        to: 0.4
                        duration: 150
                    }
                    PropertyAction { target: translationText; property: "text" }
                    NumberAnimation {
                        target: translationText
                        property: "opacity"
                        to: 0.85
                        duration: 150
                    }
                }
            }
        }
    }
}
