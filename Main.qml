import QtQuick
import qs.sdk

// Background bridge for Task Center: collects process snapshots and ends tasks.
PluginMain {
    id: root

    readonly property bool canExec: {
        let p = root.plugin;
        if (!p || !p.permissions || !p.permissions.has) return false;
        return p.permissions.has("exec");
    }
    readonly property string helperPath: root.plugin ? (root.plugin.path + "/helper/taskcenter_helper.py") : "helper/taskcenter_helper.py"

    property var snapshot: ({})
    property bool loading: false
    property bool ready: false
    property int killingPid: -1
    property string lastErrorCode: ""
    property string lastError: ""

    function baseArgs() {
        return [
            "python3", root.helperPath,
            "--data-dir", root.plugin.dataDir,
            "--run-dir", root.plugin.runDir,
            "--cache-dir", root.plugin.cacheDir
        ];
    }

    function helper(args, cb) {
        if (!root.canExec) {
            let res = { "ok": false, "code": "permission_exec", "error": "" };
            if (cb) cb(res, 1);
            return false;
        }
        let argv = root.baseArgs().concat(args);
        let started = root.plugin.exec(argv, function(code, out, err) {
            if (!root) return;
            let data = null;
            try {
                data = JSON.parse(String(out || "").trim());
            } catch (e) {
                data = null;
            }
            if (!data || typeof data !== "object") {
                if (code === -1) {
                    data = { "ok": false, "code": "python_missing", "error": "" };
                } else {
                    let detail = String(err || "").trim();
                    if (detail === "") detail = "The helper exited with code " + code;
                    data = { "ok": false, "code": "helper_failed", "error": detail };
                }
            }
            if (cb) cb(data, code);
        });
        if (!started) {
            let res = { "ok": false, "code": "permission_exec", "error": "" };
            if (cb) cb(res, 1);
            return false;
        }
        return true;
    }

    function isKillError(code) {
        return ["permission_denied", "not_found", "invalid_pid", "kill_failed", "busy"].indexOf(String(code || "")) >= 0;
    }

    function setErrorFrom(data) {
        if (!data) {
            root.lastErrorCode = "unknown_error";
            root.lastError = "";
            return;
        }
        let code = data.code ? String(data.code) : "";
        if (code === "" && data.error) code = "unknown_error";
        root.lastErrorCode = code;
        root.lastError = data.error ? String(data.error) : "";
    }

    function clearMessages() {
        root.lastError = "";
        root.lastErrorCode = "";
    }

    function refreshSnapshot(cb) {
        if (!root.canExec) {
            root.lastErrorCode = "permission_exec";
            root.lastError = "";
            if (cb) cb({ "ok": false, "code": "permission_exec", "error": "" });
            return;
        }
        if (root.loading) {
            if (cb) cb(null);
            return;
        }
        root.loading = true;
        root.helper(["snapshot"], function(data) {
            root.loading = false;
            if (data && data.ok === true) {
                root.snapshot = data;
                root.ready = true;
                if (!root.isKillError(root.lastErrorCode)) root.clearMessages();
            } else {
                let failure = data || { "code": "snapshot_failed", "error": "" };
                root.setErrorFrom(failure);
                if (root.plugin && root.plugin.log) {
                    root.plugin.log.warn("Snapshot failed: " + String(failure.code || "") + " " + String(failure.error || ""));
                }
            }
            if (cb) cb(data);
        });
    }

    function killProcess(pid, cb) {
        if (!root.canExec) {
            root.lastErrorCode = "permission_exec";
            root.lastError = "";
            if (cb) cb({ "ok": false, "code": "permission_exec", "error": "" });
            return;
        }
        if (root.killingPid >= 0) {
            if (cb) cb({ "ok": false, "code": "busy", "error": "" });
            return;
        }
        let target = Number(pid);
        if (!isFinite(target) || target <= 1) {
            root.lastErrorCode = "invalid_pid";
            root.lastError = "";
            if (cb) cb({ "ok": false, "code": "invalid_pid", "error": "" });
            return;
        }
        root.clearMessages();
        root.killingPid = target;
        root.helper(["kill", "--pid", String(target)], function(data) {
            root.killingPid = -1;
            if (data && data.ok === true) {
                if (cb) cb(data);
                root.refreshSnapshot(null);
            } else {
                let failure = data || { "code": "kill_failed", "error": "" };
                root.setErrorFrom(failure);
                if (root.plugin && root.plugin.log) {
                    root.plugin.log.warn("Could not end task " + String(target) + ": " + String(failure.code || "") + " " + String(failure.error || ""));
                }
                if (cb) cb(failure);
            }
        });
    }
}
