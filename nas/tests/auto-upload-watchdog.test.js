const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const path = require('node:path');
const test = require('node:test');

const watchdogPath = path.resolve(__dirname, '../scripts/watchdog.py');

function runWatchdogScenario(scenario) {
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
    module.WATCHDOG_LOG = os.path.join(tmp, "watchdog.log")
    module.RESTART_STATE_FILE = os.path.join(tmp, "watchdog.restarts")
    module.RESTART_ALERT_FILE = os.path.join(tmp, "watchdog.alert")
    restarted = []
    module.restart_watcher = lambda: restarted.append(True) or True
    module._notify = lambda *args, **kwargs: None

    with open(module.PID_FILE, "w", encoding="ascii") as handle:
        handle.write(str(os.getpid()))

    if scenario in {"missing_heartbeat_grace", "stale_heartbeat_grace"}:
        pass
    else:
        old_time = time.time() - module.STARTUP_GRACE_SECONDS - 30
        os.utime(module.PID_FILE, (old_time, old_time))

    if scenario == "stale_heartbeat_grace":
        with open(module.HEARTBEAT_FILE, "w", encoding="ascii") as handle:
            handle.write(str(int(time.time() - module.STALE_SECONDS - 60)))
        old_time = time.time() - module.STALE_SECONDS - 60
        os.utime(module.HEARTBEAT_FILE, (old_time, old_time))

    module.main()

    if scenario in {"missing_heartbeat_grace", "stale_heartbeat_grace"}:
        assert restarted == []
    else:
        assert restarted == [True]

print("ok")
`;

  return execFileSync('python3', ['-c', script, watchdogPath, scenario], {
    encoding: 'utf8'
  }).trim();
}

test('watchdog 在启动宽限期内不误杀无心跳的新进程', () => {
  assert.equal(runWatchdogScenario('missing_heartbeat_grace'), 'ok');
});

test('watchdog 忽略上一实例遗留的旧心跳', () => {
  assert.equal(runWatchdogScenario('stale_heartbeat_grace'), 'ok');
});

test('watchdog 超出宽限期后仍会重启异常进程', () => {
  assert.equal(runWatchdogScenario('restart_after_grace'), 'ok');
});

test('control.sh 使用 App 监管并清理旧 LaunchAgent', () => {
  const fs = require('node:fs');
  const source = fs.readFileSync(
    path.resolve(__dirname, '../scripts/control.sh'),
    'utf8'
  );
  assert.match(source, /install-login-item\.sh/);
  assert.match(source, /check_supervisor/);
  assert.match(source, /launchctl bootout/);
});

test('watchdog 重启只走 launchctl，不再回退 control.sh 启后台进程', () => {
  const fs = require('node:fs');
  const source = fs.readFileSync(watchdogPath, 'utf8');
  assert.match(source, /launchctl/);
  assert.doesNotMatch(source, /control\.sh/);
});
