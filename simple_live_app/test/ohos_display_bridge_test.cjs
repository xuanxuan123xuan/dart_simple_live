// Run with node --test and OHOS_TYPESCRIPT_PATH set to the SDK's typescript.js.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const ts = require(process.env.OHOS_TYPESCRIPT_PATH || 'typescript');

const source = fs.readFileSync(path.join(__dirname,
  '../ohos/entry/src/main/ets/plugins/OhosDisplayPlugin.ets'), 'utf8');
const compiled = ts.transpileModule(source, {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
}).outputText;

function query(display) {
  const exports = {};
  vm.runInNewContext(compiled, {
    exports,
    require(name) {
      if (name === '@ohos.display') return { default: display };
      if (name === '@ohos.window') return {};
      if (name === '@ohos/flutter_ohos') return { Log: { w() {} } };
      throw new Error('Unexpected dependency: ' + name);
    },
  });
  const plugin = new exports.default();
  return new Promise((resolve, reject) => {
    plugin.onMethodCall({ method: 'getFoldableShortSide' }, {
      success: resolve, error: reject, notImplemented: reject,
    });
  });
}

test('foldable reports the largest logical short side across display modes', async () => {
  const display = {
    isFoldable: () => true,
    getDefaultDisplaySync: () => ({ densityPixels: 2.5 }),
    getAllDisplayPhysicalResolution: async () => [
      { physicalWidth: 1080, physicalHeight: 2600 },
      { physicalWidth: 2150, physicalHeight: 1500 },
      { physicalWidth: 1440, physicalHeight: 2700 },
    ],
  };
  assert.equal(await query(display), 600);
});

test('ordinary and unavailable displays fall back to the Flutter window', async () => {
  let queried = false;
  const display = {
    isFoldable: () => false,
    getDefaultDisplaySync: () => ({ densityPixels: 2 }),
    getAllDisplayPhysicalResolution: async () => {
      queried = true;
      throw new Error('display service unavailable');
    },
  };
  assert.equal(await query(display), null);
  assert.equal(queried, false);
  display.isFoldable = () => true;
  assert.equal(await query(display), null);
  assert.equal(queried, true);
  display.getAllDisplayPhysicalResolution = async () => [];
  assert.equal(await query(display), null);
});
