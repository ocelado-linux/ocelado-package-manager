pragma Singleton
import QtQuick

// Words for the reasons and data that come from Rust.
QtObject {
    /// What went wrong and what to do, for a failure reason.
    function failure(reason) {
        switch (reason) {
        case "network":
            return { icon: "offline", title: qsTr("No hay conexión con los repositorios"),
                     text: qsTr("Comprueba la red y vuelve a intentarlo.") }
        case "space":
            return { icon: "storage", title: qsTr("No hay espacio suficiente"),
                     text: qsTr("Libera espacio en el disco del sistema y vuelve a intentarlo.") }
        case "busy":
            return { icon: "updates", title: qsTr("El sistema se está actualizando"),
                     text: qsTr("Solo se puede hacer un cambio cada vez. Espera a que termine y vuelve a intentarlo.") }
        case "key":
            return { icon: "key", title: qsTr("No se pudo comprobar la firma de un repositorio"),
                     text: qsTr("Los paquetes de ese repositorio no se instalan hasta que su clave sea de confianza.") }
        case "dependencies":
            return { icon: "warning", title: qsTr("Los paquetes elegidos no encajan entre sí"),
                     text: qsTr("Vuelve a revisar el carrito para ver las opciones.") }
        case "plan_changed":
            return { icon: "updates", title: qsTr("Los cambios ya no son los que viste"),
                     text: qsTr("Los repositorios se han actualizado mientras tanto. Revisa el resumen otra vez.") }
        case "blocked":
            return { icon: "shield", title: qsTr("Esto quitaría algo imprescindible"),
                     text: qsTr("Ocelado no podría arrancar o actualizarse.") }
        case "discarded":
            return { icon: "warning", title: qsTr("La instantánea nueva se ha descartado"),
                     text: qsTr("La operación terminó, pero no dejó cambios. El registro puede decir por qué.") }
        case "cancelled":
            return { icon: "cross", title: qsTr("No se ha autorizado"),
                     text: qsTr("Se ha cerrado la petición de contraseña.") }
        case "not_allowed":
            return { icon: "shield", title: qsTr("No tienes permiso para hacer esto"),
                     text: qsTr("Hace falta la contraseña de un usuario administrador.") }
        }
        return { icon: "warning", title: qsTr("Algo ha fallado"), text: qsTr("El registro tiene los detalles.") }
    }

    function kind(kind) {
        return { install: qsTr("Entra"), remove: qsTr("Sale"), upgrade: qsTr("Se actualiza"),
                 downgrade: qsTr("Baja de versión"), replace: qsTr("Se reemplaza") }[kind] || kind
    }

    /// "25.12.0-1.1" → "25.12.0"
    function version(edition) {
        var i = edition.lastIndexOf("-")
        return i > 0 ? edition.substring(0, i) : edition
    }

    /// "a, b y c", with at most `max` names
    function names(list, max) {
        if (list.length > max)
            return list.slice(0, max).join(", ") + " " + qsTr("y %1 más").arg(list.length - max)
        if (list.length < 2)
            return list.join("")
        return qsTr("%1 y %2").arg(list.slice(0, -1).join(", ")).arg(list[list.length - 1])
    }

    /// Done by an operation: "Entran a y b. Sale c."
    function changes(installed, removed) {
        var out = []
        if (installed.length > 0)
            out.push((installed.length === 1 ? qsTr("Entra %1.") : qsTr("Entran %1.")).arg(names(installed, 4)))
        if (removed.length > 0)
            out.push((removed.length === 1 ? qsTr("Sale %1.") : qsTr("Salen %1.")).arg(names(removed, 4)))
        return out.join(" ")
    }

    function snapshot(snap) {
        switch (snap.origin) {
        case "packages": return changes(snap.installed, snap.removed)
        case "update": return qsTr("Actualización del sistema")
        case "rollback": return qsTr("Vuelta atrás")
        }
        return qsTr("Sistema")
    }

    /// What a solution of a conflict does
    function solution(actions) {
        function pick(kind) {
            return actions.filter(function (a) { return a["do"] === kind }).map(function (a) { return a.what })
        }
        var out = []
        if (pick("remove").length > 0)
            out.push(qsTr("Quitar %1").arg(names(pick("remove"), 6)))
        if (pick("dont_install").length > 0)
            out.push(qsTr("No instalar %1").arg(names(pick("dont_install"), 6)))
        if (pick("keep").length > 0)
            out.push(qsTr("Conservar %1").arg(names(pick("keep"), 6)))
        return out.concat(pick("other")).join(". ")
    }
}
