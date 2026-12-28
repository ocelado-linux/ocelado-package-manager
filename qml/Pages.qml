pragma Singleton
import QtQuick
import org.ocelado.package

// The app's sections, in navigation order.
QtObject {
    readonly property var all: [
        { id: "search", title: qsTr("Buscar"), icon: Icons.search, file: "SearchPage.qml" },
        { id: "installed", title: qsTr("Instalados"), icon: Icons.apps, file: "InstalledPage.qml" },
        { id: "cart", title: qsTr("Carrito"), icon: Icons.cart, file: "CartPage.qml" },
        { id: "undo", title: qsTr("Deshacer"), icon: Icons.rollback, file: "UndoPage.qml" }
    ]

    function find(id) {
        for (var i = 0; i < all.length; ++i)
            if (all[i].id === id)
                return all[i]
        return null
    }
}
