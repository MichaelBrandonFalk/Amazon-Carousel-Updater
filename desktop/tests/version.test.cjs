const { test } = require('node:test');
const assert = require('node:assert/strict');
const { checkVersion } = require('../../scripts/check_version.cjs');
test('canonical release validation accepts both CRLF and LF', () => {
  for (const newline of ['\r\n', '\n']) assert.equal(checkVersion('1.12.0' + newline, '1.12.0', 'tag', 'v1.12.0'), '1.12.0');
});
test('reject competing versions, placeholders, noncanonical values, and incorrect tags', () => {
  for (const version of ['1.12', '01.12.0', '0.0.0', '1.12.0-beta']) assert.throws(() => checkVersion(version, version));
  assert.throws(() => checkVersion('1.12.0', '1.11.0'), /versions differ/);
  assert.throws(() => checkVersion('1.12.0', '1.12.0', 'tag', 'v1.12'), /Tag does not match/);
});
