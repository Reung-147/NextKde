import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import Quickshell
import Quickshell.Wayland
import qs.desktop.modules.bar
import qs.desktop.modules.dock
import qs.desktop.modules.common
import "../../../shared/qml/i18n"

// Persistent details fallback for desktop cards and the Bar date cluster.
// Data stays in the existing host snapshots; no additional polling or IPC.
PersistentPanelWindow {
    id: popup
    objectName: "widget-details-popup"

    property string kind: "clock"
    readonly property string heading: kind === "system" ? I18n.tr("System")
        : kind === "activity" ? I18n.tr("Activity") : I18n.tr("Clock")
    property Item anchorItem: null
    property bool requestedOpen: false
    property double openedAt: 0
    property double suppressToggleUntil: 0
    readonly property bool interactive: popupMotion.interactive
    implicitWidth: Math.min(380, (targetScreen?.width ?? 1920) - 24)
    implicitHeight: Math.min(580, (targetScreen?.height ?? 1080) - 80)
    motion: PopupMotion { id: popupMotion }
    panelEdge: "top"
    panelOffset: 48
    panelCenter: (targetScreen?.width ?? 1920) / 2

    function showFor(item, detailKind) {
        if (Date.now() < suppressToggleUntil) return
        if (requestedOpen && anchorItem === item && kind === detailKind) { hide(); return }
        anchorItem = item
        kind = detailKind
        const point = item.mapToGlobal(item.width / 2, item.height)
        panelCenter = point.x - (targetScreen?.x ?? 0)
        panelOffset = Math.max(40, Math.min(point.y - (targetScreen?.y ?? 0) + 8,
            (targetScreen?.height ?? 1080) - implicitHeight - 16))
        requestedOpen = true
    }
    function hide() { requestedOpen = false }
    function dismissOutside(x, y, timestamp) {
        if (!requestedOpen || Number(timestamp) <= openedAt) return
        if (x < globalX || x > globalX + width || y < globalY || y > globalY + height) {
            suppressToggleUntil = Date.now() + 350
            hide()
        }
    }
    onRequestedOpenChanged: {
        if (requestedOpen) { openedAt = Date.now(); popupMotion.open() }
        else popupMotion.close()
    }
    onClosed: { requestedOpen = false; popupMotion.reset() }
    Shortcut { sequence: "Escape"; enabled: popup.requestedOpen; onActivated: popup.hide() }
    Connections {
        target: WindowService
        function onGlobalPointerPressed(x, y, button, timestamp) { popup.dismissOutside(x, y, timestamp) }
        function onActiveWindowIdChanged() { popup.hide() }
    }
    Connections {
        target: ContextMenuCoordinator
        function onActiveMenuChanged() { if (ContextMenuCoordinator.activeMenu) popup.hide() }
    }
    PanelWindow {
        id: dismissalCatcher
        objectName: "widget-details-backdrop"
        screen: popup.targetScreen
        visible: popup.requestedOpen && ScreenLifecycle.outputAvailable
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "kos-widget-details-backdrop"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        anchors { top: true; bottom: true; left: true; right: true }
        // A persistent panel was mapped before this catcher: leave its exact
        // rectangle out of the input mask, independent of surface stacking.
        mask: Region {
            item: catcherArea
            Region {
                x: popup.globalX - (popup.targetScreen?.x ?? 0)
                y: popup.globalY - (popup.targetScreen?.y ?? 0)
                width: popup.width
                height: popup.height
                intersection: Intersection.Subtract
            }
        }
        MouseArea {
            id: catcherArea
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onPressed: { popup.suppressToggleUntil = Date.now() + 350; popup.hide() }
        }
    }

    Connections {
        target: ScreenLifecycle
        function onOutputAvailableChanged() { if (!ScreenLifecycle.outputAvailable) popup.hide() }
        function onSessionLockedChanged() { if (ScreenLifecycle.sessionLocked) popup.hide() }
    }

    BackgroundEffect.blurRegion: (requestedOpen || popupMotion.progress > 0) && AppearanceTokens.surface.usesBackdrop
        ? surface.blurRegion : null

    ControlCenterGlass {
        id: surface
        anchors.fill: parent
        radius: AppearanceTokens.widget.radius

        Loader {
            id: bodyLoader
            anchors.fill: parent
            anchors.margins: 20
            active: true
            focus: true
            onLoaded: item.forceActiveFocus()
            sourceComponent: detailsBody
        }
    }

    component DetailText: GlassText {
        outlineEnabled: false
    }

    component DetailButton: Controls.Button {
        id: button
        implicitWidth: Math.max(32, contentItem.implicitWidth + 20)
        implicitHeight: 32
        contentItem: DetailText {
            text: button.text
            color: surface.foregroundColor
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            font.pixelSize: 13
        }
        background: Rectangle {
            radius: 10
            color: Qt.rgba(surface.foregroundColor.r, surface.foregroundColor.g,
                surface.foregroundColor.b, button.down ? 0.18 : button.hovered ? 0.12 : 0.06)
        }
    }

    Component {
        id: detailsBody
        ColumnLayout {
            id: body
            objectName: "widget-details-body"
            focus: true
            Keys.onEscapePressed: popup.hide()
            spacing: 14
            property var metrics: ({})
            property var activity: ({})
            property date now: new Date()
            Binding { target: body; property: "metrics"; value: WidgetHostService.system; when: popup.requestedOpen; restoreMode: Binding.RestoreNone }
            Binding { target: body; property: "activity"; value: WidgetHostService.activity; when: popup.requestedOpen; restoreMode: Binding.RestoreNone }
            Binding { target: body; property: "now"; value: new Date(WidgetHostService.clock.timestampMs); when: popup.requestedOpen; restoreMode: Binding.RestoreNone }
            property date month: new Date(now.getFullYear(), now.getMonth(), 1)
            readonly property color ink: surface.foregroundColor
            readonly property color secondaryInk: Qt.rgba(ink.r, ink.g, ink.b, 0.65)
            readonly property bool ready: popup.kind === "system" ? metrics.status === "ready"
                : popup.kind === "activity" ? activity.status === "ready" : true

            function duration(seconds) {
                const minutes = Math.floor(Math.max(0, seconds || 0) / 60)
                return I18n.tr("%1 h %2 min").arg(Math.floor(minutes / 60)).arg(minutes % 60)
            }
            function bytes(value) { return (value / 1073741824).toFixed(1) + " GiB" }
            function changeMonth(delta) {
                month = new Date(month.getFullYear(), month.getMonth() + delta, 1)
            }

            RowLayout {
                Layout.fillWidth: true
                DetailText {
                    Layout.fillWidth: true
                    text: popup.heading
                    color: body.ink
                    font { pixelSize: 20; weight: Font.DemiBold }
                }
            }

            Flickable {
                Layout.fillWidth: true
                Layout.fillHeight: true
                id: scrollView
                contentWidth: width
                contentHeight: detailColumn.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                Connections {
                    target: popup
                    function onRequestedOpenChanged() {
                        if (popup.requestedOpen) scrollView.contentY = 0
                    }
                }
                clip: true

                Column {
                    id: detailColumn
                    width: scrollView.width
                    spacing: 16

                    Column {
                        width: parent.width
                        visible: popup.kind === "clock"
                        spacing: 8
                        DeskClockFace {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 116
                            height: width
                            date: body.now
                            faceColor: Qt.rgba(body.ink.r, body.ink.g, body.ink.b, 0.06)
                            numeralColor: body.ink
                            markColor: body.ink
                        }
                        DetailText {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: Qt.formatTime(body.now, "HH:mm:ss")
                            color: body.ink
                            font { pixelSize: 30; weight: Font.Light }
                        }
                        DetailText {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: I18n.fmt(body.now, I18n.tr("dddd, MMMM d"))
                            color: body.secondaryInk
                            font.pixelSize: 13
                        }
                        RowLayout {
                            width: parent.width
                            DetailButton {
                                text: "‹"
                                Accessible.name: I18n.tr("Previous month")
                                onClicked: body.changeMonth(-1)
                            }
                            DetailText {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: I18n.fmt(body.month, I18n.tr("MMMM yyyy"))
                                color: body.ink
                                font { pixelSize: 15; weight: Font.DemiBold }
                            }
                            DetailButton {
                                text: "›"
                                Accessible.name: I18n.tr("Next month")
                                onClicked: body.changeMonth(1)
                            }
                        }
                        Grid {
                            width: parent.width
                            columns: 7
                            Repeater {
                                model: 7
                                DetailText {
                                    required property int index
                                    width: parent.width / 7
                                    height: 26
                                    horizontalAlignment: Text.AlignHCenter
                                    text: I18n.fmt(new Date(2024, 0, 1 + index), "ddd")
                                    color: body.secondaryInk
                                    font.pixelSize: 11
                                }
                            }
                            Repeater {
                                model: 42
                                Rectangle {
                                    required property int index
                                    readonly property int day: index - (body.month.getDay() + 6) % 7 + 1
                                    readonly property int days: new Date(body.month.getFullYear(), body.month.getMonth() + 1, 0).getDate()
                                    readonly property bool today: day === body.now.getDate()
                                        && body.month.getMonth() === body.now.getMonth()
                                        && body.month.getFullYear() === body.now.getFullYear()
                                    width: parent.width / 7
                                    height: 29
                                    radius: 10
                                    color: today ? AppearanceTokens.colors.primary : "transparent"
                                    DetailText {
                                        anchors.centerIn: parent
                                        text: parent.day > 0 && parent.day <= parent.days ? parent.day : ""
                                        color: parent.today ? AppearanceTokens.colors.primaryForeground : body.ink
                                        font.pixelSize: 13
                                    }
                                }
                            }
                        }
                        RowLayout {
                            width: parent.width
                            DetailButton {
                                text: I18n.tr("Today")
                                onClicked: body.month = new Date(body.now.getFullYear(), body.now.getMonth(), 1)
                            }
                            Item { Layout.fillWidth: true }
                            DetailButton {
                                text: I18n.tr("Open Calendar")
                                onClicked: {
                                    WidgetHostService.invokeAction("app.open-calendar", {view: "today"})
                                    popup.hide()
                                }
                            }
                        }
                    }

                    DetailText {
                        width: parent.width
                        visible: !body.ready
                        text: I18n.tr("Data is unavailable. Waiting for the data service…")
                        color: body.secondaryInk
                        wrapMode: Text.WordWrap
                        font.pixelSize: 14
                    }

                    Column {
                        width: parent.width
                        visible: popup.kind === "system" && body.ready
                        spacing: 12
                        Repeater {
                            model: [
                                {label: "CPU", value: Math.round(body.metrics.cpuUsage * 100) + "%", ratio: body.metrics.cpuUsage},
                                {label: I18n.tr("Memory"), value: body.metrics.memoryTotalBytes > 0
                                    ? body.bytes(body.metrics.memoryUsedBytes) + " / " + body.bytes(body.metrics.memoryTotalBytes) : "—",
                                    ratio: body.metrics.memoryTotalBytes > 0 ? body.metrics.memoryUsedBytes / body.metrics.memoryTotalBytes : 0},
                                {label: I18n.tr("Storage"), value: body.metrics.diskTotalBytes > 0
                                    ? body.bytes(body.metrics.diskUsedBytes) + " / " + body.bytes(body.metrics.diskTotalBytes) : "—",
                                    ratio: body.metrics.diskTotalBytes > 0 ? body.metrics.diskUsedBytes / body.metrics.diskTotalBytes : 0},
                                {label: I18n.tr("Average frequency"), value: body.metrics.cpuFrequencyMhz > 0 ? Math.round(body.metrics.cpuFrequencyMhz) + " MHz" : "—", ratio: -1},
                                {label: I18n.tr("Temperature"), value: body.metrics.temperatureMilliC >= 0 ? Math.round(body.metrics.temperatureMilliC / 1000) + " °C" : "—", ratio: -1}
                            ]
                            Rectangle {
                                required property var modelData
                                width: parent.width
                                height: 72
                                radius: 16
                                color: Qt.rgba(body.ink.r, body.ink.g, body.ink.b, 0.05)
                                Column {
                                    anchors { fill: parent; margins: 14 }
                                    spacing: 6
                                    DetailText { text: modelData.label; color: body.secondaryInk; font.pixelSize: 12 }
                                    DetailText { text: modelData.value; color: body.ink; font.pixelSize: 16 }
                                    Rectangle {
                                        width: parent.width
                                        height: 3
                                        radius: 2
                                        visible: modelData.ratio >= 0
                                        color: Qt.rgba(body.ink.r, body.ink.g, body.ink.b, 0.08)
                                        Rectangle {
                                            height: parent.height
                                            width: parent.width * Math.max(0, Math.min(1, modelData.ratio))
                                            radius: 2
                                            color: AppearanceTokens.colors.primary
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Column {
                        width: parent.width
                        visible: popup.kind === "activity" && body.ready
                        spacing: 6
                        DetailText {
                            text: I18n.tr("Uptime: %1").arg(body.duration(body.activity.todayUptimeSeconds))
                            color: body.ink
                            font { pixelSize: 18; weight: Font.DemiBold }
                        }
                        DetailText { text: I18n.tr("Last 14 days"); color: body.secondaryInk; font.pixelSize: 12 }
                        Row {
                            width: parent.width
                            height: 64
                            spacing: 4
                            Repeater {
                                model: (body.activity.recentUptimeDays ?? []).slice(-14)
                                Rectangle {
                                    required property var modelData
                                    width: (parent.width - 13 * 4) / 14
                                    height: Math.max(3, parent.height * Math.min(1, modelData.seconds / 86400))
                                    anchors.bottom: parent.bottom
                                    radius: 3
                                    color: AppearanceTokens.colors.primary
                                    Controls.ToolTip.visible: historyHover.hovered
                                    Controls.ToolTip.text: modelData.key + " · " + body.duration(modelData.seconds)
                                    HoverHandler { id: historyHover }
                                }
                            }
                        }
                        DetailText { text: I18n.tr("Today's applications"); color: body.secondaryInk; font.pixelSize: 12 }
                        DetailText {
                            visible: (body.activity.todayApps ?? []).length === 0
                            text: I18n.tr("No application activity yet.")
                            color: body.secondaryInk
                            font.pixelSize: 13
                        }
                        Repeater {
                            model: body.activity.todayApps ?? []
                            RowLayout {
                                required property var modelData
                                width: parent.width
                                height: 36
                                DetailText {
                                    Layout.fillWidth: true
                                    text: modelData.name
                                    elide: Text.ElideRight
                                    color: body.ink
                                    font.pixelSize: 13
                                }
                                DetailText {
                                    text: body.duration(modelData.seconds)
                                    color: body.secondaryInk
                                    font.pixelSize: 12
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
