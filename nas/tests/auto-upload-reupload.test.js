const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const path = require('node:path');
const test = require('node:test');

test('local upload record does not block re-upload after NAS record is deleted', () => {
  const sourcePath = path.resolve(
    __dirname,
    '../scripts/auto_upload_invoices.py'
  );
  const script = String.raw`
import importlib.util
import os
import sys
import tempfile

source_path = sys.argv[1]
spec = importlib.util.spec_from_file_location("ecs_auto_upload", source_path)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

watch_dir = tempfile.mkdtemp()
file_path = os.path.join(watch_dir, "invoice.pdf")
with open(file_path, "wb") as f:
    f.write(b"invoice")

file_size = os.path.getsize(file_path)
modified_at = os.path.getmtime(file_path)
fixed_hash = "fixed-hash"
calls = []

module.DEFAULT_WATCH_DIR = watch_dir
module.log.disabled = True
module.get_record = lambda conn, rel: (fixed_hash, file_size, modified_at)
module.check_nas_duplicate = lambda filename, size: False
module.wait_file_stable = lambda path: True
module.compute_hash = lambda path: fixed_hash
module.find_by_hash = lambda conn, file_hash: ("Oct/invoice.pdf", file_size, modified_at)
module.nas_upload_file = lambda path, storage_path: (calls.append("upload") or True, {})
module.nas_insert_invoice = lambda storage_path, filename, size, date: (calls.append("insert") or True, {})
module.move_file = lambda src, dest_dir: src
module.upsert_record = lambda *args: None

module._process_file_inner(
    file_path,
    None,
    watch_dir,
    os.path.relpath(file_path, watch_dir),
)

assert calls == ["upload", "insert"], calls

os.environ["ECS_UPLOAD_DB_PATH"] = os.path.join(watch_dir, "custom-upload.db")
assert module._db_path() == os.path.join(watch_dir, "custom-upload.db")
del os.environ["ECS_UPLOAD_DB_PATH"]
assert module._db_path().endswith("_upload_log.db")

pid_file = os.path.join(watch_dir, "watcher.pid")
module.PID_FILE = pid_file
with open(pid_file, "w", encoding="ascii") as f:
    f.write("999999")
module.cleanup()
assert os.path.exists(pid_file), "old process removed a newer process PID file"

with open(pid_file, "w", encoding="ascii") as f:
    f.write(str(os.getpid()))
module.cleanup()
assert not os.path.exists(pid_file), "owner process did not remove its PID file"

print("ok")
`;

  const output = execFileSync('python3', ['-c', script, sourcePath], {
    encoding: 'utf8'
  });

  assert.equal(output.trim(), 'ok');
});
