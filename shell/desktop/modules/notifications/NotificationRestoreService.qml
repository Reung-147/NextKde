pragma Singleton
import QtQuick
import Quickshell.Services.SystemTray
import qs.desktop.modules.bar
import qs.desktop.modules.dock
import "NotificationActivation.mjs" as Activation

// A tray item can create its window after the original notification is gone.
// Share one short-lived focus request across banners and both history panels.
NotificationOpenController {
    windowService: WindowService
    launcher: DockModelService
    lookupEntry: function() { return null }

    function restoreTray(source, desktopId) {
        const item = Activation.uniqueTrayItem(SystemTray.items.values, source, desktopId,
            entry => SysTrayIdentityService.friendlyName(entry))
        if (!item)
            return false
        watchRestore(source, desktopId)
        try {
            item.activate()
            return true
        } catch (error) {
            cancel()
            return false
        }
    }
}
