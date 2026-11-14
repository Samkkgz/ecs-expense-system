const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');

const scriptsDir = path.resolve(__dirname, '../scripts');
const controlScript = fs.readFileSync(
  path.join(scriptsDir, 'control.sh'),
  'utf8'
);
const supervisorScript = fs.readFileSync(
  path.join(scriptsDir, 'supervise-auto-upload.sh'),
  'utf8'
);
const loginItemInstaller = fs.readFileSync(
  path.join(scriptsDir, 'install-login-item.sh'),
  'utf8'
);

test('login app supervises the uploader using the Full Disk Access Python app', () => {
  assert.match(
    supervisorScript,
    /PYTHON_BIN="\/Library\/Developer\/CommandLineTools\/Library\/Frameworks\/Python3\.framework\/Versions\/3\.9\/Resources\/Python\.app\/Contents\/MacOS\/Python"/
  );
  assert.match(
    supervisorScript,
    /ECS_UPLOAD_DB_PATH="\$UPLOAD_DB" "\$PYTHON_BIN" "\$UPLOAD_INSTALLED"/
  );
  assert.match(supervisorScript, /HEARTBEAT_FILE/);
  assert.match(supervisorScript, /SCAN_HEARTBEAT_FILE/);
  assert.match(supervisorScript, /执行重启/);
});

test('installed code and database live outside the Synology Drive sync directory', () => {
  assert.match(
    controlScript,
    /INSTALL_DIR="\$HOME\/Library\/Application Support\/ECS-AutoUpload"/
  );
  assert.match(controlScript, /if \[ ! -f "\$UPLOAD_DB" \]/);
  assert.match(controlScript, /cp "\$MAIN_SCRIPT" "\$UPLOAD_INSTALLED"/);
  assert.match(
    controlScript,
    /cp "\$SCRIPT_DIR\/watchdog\.py" "\$WATCHDOG_INSTALLED"/
  );
  assert.match(controlScript, /install-login-item\.sh/);
});

test('the login item launches the supervisor directly', () => {
  assert.match(loginItemInstaller, /osacompile -o "\$APP_PATH"/);
  assert.match(loginItemInstaller, /make login item at end with properties/);
  assert.match(loginItemInstaller, /supervise-auto-upload\.sh/);
});

test('auto-on removes legacy agents and starts the login-item supervisor', () => {
  assert.match(controlScript, /launchctl bootout/);
  assert.match(
    controlScript,
    /bash "\$SCRIPT_DIR\/install-login-item\.sh"/
  );
  assert.match(controlScript, /open -gj "\$LOGIN_ITEM_APP"/);
  assert.match(controlScript, /check_supervisor/);
});
