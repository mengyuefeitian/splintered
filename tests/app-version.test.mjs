import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const read = (path) => readFileSync(new URL(`../${path}`, import.meta.url), 'utf8');
const app = JSON.parse(read('harmony/AppScope/app.json5')).app;

assert.equal(app.versionName, '1.0.0');
assert.equal(app.versionCode, 1000100);
// Every place that shows or repeats the version has to match app.json5.
for (const path of ['harmony/oh-package.json5', 'harmony/entry/oh-package.json5']) {
  assert.ok(read(path).includes(`"version": "${app.versionName}"`), `${path} version`);
}
assert.ok(read('harmony/entry/src/main/ets/pages/Index.ets').includes(`版本 ${app.versionName}`), 'about page version');
assert.ok(read('README.md').includes(`版本-${app.versionName}-`), 'README badge version');

console.log('app version tests passed');
