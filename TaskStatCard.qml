import QtQuick
import QtQuick.Layouts
import qs
import qs.reusables
import qs.sdk

Rectangle {
    id: root

    property string title: ""
    property string value: "—"
    property string detail: ""
    property color valueColor: ThemeBackend.text
    property bool showDetail: false

    implicitHeight: root.showDetail ? s(52) : s(34)
    radius: Math.min(ThemeBackend.borderRadius, s(14))
    color: ThemeBackend.liquidGlass ? "transparent" : ThemeBackend.surface0
    Behavior on color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }

    function s(v) {
        return Scaler.s(v);
    }

    GlassFill {
        anchors.fill: parent
        radius: parent.radius
        tintColor: ThemeBackend.surface0
        tintAmount: 0.3
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: root.s(10)
        anchors.rightMargin: root.s(10)
        anchors.topMargin: root.showDetail ? root.s(7) : root.s(5)
        anchors.bottomMargin: root.showDetail ? root.s(7) : root.s(5)
        spacing: root.s(1)

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: root.s(6)

            PluginText {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                text: root.title
                textFormat: Text.PlainText
                color: ThemeBackend.subtext0
                font.family: ThemeBackend.fontFamily
                font.pixelSize: root.s(10)
                font.weight: Font.Bold
                elide: Text.ElideRight
            }

            PluginText {
                Layout.alignment: Qt.AlignVCenter
                text: root.value
                textFormat: Text.PlainText
                color: root.valueColor
                Behavior on color { ColorAnimation { duration: 220; easing.type: Easing.OutCubic } }
                font.family: ThemeBackend.fontFamily
                font.pixelSize: root.s(13)
                font.weight: Font.Bold
            }
        }

        PluginText {
            Layout.fillWidth: true
            visible: root.showDetail
            text: root.detail !== "" ? root.detail : "—"
            textFormat: Text.PlainText
            color: ThemeBackend.subtext0
            font.family: ThemeBackend.fontFamily
            font.pixelSize: root.s(9)
            elide: Text.ElideRight
        }
    }
}
