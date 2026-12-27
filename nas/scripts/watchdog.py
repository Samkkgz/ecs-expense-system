#!/usr/bin/env python3
"""ECS 发票自动上传 — 心跳看门狗

由 launchd com.ecs.auto-upload-watchdog 每 5 分钟调用：
  1. 进程未运行 → 重启监听（必要时重新 bootstrap LaunchAgent）
  2. 心跳超过 300 秒未更新 → 判定假死，强制重启
  3. 扫描心跳超过 600 秒未更新 → 判定扫描停滞，强制重启
     监听目录当前不可读时也照样重启：长驻进程可能缓存了 macOS
     文件访问拒绝（TCC），重启进程才能刷新授权，不能只告警不处理。
  4. 重启节流：30 分钟内最多 5 次；超限只告警，避免反复重启。

安装位置：~/Library/Application Support/ECS-AutoUpload/watchdog.py
该目录不在 Synology Drive 同步范围内，避免同步锁导致 launchd 无法读取脚本。
日志: /tmp/auto_upload_watchdog.log
"""

import os
import subprocess
import time

PID_FILE = "/tmp/auto_upload_invoices.pid"
HEARTBEAT_FILE = "/tmp/auto_upload_invoices.heartbeat"
SCAN_HEARTBEAT_FILE = "/tmp/auto_upload_invoices.scan"
WATCHDOG_LOG = "/tmp/auto_upload_watchdog.log"
RESTART_STATE_FILE = "/tmp/auto_upload_watchdog.restarts"
RESTART_ALERT_FILE = "/tmp/auto_upload_watchdog.alert"
PLIST_LABEL = "com.ecs.auto-upload"
PLIST_PATH = os.path.expanduser(
    "~/Library/LaunchAgents/com.ecs.auto-upload.plist"
)
WATCH_DIR = os.path.expanduser(
    "~/Documents/Business Related/Finance/Expenses/ECS  Expenses"
)
STALE_SECONDS = int(os.environ.get("WATCHDOG_STALE_SECONDS", "300"))
SCAN_STALE_SECONDS = int(
    os.environ.get("WATCHDOG_SCAN_STALE_SECONDS", "600")
)
STARTUP_GRACE_SECONDS = int(
    os.environ.get("WATCHDOG_STARTUP_GRACE_SECONDS", "120")
)
RESTART_WINDOW_SECONDS = int(
    os.environ.get("WATCHDOG_RESTART_WINDOW_SECONDS", "1800")
)
MAX_RESTARTS_PER_WINDOW = int(
    os.environ.get("WATCHDOG_MAX_RESTARTS", "5")
)
RESTART_ALERT_INTERVAL = int(
    os.environ.get("WATCHDOG_ALERT_INTERVAL_SECONDS", "1800")
)


def log(msg):
    with open(WATCHDOG_LOG, "a", encoding="utf-8") as f:
        f.write(f"{time.strftime('%m-%d %H:%M:%S')} [watchdog] {msg}\n")


def _notify(title, message):
    """macOS 本地通知；失败只记日志，不影响看门狗主流程。"""
    try:
        script = 'display notification "{}" with title "{}"'.format(
            str(message).replace('"', "'"), str(title).replace('"', "'")
        )
        subprocess.run(
            ["osascript", "-e", script],
            timeout=10,
            capture_output=True,
        )
    except Exception as e:
        log(f"本地通知失败: {e}")


def _notify_rate_limited(title, message, now=None):
    """同一类告警最多每 RESTART_ALERT_INTERVAL 秒通知一次。"""
    now = now or time.time()
    try:
        with open(RESTART_ALERT_FILE, encoding="ascii") as f:
            last = float(f.read().strip())
    except (OSError, ValueError):
        last = 0.0
    if now - last < RESTART_ALERT_INTERVAL:
        return
    try:
        with open(RESTART_ALERT_FILE, "w", encoding="ascii") as f:
            f.write(f"{now:.0f}\n")
    except OSError as e:
        log(f"告警时间写入失败: {e}")
    _notify(title, message)


def pid_alive(pid):
    if pid <= 0:
        return False
    try:
        os.kill(pid, 0)
        return True
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    except OSError:
        return False


def _run_launchctl(args):
    with open(WATCHDOG_LOG, "a", encoding="utf-8") as out:
        return subprocess.run(
            ["launchctl"] + args,
            stdout=out,
            stderr=subprocess.STDOUT,
            timeout=30,
        )


def restart_watcher():
    """用 launchd 重启主监听进程；不通过控制脚本另起后台进程。"""
    domain = f"gui/{os.getuid()}"
    service = f"{domain}/{PLIST_LABEL}"
    log(f"重启监听: launchctl kickstart -k {service}")
    try:
        result = _run_launchctl(["kickstart", "-k", service])
        if result.returncode == 0:
            return True
        log(f"kickstart 失败 (exit {result.returncode})，尝试重新 bootstrap")
    except (OSError, subprocess.TimeoutExpired) as e:
        log(f"kickstart 执行异常: {e}，尝试重新 bootstrap")

    try:
        result = _run_launchctl(["bootstrap", domain, PLIST_PATH])
        if result.returncode == 0:
            return True
        log(f"bootstrap 失败 (exit {result.returncode})，再次尝试 kickstart")
        result = _run_launchctl(["kickstart", "-k", service])
        return result.returncode == 0
    except (OSError, subprocess.TimeoutExpired) as e:
        log(f"bootstrap 执行异常: {e}")
        return False


def _read_restart_times(now=None):
    now = now or time.time()
    try:
        with open(RESTART_STATE_FILE, encoding="ascii") as f:
            stamps = [float(x) for x in f.read().split() if x]
    except (OSError, ValueError):
        return []
    return [t for t in stamps if 0 <= now - t <= RESTART_WINDOW_SECONDS]


def restart_allowed(now=None):
    return len(_read_restart_times(now)) < MAX_RESTARTS_PER_WINDOW


def _record_restart(now=None):
    now = now or time.time()
    stamps = _read_restart_times(now) + [now]
    try:
        with open(RESTART_STATE_FILE, "w", encoding="ascii") as f:
            f.write("\n".join(f"{t:.0f}" for t in stamps) + "\n")
    except OSError as e:
        log(f"重启节流状态写入失败: {e}")


def restart_with_throttle(reason):
    """扫描停滞类问题的受控重启；超限时只告警，避免无限重启。"""
    now = time.time()
    if not restart_allowed(now):
        recent = len(_read_restart_times(now))
        log(
            f"{reason}；但 {RESTART_WINDOW_SECONDS // 60} 分钟内已重启 "
            f"{recent} 次（上限 {MAX_RESTARTS_PER_WINDOW}），暂停重启，需人工检查"
        )
        _notify_rate_limited(
            "ECS 发票自动上传",
            "目录扫描持续失败，自动重启已达上限，请检查 macOS 完全磁盘访问权限",
            now,
        )
        return False

    _record_restart(now)
    ok = restart_watcher()
    if ok:
        log(f"{reason}，已执行重启")
        _notify_rate_limited(
            "ECS 发票自动上传",
            "检测到扫描停滞，已自动重启上传进程",
            now,
        )
    else:
        log(f"{reason}，自动重启失败，需人工检查 LaunchAgent")
        _notify_rate_limited(
            "ECS 发票自动上传",
            "自动重启失败，请检查自动上传 LaunchAgent",
            now,
        )
    return ok


def file_age(path):
    try:
        return max(0.0, time.time() - os.path.getmtime(path))
    except OSError:
        return None


def watch_dir_readable():
    """仅用于诊断日志；不再作为跳过重启的理由。"""
    try:
        os.listdir(WATCH_DIR)
        return True
    except OSError:
        return False


def main():
    try:
        pid = int(open(PID_FILE, encoding="ascii").read().strip())
    except (OSError, ValueError):
        pid = 0

    if not pid_alive(pid):
        log(f"进程未运行（PID: {pid or '无'}），执行重启")
        restart_watcher()
        return

    pid_age = file_age(PID_FILE)
    heartbeat_age = file_age(HEARTBEAT_FILE)
    if heartbeat_age is None:
        if pid_age is not None and pid_age < STARTUP_GRACE_SECONDS:
            log(
                f"启动保护: PID {pid} 已运行 {pid_age:.0f}s，"
                f"尚未生成心跳，暂不重启"
            )
            return
        restart_with_throttle("心跳文件缺失，判定异常")
        return

    age = int(heartbeat_age)
    if age > STALE_SECONDS and pid_age is not None and pid_age < STARTUP_GRACE_SECONDS:
        log(
            f"启动保护: PID {pid} 已运行 {pid_age:.0f}s，"
            f"旧心跳 {age}s 仍在启动宽限期内，暂不重启"
        )
        return
    if age > STALE_SECONDS:
        restart_with_throttle(
            f"心跳超时 {age}s > {STALE_SECONDS}s，判定假死"
        )
        return

    scan_age = file_age(SCAN_HEARTBEAT_FILE)
    if scan_age is None:
        if pid_age is not None and pid_age < STARTUP_GRACE_SECONDS:
            log(
                f"启动保护: PID {pid} 已运行 {pid_age:.0f}s，"
                f"尚未生成扫描心跳，暂不重启"
            )
            return
        reason = "扫描心跳缺失，判定扫描异常"
        if not watch_dir_readable():
            reason += "（监听目录当前不可读，重启以刷新 macOS 授权）"
        restart_with_throttle(reason)
        return

    scan_age_int = int(scan_age)
    if scan_age_int > SCAN_STALE_SECONDS:
        if pid_age is not None and pid_age < STARTUP_GRACE_SECONDS:
            log(
                f"启动保护: PID {pid} 已运行 {pid_age:.0f}s，"
                f"扫描心跳 {scan_age_int}s 仍在启动宽限期内，暂不重启"
            )
            return
        reason = (
            f"扫描心跳超时 {scan_age_int}s > {SCAN_STALE_SECONDS}s，"
            f"判定扫描停滞"
        )
        if not watch_dir_readable():
            reason += "（监听目录当前不可读，重启以刷新 macOS 授权）"
        restart_with_throttle(reason)
        return

    log(f"检查正常 (PID: {pid}, 心跳 {age}s, 扫描 {scan_age_int}s)")


if __name__ == "__main__":
    main()
