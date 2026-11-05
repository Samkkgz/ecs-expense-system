#!/usr/bin/env python3
"""ECS 发票自动上传 — 心跳看门狗

由 launchd com.ecs.auto-upload-watchdog 每 5 分钟调用：
  1. 进程未运行 → 重启监听
  2. 心跳超过 300 秒未更新 → 判定假死，强制重启
  3. 扫描心跳超过 600 秒未更新 → 判定扫描停滞，强制重启
     （监听目录不可读时只告警不重启，避免权限问题导致反复重启）
日志: /tmp/auto_upload_watchdog.log
"""

import os
import subprocess
import time

PID_FILE = "/tmp/auto_upload_invoices.pid"
HEARTBEAT_FILE = "/tmp/auto_upload_invoices.heartbeat"
SCAN_HEARTBEAT_FILE = "/tmp/auto_upload_invoices.scan"
WATCHDOG_LOG = "/tmp/auto_upload_watchdog.log"
PLIST_LABEL = "com.ecs.auto-upload"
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


def log(msg):
    with open(WATCHDOG_LOG, "a", encoding="utf-8") as f:
        f.write(f"{time.strftime('%m-%d %H:%M:%S')} [watchdog] {msg}\n")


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


def restart_watcher():
    log(f"重启监听: launchctl kickstart -k gui/{os.getuid()}/{PLIST_LABEL}")
    try:
        subprocess.run(
            ["launchctl", "kickstart", "-k", f"gui/{os.getuid()}/{PLIST_LABEL}"],
            check=True,
            stdout=open(WATCHDOG_LOG, "a"),
            stderr=subprocess.STDOUT,
        )
    except subprocess.CalledProcessError:
        control_sh = os.path.join(os.path.dirname(os.path.abspath(__file__)), "control.sh")
        subprocess.run(["bash", control_sh, "restart"], stdout=open(WATCHDOG_LOG, "a"), stderr=subprocess.STDOUT)


def file_age(path):
    try:
        return max(0.0, time.time() - os.path.getmtime(path))
    except OSError:
        return None


def watch_dir_readable():
    """看门狗自身能否读取监听目录；不可读时重启主进程也无济于事。"""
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
        log("心跳文件缺失，判定异常，执行重启")
        restart_watcher()
        return

    age = int(heartbeat_age)
    if age > STALE_SECONDS and pid_age is not None and pid_age < STARTUP_GRACE_SECONDS:
        log(
            f"启动保护: PID {pid} 已运行 {pid_age:.0f}s，"
            f"旧心跳 {age}s 仍在启动宽限期内，暂不重启"
        )
        return
    if age > STALE_SECONDS:
        log(f"心跳超时 {age}s > {STALE_SECONDS}s，判定假死，执行重启")
        restart_watcher()
        return

    scan_age = file_age(SCAN_HEARTBEAT_FILE)
    if scan_age is None:
        if pid_age is not None and pid_age < STARTUP_GRACE_SECONDS:
            log(
                f"启动保护: PID {pid} 已运行 {pid_age:.0f}s，"
                f"尚未生成扫描心跳，暂不重启"
            )
            return
        if not watch_dir_readable():
            log("扫描心跳缺失，且监听目录当前不可读；跳过重启，需检查 macOS 文件访问权限")
            return
        log("扫描心跳缺失，判定扫描异常，执行重启")
        restart_watcher()
        return

    scan_age_int = int(scan_age)
    if scan_age_int > SCAN_STALE_SECONDS:
        if pid_age is not None and pid_age < STARTUP_GRACE_SECONDS:
            log(
                f"启动保护: PID {pid} 已运行 {pid_age:.0f}s，"
                f"扫描心跳 {scan_age_int}s 仍在启动宽限期内，暂不重启"
            )
            return
        if not watch_dir_readable():
            log(
                f"扫描心跳超时 {scan_age_int}s，但监听目录当前不可读；"
                f"跳过重启，需检查 macOS 文件访问权限"
            )
            return
        log(
            f"扫描心跳超时 {scan_age_int}s > {SCAN_STALE_SECONDS}s，"
            f"判定扫描停滞，执行重启"
        )
        restart_watcher()
        return

    log(f"检查正常 (PID: {pid}, 心跳 {age}s, 扫描 {scan_age_int}s)")


if __name__ == "__main__":
    main()
