const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');

const nasRoot = path.resolve(__dirname, '..');
const indexHtml = fs.readFileSync(path.join(nasRoot, 'index.html'), 'utf8');
const ocrService = fs.readFileSync(
  path.join(nasRoot, 'ocr-service', 'app.py'),
  'utf8'
);
const autoUpload = fs.readFileSync(
  path.join(nasRoot, 'scripts', 'auto_upload_invoices.py'),
  'utf8'
);

test('approved invoices cannot be sent to OCR again', () => {
  assert.match(indexHtml, /if \(inv\.status === 'approved'\)/);
  assert.match(indexHtml, /var ocrBtn = inv\.status==='approved' \? ''/);
  assert.match(ocrService, /get_invoice_status\(invoice_id\) == "approved"/);
  assert.match(ocrService, /已审批发票已锁定/);
});

test('OCR result is not saved twice when backend reports db_save=true', () => {
  assert.match(indexHtml, /if \(result\.db_save === true\)/);
  assert.match(indexHtml, /if \(result2\.db_save !== true\)/);
});

test('auto upload falls back to public expense endpoint after internal hosts', () => {
  assert.match(
    autoUpload,
    /http:\/\/192\.168\.3\.150:18000[\s\S]*http:\/\/100\.105\.75\.56:18000[\s\S]*https:\/\/expense\.bsctradingpty\.top:9443/
  );
});
