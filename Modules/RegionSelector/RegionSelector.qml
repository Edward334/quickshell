import QtQuick
import Quickshell
import qs.Services

Scope {
    Variants {
        model: Quickshell.screens

        delegate: Loader {
            id: selectorLoader
            required property var modelData

            active: RegionSelectionService.active
            sourceComponent: RegionSelectionWindow {
                targetScreen: selectorLoader.modelData
            }
        }

        Connections {
            target: RegionSelectionService

            function onActiveChanged() {
                selectorLoader.active = RegionSelectionService.active;
            }
        }
    }
}
