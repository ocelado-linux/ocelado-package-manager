pragma Singleton
import QtQuick

// Words for the reasons and data that come from Rust.
QtObject {
    /// What went wrong and what to do, for a failure reason.
    function failure(reason) {
        switch (reason) {
        case "network":
            return { icon: "offline", title: qsTr("Cannot reach the repositories"),
                     text: qsTr("Check the network and try again.") }
        case "space":
            return { icon: "storage", title: qsTr("Not enough space"),
                     text: qsTr("Free up space on the system disk and try again.") }
        case "busy":
            return { icon: "updates", title: qsTr("The system is updating"),
                     text: qsTr("Only one change can be made at a time. Wait until it finishes and try again.") }
        case "key":
            return { icon: "key", title: qsTr("Could not verify the signature of a repository"),
                     text: qsTr("Packages from that repository are not installed until its key is trusted.") }
        case "dependencies":
            return { icon: "warning", title: qsTr("The chosen packages do not fit together"),
                     text: qsTr("Review the cart again to see the options.") }
        case "plan_changed":
            return { icon: "updates", title: qsTr("The changes are no longer the ones you saw"),
                     text: qsTr("The repositories have been updated in the meantime. Review the summary again.") }
        case "blocked":
            return { icon: "shield", title: qsTr("This would remove something required"),
                     text: qsTr("Ocelado could not start or update.") }
        case "discarded":
            return { icon: "warning", title: qsTr("The new snapshot was discarded"),
                     text: qsTr("The operation finished, but left no changes. The log may say why.") }
        case "cancelled":
            return { icon: "cross", title: qsTr("Not authorized"),
                     text: qsTr("The password prompt was closed.") }
        case "not_allowed":
            return { icon: "shield", title: qsTr("You are not allowed to do this"),
                     text: qsTr("The password of an administrator is needed.") }
        }
        return { icon: "warning", title: qsTr("Something went wrong"), text: qsTr("The log has the details.") }
    }

    /// The Ocelado edition, under the name of the app
    function edition(id) {
        return { steam_deck: qsTr("Steam Deck edition"), handheld: qsTr("Handheld edition"),
                 desktop: qsTr("Desktop edition"), desktop_minimal: qsTr("Desktop Minimal edition") }[id] || ""
    }

    /// What happens to a package, in the table of changes
    function kind(kind) {
        return { install: qsTr("Install"), remove: qsTr("Remove"), upgrade: qsTr("Update"),
                 downgrade: qsTr("Downgrade"), replace: qsTr("Replace") }[kind] || kind
    }

    /// "25.12.0-1.1" → "25.12.0"
    function version(edition) {
        var i = edition.lastIndexOf("-")
        return i > 0 ? edition.substring(0, i) : edition
    }

    /// "a, b and c", with at most `max` names
    function names(list, max) {
        if (list.length > max)
            //: End of a list: a, b, c and 3 more
            return list.slice(0, max).join(", ") + " " + qsTr("and %n more", "", list.length - max)
        if (list.length < 2)
            return list.join("")
        //: End of a list: %1 is "a, b" and %2 the last one
        return qsTr("%1 and %2").arg(list.slice(0, -1).join(", ")).arg(list[list.length - 1])
    }

    /// Done by an operation: "Installs a and b. Removes c."
    function changes(installed, removed) {
        var out = []
        if (installed.length > 0)
            //: %1 is a list of packages, never a number. The plural is for several packages
            out.push(qsTr("Installs %1.", "", installed.length).arg(names(installed, 4)))
        if (removed.length > 0)
            //: %1 is a list of packages, never a number. The plural is for several packages
            out.push(qsTr("Removes %1.", "", removed.length).arg(names(removed, 4)))
        return out.join(" ")
    }

    function snapshot(snap) {
        switch (snap.origin) {
        case "packages": return changes(snap.installed, snap.removed)
        case "update": return qsTr("System update")
        //: A snapshot made by going back to an older one
        case "rollback": return qsTr("Went back")
        }
        return qsTr("System")
    }

    /// What a solution of a conflict does
    function solution(actions) {
        function pick(kind) {
            return actions.filter(function (a) { return a["do"] === kind }).map(function (a) { return a.what })
        }
        var out = []
        if (pick("remove").length > 0)
            out.push(qsTr("Remove %1").arg(names(pick("remove"), 6)))
        if (pick("dont_install").length > 0)
            out.push(qsTr("Do not install %1").arg(names(pick("dont_install"), 6)))
        if (pick("keep").length > 0)
            out.push(qsTr("Keep %1").arg(names(pick("keep"), 6)))
        return out.concat(pick("other")).join(". ")
    }
}
