// What a notification click means. Kept pure so the decision can be tested
// without a compositor: the click raises the window the app already has and
// lets the notification act inside it, starts the app when nothing is running,
// and otherwise lets the notification act for itself.
//
// Desktop notifications are unreliable about identity: many apps (Electron
// wrappers such as QQ and QQ Music among them) send only an app name, and some
// send an icon name instead of `desktop-entry`. The window search therefore
// accepts any evidence the notification carries and matches it against every
// tracked window, so the click raises the right app before its default action
// runs. For senders whose action creates a second instance, a confirmed
// focus handoff can complete the click on its own.

function token(value) {
    return String(value ?? "")
        .trim()
        .toLowerCase()
        .replace(/\.desktop$/i, "")
        .replace(/\s+/g, " ");
}

function iconName(value) {
    const text = String(value ?? "").trim();
    if (!text)
        return "";
    // Icons arrive as theme names or absolute file paths; only the basename is
    // an application identifier.
    const base = text.split("/").pop() || "";
    return base.replace(/\.(png|svg|xpm|ico)$/i, "");
}

export function desktopIdOf(notification) {
    return String(notification?.desktopEntry || "").trim().replace(/\.desktop$/i, "");
}

// The id of an installed entry a click may launch, or "" when there is none.
//
// A NoDisplay entry is a background service describing itself, not an
// application: kdeconnectd, kded6, DrKonqi, Discover's update notifier, the
// desktop portal. Their notifications carry exactly that entry, and launching
// it starts a second copy of the daemon -- which opens no window, so the click
// used to sit waiting for one for the whole launch timeout while the banner
// stayed frozen on screen.
export function launchableEntryId(entry) {
    if (!entry || entry.noDisplay === true)
        return "";
    return String(entry.id || "").trim();
}

// Every value the notification offers that can name the sending application,
// strongest first.
export function identityCandidates(notification) {
    const values = [];
    const push = value => {
        const text = String(value ?? "").trim();
        if (!text || values.indexOf(text) >= 0)
            return;
        values.push(text);
        const withoutSuffix = text.replace(/\.desktop$/i, "");
        if (withoutSuffix !== text && values.indexOf(withoutSuffix) < 0)
            values.push(withoutSuffix);
    };
    push(notification?.desktopEntry);
    const hints = notification?.hints;
    if (hints && typeof hints === "object") {
        push(hints["desktop-entry"]);
        push(hints.desktopEntry);
    }
    const icon = iconName(notification?.appIcon);
    if (icon)
        push(icon);
    push(notification?.appName);
    return values;
}

// Only opening a notification implies a focus request. Reply, dismiss,
// mark-as-read and other application commands remain independent.
export function opensWindow(action) {
    if (!action)
        return true;
    const key = token(action.identifier);
    return ["default", "view", "open"].includes(key)
        || ["view", "open", "查看", "打开"].includes(token(action.text));
}

// The local ChatGPT Community package advertises a different desktop ID
// from the name used by its notification and tray item.
function senderIds(notification, resolvedDesktopId) {
    const ids = [notification?.desktopEntry, notification?.hints?.["desktop-entry"],
        notification?.hints?.desktopEntry, resolvedDesktopId].map(token).filter(Boolean);
    const name = token(notification?.appName);
    if (["chatgpt", "chatgpt community"].includes(name)
            && ids.every(id => ["chatgpt", "codex-desktop"].includes(id)))
        ids.push("codex-desktop");
    return ids;
}

export function uniqueTrayItem(items, notification, resolvedDesktopId, friendlyName) {
    const ids = senderIds(notification, resolvedDesktopId);
    const names = new Set([...ids, token(notification?.appName)]);
    if (ids.includes("codex-desktop"))
        names.add("chatgpt");
    names.delete("");
    const matches = Array.from(items || []).filter(item => item && !item.onlyMenu
        && typeof item.activate === "function"
        && [item.id, friendlyName(item)].some(value => {
            const key = token(value);
            return names.has(key) && !/^chrome[_-]status[_-]icon/.test(key);
        }));
    return matches.length === 1 ? matches[0] : null;
}

// QQ's View action can start another instance even after focus. Keep
// document links and other senders' in-app navigation under their control.
export function preferExistingWindow(notification, action) {
    const id = token(notification?.desktopEntry || notification?.hints?.["desktop-entry"] || notification?.hints?.desktopEntry);
    if (id ? !["qq", "linuxqq", "com.qq.qq"].includes(id) : token(notification?.appName) !== "qq")
        return false;
    if (!action)
        return true;
    return opensWindow(action);
}

function matchTier(window, desktopIds, icon, appNameToken) {
    const ids = [token(window?.desktopId), token(window?.rawAppId)].filter(Boolean);
    if (ids.some(id => desktopIds.includes(id)))
        return 3;
    if (icon && ids.includes(icon))
        return 2;
    if (appNameToken) {
        if (token(window?.name) === appNameToken)
            return 1;
        if (ids.indexOf(appNameToken) >= 0)
            return 1;
    }
    return 0;
}

// Best running window for the notification, or "" when nothing matches.
export function matchWindow(windows, notification, resolvedDesktopId = "") {
    if (!windows || windows.length === 0)
        return "";
    const desktopIds = senderIds(notification, resolvedDesktopId);
    const icon = token(iconName(notification?.appIcon));
    const appNameToken = token(notification?.appName);
    let best = null;
    for (const window of windows) {
        const tier = matchTier(window, desktopIds, icon, appNameToken);
        if (tier <= 0)
            continue;
        // A requesting window wins over an unrelated visible sibling.
        const score = tier * 10 + (window.urgent ? 4 : 0) + (window.focused ? 2 : 0)
            + (window.minimized === true ? 0 : 1);
        if (!best || score > best.score)
            best = { window, score };
    }
    return best ? String(best.window.windowId || "") : "";
}

export function planClick(notification, windows, resolvedDesktopId = "") {
    const windowId = matchWindow(windows, notification, resolvedDesktopId);
    if (windowId)
        return { kind: "activate", desktopId: resolvedDesktopId, windowId };
    // Only the caller's live DesktopEntry lookup authorizes a launch. An
    // arbitrary notification hint (or a synthesized identity) is not an entry.
    const launchId = String(resolvedDesktopId || "").trim();
    if (launchId)
        return { kind: "launch", desktopId: launchId, windowId: "" };
    // Some daemons send only an app name and nothing is installed under it.
    // Let the notification act for itself when it carries a default action.
    if (defaultAction(notification))
        return { kind: "defaultAction", desktopId: "", windowId: "" };
    return { kind: "none", desktopId: "", windowId: "" };
}

export function defaultAction(notification) {
    // Notification.actions is a QML sequence, not necessarily a JS Array.
    const actions = notification?.actions;
    for (let i = 0; i < (actions?.length || 0); ++i) {
        if (actions[i]?.identifier === "default")
            return actions[i];
    }
    return null;
}

let requestSequence = 0;
export function nextTicket() {
    return "notification-open-" + (++requestSequence);
}
