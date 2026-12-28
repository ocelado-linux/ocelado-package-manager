pragma Singleton
import QtQuick
import org.ocelado.package

// What the user wants to install and remove. Nothing happens until the
// summary is confirmed.
QtObject {
    id: cart
    property var install: []
    property var remove: []
    readonly property int count: install.length + remove.length
    /// {"install": [names], "remove": [names]}
    readonly property string json: JSON.stringify({ install: names(install), remove: names(remove) })

    function names(list) { return list.map(function (p) { return p.name }) }
    function without(list, name) { return list.filter(function (p) { return p.name !== name }) }

    /// "install", "remove" or ""
    function state(name) {
        if (names(install).indexOf(name) >= 0)
            return "install"
        return names(remove).indexOf(name) >= 0 ? "remove" : ""
    }

    function drop(name) {
        if (state(name) === "install")
            install = without(install, name)
        else if (state(name) === "remove")
            remove = without(remove, name)
    }

    /// Adds or takes back; `present`: the package will be there after the
    /// reboot, so the only thing to do is to remove it.
    function toggle(pkg, present) {
        if (state(pkg.name) !== "")
            drop(pkg.name)
        else if (!present)
            install = install.concat([pkg])
        else if (pkg.essential !== "blocked")
            remove = remove.concat([pkg])
    }

    function clear() {
        install = []
        remove = []
    }

    /// Replaces the contents, keeping what is known about each package.
    function load(json) {
        var data = JSON.parse(json)
        var known = install.concat(remove)
        function expand(list) {
            return (list || []).map(function (name) {
                for (var i = 0; i < known.length; ++i)
                    if (known[i].name === name)
                        return known[i]
                return { name: name, version: "", essential: "none" }
            })
        }
        var i = expand(data.install), r = expand(data.remove)
        install = i
        remove = r
    }
}
