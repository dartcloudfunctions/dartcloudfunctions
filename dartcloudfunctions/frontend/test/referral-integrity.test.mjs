import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { createRequire } from 'node:module';
const ts = createRequire(import.meta.url)('typescript');
const transpile = source => ts.transpileModule(source, {compilerOptions: {target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.ESNext}}).outputText;

const id = 'f6e56464-9e88-4aaf-a737-07096b0eb65c';
function fixture(cookie = '', query = '?via=brian25') {
  let cookieValue = cookie;
  const writes = [], scripts = [], removed = [];
  const location = new URL('https://app.example.com/' + query);
  const document = {
    get cookie() { return cookieValue; },
    set cookie(value) { writes.push(value); if (value.includes('Max-Age=0')) cookieValue = ''; },
    querySelector: () => scripts[0],
    createElement: () => ({ setAttribute() {} }),
    head: { appendChild: script => scripts.push(script) },
  };
  const globals = { document, location, URL, URLSearchParams,
    process: { client: true }, localStorage: { removeItem: key => removed.push(key) },
    history: { state: { preserved: true }, replaceState: (_state, _title, url) => { location.href = url; } },
    setTimeout: callback => { cookieValue = `promotekit_referral=${id}`; callback(); },
    defineNuxtPlugin: callback => callback(),
  };
  const context = vm.createContext(globals);
  function load(path, exports = '') {
    let source = fs.readFileSync(new URL('../' + path, import.meta.url), 'utf8');
    if (path.startsWith('plugins/')) source = source.replace("const REF_COOKIE = 'promotekit_referral';", '');
    source = source.replace(/^import .*;\r?\n/gm, '').replace(/export default /g, '').replace(/export /g, '');
    vm.runInContext(transpile(source) + exports, context);
  }
  load('utils/useReferral.ts', ';globalThis.api = {getReferral, waitForReferral, isReferralId};');
  return { context, load, scripts, writes, removed, location, setCookie: value => {cookieValue = value;} };
}
test('short-code query remains available to vendor and is never written as attribution', () => {
  const f = fixture();
  f.load('plugins/00-promotekit.client.ts');
  assert.equal(f.location.search, '?via=brian25');
  assert.equal(f.scripts.length, 1);
  assert.equal(f.writes.length, 0);
  assert.equal(f.context.api.getReferral(), undefined);
  assert.deepEqual(f.removed, ['promotekit_referral']);
});
test('existing valid vendor attribution keeps its original expiry and first touch', () => {
  const f = fixture(`promotekit_referral=${id}`);
  f.load('plugins/00-promotekit.client.ts');
  assert.equal(f.context.api.getReferral(), id);
  assert.equal(f.writes.length, 0);
});
test('legacy raw cookie is expired on host and parent; raw codes are rejected', () => {
  const f = fixture('promotekit_referral=brian25');
  assert.equal(f.context.api.getReferral(), undefined);
  f.load('plugins/00-promotekit.client.ts');
  assert.equal(f.writes.length, 3);
  assert.ok(f.writes.every(value => value.includes('Max-Age=0')));
});
test('expired cookie is not resurrected from global, legacy cookie or localStorage', () => {
  const f = fixture(`promotekit_referral_code=${id}`, '');
  f.context.promotekit_referral = id;
  f.context.localStorage.getItem = () => id;
  assert.equal(f.context.api.getReferral(), undefined);
});
test('checkout waits for vendor lookup and then reads the real referral ID', async () => {
  const f = fixture();
  assert.equal(await f.context.api.waitForReferral(), id);
});
test('legacy links are translated without losing other query parameters', () => {
  const f = fixture('', '?pk=partner&utm_source=test');
  f.load('plugins/00-promotekit.client.ts');
  assert.equal(f.location.searchParams.get('ref'), 'partner');
  assert.equal(f.location.searchParams.get('utm_source'), 'test');
});

test('legacy host cookie does not erase a valid parent-domain referral', () => {
  const f = fixture(`promotekit_referral=legacy; promotekit_referral=${id}`);
  f.load('plugins/00-promotekit.client.ts');
  assert.equal(f.writes.length, 0);
  assert.equal(f.context.api.getReferral(), id);
});
