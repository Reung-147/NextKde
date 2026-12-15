import QtQuick
import QtTest
import Quickshell
import qs.desktop.modules.bar
import qs.desktop.modules.dock
import qs.desktop.modules.common
import qs.desktop.modules.deskcenter

ShellRoot {
    id: test
    Component.onCompleted: StartupReveal.finish()
    DeskCenterWindow { id: desktop; visible: true; TestEvent { id: events } }
    PanelWindow {
        id: bar
        anchors { top: true; left: true }
        implicitWidth: 400
        implicitHeight: 35
        BarDateStatus { id: dateStatus; anchors.fill: parent }
        TestEvent { id: barEvents }
    }
    Component { id: inputFactory; TestEvent {} }
    property int stage: 0
    property int cardIndex: 0
    property var currentPopup: null
    function find(object, name, seen) {
        if (!object || seen.indexOf(object) >= 0) return null
        seen.push(object)
        if (object.objectName === name) return object
        for (const list of [object.data, object.children]) {
            if (!list || typeof list === "string" || typeof list.length !== "number") continue
            for (let i = 0; i < list.length; ++i) {
                const result = find(list[i], name, seen)
                if (result) return result
            }
        }
        return null
    }
    function check(ok, message) { if (!ok) throw new Error(message) }
    Timer {
        interval: 500; running: true; repeat: true
        onTriggered: {
            try {
                if (!AppearanceConfigService.ready || desktop.widgetCatalog.length === 0) return
                if (stage === 0) {
                    ScreenLifecycle.activeScreen = desktop.screen
                    AppearanceConfigService.setDeskCenterWidgetVisible("groups", false)
                    for (const packageId of ["org.nextkde.widget.clock.macos.analog", "org.nextkde.widget.system.macos", "org.nextkde.widget.activity.macos"]) {
                        const entry = desktop.widgetCatalog.find(item => item.id === packageId)
                        check(!!entry, "missing package " + packageId)
                        desktop.addGalleryWidget(entry, "1x1")
                    }
                    MetricsService.ready = true
                    MetricsService.cpuUsage = 0.34
                    MetricsService.memoryUsedBytes = 4294967296
                    MetricsService.memoryTotalBytes = 17179869184
                    MetricsService.diskUsedBytes = 107374182400
                    MetricsService.diskTotalBytes = 536870912000
                    MetricsService.cpuFrequencyMhz = 2800
                    MetricsService.currentMilliC = 47000
                    ActivityUsageService.ready = true
                    const uptime = ({})
                    uptime[Qt.formatDate(new Date(), "yyyy-MM-dd")] = 5400
                    ActivityUsageService.uptimeByDay = uptime
                    stage = 1
                    return
                }
                if (stage === 1) {
                    const instance = desktop.widgetInstances[cardIndex]
                    const card = find(desktop.contentItem, "desktop-widget-" + instance.id, [])
                    check(!!card && card.hasDetails, "card details enabled")
                    currentPopup = find(desktop, "widget-details-popup", [])
                    check(!!currentPopup, "popup created")
                    if (card.detailKind === "system") {
                        currentPopup.showFor(card, "system")
                        stage = 2
                        return
                    }
                    events.mouseMove(card, card.width / 2, card.height / 2, 10, Qt.NoButton, Qt.NoModifier)
                    events.mousePress(card, card.width / 2, card.height / 2, Qt.LeftButton, Qt.NoModifier, 10)
                    events.mouseRelease(card, card.width / 2, card.height / 2, Qt.LeftButton, Qt.NoModifier, 10)
                    stage = 2
                    return
                }
                if (stage === 2) {
                    check(currentPopup.requestedOpen && currentPopup.visible, "card tap opens popup")
                    const body = find(currentPopup.contentItem, "widget-details-body", [])
                    check(!!body, "details body loaded")
                    if (currentPopup.kind === "clock") {
                        const previous = body.month.getMonth()
                        body.changeMonth(1)
                        check(body.month.getMonth() === (previous + 1) % 12, "month navigation")
                        body.changeMonth(-1)
                    } else {
                        check(body.ready, "ready snapshot rendered")
                        if (currentPopup.kind === "system") MetricsService.ready = false
                        else ActivityUsageService.ready = false
                        check(!body.ready, "unavailable snapshot shown")
                        if (currentPopup.kind === "system") MetricsService.ready = true
                        else ActivityUsageService.ready = true
                    }
                    if (Quickshell.env("DETAIL_QA_DIR")) find(currentPopup.contentItem, "widget-details-body", []).grabToImage(result => result.saveToFile(Quickshell.env("DETAIL_QA_DIR") + "/" + currentPopup.kind + ".png"))
                    console.log("DETAIL_QA_OPEN", currentPopup.kind)
                    stage = 3
                    return
                }
                if (stage === 3) {
                    check(!find(currentPopup.contentItem, "widget-details-close", []), "no close button")
                    const body = find(currentPopup.contentItem, "widget-details-body", [])
                    WindowService.globalPointerPressed(currentPopup.globalX + 10,
                        currentPopup.globalY + 10, 1, Date.now() + 1)
                    check(currentPopup.requestedOpen, "inside press retains panel")
                    if (cardIndex === 0) {
                        const backdrop = find(currentPopup, "widget-details-backdrop", [])
                        check(backdrop && backdrop.visible, "outside input surface visible")
                        const input = inputFactory.createObject(backdrop.contentItem)
                        input.mousePress(backdrop.contentItem, backdrop.width - 5, 5, Qt.LeftButton, Qt.NoModifier, 10)
                        input.destroy()
                    } else {
                        WindowService.globalPointerPressed(currentPopup.globalX - 10,
                            currentPopup.globalY - 10, 1, Date.now() + 1)
                    }
                    check(!currentPopup.requestedOpen, "outside press dismisses details")
                    check(currentPopup.visible, "surface remains mapped for instant reopen")
                    check(find(currentPopup.contentItem, "widget-details-body", []) === body,
                        "closing retains the body")
                    stage = 6
                    return
                }
                if (stage === 6) {
                    const instance = desktop.widgetInstances[cardIndex]
                    const card = find(desktop.contentItem, "desktop-widget-" + instance.id, [])
                    const center = card.mapToItem(desktop.contentItem, card.width / 2, card.height / 2)
                    events.mousePress(card, card.width / 2, card.height / 2, Qt.LeftButton, Qt.NoModifier, 10)
                    events.mouseMove(desktop.contentItem, center.x + 50, center.y + 35, 20, Qt.LeftButton, Qt.NoModifier)
                    events.mouseMove(desktop.contentItem, center.x + 80, center.y + 60, 20, Qt.LeftButton, Qt.NoModifier)
                    events.mouseRelease(desktop.contentItem, center.x + 80, center.y + 60, Qt.LeftButton, Qt.NoModifier, 10)
                    check(!currentPopup.requestedOpen, "drag does not open details")
                    check(!currentPopup.requestedOpen, "drag keeps panel closed")
                    cardIndex++
                    stage = cardIndex < 3 ? 1 : 4
                    return
                }
                if (stage === 4) {
                    currentPopup = find(dateStatus, "widget-details-popup", [])
                    check(!!currentPopup, "date popup created")
                    barEvents.mouseClick(dateStatus, 60, 16, Qt.LeftButton, Qt.NoModifier, 10)
                    stage = 5
                    return
                }
                check(currentPopup.visible && currentPopup.requestedOpen, "bar tap opens clock")
                ScreenLifecycle.sessionLocked = true
                check(!currentPopup.requestedOpen, "locking closes details")
                console.log("DETAIL_QA_PASS")
                Qt.quit()
            } catch (error) { console.error("DETAIL_QA_FAIL", stage, error, error.stack); Qt.quit() }
        }
    }
    Timer { interval: 20000; running: true; onTriggered: { console.error("DETAIL_QA_FAIL timeout"); Qt.quit() } }
}
