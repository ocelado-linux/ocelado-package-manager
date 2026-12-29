import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.ocelado.ozyp

// Paragraph that fills the width.
Label {
    Layout.fillWidth: true
    color: Theme.textMuted
    font.pixelSize: Theme.fontBody
    wrapMode: Text.WordWrap
}
