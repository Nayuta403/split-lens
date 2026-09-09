const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
// Compile the actual pure settings source; test boundary inputs used by persistence and output sizing.
const ts = require('/Applications/DevEco-Studio.app/Contents/tools/hvigor/hvigor-ohos-plugin/node_modules/typescript');
const source = fs.readFileSync(require('node:path').join(__dirname, '../entry/src/main/ets/model/Models.ets'), 'utf8');
const context = { exports: {}, require };
vm.runInNewContext(ts.transpileModule(source, { compilerOptions: { module: ts.ModuleKind.CommonJS } }).outputText, context);
const { CameraSettings, normalizeSettings, outputSize } = context.exports;
const corrupt = new CameraSettings();
Object.assign(corrupt, { layout: 999, ratio: NaN, aspect: 'broken', border: -4, pipSize: 4, borderColor: 'url(bad)', quality: 9999 });
const safe = normalizeSettings(corrupt);
assert.equal(safe.layout, 5); assert.equal(safe.ratio, .5); assert.equal(safe.aspect, '9:16');
assert.equal(safe.border, 0); assert.equal(safe.pipSize, .55); assert.equal(safe.borderColor, '#FFFFFF');
for (const aspect of ['9:16','3:4','1:1','16:9']) {
  for (const quality of [720,1080,2160]) {
    const settings = new CameraSettings(); settings.aspect = aspect; settings.quality = quality;
    const [width,height] = outputSize(settings); const [a,b] = aspect.split(':').map(Number);
    assert.equal(width % 2, 0); assert.equal(height % 2, 0);
    assert(Math.abs(width/height - a/b) < .002); assert.equal(Math.min(width,height), quality);
  }
}
const persisted = normalizeSettings(JSON.parse(JSON.stringify(safe)));
assert.equal(JSON.stringify(persisted), JSON.stringify(safe));
console.log('PASS: corrupt settings boundaries, 12 output size cases, persistence roundtrip');
