pragma Singleton

import QtQuick

QtObject {
    id: root

    property bool qsOpen: false
    property string qsView: "settings"
    property string qsScreenName: ""
    readonly property bool assistantOpen: qsOpen && qsView === "assistant"

    property bool leftSidebarOpen: false
    property string leftSidebarView: "info"

    onQsOpenChanged: {
        if (!qsOpen)
            qsScreenName = "";
    }

    function closeAllPopups() {
        qsOpen = false;
        leftSidebarOpen = false;
    }
}
