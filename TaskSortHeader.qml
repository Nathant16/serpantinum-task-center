import QtQuick
import QtQuick.Layouts
import qs
import qs.sdk

Rectangle {
    id: root

    property string label: ""
    property bool active: false
    property bool descending: true
    property bool filterActive: false
    signal activated()
    signal filterToggled()

    implicitHeight: s(30)
    radius: s(9)
    color: root.active
        ? Qt.alpha(ThemeBackend.mauve, 0.20)
        : (root.filterActive
            ? Qt.alpha(ThemeBackend.mauve, 0.10)
            : (hover.hovered ? ThemeBackend.surface1 : Qt.alpha(ThemeBackend.surface1, 0.38)))
    Behavior on color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }

    function s(v) {
        return Scaler.s(v);
    }

    HoverHandler {
        id: hover
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: function(mouse) {
            if (mouse.button === Qt.RightButton) root.filterToggled();
            else root.activated();
        }
    }

    RowLayout {
        anchors.centerIn: parent
        spacing: root.s(3)

        PluginText {
            Layout.alignment: Qt.AlignVCenter
            text: root.label
            textFormat: Text.PlainText
            color: root.active ? ThemeBackend.mauve : ThemeBackend.text
            Behavior on color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
            font.family: ThemeBackend.fontFamily
            font.pixelSize: root.s(10)
            font.weight: Font.Bold
        }

        PluginText {
            Layout.alignment: Qt.AlignVCenter
            visible: root.active
            text: root.descending ? "↓" : "↑"
            textFormat: Text.PlainText
            color: ThemeBackend.mauve
            Behavior on color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
            font.family: ThemeBackend.fontFamily
            font.pixelSize: root.s(11)
            font.weight: Font.Bold
        }
    }
}
