const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');

const repoRoot = path.resolve(__dirname, '..', '..');
const nasHtml = fs.readFileSync(path.join(repoRoot, 'nas', 'index.html'), 'utf8');
const cloudHtml = fs.readFileSync(path.join(repoRoot, 'cloud', 'index.html'), 'utf8');

for (const [label, html] of [
  ['NAS', nasHtml],
  ['Cloud', cloudHtml],
]) {
  test(`${label} embeds the supplied brand logo in login and navigation`, () => {
    assert.match(html, /--brand-logo:url\("data:image\/webp;base64,/);
    assert.match(html, /<div class="login-shell">/);
    assert.match(html, /class="brand-logo brand-logo--login"/);
    assert.match(html, /<nav class="sidebar" id="appSidebar"/);
    assert.match(html, /class="brand-logo brand-logo--sidebar"/);
    assert.match(html, /class="brand-logo brand-logo--mobile"/);
    assert.doesNotMatch(html, /linear-gradient\(/);
    assert.doesNotMatch(html, /🧾|📋|📊|📤|📈|🏷️|🛡️/);
  });

  test(`${label} keeps responsive navigation and semantic table controls`, () => {
    assert.match(html, /id="mobileMenuBtn"/);
    assert.match(html, /id="sidebarBackdrop"/);
    assert.match(html, /function setMobileNav\(open\)/);
    assert.match(html, /class="table table-hover responsive-ledger"/);
    assert.match(html, /data-label="invoice"/);
    assert.match(html, /data-label="amount"/);
    assert.match(html, /data-label="actions"/);
  });
}

test('release markers match the dual-version release', () => {
  assert.match(nasHtml, /ECS v4\.22\.0/);
  assert.match(nasHtml, /class="version-pill">v4\.22\.0<\/span>/);
  assert.match(cloudHtml, /ECS Cloud v4\.8\.0/);
  assert.match(cloudHtml, /class="version-pill">v4\.8\.0<\/span>/);
});
