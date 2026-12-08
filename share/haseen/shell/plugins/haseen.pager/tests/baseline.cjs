// From omapager's tests/baseline.cjs (https://github.com/njpatel/omapager,
// MIT, Copyright (c) 2026 Neil Jagdish Patel).
const assert = require('node:assert/strict'), load = require('./js-loader.cjs');
const M=load('Markup'), D=load('Detect'), S=load('Store');
const payload='<a href="https://paypal.com@evil.example">paypal.com</a>Your code is 1234';
assert.notEqual(M.liftSource(payload).source, 'paypal.com');
assert.notEqual(M.liftSource(payload).source, 'paypal.com@evil.example');
assert.equal(M.linkable('https://paypal.com@evil.example'), false);
assert.equal(D.scan('Verification', 'Your code is 938271').code, '938271');
assert.equal(D.scan('codes', 'your code is 482913, backup code is 771204').codes, '482913 771204');
assert.equal(D.scan('Build', '412 passed, 0 failed').code, '');
assert.equal(M.liftSource('<a href="https://app.slack.com">app.slack.com</a>Hello').source, 'app.slack.com');
assert.equal(M.forwardedApp('KDE Connect', 'WhatsApp').name, 'WhatsApp');
assert.ok(D.scan('', '+44 7911 123456').phone);
assert.equal(S.restored({key:'test'}).restored, true);
// haseen (plan 234): the spec's transient hint, as a bool or a byte.
assert.equal(S.snapshot({hints:{transient:true}}, 't', {Normal:1}).transient, true);
assert.equal(S.snapshot({hints:{transient:1}}, 't', {Normal:1}).transient, true);
assert.equal(S.snapshot({}, 't', {Normal:1}).transient, false);
assert.equal(S.normalise({key:'old'}).transient, false);
// A transient row is never written to the live set, and takes an older
// entry with its key out with it.
assert.equal(S.putLive([], {key:'k', transient:true}).length, 0);
assert.equal(S.putLive(S.putLive([], {key:'k'}), {key:'k', transient:true}).length, 0);
assert.equal(S.putLive([], {key:'k'}).length, 1);
// haseen (plan 244): Omarchy's duplicate rule, the same words from the same
// sender within two seconds.
const dupA = {app:'Chromium', source:'mail.example.com', summary:'Standup', body:'In 5 minutes', ts:100, image:'a'};
assert.equal(S.isDuplicate(Object.assign({}, dupA, {ts:101.5, image:'b'}), dupA), true);
assert.equal(S.isDuplicate(Object.assign({}, dupA, {ts:102.5}), dupA), false);
assert.equal(S.isDuplicate(Object.assign({}, dupA, {ts:101, body:'In 4 minutes'}), dupA), false);
assert.equal(S.isDuplicate(Object.assign({}, dupA, {ts:101, source:'cal.example.com'}), dupA), false);
assert.equal(S.isDuplicate(dupA, null), false);
console.log('baseline: passed');
