const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
// Compile the actual pure settings source; test boundary inputs used by persistence and output sizing.
const ts = require('/Applications/DevEco-Studio.app/Contents/tools/hvigor/hvigor-ohos-plugin/node_modules/typescript');
const source = fs.readFileSync(require('node:path').join(__dirname, '../entry/src/main/ets/model/Models.ets'), 'utf8');
const context = { exports: {}, require };
vm.runInNewContext(ts.transpileModule(source, { compilerOptions: { module: ts.ModuleKind.CommonJS } }).outputText, context);
const { CameraSettings, normalizeSettings, outputSize, nextPresetName, pipBounds } = context.exports;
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
assert.equal(nextPresetName([{name:'测试1'}, {name:'测试2'}, {name:'测试3'}]), '我的构图 1');
assert.equal(nextPresetName([{name:'我的构图 4'}, {name:'我的构图 1'}]), '我的构图 2');
assert.equal(nextPresetName([{name:'我的构图 4'}, {name:'我的构图 4'}]), '我的构图 1');
for (const layout of [2,3]) for (const aspect of ['9:16','3:4','1:1','16:9']) for (const pipSize of [.2,.32,.55]) {
  const [a,b] = aspect.split(':').map(Number);
  const settings = normalizeSettings(Object.assign(new CameraSettings(), {layout,aspect,pipSize,pipX:1,pipY:1,zoom:3}));
  const [right,bottom] = pipBounds(layout,a/b,pipSize);
  assert.equal(settings.pipX,right); assert.equal(settings.pipY,bottom);
  assert(right>=0 && bottom>=0 && right<1 && bottom<1);
  assert.equal(settings.zoom,1,'saved presets must never silently restore telephoto');
}
console.log('PASS: custom/default preset names, deletion collisions, 24 PIP bounds and focal length reset');
