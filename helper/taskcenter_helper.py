#!/usr/bin/env python3
"""Task Center plugin helper.

Short-lived JSON commands for the Task Center popup:
- snapshot: collect CPU / GPU / RAM / disk / network counters and per-process rates
- kill: end one process (SIGTERM, falling back to SIGKILL after a short wait)

Only standard-library Python is used. The helper reads /proc, /sys and Linux
sock_diag netlink for per-process TCP counters; NVIDIA GPUs use NVML via
ctypes when the driver library is present. It writes only sample.json inside
the plugin run directory.
"""

import argparse
import ctypes
import glob
import json
import os
import signal
import socket
import struct
import sys
import time

APP_NAME = "TaskCenter"
SAMPLE_DELAY = 0.30
STALE_SECONDS = 8.0
PAGE_SIZE = os.sysconf("SC_PAGE_SIZE")
KILL_TERM_WAIT = 0.75
KILL_KILL_WAIT = 0.45

SKIP_DISK_PREFIXES = ("loop", "ram", "zram", "dm-", "md", "sr")
VIRTUAL_NET_PREFIXES = ("lo", "veth", "docker", "br-", "virbr", "tun", "tap", "wg", "tailscale", "zt")

NETLINK_SOCK_DIAG = 4
SOCK_DIAG_BY_FAMILY = 20
NLMSG_ERROR = 2
NLMSG_DONE = 3
NLM_F_REQUEST = 0x01
NLM_F_ROOT = 0x100
NLM_F_MATCH = 0x200
INET_DIAG_INFO = 2
TCP_INFO_BYTES_ACKED_OFFSET = 120
TCP_INFO_BYTES_RECEIVED_OFFSET = 128
TCP_INFO_MIN_BYTES = 136

_NVIDIA_CACHE = {"loaded": False, "value": None}


class Paths:
    def __init__(self, data_dir, run_dir, cache_dir):
        self.data_dir = os.path.abspath(data_dir)
        self.run_dir = os.path.abspath(run_dir)
        self.cache_dir = os.path.abspath(cache_dir)
        for folder in (self.data_dir, self.run_dir, self.cache_dir):
            try:
                os.makedirs(folder, exist_ok=True)
                os.chmod(folder, 0o700)
            except OSError:
                pass
        self.state_file = os.path.join(self.run_dir, "sample.json")


def read_json(path, default=None):
    try:
        with open(path, "r", encoding="utf-8") as handle:
            return json.load(handle)
    except Exception:
        return default


def write_json(path, obj, mode=0o600):
    directory = os.path.dirname(os.path.abspath(path))
    try:
        os.makedirs(directory, exist_ok=True)
    except OSError:
        pass
    tmp = "%s.tmp.%d" % (path, os.getpid())
    try:
        data = json.dumps(obj, ensure_ascii=False, separators=(",", ":"))
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, mode)
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(data)
            handle.flush()
        try:
            os.chmod(tmp, mode)
        except OSError:
            pass
        os.replace(tmp, path)
    except Exception:
        try:
            if os.path.exists(tmp):
                os.unlink(tmp)
        except OSError:
            pass
        raise


def read_text(path, limit=65536):
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as handle:
            return handle.read(limit)
    except OSError:
        return ""


def read_cpu_times():
    text = read_text("/proc/stat", 16384)
    for line in text.splitlines():
        if not line.startswith("cpu "):
            continue
        parts = line.split()[1:]
        try:
            values = [int(part) for part in parts]
        except ValueError:
            return 0, 0
        total = sum(values)
        idle = values[3] + (values[4] if len(values) > 4 else 0)
        return total, idle
    return 0, 0


def read_memory():
    data = {}
    for line in read_text("/proc/meminfo", 65536).splitlines():
        if ":" not in line:
            continue
        key, value = line.split(":", 1)
        parts = value.split()
        if parts and parts[0].isdigit():
            data[key] = int(parts[0]) * 1024
    total = data.get("MemTotal", 0)
    available = data.get("MemAvailable", data.get("MemFree", 0))
    used = max(0, total - available)
    percent = round(used / total * 100.0, 1) if total > 0 else 0.0
    return {"total": total, "used": used, "percent": percent}


def read_diskstats():
    devices = set()
    try:
        for name in os.listdir("/sys/block"):
            if name.startswith(SKIP_DISK_PREFIXES):
                continue
            devices.add(name)
    except OSError:
        devices = set()
    counters = {}
    for line in read_text("/proc/diskstats", 262144).splitlines():
        parts = line.split()
        if len(parts) < 10:
            continue
        name = parts[2]
        if name.startswith(SKIP_DISK_PREFIXES):
            continue
        if devices and name not in devices:
            continue
        try:
            counters[name] = [int(parts[5]), int(parts[9])]
        except ValueError:
            continue
    return counters


def read_netdev():
    all_non_lo = {}
    physical = {}
    for line in read_text("/proc/net/dev", 131072).splitlines():
        if ":" not in line:
            continue
        name, data = line.split(":", 1)
        name = name.strip()
        if name == "" or name == "lo":
            continue
        parts = data.split()
        if len(parts) < 9:
            continue
        try:
            rx = int(parts[0])
            tx = int(parts[8])
        except ValueError:
            continue
        all_non_lo[name] = [rx, tx]
        if os.path.isdir("/sys/class/net/%s/device" % name):
            physical[name] = [rx, tx]
    if physical:
        return physical
    return {name: data for name, data in all_non_lo.items() if not name.startswith(VIRTUAL_NET_PREFIXES)}


def read_int_file(path):
    text = read_text(path, 64).strip()
    if text == "":
        return 0
    try:
        return int(text)
    except ValueError:
        try:
            return int(float(text))
        except ValueError:
            return 0


def read_cpu_frequency():
    current = []
    maximum = []
    try:
        cpu_dirs = sorted(glob.glob("/sys/devices/system/cpu/cpu[0-9]*"))
    except OSError:
        cpu_dirs = []
    for cpu_dir in cpu_dirs:
        base = os.path.join(cpu_dir, "cpufreq")
        cur = read_int_file(os.path.join(base, "scaling_cur_freq"))
        if cur <= 0:
            cur = read_int_file(os.path.join(base, "cpuinfo_cur_freq"))
        mx = read_int_file(os.path.join(base, "cpuinfo_max_freq"))
        if mx <= 0:
            mx = read_int_file(os.path.join(base, "scaling_max_freq"))
        if cur > 0:
            current.append(cur / 1000.0)
        if mx > 0:
            maximum.append(mx / 1000.0)
    if current:
        cur_avg = sum(current) / len(current)
        max_avg = sum(maximum) / len(maximum) if maximum else 0.0
        return cur_avg, max_avg
    mhz = []
    for line in read_text("/proc/cpuinfo", 524288).splitlines():
        if line.lower().startswith("cpu mhz") and ":" in line:
            try:
                mhz.append(float(line.split(":", 1)[1].strip()))
            except ValueError:
                pass
    if mhz:
        return sum(mhz) / len(mhz), 0.0
    return 0.0, 0.0


class _NvmlUtilization(ctypes.Structure):
    _fields_ = [
        ("gpu", ctypes.c_uint),
        ("memory", ctypes.c_uint),
    ]


class _NvmlMemory(ctypes.Structure):
    _fields_ = [
        ("total", ctypes.c_ulonglong),
        ("free", ctypes.c_ulonglong),
        ("used", ctypes.c_ulonglong),
    ]


def read_nvidia_gpu():
    if _NVIDIA_CACHE["loaded"]:
        return _NVIDIA_CACHE["value"]
    _NVIDIA_CACHE["loaded"] = True
    _NVIDIA_CACHE["value"] = None
    lib = None
    for name in ("libnvidia-ml.so.1", "libnvidia-ml.so"):
        try:
            lib = ctypes.CDLL(name)
            break
        except OSError:
            lib = None
    if lib is None:
        return None
    try:
        init = getattr(lib, "nvmlInit_v2", None) or getattr(lib, "nvmlInit", None)
        shutdown = getattr(lib, "nvmlShutdown", None)
        get_count = getattr(lib, "nvmlDeviceGetCount_v2", None) or getattr(lib, "nvmlDeviceGetCount", None)
        get_handle = getattr(lib, "nvmlDeviceGetHandleByIndex_v2", None) or getattr(lib, "nvmlDeviceGetHandleByIndex", None)
        get_util = getattr(lib, "nvmlDeviceGetUtilizationRates", None)
        get_mem = getattr(lib, "nvmlDeviceGetMemoryInfo", None)
        if not (init and get_count and get_handle and get_util and get_mem):
            return None
        init.restype = ctypes.c_int
        if shutdown:
            shutdown.restype = ctypes.c_int
        get_count.argtypes = [ctypes.POINTER(ctypes.c_uint)]
        get_count.restype = ctypes.c_int
        get_handle.argtypes = [ctypes.c_uint, ctypes.POINTER(ctypes.c_void_p)]
        get_handle.restype = ctypes.c_int
        get_util.argtypes = [ctypes.c_void_p, ctypes.POINTER(_NvmlUtilization)]
        get_util.restype = ctypes.c_int
        get_mem.argtypes = [ctypes.c_void_p, ctypes.POINTER(_NvmlMemory)]
        get_mem.restype = ctypes.c_int
        if init() != 0:
            return None
        try:
            count = ctypes.c_uint(0)
            if get_count(ctypes.byref(count)) != 0:
                return None
            utils = []
            used = 0
            total = 0
            for index in range(count.value):
                handle = ctypes.c_void_p()
                if get_handle(index, ctypes.byref(handle)) != 0:
                    continue
                util = _NvmlUtilization()
                if get_util(handle, ctypes.byref(util)) == 0:
                    utils.append(float(util.gpu))
                mem = _NvmlMemory()
                if get_mem(handle, ctypes.byref(mem)) == 0 and mem.total > 0:
                    used += int(mem.used)
                    total += int(mem.total)
            if utils:
                _NVIDIA_CACHE["value"] = {
                    "percent": max(0.0, min(100.0, max(utils))),
                    "memory_used": used if total > 0 else 0,
                    "memory_total": total if total > 0 else 0,
                }
        finally:
            if shutdown:
                try:
                    shutdown()
                except Exception:
                    pass
    except Exception:
        _NVIDIA_CACHE["value"] = None
    return _NVIDIA_CACHE["value"]


def read_gpu_overall():
    for path in sorted(glob.glob("/sys/class/drm/card*/device/gpu_busy_percent")):
        text = read_text(path, 64).strip()
        try:
            value = float(text)
        except ValueError:
            continue
        return max(0.0, min(100.0, value))
    nv = read_nvidia_gpu()
    if nv:
        return nv["percent"]
    return None


def read_gpu_memory():
    used = 0
    total = 0
    for device in sorted(glob.glob("/sys/class/drm/card*/device")):
        mem_used = read_int_file(os.path.join(device, "mem_info_vram_used"))
        mem_total = read_int_file(os.path.join(device, "mem_info_vram_total"))
        if mem_total > 0:
            used += max(0, mem_used)
            total += mem_total
    if total > 0:
        return used, total
    nv = read_nvidia_gpu()
    if nv and nv["memory_total"] > 0:
        return nv["memory_used"], nv["memory_total"]
    return 0, 0


def parse_fdinfo_gpu(path):
    text = read_text(path, 65536)
    if "drm-driver:" not in text:
        return None
    driver = ""
    pdev = ""
    client = ""
    engines = {}
    memory = {}
    for raw in text.splitlines():
        line = raw.strip()
        if line.startswith("drm-driver:"):
            driver = line.split(":", 1)[1].strip()
        elif line.startswith("drm-pdev:"):
            pdev = line.split(":", 1)[1].strip()
        elif line.startswith("drm-client-id:"):
            client = line.split(":", 1)[1].strip()
        elif line.startswith("drm-engine-"):
            key, value = line.split(":", 1)
            key = key.strip()
            if "capacity" in key:
                continue
            field = value.strip().split()[0] if value.strip() else ""
            if field.isdigit():
                engines[key] = int(field)
        elif line.startswith("drm-memory-"):
            key, value = line.split(":", 1)
            key = key.strip()
            parts = value.strip().split()
            if not parts or not parts[0].isdigit():
                continue
            amount = int(parts[0])
            unit = parts[1].lower() if len(parts) > 1 else "kib"
            if unit in ("kib", "kb"):
                amount *= 1024
            elif unit in ("mib", "mb"):
                amount *= 1024 * 1024
            elif unit in ("gib", "gb"):
                amount *= 1024 * 1024 * 1024
            memory[key] = amount
    if driver == "":
        return None
    return {
        "key": (driver, pdev, client or os.path.basename(path)),
        "engines": engines,
        "memory": memory,
    }


def read_process_gpu(proc_dir):
    fd_dir = os.path.join(proc_dir, "fdinfo")
    try:
        names = os.listdir(fd_dir)
    except OSError:
        return 0, False, 0
    clients = {}
    engine_seen = False
    for name in names:
        parsed = parse_fdinfo_gpu(os.path.join(fd_dir, name))
        if not parsed:
            continue
        key = parsed["key"]
        slot = clients.setdefault(key, {"engines": {}, "memory": {}})
        for engine, value in parsed["engines"].items():
            engine_seen = True
            if value > slot["engines"].get(engine, -1):
                slot["engines"][engine] = value
        for mem_key, amount in parsed["memory"].items():
            if amount > slot["memory"].get(mem_key, -1):
                slot["memory"][mem_key] = amount
    total_ns = 0
    total_mem = 0
    for slot in clients.values():
        total_ns += sum(slot["engines"].values())
        total_mem += sum(slot["memory"].values())
    return total_ns, engine_seen, total_mem


def netlink_tcp_dump(family):
    results = {}
    try:
        sock = socket.socket(socket.AF_NETLINK, socket.SOCK_DGRAM, NETLINK_SOCK_DIAG)
    except OSError:
        return results
    try:
        sock.settimeout(0.8)
        sock.bind((0, 0))
        seq = 1
        request = struct.pack(
            "=BBBBI2s2s4I4II2I",
            family,
            socket.IPPROTO_TCP,
            1 << (INET_DIAG_INFO - 1),
            0,
            0xFFFFFFFF,
            b"\0\0",
            b"\0\0",
            0, 0, 0, 0,
            0, 0, 0, 0,
            0,
            0, 0,
        )
        header = struct.pack(
            "=IHHII",
            16 + len(request),
            SOCK_DIAG_BY_FAMILY,
            NLM_F_REQUEST | NLM_F_ROOT | NLM_F_MATCH,
            seq,
            0,
        )
        sock.send(header + request)
        done = False
        while not done:
            try:
                data = sock.recv(262144)
            except (socket.timeout, OSError):
                break
            if not data:
                break
            offset = 0
            while offset + 16 <= len(data):
                msg_len, msg_type, _flags, _seq, _pid = struct.unpack_from("=IHHII", data, offset)
                if msg_len < 16 or offset + msg_len > len(data):
                    done = True
                    break
                if msg_type == NLMSG_DONE or msg_type == NLMSG_ERROR:
                    done = True
                    break
                if msg_type == SOCK_DIAG_BY_FAMILY:
                    payload = data[offset + 16:offset + msg_len]
                    if len(payload) >= 72:
                        inode = struct.unpack_from("=I", payload, 68)[0]
                        if inode > 0:
                            received = 0
                            sent = 0
                            pos = 72
                            while pos + 4 <= len(payload):
                                rta_len, rta_type = struct.unpack_from("=HH", payload, pos)
                                if rta_len < 4 or pos + rta_len > len(payload):
                                    break
                                if rta_type == INET_DIAG_INFO and rta_len >= 4 + TCP_INFO_MIN_BYTES:
                                    info = payload[pos + 4:pos + rta_len]
                                    sent = struct.unpack_from("=Q", info, TCP_INFO_BYTES_ACKED_OFFSET)[0]
                                    received = struct.unpack_from("=Q", info, TCP_INFO_BYTES_RECEIVED_OFFSET)[0]
                                    break
                                pos += (rta_len + 3) & ~3
                            entry = results.get(inode)
                            if entry is None:
                                results[inode] = [received, sent]
                            else:
                                entry[0] = max(entry[0], received)
                                entry[1] = max(entry[1], sent)
                offset += (msg_len + 3) & ~3
    finally:
        try:
            sock.close()
        except OSError:
            pass
    return results


def read_net_sockets():
    by_inode = {}
    for family in (socket.AF_INET, socket.AF_INET6):
        for inode, counters in netlink_tcp_dump(family).items():
            entry = by_inode.get(inode)
            if entry is None:
                by_inode[inode] = [counters[0], counters[1]]
            else:
                entry[0] = max(entry[0], counters[0])
                entry[1] = max(entry[1], counters[1])
    if not by_inode:
        return {}
    out = {}
    try:
        entries = os.listdir("/proc")
    except OSError:
        entries = []
    for entry in entries:
        if not entry.isdigit():
            continue
        fd_dir = os.path.join("/proc", entry, "fd")
        try:
            fds = os.listdir(fd_dir)
        except OSError:
            continue
        total = None
        for fd in fds:
            try:
                target = os.readlink(os.path.join(fd_dir, fd))
            except OSError:
                continue
            if not target.startswith("socket:[") or not target.endswith("]"):
                continue
            try:
                inode = int(target[8:-1])
            except ValueError:
                continue
            counters = by_inode.get(inode)
            if counters is None:
                continue
            if total is None:
                total = [0, 0]
            total[0] += counters[0]
            total[1] += counters[1]
        if total is not None:
            out[int(entry)] = total
    return out


def parse_stat(text):
    start = text.find("(")
    end = text.rfind(")")
    if start < 0 or end < 0 or end <= start:
        return None
    comm = text[start + 1:end]
    rest = text[end + 2:].split()
    if len(rest) < 20:
        return None
    try:
        return {
            "comm": comm,
            "state": rest[0],
            "ppid": int(rest[1]),
            "utime": int(rest[11]),
            "stime": int(rest[12]),
            "starttime": int(rest[19]),
        }
    except ValueError:
        return None


def read_process_io(proc_dir):
    read_bytes = 0
    write_bytes = 0
    text = read_text(os.path.join(proc_dir, "io"), 8192)
    for line in text.splitlines():
        if line.startswith("read_bytes:"):
            try:
                read_bytes = int(line.split(":", 1)[1].strip())
            except ValueError:
                pass
        elif line.startswith("write_bytes:"):
            try:
                write_bytes = int(line.split(":", 1)[1].strip())
            except ValueError:
                pass
    return read_bytes, write_bytes


def read_rss(proc_dir):
    parts = read_text(os.path.join(proc_dir, "statm"), 256).split()
    if len(parts) < 2:
        return 0
    try:
        return max(0, int(parts[1])) * PAGE_SIZE
    except ValueError:
        return 0


def collect_processes():
    sockets = read_net_sockets()
    processes = {}
    gpu_supported = False
    gpu_mem_total = 0
    try:
        entries = os.listdir("/proc")
    except OSError:
        entries = []
    self_pid = os.getpid()
    for entry in entries:
        if not entry.isdigit():
            continue
        pid = int(entry)
        if pid == self_pid:
            continue
        proc_dir = os.path.join("/proc", entry)
        stat = parse_stat(read_text(os.path.join(proc_dir, "stat"), 4096))
        if not stat:
            continue
        if pid == 2 or stat["ppid"] == 2 or stat["state"] == "Z":
            continue
        rss = read_rss(proc_dir)
        disk_read, disk_write = read_process_io(proc_dir)
        gpu_ns, gpu_seen, gpu_mem = read_process_gpu(proc_dir)
        if gpu_seen:
            gpu_supported = True
        gpu_mem_total += gpu_mem
        net = sockets.get(pid, [0, 0])
        name = stat["comm"].strip()
        if name == "":
            name = "pid %d" % pid
        processes[str(pid)] = {
            "pid": pid,
            "name": name,
            "start": stat["starttime"],
            "cpu": stat["utime"] + stat["stime"],
            "rss": rss,
            "disk_r": disk_read,
            "disk_w": disk_write,
            "gpu_ns": gpu_ns,
            "net_r": net[0],
            "net_t": net[1],
        }
    return processes, gpu_supported, gpu_mem_total


def collect_counters():
    t = time.monotonic()
    cpu_total, cpu_idle = read_cpu_times()
    cpu_freq, cpu_freq_max = read_cpu_frequency()
    memory = read_memory()
    disk = read_diskstats()
    net = read_netdev()
    gpu_overall = read_gpu_overall()
    gpu_mem_used, gpu_mem_total = read_gpu_memory()
    processes, gpu_supported, proc_gpu_mem = collect_processes()
    if gpu_mem_total <= 0 and proc_gpu_mem > 0:
        gpu_mem_used = proc_gpu_mem
    return {
        "t": t,
        "cpu_total": cpu_total,
        "cpu_idle": cpu_idle,
        "cpu_freq_mhz": cpu_freq,
        "cpu_freq_max_mhz": cpu_freq_max,
        "mem": memory,
        "disk": disk,
        "net": net,
        "gpu_overall": gpu_overall,
        "gpu_mem_used": gpu_mem_used,
        "gpu_mem_total": gpu_mem_total,
        "gpu_supported": gpu_supported,
        "procs": processes,
    }


def compute_snapshot(prev, cur):
    dt = cur["t"] - prev["t"]
    if dt <= 0.001:
        dt = 0.001

    cpu_total_delta = max(0, cur["cpu_total"] - prev["cpu_total"])
    cpu_idle_delta = max(0, cur["cpu_idle"] - prev["cpu_idle"])
    if cpu_total_delta > 0:
        cpu_percent = max(0.0, min(100.0, (1.0 - cpu_idle_delta / cpu_total_delta) * 100.0))
    else:
        cpu_percent = 0.0

    read_bps = 0.0
    write_bps = 0.0
    for name, values in cur["disk"].items():
        before = prev["disk"].get(name)
        if not before:
            continue
        try:
            read_bps += max(0, int(values[0]) - int(before[0])) * 512.0 / dt
            write_bps += max(0, int(values[1]) - int(before[1])) * 512.0 / dt
        except (TypeError, ValueError, IndexError):
            pass

    rx_bps = 0.0
    tx_bps = 0.0
    for name, values in cur["net"].items():
        before = prev["net"].get(name)
        if not before:
            continue
        try:
            rx_bps += max(0, int(values[0]) - int(before[0])) / dt
            tx_bps += max(0, int(values[1]) - int(before[1])) / dt
        except (TypeError, ValueError, IndexError):
            pass

    processes = []
    gpu_delta_sum = 0
    for pid_key, proc in cur["procs"].items():
        before = prev["procs"].get(pid_key)
        same = bool(before and before.get("start") == proc.get("start"))
        cpu_delta = max(0, proc["cpu"] - before["cpu"]) if same else 0
        disk_r_delta = max(0, proc["disk_r"] - before["disk_r"]) if same else 0
        disk_w_delta = max(0, proc["disk_w"] - before["disk_w"]) if same else 0
        gpu_delta = max(0, proc["gpu_ns"] - before["gpu_ns"]) if same else 0
        net_r_delta = max(0, proc["net_r"] - before["net_r"]) if same else 0
        net_t_delta = max(0, proc["net_t"] - before["net_t"]) if same else 0
        gpu_delta_sum += gpu_delta
        cpu_pct = (cpu_delta / cpu_total_delta * 100.0) if cpu_total_delta > 0 else 0.0
        gpu_pct = (gpu_delta / (dt * 1e9) * 100.0) if dt > 0 else 0.0
        processes.append({
            "pid": proc["pid"],
            "name": proc["name"],
            "cpu": round(max(0.0, cpu_pct), 2),
            "gpu": round(max(0.0, gpu_pct), 2),
            "rss": int(proc.get("rss", 0)),
            "disk": int(round((disk_r_delta + disk_w_delta) / dt)),
            "net": int(round((net_r_delta + net_t_delta) / dt)),
        })
    processes.sort(key=lambda item: (-item["cpu"], item["name"].lower(), item["pid"]))

    memory = cur.get("mem") or {"total": 0, "used": 0, "percent": 0.0}
    gpu_overall = cur.get("gpu_overall")
    gpu_supported = bool(cur.get("gpu_supported"))
    if gpu_overall is None and gpu_supported:
        gpu_overall = min(100.0, gpu_delta_sum / (dt * 1e9) * 100.0)
    gpu_available = gpu_overall is not None
    return {
        "ok": True,
        "updated_at": time.time(),
        "elapsed_ms": round(dt * 1000.0, 1),
        "cpu": {
            "percent": round(cpu_percent, 1),
            "cores": os.cpu_count() or 1,
            "freq_mhz": round(float(cur.get("cpu_freq_mhz", 0.0) or 0.0), 1),
            "freq_max_mhz": round(float(cur.get("cpu_freq_max_mhz", 0.0) or 0.0), 1),
        },
        "gpu": {
            "available": gpu_available,
            "percent": round(float(gpu_overall), 1) if gpu_available else 0.0,
            "per_process": gpu_supported,
            "memory_used": int(cur.get("gpu_mem_used", 0) or 0),
            "memory_total": int(cur.get("gpu_mem_total", 0) or 0),
        },
        "ram": {
            "total": int(memory.get("total", 0)),
            "used": int(memory.get("used", 0)),
            "percent": round(float(memory.get("percent", 0.0)), 1),
        },
        "disk": {
            "read_bps": round(read_bps, 1),
            "write_bps": round(write_bps, 1),
            "total_bps": round(read_bps + write_bps, 1),
        },
        "net": {
            "rx_bps": round(rx_bps, 1),
            "tx_bps": round(tx_bps, 1),
            "total_bps": round(rx_bps + tx_bps, 1),
        },
        "processes": processes,
        "count": len(processes),
    }


def cmd_snapshot(paths):
    prev = read_json(paths.state_file, None)
    now = time.monotonic()
    if isinstance(prev, dict) and isinstance(prev.get("t"), (int, float)):
        age = now - float(prev["t"])
        if 0.15 <= age <= STALE_SECONDS:
            cur = collect_counters()
            if cur["t"] - float(prev["t"]) > 0.05:
                result = compute_snapshot(prev, cur)
                write_json(paths.state_file, cur)
                return result
    first = collect_counters()
    time.sleep(SAMPLE_DELAY)
    second = collect_counters()
    result = compute_snapshot(first, second)
    write_json(paths.state_file, second)
    return result


def process_alive(pid):
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    except OSError:
        return False
    stat = parse_stat(read_text("/proc/%d/stat" % pid, 4096))
    if stat and stat.get("state") == "Z":
        return False
    return os.path.exists("/proc/%d" % pid)


def wait_dead(pid, timeout):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if not process_alive(pid):
            return True
        time.sleep(0.08)
    return not process_alive(pid)


def cmd_kill(pid):
    try:
        pid = int(pid)
    except (TypeError, ValueError):
        return {"ok": False, "code": "invalid_pid", "error": ""}
    if pid <= 1 or pid == os.getpid():
        return {"ok": False, "code": "invalid_pid", "error": ""}
    if not process_alive(pid):
        return {"ok": False, "code": "not_found", "error": ""}
    try:
        os.kill(pid, signal.SIGTERM)
    except ProcessLookupError:
        return {"ok": False, "code": "not_found", "error": ""}
    except PermissionError:
        return {"ok": False, "code": "permission_denied", "error": ""}
    except OSError as exc:
        return {"ok": False, "code": "kill_failed", "error": str(exc)}
    if wait_dead(pid, KILL_TERM_WAIT):
        return {"ok": True, "pid": pid, "signal": "SIGTERM", "forced": False}
    try:
        os.kill(pid, signal.SIGKILL)
    except ProcessLookupError:
        return {"ok": True, "pid": pid, "signal": "SIGTERM", "forced": False}
    except PermissionError:
        return {"ok": False, "code": "permission_denied", "error": ""}
    except OSError as exc:
        return {"ok": False, "code": "kill_failed", "error": str(exc)}
    wait_dead(pid, KILL_KILL_WAIT)
    return {"ok": True, "pid": pid, "signal": "SIGKILL", "forced": True}


def main():
    parser = argparse.ArgumentParser(description="Task Center helper")
    parser.add_argument("--data-dir", required=True)
    parser.add_argument("--run-dir", required=True)
    parser.add_argument("--cache-dir", required=True)
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("snapshot")
    kill_parser = sub.add_parser("kill")
    kill_parser.add_argument("--pid", required=True)
    try:
        args = parser.parse_args()
        paths = Paths(args.data_dir, args.run_dir, args.cache_dir)
        if args.command == "snapshot":
            result = cmd_snapshot(paths)
        elif args.command == "kill":
            result = cmd_kill(args.pid)
        else:
            result = {"ok": False, "code": "helper_failed", "error": "unknown command"}
    except Exception as exc:
        result = {"ok": False, "code": "helper_failed", "error": str(exc)}
    print(json.dumps(result, ensure_ascii=False, separators=(",", ":")))
    return 0


if __name__ == "__main__":
    sys.exit(main())
