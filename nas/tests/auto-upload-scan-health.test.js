const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const path = require('node:path');
const test = require('node:test');

const uploadScript = path.resolve(__dirname, '../scripts/auto_upload_invoices.py');
const watchdogScript = path.resolve(__dirname, '../scripts/watchdog.py');

function runScanScenario(mode) {
  const script = String.raw`
import importlib.util
import os
import sqlite3
import sys
import tempfile

source_path = sys.argv[1]
mode = sys.argv[2]
spec = importlib.util.spec_from_file_location("ecs_auto_upload", source_path)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
module.log.disabled = True
module.move_file = lambda *args, **kwargs: None
module.check_nas_duplicate = lambda *args, **kwargs: False

with tempfile.TemporaryDirectory() as tmp:
    conn = sqlite3.connect(":memory:")
    conn.execute(
        "CREATE TABLE uploads (file_path TEXT PRIMARY KEY, file_hash TEXT NOT NULL, "
        "file_size INTEGER DEFAULT 0, modified_at REAL DEFAULT 0, "
        "uploaded_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP)"
    )

    if mode == "found":
        with open(os.path.join(tmp, "invoice.pdf"), "wb") as handle:
            handle.write(b"%PDF-1.4")
        files = module.scan_directory(tmp, conn)
        assert len(files) == 1
        assert module._scan_ok is True
    else:
        files = module.scan_directory(os.path.join(tmp, "missing"), conn)
        assert files == []
        assert module._scan_ok is False

print("ok")
`;

  return execFileSync('python3', ['-c', script, uploadScript, mode], {
    encoding: 'utf8'
  }).trim();
}

function runWatchdogScanScenario(scenario) {
  const script = String.raw`
import importlib.util
import os
import sys
import tempfile
import time

watchdog_path = sys.argv[1]
scenario = sys.argv[2]
spec = importlib.util.spec_from_file_location("ecs_watchdog", watchdog_path)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

with tempfile.TemporaryDirectory() as tmp:
    module.PID_FILE = os.path.join(tmp, "watchdog.pid")
    module.HEARTBEAT_FILE = os.path.join(tmp, "watchdog.heartbeat")
    module.SCAN_HEARTBEAT_FILE = os.path.join(tmp, "watchdog.scan")
    module.WATCHDOG_LOG = os.path.join(tmp, "watchdog.log")
    module.WATCH_DIR = (
        os.path.join(tmp, "missing")
        if scenario == "dir_unreadable"
        else tmp
    )
    restarted = []
    module.restart_watcher = lambda: restarted.append(True)

    with open(module.PID_FILE, "w", encoding="ascii") as handle:
        handle.write(str(os.getpid()))
    with open(module.HEARTBEAT_FILE, "w", encoding="ascii") as handle:
        handle.write(str(int(time.time())))

    if scenario == "scan_missing_grace":
        pass
    else:
        old_time = time.time() - module.STARTUP_GRACE_SECONDS - 30
        os.utime(module.PID_FILE, (old_time, old_time))

    if scenario in {"scan_stale", "dir_unreadable"}:
        with open(module.SCAN_HEARTBEAT_FILE, "w", encoding="ascii") as handle:
            handle.write(str(int(time.time() - module.SCAN_STALE_SECONDS - 60)))
        old_time = time.time() - module.SCAN_STALE_SECONDS - 60
        os.utime(module.SCAN_HEARTBEAT_FILE, (old_time, old_time))
    elif scenario == "healthy":
        with open(module.SCAN_HEARTBEAT_FILE, "w", encoding="ascii") as handle:
            handle.write(str(int(time.time())))

    module.main()

    expected_restart = scenario == "scan_stale"
    assert restarted == ([True] if expected_restart else [])

print("ok")
`;

  return execFileSync('python3', ['-c', script, watchdogScript, scenario], {
    encoding: 'utf8'
  }).trim();
}

test('扫描成功时更新扫描健康状态', () => {
  assert.equal(runScanScenario('found'), 'ok');
});

test('监听目录不可读时扫描失败且不更新健康状态', () => {
  assert.equal(runScanScenario('missing'), 'ok');
});

test('扫描心跳停滞时看门狗重启主进程', () => {
  assert.equal(runWatchdogScanScenario('scan_stale'), 'ok');
});

test('监听目录不可读时看门狗只告警不重启', () => {
  assert.equal(runWatchdogScanScenario('dir_unreadable'), 'ok');
});

test('启动宽限期内缺少扫描心跳不误杀', () => {
  assert.equal(runWatchdogScanScenario('scan_missing_grace'), 'ok');
});

test('扫描心跳正常时看门狗不重启', () => {
  assert.equal(runWatchdogScanScenario('healthy'), 'ok');
});
