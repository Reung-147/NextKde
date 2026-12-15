import QtQuick
import "NotificationActivation.mjs" as Activation

// A request being accepted is not proof that a Wayland window gained focus.
// Observe the provider's actual window state before completing the handoff.
QtObject {
    id: root
    required property var windowService
    required property var launcher
    required property var lookupEntry
    property var notification: null
    property var restoreService: null
    property int activationTimeout: 3000
    property int launchTimeout: 15000
    readonly property bool busy: _phase !== ""
    property string _phase: ""
    property string _windowId: ""
    property string _desktopId: ""
    property string _ticket: ""
    property int _generation: 0
    property var _operation: null

    signal finished(var source, bool success)
    // The click had nothing to act on: no window of the sender, no
    // launchable application and no default action. Typical for background
    // services (KDE Connect relaying a phone, kded, DrKonqi), whose only
    // identity is their own NoDisplay entry.
    signal nothingToOpen(var source)

    onNotificationChanged: cancel()
    Component.onDestruction: cancel()

    function cancel() {
        ++_generation
        if (_operation)
            _operation.active = false
        _operation = null
        deadline.stop()
        _phase = ""
        _windowId = ""
        _desktopId = ""
        _ticket = ""
    }

    function _finish(success) {
        const source = notification
        cancel()
        finished(source, success)
    }

    function _selectedAction() {
        const key = _operation?.actionId
        if (key === undefined)
            return Activation.defaultAction(notification)
        const actions = notification?.actions || []
        for (let i = 0; i < actions.length; ++i) {
            if (actions[i].identifier === key)
                return actions[i]
        }
        return null
    }

    function _fallback() {
        if (_operation?.focusOnly)
            _finish(false)
        else
            _dispatchAction(_selectedAction())
    }

    function _finishFocused() {
        // Resolve the selected action again after focus. Never substitute
        // the default for an explicit command that disappeared while waiting.
        const action = _selectedAction()
        if (action && !_operation?.focusOnly)
            _dispatchAction(action)
        else
            _finish(true)
    }

    function _dispatchAction(action, watcher = null) {
        const source = notification
        // invoke() can synchronously remove/replace the notification. Stop
        // listening first, and deliver only the original source to the card.
        cancel()
        let accepted = false
        if (action) {
            try {
                action.invoke()
                accepted = true
            } catch (error) {
                watcher?.cancel()
                console.warn("[NotificationOpen] action failed: " + error)
            }
        }
        finished(source, accepted)
    }

    function _windows() {
        return windowService.records.map(record => ({
            windowId: String(record.windowId),
            desktopId: record.identity?.desktopId || "",
            rawAppId: record.identity?.rawAppId || "",
            name: record.identity?.name || "",
            urgent: record.isUrgent === true,
            focused: root._isFocused(record),
            minimized: record.toplevel?.minimized === true
        }))
    }

    function _activate(windowId) {
        // A window can map while the Dock animation ticket is being prepared.
        // Stop that deferred launch before it starts a second application.
        if (_operation)
            _operation.launchPending = false
        _phase = "activate"
        _windowId = windowId
        _ticket = Activation.nextTicket()
        const record = windowService.windowById(windowId)
        if (!record) {
            _fallback()
            return
        }
        if (_isFocused(record)) {
            _finishFocused()
            return
        }
        const generation = _generation
        deadline.interval = activationTimeout
        deadline.restart()
        let accepted = false
        try {
            accepted = windowService.activateWindow(windowId, {
                forceAnim: record.toplevel?.minimized === true,
                ticket: _ticket
            })
        } catch (error) {
            console.warn("[NotificationOpen] activation failed: " + error)
        }
        if (_generation !== generation)
            return
        if (!accepted)
            _fallback()
        else
            _observe()
    }

    function _isFocused(record) {
        // KWin's activated flag includes an optimistic animation lag guard.
        // Older bridges without confirmation must time out, not claim focus.
        const focused = record.provider === "kwin"
            ? record.toplevel?.focusConfirmed === true
            : record.toplevel?.activated === true
        return focused && !record.toplevel?.minimized
    }

    function _observe() {
        if (_phase === "launch") {
            const id = Activation.matchWindow(_windows(), notification, _desktopId)
            if (id)
                _activate(id)
        } else if (_phase === "activate") {
            const record = windowService.windowById(_windowId)
            if (!record)
                _fallback()
            else if (_isFocused(record))
                _finishFocused()
        }
    }

    // The singleton can outlive a banner destroyed synchronously by invoke().
    // Retain only identity data. A later click supersedes the pending restore.
    function watchRestore(source, desktopId) {
        cancel()
        notification = { desktopEntry: source.desktopEntry || source.hints?.["desktop-entry"] || source.hints?.desktopEntry || "",
            appName: source.appName || "", appIcon: source.appIcon || "" }
        _operation = { active: true, focusOnly: true }
        _desktopId = desktopId
        _phase = "launch"
        deadline.interval = activationTimeout
        deadline.restart()
    }

    function open(action = null) {
        if (busy || !notification)
            return
        ++_generation
        const focusOnly = Activation.preferExistingWindow(notification, action)
        if (!Activation.opensWindow(action)) {
            _dispatchAction(action)
            return
        }
        restoreService?.cancel()
        _operation = { active: true, launchPending: true, focusOnly, actionId: action?.identifier }
        // Resolve a live installed entry; never retain its QObject across an
        // async launch or accept a synthetic AppIdentityService desktop id.
        // The strongest identity that names an installed entry decides: when
        // that entry is a background service's own NoDisplay entry, there is
        // nothing to launch, and weaker hints (an icon, a display name) must
        // not substitute some other application for it.
        let desktopId = ""
        let backgroundService = false
        for (const hint of Activation.identityCandidates(notification)) {
            const entry = lookupEntry(hint)
            if (entry) {
                desktopId = Activation.launchableEntryId(entry)
                backgroundService = entry.noDisplay === true
                break
            }
        }
        const plan = Activation.planClick(notification, _windows(), desktopId)
        const restore = action || Activation.defaultAction(notification)
        // Never toggle a tray icon while a tracked window can be raised.
        if (plan.kind !== "activate" && !backgroundService && restoreService
                && restoreService.restoreTray(notification, desktopId)) {
            _finish(true)
        } else if (plan.kind !== "activate" && restore && (action || focusOnly || restoreService)) {
            const watcher = backgroundService ? null : restoreService
            watcher?.watchRestore(notification, desktopId)
            _dispatchAction(restore, watcher)
        } else if (plan.kind === "none") {
            const source = notification
            cancel()
            nothingToOpen(source)
        } else if (plan.kind === "activate") {
            _activate(plan.windowId)
        } else if (plan.kind === "launch") {
            _desktopId = plan.desktopId
            _phase = "launch"
            const generation = _generation
            const operation = _operation
            deadline.interval = launchTimeout
            deadline.restart()
            try {
                const accepted = launcher.launchApp(plan.desktopId, function(ok) {
                    // The token survives delegate destruction; never touch a
                    // dead QML object from a delayed platform callback.
                    if (operation.active && root._phase === "launch" && !ok)
                        root._fallback()
                }, function() { return operation.active && operation.launchPending })
                if (_generation === generation && !accepted)
                    _fallback()
            } catch (error) {
                if (_generation === generation)
                    _fallback()
            }
            _observe()
        } else {
            _fallback()
        }
    }

    property Timer deadline: Timer {
        // A slow launch may still succeed. Do not invoke a second action on
        // timeout: keep the notice available without duplicating the launch.
        onTriggered: root._finish(false)
    }
    property Connections windowChanges: Connections {
        target: root.windowService
        function onRevisionChanged() { root._observe() }
        function onActiveWindowIdChanged() { root._observe() }
        function onCommandFinished(action, ticket, found) {
            if (root._phase !== "activate" || action !== "activate" || ticket !== root._ticket)
                return
            if (!found)
                root._fallback()
            else
                root._observe()
        }
    }
}
