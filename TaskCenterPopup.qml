import QtQuick
import QtQuick.Layouts
import qs
import qs.reusables
import qs.sdk

Popup {
    id: root

    readonly property var main: plugin ? plugin.main : null
    readonly property bool canExec: root.main ? root.main.canExec === true : false
    readonly property var snap: (root.main && root.main.snapshot && typeof root.main.snapshot === "object") ? root.main.snapshot : ({})
    readonly property bool hasSnapshot: root.snap !== null && typeof root.snap === "object" && root.snap.ok === true
    readonly property var procs: Array.isArray(root.snap.processes) ? root.snap.processes : []
    readonly property var cpuStats: (root.snap.cpu && typeof root.snap.cpu === "object") ? root.snap.cpu : ({})
    readonly property var gpuStats: (root.snap.gpu && typeof root.snap.gpu === "object") ? root.snap.gpu : ({})
    readonly property var ramStats: (root.snap.ram && typeof root.snap.ram === "object") ? root.snap.ram : ({})
    readonly property var diskStats: (root.snap.disk && typeof root.snap.disk === "object") ? root.snap.disk : ({})
    readonly property var netStats: (root.snap.net && typeof root.snap.net === "object") ? root.snap.net : ({})

    property int settingsTick: 0
    property string sortKey: "cpu"
    property bool sortDesc: true
    property bool sortTouched: false
    property int confirmPid: -1
    property real introMain: 0.0

    property bool filterCpu: false
    property bool filterGpu: false
    property bool filterRam: false
    property bool filterDisk: false
    property bool filterNet: false
    property int hoveredPid: -1

    readonly property string defaultSort: {
        let value = String(root.settingValue("default_sort", "cpu"));
        return ["cpu", "gpu", "rss", "disk", "net"].indexOf(value) >= 0 ? value : "cpu";
    }
    readonly property bool defaultDescending: root.settingValue("sort_descending", true) !== false
    readonly property real refreshIntervalMs: {
        let value = root.settingValue("refresh_interval_ms", undefined);
        if (value === undefined || value === null) {
            let legacy = root.settingValue("refresh_interval", undefined);
            if (legacy !== undefined && legacy !== null) {
                let ms = Number(legacy) * 1000;
                if (isFinite(ms) && ms > 0) value = ms;
            }
        }
        let ms = Number(value === undefined || value === null ? 1500 : value);
        if (!isFinite(ms) || ms <= 0) return 1500;
        return Math.max(500, Math.min(10000, Math.round(ms)));
    }
    readonly property bool showSummary: root.settingValue("show_summary", true) !== false
    readonly property bool summaryDetails: root.settingValue("show_summary_details", false) === true
    readonly property bool alternateRows: root.settingValue("alternate_rows", true) !== false
    readonly property bool confirmEnd: root.settingValue("confirm_end", true) !== false

    readonly property real colGap: root.s(8)
    readonly property real colCpu: root.s(66)
    readonly property real colGpu: root.s(64)
    readonly property real colRam: root.s(84)
    readonly property real colDisk: root.s(102)
    readonly property real colNet: root.s(102)
    readonly property real colAction: root.s(90)

    readonly property bool hasError: root.canExec && root.errorText !== ""
    readonly property color mutedValueColor: root.plugin && root.plugin.theme ? root.plugin.theme.subtext0 : ThemeBackend.subtext0
    readonly property bool hasActiveFilters: root.filterCpu || root.filterGpu || root.filterRam || root.filterDisk || root.filterNet

    readonly property real cpuPercent: root.hasSnapshot ? Number(root.cpuStats.percent || 0) : 0
    readonly property real gpuPercent: root.hasSnapshot && root.gpuStats.available === true ? Number(root.gpuStats.percent || 0) : 0
    readonly property real ramPercent: root.hasSnapshot ? Number(root.ramStats.percent || 0) : 0

    readonly property string cpuText: root.hasSnapshot ? root.fmtPct(root.cpuPercent, false) : "—"
    readonly property string gpuText: root.hasSnapshot && root.gpuStats.available === true ? root.fmtPct(root.gpuPercent, false) : "—"
    readonly property string ramText: root.hasSnapshot ? root.fmtPct(root.ramPercent, false) : "—"
    readonly property string diskText: root.hasSnapshot ? root.fmtRate(Number(root.diskStats.total_bps || 0)) : "—"
    readonly property string netText: root.hasSnapshot ? root.fmtRate(Number(root.netStats.total_bps || 0)) : "—"

    readonly property string cpuDetailText: {
        if (!root.hasSnapshot) return "—";
        return root.fmtFreqPair(Number(root.cpuStats.freq_mhz || 0), Number(root.cpuStats.freq_max_mhz || 0));
    }
    readonly property string gpuDetailText: {
        if (!root.hasSnapshot) return "—";
        let used = Number(root.gpuStats.memory_used || 0);
        let total = Number(root.gpuStats.memory_total || 0);
        if (total > 0) return root.fmtBytes(used) + " / " + root.fmtBytes(total);
        if (used > 0) return root.fmtBytes(used);
        return "—";
    }
    readonly property string ramDetailText: {
        if (!root.hasSnapshot) return "—";
        let text = root.tr("summary.ram_detail", "{used} / {total}");
        text = root.replace(text, "used", root.fmtBytes(Number(root.ramStats.used || 0)));
        text = root.replace(text, "total", root.fmtBytes(Number(root.ramStats.total || 0)));
        return text;
    }
    readonly property string diskDetailText: {
        if (!root.hasSnapshot) return "—";
        let text = root.tr("summary.disk_detail", "R {read} · W {write}");
        text = root.replace(text, "read", root.fmtRateShort(Number(root.diskStats.read_bps || 0)));
        text = root.replace(text, "write", root.fmtRateShort(Number(root.diskStats.write_bps || 0)));
        return text;
    }
    readonly property string netDetailText: {
        if (!root.hasSnapshot) return "—";
        let text = root.tr("summary.net_detail", "↓ {rx} ↑ {tx}");
        text = root.replace(text, "rx", root.fmtRateShort(Number(root.netStats.rx_bps || 0)));
        text = root.replace(text, "tx", root.fmtRateShort(Number(root.netStats.tx_bps || 0)));
        return text;
    }

    readonly property string errorText: {
        if (!root.main) return "";
        let code = String(root.main.lastErrorCode || "");
        let detail = String(root.main.lastError || "");
        if (code === "" && detail === "") return "";
        let text = "";
        if (code !== "" && root.plugin) text = root.plugin.t("error." + code, "");
        if (text === "") text = detail !== "" ? detail : root.tr("error.unknown", "Something went wrong.");
        return text;
    }

    readonly property var filteredProcesses: {
        if (!root.hasActiveFilters) return root.procs;
        let out = [];
        for (let i = 0; i < root.procs.length; i++) {
            let p = root.procs[i];
            if (!p) continue;
            if (root.filterCpu && Number(p.cpu || 0) < 0.05) continue;
            if (root.filterGpu && Number(p.gpu || 0) < 0.05) continue;
            if (root.filterRam && Number(p.rss || 0) <= 0) continue;
            if (root.filterDisk && Number(p.disk || 0) <= 0) continue;
            if (root.filterNet && Number(p.net || 0) <= 0) continue;
            out.push(p);
        }
        return out;
    }

    readonly property var sortedProcesses: {
        let list = root.filteredProcesses.slice();
        let key = root.sortKey;
        let desc = root.sortDesc;
        list.sort(function(a, b) {
            let av = Number(a && a[key] !== undefined ? a[key] : 0);
            let bv = Number(b && b[key] !== undefined ? b[key] : 0);
            if (!isFinite(av)) av = 0;
            if (!isFinite(bv)) bv = 0;
            let diff = desc ? (bv - av) : (av - bv);
            if (diff !== 0) return diff;
            let an = String(a && a.name ? a.name : "").toLowerCase();
            let bn = String(b && b.name ? b.name : "").toLowerCase();
            if (an !== bn) return an < bn ? -1 : 1;
            return Number(a && a.pid ? a.pid : 0) - Number(b && b.pid ? b.pid : 0);
        });
        return list;
    }

    function s(v) {
        return Scaler.s(v);
    }

    function tr(key, fallback) {
        return (root.plugin && root.plugin.t) ? root.plugin.t(key, fallback) : fallback;
    }

    function replace(text, key, value) {
        return String(text).split("{" + key + "}").join(String(value));
    }

    function settingValue(key, fallback) {
        let tick = root.settingsTick;
        if (!root.plugin || !root.plugin.setting) return fallback;
        let value = root.plugin.setting(key, fallback);
        return value === undefined || value === null ? fallback : value;
    }

    function fmtPct(value, dashZero) {
        let n = Number(value);
        if (!isFinite(n) || n < 0) n = 0;
        if (dashZero === true && n < 0.05) return "—";
        if (n >= 99.95) return "100%";
        if (n > 0 && n < 10) return (Math.round(n * 10) / 10).toFixed(1) + "%";
        return Math.round(n) + "%";
    }

    function fmtPctOrDash(value) {
        let n = Number(value);
        if (!isFinite(n) || n < 0.05) return "—";
        return root.fmtPct(n, false);
    }

    function fmtBytes(value) {
        let n = Number(value);
        if (!isFinite(n) || n < 0) n = 0;
        if (n >= 1024 * 1024 * 1024) return (n / (1024 * 1024 * 1024)).toFixed(1) + " GB";
        if (n >= 1024 * 1024) return Math.round(n / (1024 * 1024)) + " MB";
        if (n >= 1024) return Math.round(n / 1024) + " KB";
        return Math.round(n) + " B";
    }

    function fmtRate(value) {
        let n = Number(value);
        if (!isFinite(n) || n < 0) n = 0;
        if (n >= 1024 * 1024 * 1024) return (n / (1024 * 1024 * 1024)).toFixed(1) + " GB/s";
        if (n >= 1024 * 1024) {
            let mb = n / (1024 * 1024);
            return (mb >= 100 ? Math.round(mb) : (Math.round(mb * 10) / 10).toFixed(1)) + " MB/s";
        }
        if (n >= 1024) return Math.round(n / 1024) + " KB/s";
        return Math.round(n) + " B/s";
    }

    function fmtRateShort(value) {
        let n = Number(value);
        if (!isFinite(n) || n < 1) return "0 B/s";
        if (n >= 1024 * 1024 * 1024) return (n / (1024 * 1024 * 1024)).toFixed(1) + " GB/s";
        if (n >= 1024 * 1024) return (n / (1024 * 1024)).toFixed(1) + " MB/s";
        if (n >= 1024) return Math.round(n / 1024) + " KB/s";
        return Math.round(n) + " B/s";
    }

    function fmtFreq(mhz) {
        let n = Number(mhz);
        if (!isFinite(n) || n <= 0) return "—";
        if (n >= 1000) return (n / 1000).toFixed(1) + " GHz";
        return Math.round(n) + " MHz";
    }

    function fmtFreqPair(current, maximum) {
        let cur = Number(current);
        let max = Number(maximum);
        if (!isFinite(cur) || cur <= 0) return "—";
        if (isFinite(max) && max > 0) {
            if (cur >= 1000 && max >= 1000) {
                return (cur / 1000).toFixed(1) + " / " + (max / 1000).toFixed(1) + " GHz";
            }
            return root.fmtFreq(cur) + " / " + root.fmtFreq(max);
        }
        return root.fmtFreq(cur);
    }

    function applyDefaultSort() {
        root.sortKey = root.defaultSort;
        root.sortDesc = root.defaultDescending;
    }

    function setSort(key) {
        if (root.sortKey === key) {
            root.sortDesc = !root.sortDesc;
        } else {
            root.sortKey = key;
            root.sortDesc = true;
        }
        root.sortTouched = true;
        root.hoveredPid = -1;
        orderReleaseTimer.stop();
        root.syncProcessModel(true);
    }

    function toggleFilter(key) {
        if (key === "cpu") root.filterCpu = !root.filterCpu;
        else if (key === "gpu") root.filterGpu = !root.filterGpu;
        else if (key === "rss") root.filterRam = !root.filterRam;
        else if (key === "disk") root.filterDisk = !root.filterDisk;
        else if (key === "net") root.filterNet = !root.filterNet;
        root.hoveredPid = -1;
        orderReleaseTimer.stop();
    }

    function clearFilters() {
        root.filterCpu = false;
        root.filterGpu = false;
        root.filterRam = false;
        root.filterDisk = false;
        root.filterNet = false;
        root.hoveredPid = -1;
        orderReleaseTimer.stop();
    }

    function requestKill(pid) {
        if (!root.main) return;
        let target = Number(pid);
        if (!isFinite(target) || target <= 1) return;
        if (root.confirmEnd && root.confirmPid !== target) {
            root.confirmPid = target;
            confirmTimer.restart();
            return;
        }
        root.confirmPid = -1;
        confirmTimer.stop();
        root.main.killProcess(target);
    }

    function processValues(p) {
        return {
            pid: Number(p.pid),
            name: String(p.name || ""),
            cpu: Number(p.cpu || 0),
            gpu: Number(p.gpu || 0),
            rss: Number(p.rss || 0),
            disk: Number(p.disk || 0),
            net: Number(p.net || 0)
        };
    }

    function applyProcessValues(index, current, p) {
        let values = root.processValues(p);
        let keys = ["name", "cpu", "gpu", "rss", "disk", "net"];
        for (let i = 0; i < keys.length; i++) {
            let key = keys[i];
            if (current[key] !== values[key]) processModel.setProperty(index, key, values[key]);
        }
    }

    function syncProcessModel(forceOrder) {
        let desired = root.sortedProcesses || [];
        let wanted = {};
        for (let i = 0; i < desired.length; i++) wanted[String(desired[i].pid)] = desired[i];
        if (root.hoveredPid >= 0 && wanted[String(root.hoveredPid)] === undefined) root.hoveredPid = -1;
        for (let i = processModel.count - 1; i >= 0; i--) {
            let current = processModel.get(i);
            if (wanted[String(current.pid)] === undefined) processModel.remove(i);
        }
        let keepOrder = (root.hoveredPid >= 0 || orderReleaseTimer.running) && forceOrder !== true;
        if (keepOrder) {
            for (let i = 0; i < processModel.count; i++) {
                let current = processModel.get(i);
                let p = wanted[String(current.pid)];
                if (p) root.applyProcessValues(i, current, p);
            }
            let exists = {};
            for (let i = 0; i < processModel.count; i++) exists[String(processModel.get(i).pid)] = true;
            for (let i = 0; i < desired.length; i++) {
                let p = desired[i];
                if (exists[String(p.pid)] === true) continue;
                processModel.append(root.processValues(p));
            }
            return;
        }
        for (let target = 0; target < desired.length; target++) {
            let p = desired[target];
            let pid = Number(p.pid);
            let curIndex = -1;
            for (let i = 0; i < processModel.count; i++) {
                if (Number(processModel.get(i).pid) === pid) {
                    curIndex = i;
                    break;
                }
            }
            if (curIndex < 0) {
                processModel.insert(target, root.processValues(p));
            } else {
                if (curIndex !== target) processModel.move(curIndex, target, 1);
                let current = processModel.get(target);
                root.applyProcessValues(target, current, p);
            }
        }
        while (processModel.count > desired.length) processModel.remove(processModel.count - 1);
    }

    NumberAnimation {
        id: introAnim
        target: root
        property: "introMain"
        from: 0.0
        to: 1.0
        duration: 240
        easing.type: Easing.OutCubic
    }

    Timer {
        id: refreshTimer
        interval: root.refreshIntervalMs
        repeat: true
        running: root.shown
        onTriggered: if (root.main) root.main.refreshSnapshot()
    }

    Timer {
        id: confirmTimer
        interval: 3200
        repeat: false
        onTriggered: root.confirmPid = -1
    }

    Timer {
        id: orderReleaseTimer
        interval: 350
        repeat: false
        onTriggered: {
            if (root.hoveredPid < 0) root.syncProcessModel(true);
        }
    }

    ListModel {
        id: processModel
    }

    onShownChanged: {
        if (root.shown) {
            root.introMain = 0.0;
            introAnim.restart();
            root.confirmPid = -1;
            confirmTimer.stop();
            root.clearFilters();
            root.hoveredPid = -1;
            orderReleaseTimer.stop();
            root.sortTouched = false;
            root.applyDefaultSort();
            if (root.main) {
                root.main.clearMessages();
                root.main.refreshSnapshot();
            }
            refreshTimer.restart();
        } else {
            refreshTimer.stop();
            confirmTimer.stop();
            orderReleaseTimer.stop();
            root.confirmPid = -1;
            root.hoveredPid = -1;
            introAnim.stop();
            root.introMain = 0.0;
        }
    }

    onSortedProcessesChanged: root.syncProcessModel(false)

    Component.onCompleted: {
        root.applyDefaultSort();
        root.syncProcessModel(true);
        if (root.shown) {
            root.introMain = 1.0;
            if (root.main) root.main.refreshSnapshot();
            refreshTimer.restart();
        }
    }

    Connections {
        target: root.plugin
        ignoreUnknownSignals: true
        function onSettingsChanged() {
            root.settingsTick += 1;
            if (!root.sortTouched) root.applyDefaultSort();
        }
    }

    Item {
        id: bodyRoot
        anchors.fill: parent
        scale: 0.985 + 0.015 * root.introMain
        opacity: root.introMain
        transform: Translate { y: root.s(8) * (1.0 - root.introMain) }
        readonly property Item glassBackdropItem: bgBlur

        Rectangle {
            id: panel
            anchors.fill: parent
            radius: ThemeBackend.borderRadius
            color: Qt.alpha(ThemeBackend.base, ThemeBackend.elementOpacity)
            clip: true

            WallpaperBlur {
                id: bgBlur
                z: -1
                anchors.fill: parent
                radius: parent.radius
                surfaceEnabled: root.shown
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: root.s(16)
            spacing: root.s(10)

            RowLayout {
                Layout.fillWidth: true
                visible: root.showSummary && root.canExec
                spacing: root.s(8)

                TaskStatCard {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.minimumWidth: 0
                    title: root.tr("summary.cpu", "CPU")
                    value: root.cpuText
                    detail: root.cpuDetailText
                    showDetail: root.summaryDetails
                    valueColor: root.cpuPercent >= 85
                        ? ThemeBackend.red
                        : (root.cpuPercent >= 50 ? ThemeBackend.peach : ThemeBackend.text)
                }

                TaskStatCard {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.minimumWidth: 0
                    title: root.tr("summary.gpu", "GPU")
                    value: root.gpuText
                    detail: root.gpuDetailText
                    showDetail: root.summaryDetails
                    valueColor: root.gpuPercent >= 85
                        ? ThemeBackend.red
                        : (root.gpuPercent >= 50 ? ThemeBackend.peach : ThemeBackend.text)
                }

                TaskStatCard {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.minimumWidth: 0
                    title: root.tr("summary.ram", "RAM")
                    value: root.ramText
                    detail: root.ramDetailText
                    showDetail: root.summaryDetails
                    valueColor: root.ramPercent >= 90 ? ThemeBackend.red : ThemeBackend.text
                }

                TaskStatCard {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.minimumWidth: 0
                    title: root.tr("summary.disk", "Disk")
                    value: root.diskText
                    detail: root.diskDetailText
                    showDetail: root.summaryDetails
                }

                TaskStatCard {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.minimumWidth: 0
                    title: root.tr("summary.net", "Net")
                    value: root.netText
                    detail: root.netDetailText
                    showDetail: root.summaryDetails
                }
            }

            PluginText {
                Layout.fillWidth: true
                visible: root.hasError
                text: root.errorText
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: ThemeBackend.red
                font.family: ThemeBackend.fontFamily
                font.pixelSize: root.s(10.5)
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: Math.min(ThemeBackend.borderRadius, root.s(20))
                color: ThemeBackend.liquidGlass ? "transparent" : ThemeBackend.surface0
                clip: true

                GlassFill {
                    anchors.fill: parent
                    radius: parent.radius
                    tintColor: ThemeBackend.surface0
                    tintAmount: 0.3
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: root.s(10)
                    spacing: root.s(4)

                    Item {
                        id: columnHeader
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.s(28)
                        visible: root.canExec

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: root.s(8)
                            anchors.rightMargin: root.s(8)
                            spacing: root.colGap

                            PluginText {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.leftMargin: root.s(2)
                                verticalAlignment: Text.AlignVCenter
                                text: root.tr("column.process", "Process")
                                textFormat: Text.PlainText
                                color: ThemeBackend.subtext0
                                font.family: ThemeBackend.fontFamily
                                font.pixelSize: root.s(10)
                                font.weight: Font.Bold
                                elide: Text.ElideRight
                            }

                            TaskSortHeader {
                                Layout.preferredWidth: root.colCpu
                                Layout.fillHeight: true
                                label: root.tr("column.cpu", "CPU")
                                active: root.sortKey === "cpu"
                                descending: root.sortDesc
                                filterActive: root.filterCpu
                                onActivated: root.setSort("cpu")
                                onFilterToggled: root.toggleFilter("cpu")
                            }

                            TaskSortHeader {
                                Layout.preferredWidth: root.colGpu
                                Layout.fillHeight: true
                                label: root.tr("column.gpu", "GPU")
                                active: root.sortKey === "gpu"
                                descending: root.sortDesc
                                filterActive: root.filterGpu
                                onActivated: root.setSort("gpu")
                                onFilterToggled: root.toggleFilter("gpu")
                            }

                            TaskSortHeader {
                                Layout.preferredWidth: root.colRam
                                Layout.fillHeight: true
                                label: root.tr("column.ram", "RAM")
                                active: root.sortKey === "rss"
                                descending: root.sortDesc
                                filterActive: root.filterRam
                                onActivated: root.setSort("rss")
                                onFilterToggled: root.toggleFilter("rss")
                            }

                            TaskSortHeader {
                                Layout.preferredWidth: root.colDisk
                                Layout.fillHeight: true
                                label: root.tr("column.disk", "Disk I/O")
                                active: root.sortKey === "disk"
                                descending: root.sortDesc
                                filterActive: root.filterDisk
                                onActivated: root.setSort("disk")
                                onFilterToggled: root.toggleFilter("disk")
                            }

                            TaskSortHeader {
                                Layout.preferredWidth: root.colNet
                                Layout.fillHeight: true
                                label: root.tr("column.net", "Network")
                                active: root.sortKey === "net"
                                descending: root.sortDesc
                                filterActive: root.filterNet
                                onActivated: root.setSort("net")
                                onFilterToggled: root.toggleFilter("net")
                            }

                            Item {
                                Layout.preferredWidth: root.colAction
                                Layout.fillHeight: true
                            }
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        ListView {
                            id: appList
                            anchors.fill: parent
                            visible: root.canExec
                            clip: true
                            spacing: root.s(2)
                            boundsBehavior: Flickable.StopAtBounds
                            cacheBuffer: root.s(260)
                            model: processModel

                            delegate: Rectangle {
                                id: processRow

                                required property int index
                                required property int pid
                                required property string name
                                required property real cpu
                                required property real gpu
                                required property real rss
                                required property real disk
                                required property real net

                                readonly property bool armed: root.confirmPid === processRow.pid
                                readonly property bool ending: root.main !== null && Number(root.main.killingPid) === processRow.pid
                                readonly property bool hovered: processHover.hovered

                                width: appList.width
                                height: root.s(38)
                                radius: root.s(10)
                                color: processRow.armed
                                    ? Qt.alpha(ThemeBackend.red, 0.10)
                                    : (processRow.hovered
                                        ? ThemeBackend.surface1
                                        : ((root.alternateRows && processRow.index % 2 === 0)
                                            ? Qt.alpha(ThemeBackend.surface1, 0.35)
                                            : "transparent"))

                                HoverHandler {
                                    id: processHover
                                    onHoveredChanged: {
                                        if (processHover.hovered) {
                                            root.hoveredPid = processRow.pid;
                                            orderReleaseTimer.stop();
                                        } else if (root.hoveredPid === processRow.pid) {
                                            root.hoveredPid = -1;
                                            orderReleaseTimer.restart();
                                        }
                                    }
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: root.s(8)
                                    anchors.rightMargin: root.s(8)
                                    spacing: root.colGap

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.alignment: Qt.AlignVCenter
                                        spacing: 0

                                        PluginText {
                                            Layout.fillWidth: true
                                            text: processRow.name
                                            textFormat: Text.PlainText
                                            color: ThemeBackend.text
                                            font.family: ThemeBackend.fontFamily
                                            font.pixelSize: root.s(11.5)
                                            font.weight: Font.Medium
                                            elide: Text.ElideRight
                                        }

                                        PluginText {
                                            Layout.fillWidth: true
                                            text: "PID " + String(processRow.pid)
                                            textFormat: Text.PlainText
                                            color: ThemeBackend.subtext0
                                            font.family: ThemeBackend.fontFamily
                                            font.pixelSize: root.s(9.5)
                                            elide: Text.ElideRight
                                        }
                                    }

                                    PluginText {
                                        Layout.preferredWidth: root.colCpu
                                        Layout.alignment: Qt.AlignVCenter
                                        horizontalAlignment: Text.AlignRight
                                        text: root.fmtPct(processRow.cpu, false)
                                        textFormat: Text.PlainText
                                        color: processRow.cpu >= 0.05 ? ThemeBackend.text : root.mutedValueColor
                                        font.family: ThemeBackend.fontFamily
                                        font.pixelSize: root.s(10.5)
                                        font.weight: Font.Medium
                                        elide: Text.ElideRight
                                    }

                                    PluginText {
                                        Layout.preferredWidth: root.colGpu
                                        Layout.alignment: Qt.AlignVCenter
                                        horizontalAlignment: Text.AlignRight
                                        text: root.fmtPctOrDash(processRow.gpu)
                                        textFormat: Text.PlainText
                                        color: processRow.gpu >= 0.05 ? ThemeBackend.text : root.mutedValueColor
                                        font.family: ThemeBackend.fontFamily
                                        font.pixelSize: root.s(10.5)
                                        font.weight: Font.Medium
                                        elide: Text.ElideRight
                                    }

                                    PluginText {
                                        Layout.preferredWidth: root.colRam
                                        Layout.alignment: Qt.AlignVCenter
                                        horizontalAlignment: Text.AlignRight
                                        text: root.fmtBytes(processRow.rss)
                                        textFormat: Text.PlainText
                                        color: ThemeBackend.text
                                        font.family: ThemeBackend.fontFamily
                                        font.pixelSize: root.s(10.5)
                                        font.weight: Font.Medium
                                        elide: Text.ElideRight
                                    }

                                    PluginText {
                                        Layout.preferredWidth: root.colDisk
                                        Layout.alignment: Qt.AlignVCenter
                                        horizontalAlignment: Text.AlignRight
                                        text: processRow.disk > 0 ? root.fmtRate(processRow.disk) : "—"
                                        textFormat: Text.PlainText
                                        color: processRow.disk > 0 ? ThemeBackend.text : root.mutedValueColor
                                        font.family: ThemeBackend.fontFamily
                                        font.pixelSize: root.s(10.5)
                                        font.weight: Font.Medium
                                        elide: Text.ElideRight
                                    }

                                    PluginText {
                                        Layout.preferredWidth: root.colNet
                                        Layout.alignment: Qt.AlignVCenter
                                        horizontalAlignment: Text.AlignRight
                                        text: processRow.net > 0 ? root.fmtRate(processRow.net) : "—"
                                        textFormat: Text.PlainText
                                        color: processRow.net > 0 ? ThemeBackend.text : root.mutedValueColor
                                        font.family: ThemeBackend.fontFamily
                                        font.pixelSize: root.s(10.5)
                                        font.weight: Font.Medium
                                        elide: Text.ElideRight
                                    }

                                    ClickButton {
                                        Layout.preferredWidth: root.colAction
                                        Layout.preferredHeight: root.s(26)
                                        Layout.alignment: Qt.AlignVCenter | Qt.AlignRight
                                        enabled: root.canExec && root.main !== null && Number(root.main.killingPid) < 0
                                        opacity: enabled ? 1.0 : 0.5
                                        horizontalPadding: root.s(8)
                                        cornerRadius: root.s(7)
                                        buttonText: processRow.ending
                                            ? root.tr("action.working", "Ending…")
                                            : (processRow.armed
                                                ? root.tr("action.confirm", "Confirm?")
                                                : root.tr("action.end", "End"))
                                        textFontSize: root.s(10)
                                        accentColor: processRow.armed
                                            ? Qt.alpha(ThemeBackend.red, 0.30)
                                            : ThemeBackend.surface2
                                        textColor: processRow.armed ? ThemeBackend.red : ThemeBackend.text
                                        onClicked: root.requestKill(processRow.pid)
                                    }
                                }
                            }
                        }

                        ColumnLayout {
                            anchors.centerIn: parent
                            width: parent.width - root.s(40)
                            spacing: root.s(6)
                            visible: !root.canExec

                            PluginIcon {
                                Layout.alignment: Qt.AlignHCenter
                                text: "󰌾"
                                font.pixelSize: root.s(24)
                                color: ThemeBackend.surface2
                            }

                            PluginText {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: root.tr("state.permission_title", "Run commands permission required")
                                textFormat: Text.PlainText
                                wrapMode: Text.WordWrap
                                color: ThemeBackend.text
                                font.family: ThemeBackend.fontFamily
                                font.pixelSize: root.s(12.5)
                                font.weight: Font.Bold
                            }

                            PluginText {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: root.tr("state.permission_desc", "Allow Run commands (exec) for Task Center to read processes and end tasks.")
                                textFormat: Text.PlainText
                                wrapMode: Text.WordWrap
                                color: ThemeBackend.subtext0
                                font.family: ThemeBackend.fontFamily
                                font.pixelSize: root.s(10.5)
                            }
                        }

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: root.s(6)
                            visible: root.canExec && root.procs.length === 0 && root.main !== null && root.main.loading === true && root.errorText === ""

                            PluginIcon {
                                Layout.alignment: Qt.AlignHCenter
                                text: "󰔟"
                                font.pixelSize: root.s(22)
                                color: ThemeBackend.surface2
                            }

                            PluginText {
                                Layout.alignment: Qt.AlignHCenter
                                text: root.tr("state.loading", "Reading processes…")
                                textFormat: Text.PlainText
                                color: ThemeBackend.subtext0
                                font.family: ThemeBackend.fontFamily
                                font.pixelSize: root.s(11)
                            }
                        }

                        ColumnLayout {
                            anchors.centerIn: parent
                            width: parent.width - root.s(40)
                            spacing: root.s(6)
                            visible: root.canExec && root.procs.length === 0 && !(root.main !== null && root.main.loading === true) && root.errorText === ""

                            PluginIcon {
                                Layout.alignment: Qt.AlignHCenter
                                text: "󰍛"
                                font.pixelSize: root.s(22)
                                color: ThemeBackend.surface2
                            }

                            PluginText {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: root.tr("state.no_processes", "No processes found")
                                textFormat: Text.PlainText
                                wrapMode: Text.WordWrap
                                color: ThemeBackend.subtext0
                                font.family: ThemeBackend.fontFamily
                                font.pixelSize: root.s(11)
                            }
                        }

                        ColumnLayout {
                            anchors.centerIn: parent
                            width: parent.width - root.s(40)
                            spacing: root.s(6)
                            visible: root.canExec && root.procs.length > 0 && root.hasActiveFilters && root.sortedProcesses.length === 0

                            PluginIcon {
                                Layout.alignment: Qt.AlignHCenter
                                text: "󰈲"
                                font.pixelSize: root.s(22)
                                color: ThemeBackend.surface2
                            }

                            PluginText {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: root.tr("state.no_matches", "No processes match the active filters")
                                textFormat: Text.PlainText
                                wrapMode: Text.WordWrap
                                color: ThemeBackend.subtext0
                                font.family: ThemeBackend.fontFamily
                                font.pixelSize: root.s(11)
                            }

                            ClickButton {
                                Layout.alignment: Qt.AlignHCenter
                                implicitHeight: root.s(28)
                                horizontalPadding: root.s(12)
                                cornerRadius: root.s(7)
                                buttonText: root.tr("action.clear_filters", "Clear filters")
                                textFontSize: root.s(10.5)
                                accentColor: ThemeBackend.surface1
                                textColor: ThemeBackend.text
                                onClicked: root.clearFilters()
                            }
                        }

                        ColumnLayout {
                            anchors.centerIn: parent
                            width: parent.width - root.s(40)
                            spacing: root.s(6)
                            visible: root.canExec && root.procs.length === 0 && root.errorText !== "" && !(root.main !== null && root.main.loading === true)

                            PluginIcon {
                                Layout.alignment: Qt.AlignHCenter
                                text: "󰀦"
                                font.pixelSize: root.s(22)
                                color: ThemeBackend.red
                            }

                            PluginText {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: root.tr("state.read_failed", "Could not read process information")
                                textFormat: Text.PlainText
                                wrapMode: Text.WordWrap
                                color: ThemeBackend.subtext0
                                font.family: ThemeBackend.fontFamily
                                font.pixelSize: root.s(11)
                            }
                        }
                    }
                }
            }
        }
    }
}
