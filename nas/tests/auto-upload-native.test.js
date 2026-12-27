const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');

const repoRoot = path.resolve(__dirname, '../..');
const nativeRoot = path.join(repoRoot, 'macos/auto-upload');
const entitlements = fs.readFileSync(
  path.join(nativeRoot, 'ECSAutoUpload.entitlements'),
  'utf8'
);
const infoPlist = fs.readFileSync(path.join(nativeRoot, 'Info.plist'), 'utf8');
const appDelegate = fs.readFileSync(
  path.join(nativeRoot, 'Sources/AppDelegate.swift'),
  'utf8'
);
const bookmarkStore = fs.readFileSync(
  path.join(nativeRoot, 'Sources/BookmarkStore.swift'),
  'utf8'
);
const controlScript = fs.readFileSync(
  path.join(repoRoot, 'nas/scripts/control.sh'),
  'utf8'
);
const legacyUploader = fs.readFileSync(
  path.join(repoRoot, 'nas/scripts/auto_upload_invoices.py'),
  'utf8'
);

test('native uploader uses sandboxed user-selected folder access without Full Disk Access', () => {
  assert.match(entitlements, /com\.apple\.security\.app-sandbox/);
  assert.match(entitlements, /com\.apple\.security\.files\.user-selected\.read-write/);
  assert.match(entitlements, /com\.apple\.security\.files\.bookmarks\.app-scope/);
  assert.match(entitlements, /com\.apple\.security\.network\.client/);
  assert.doesNotMatch(entitlements, /SystemPolicyAllFiles|files\.all/);
  assert.match(bookmarkStore, /bookmarkData\([\s\S]*\.withSecurityScope/);
  assert.match(bookmarkStore, /startAccessingSecurityScopedResource/);
});

test('native menu bar app replaces the AppleScript login item and uses Keychain', () => {
  assert.match(infoPlist, /com\.ecsomni\.auto-upload/);
  assert.match(infoPlist, /<key>LSUIElement<\/key>\s*<true\/>/);
  assert.match(appDelegate, /NSStatusBar\.system\.statusItem/);
  assert.match(appDelegate, /SMAppService\.mainApp\.register/);
  assert.match(appDelegate, /KeychainStore\.loadServiceKey/);
  assert.doesNotMatch(appDelegate, /osascript|do shell script|\/usr\/bin\/python/);
});

test('legacy entry points cannot silently reintroduce the Full Disk Access uploader', () => {
  assert.match(controlScript, /is_native_app/);
  assert.match(controlScript, /不需要完全磁盘访问/);
  assert.match(controlScript, /请在菜单栏 ECS Auto Upload 菜单中取消勾选/);
});

test('legacy uploader no longer embeds a service_role JWT in source', () => {
  assert.doesNotMatch(legacyUploader, /eyJ0eXAiOiJKV1QiLCJhbGciOiJIUzI1NiJ9/);
  assert.match(legacyUploader, /os\.environ\.get\("ECS_SERVICE_KEY"/);
});
