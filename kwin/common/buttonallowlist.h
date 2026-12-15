#pragma once

#include <QJsonArray>
#include <QJsonObject>
#include <QStringList>

namespace KOS
{
struct ButtonAllowlist {
    bool enabled = false;
    QStringList classes;

    static ButtonAllowlist fromJson(const QJsonObject &doc)
    {
        ButtonAllowlist list;
        list.enabled = doc.value("buttonListMode").toString() == "allowlist";
        const auto entries = doc.value("buttonAllowlist");
        if (entries.isUndefined()) {
            list.classes = {"kos-settings", "org.kde.ark", "org.kde.dolphin",
                            "org.kde.kate", "org.kde.konsole", "org.kde.kwrite"};
        } else {
            for (const auto &entry : entries.toArray()) {
                const auto name = entry.toString().trimmed();
                if (!name.isEmpty()) list.classes.append(name);
            }
            list.classes.removeDuplicates();
            list.classes.sort();
        }
        return list;
    }

    bool permits(const QString &windowClass) const
    {
        if (!enabled || classes.contains(windowClass)) return true;
        // KWin may combine the resource name and class into one string.
        for (const auto &token : QStringView(windowClass).tokenize(u' ', Qt::SkipEmptyParts))
            if (classes.contains(token)) return true;
        return false;
    }
};
}
