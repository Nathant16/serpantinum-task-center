import QtQuick
import qs
import qs.reusables
import qs.sdk

BarFace {
    id: root

    property int settingsTick: 0

    readonly property string style: root.variant === "icon" ? "icon" : "button"
    readonly property bool activeVariant: root.style === "button" && root.variant === "button_active"
    readonly property bool showText: {
        let tick = root.settingsTick + root.configRevision;
        if (!root.plugin || !root.plugin.setting) return true;
        return root.plugin.setting("bar_show_text", true) !== false;
    }
    readonly property bool vertical: root.isVertical === true
    readonly property bool showButtonText: root.style === "button" && root.showText && !root.vertical
    readonly property color accentColor: root.themeAccent(root.module && root.module.moduleId ? root.module.moduleId : "")
    readonly property color pillColor: root.activeVariant
        ? (root.isCompact ? Qt.lighter(root.accentColor, 1.08) : root.accentColor)
        : (root.isCompact ? Qt.lighter(ThemeBackend.surface1, 1.12) : ThemeBackend.surface1)
    readonly property color pillInk: root.activeVariant
        ? ThemeBackend.base
        : (root.isCompact ? ThemeBackend.text : ThemeBackend.subtext0)
    readonly property string buttonLabel: root.showButtonText ? root.tr("bar_button_text", "Tasks") : ""
    readonly property real iconSize: root.s(root.isCompact ? 14 : 15)
    readonly property real textSize: root.s(root.isCompact ? 11 : 12)
    readonly property real horizontalPadding: root.s(root.isCompact ? 10 : 12)
    readonly property real pillHeight: root.s(root.isCompact ? 28 : 30)
    readonly property real iconWidth: Math.ceil(iconMetrics.advanceWidth)
    readonly property real iconHeight: Math.ceil(iconMetrics.height)
    readonly property real buttonPillWidth: {
        if (!root.showButtonText) return root.pillHeight;
        return Math.ceil(root.iconWidth + 8 + labelMetrics.advanceWidth) + root.horizontalPadding * 2 + 2;
    }
    readonly property real verticalPill: {
        let limit = root.barHeight - (root.isCompact ? root.s(8) : root.s(6));
        return Math.max(root.s(16), Math.min(root.pillHeight, limit));
    }

    padding: root.style === "icon" ? root.s(root.isCompact ? 6 : 8) : root.s(root.isCompact ? 4 : 5)

    function tr(key, fallback) {
        return (root.plugin && root.plugin.t) ? root.plugin.t(key, fallback) : fallback;
    }

    function openPopup() {
        if (root.isPreview === true) return;
        root.togglePopup("tasks");
    }

    onClicked: root.openPopup()

    Connections {
        target: root.plugin
        ignoreUnknownSignals: true
        function onSettingsDataChanged() { root.settingsTick += 1; }
    }

    HoverHandler {
        id: barHover
    }

    TextMetrics {
        id: iconMetrics
        font.family: ThemeBackend.iconFont
        font.pixelSize: root.iconSize
        text: "󰓅"
    }

    TextMetrics {
        id: labelMetrics
        font.family: ThemeBackend.fontFamily
        font.pixelSize: root.textSize
        font.weight: Font.Bold
        text: root.buttonLabel
    }

    Item {
        implicitWidth: root.style === "icon" ? root.iconWidth : (root.vertical ? root.verticalPill : root.buttonPillWidth)
        implicitHeight: root.style === "icon" ? root.iconHeight : (root.vertical ? root.verticalPill : root.pillHeight)
        width: implicitWidth
        height: implicitHeight

        ClickButton {
            id: buttonPill
            anchors.fill: parent
            visible: root.style === "button"
            cornerRadius: Math.max(0, ThemeBackend.borderRadius - root.s(2))
            horizontalPadding: root.showButtonText ? root.horizontalPadding : 0
            buttonIcon: "󰓅"
            iconFontSize: root.iconSize
            buttonText: root.buttonLabel
            textFontSize: root.textSize
            accentColor: root.pillColor
            textColor: root.pillInk
            onClicked: root.openPopup()
        }

        Text {
            anchors.centerIn: parent
            visible: root.style === "icon"
            text: "󰓅"
            font.family: ThemeBackend.iconFont
            font.pixelSize: root.iconSize
            color: barHover.hovered ? root.accentColor : ThemeBackend.text
            Behavior on color { ColorAnimation { duration: 150 } }
        }
    }
}
