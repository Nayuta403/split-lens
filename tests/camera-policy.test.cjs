const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const ts = require('/Applications/DevEco-Studio.app/Contents/tools/hvigor/hvigor-ohos-plugin/node_modules/typescript');

// Execute the actual service with explicit capability fixtures. No camera, codec or file is created.
const source = fs.readFileSync(path.join(__dirname, '../entry/src/main/ets/services/CameraService.ets'), 'utf8');
const compiled = ts.transpileModule(source, { compilerOptions: { module: ts.ModuleKind.CommonJS } }).outputText;
const modes = { NORMAL_PHOTO: 1, NORMAL_VIDEO: 2 };
function profile(quality, frameRate, format = 1003) {
  const item = { format, size: { width: quality * 16 / 9, height: quality } };
  if (frameRate) item.frameRateRange = { min: frameRate, max: frameRate };
  return item;
}
function modeCapability(qualities, videoQualities = qualities, fps = 30, format = 1003) {
  return { previewProfiles: qualities.map(q => profile(q, undefined, format)),
    videoProfiles: videoQualities.map(q => profile(q, fps, format)), photoProfiles: [] };
}
function fixture(frontQualities, backQualities, options = {}) {
  const front = { cameraId: 'front', cameraPosition: 1, cameraOrientation: 270 };
  const back = { cameraId: 'back', cameraPosition: 0, cameraOrientation: 90 };
  const infos = [
    { device: front, type: 0, modes: [modes.NORMAL_VIDEO],
      outputCapabilities: [modeCapability(frontQualities, options.frontVideo ?? frontQualities, options.frontFps ?? 30)] },
    { device: back, type: 0, modes: [modes.NORMAL_VIDEO],
      outputCapabilities: [modeCapability(backQualities, options.backVideo ?? backQualities, options.backFps ?? 30)] }
  ];
  return { front, back, infos };
}
function load(f, apiVersion = 26, syscap = true) {
  const calls = { manager: 0, concurrent: 0, recorder: 0 };
  const output = () => ({ on() {}, off() {}, setPreviewRotation(angle, locked) {
    assert.equal(angle, 0, 'producer rotation must not duplicate compositor rotation');
    assert.equal(locked, true);
  }, async release() {} });
  const manager = {
    getCameraDevice(position) { return position === 1 ? f.front : f.back; },
    getCameraConcurrentInfos() { calls.concurrent++; return f.infos; },
    createCameraInput() { return { on() {}, off() {}, async open() {}, async close() {} }; },
    createPreviewOutput() { return output(); },
    createSession() { return { on() {}, off() {}, beginConfig() {}, canAddInput() { return true; },
      addInput() {}, canAddOutput() { return true; }, addOutput() {}, async commitConfig() {},
      async start() {}, async stop() {}, async release() {} }; }
  };
  const camera = { SceneMode: modes, CameraPosition: { CAMERA_POSITION_FRONT: 1, CAMERA_POSITION_BACK: 0 },
    CameraType: { CAMERA_TYPE_DEFAULT: 0 }, ImageRotation: { ROTATION_0: 0 },
    CameraFormat: { CAMERA_FORMAT_RGBA_8888: 3, CAMERA_FORMAT_YUV_420_SP: 1003 },
    getCameraManager() { calls.manager++; return manager; } };
  const media = { async createAVRecorder() { calls.recorder++; throw new Error('Policy test must not create a recorder'); } };
  const modules = {
    '@kit.AbilityKit': {}, '@kit.BasicServicesKit': { deviceInfo: { sdkApiVersion: apiVersion } },
    '@kit.CameraKit': { camera }, '@kit.CoreFileKit': { fileIo: {} }, '@kit.MediaKit': { media },
    './RecordedMediaValidator': {}
  };
  const context = { exports: {}, console, canIUse() { return syscap; }, require(name) {
    if (!(name in modules)) throw new Error(`Unexpected import: ${name}`);
    return modules[name];
  } };
  vm.runInNewContext(compiled, context);
  return { service: new context.exports.CameraService(), calls };
}

(async () => {
  const legacy = load(fixture([720], [720]), 17);
  assert.equal((await legacy.service.probe({}, 2160)).available, false);
  assert.equal(legacy.calls.manager, 0, 'API17 must not reach Camera API18 methods');
  const absent = load(fixture([720], [720]), 26, false);
  assert.equal((await absent.service.probe({})).available, false);
  assert.equal(absent.calls.manager, 0, 'Missing Camera SysCap must short-circuit');

  const high = load(fixture([720, 1080, 2160], [720, 1080, 2160]));
  let result = await high.service.probe({}, 2160);
  assert.deepEqual(Array.from(result.supportedQualities), [720, 1080, 2160]);
  assert.deepEqual(Array.from(result.separateQualities), [720, 1080, 2160]);
  assert.equal(result.selectedQuality, 2160);
  assert.equal(result.frontWidth, 3840);
  assert.equal(result.backHeight, 2160);
  assert.equal(result.separateRecordingSupported, true);
  await high.service.open({}, 'front-surface', 'back-surface');
  result = await high.service.probe({}, 2160);
  assert.equal(result.selectedQuality, 2160, 'open must keep the previous 4K probe selection');
  await high.service.release();
  result = await high.service.probe({}, 720);
  assert.equal(result.frontWidth, 1280, '720 request must not start 4K preview');

  const asymmetric = load(fixture([720, 1080, 2160], [720, 1080]));
  result = await asymmetric.service.probe({}, 2160);
  assert.deepEqual(Array.from(result.supportedQualities), [720, 1080]);
  assert.equal(result.selectedQuality, 1080, 'one 4K camera is insufficient for dual 4K');

  const videoOnly4k = load(fixture([720, 1080], [720, 1080], { frontVideo: [2160], backVideo: [2160] }));
  result = await videoOnly4k.service.probe({}, 2160);
  assert.deepEqual(Array.from(result.supportedQualities), [720, 1080]);
  assert.deepEqual(Array.from(result.mergedQualities), [720, 1080]);
  assert.deepEqual(Array.from(result.separateQualities), [2160]);
  assert.equal(result.selectedQuality, 1080);
  assert.equal(result.frontWidth, 1920, '4K video output does not change actual preview dimensions');
  assert.equal(result.separateRecordingSupported, true);
  assert.equal(result.mergedRecordingSupported, false, '1080 preview cannot produce genuine merged 4K');

  const previewOnly4k = load(fixture([720, 1080, 2160], [720, 1080, 2160], { frontVideo: [720, 1080], backVideo: [720, 1080] }));
  result = await previewOnly4k.service.probe({}, 2160);
  assert.equal(result.selectedQuality, 2160);
  assert.equal(result.separateRecordingSupported, false, '4K preview may compose but is not evidence of two 4K VideoOutputs');

  const differentFps = load(fixture([1080], [1080], { frontFps: 24, backFps: 30 }));
  result = await differentFps.service.probe({}, 1080);
  assert.equal(result.available, true);
  assert.equal(result.separateRecordingSupported, false, 'no shared frame rate must disable separate recording');

  const onlyHigher = load(fixture([1080], [1080]));
  result = await onlyHigher.service.probe({}, 720);
  assert.equal(result.available, false, 'only a larger preview must not silently exceed the request');
  assert.deepEqual(Array.from(result.supportedQualities), [1080], 'UI can offer the actual higher capability');

  const low = load(fixture([720, 1080], [720, 1080]));
  await low.service.probe({}, 720);
  await low.service.open({}, 'front-surface', 'back-surface');
  await assert.rejects(low.service.prepareRecording({}, { mode: 'merged', width: 2160, height: 3840,
    frameRate: 30, audioEnabled: false }), /当前双摄输入不支持/);
  assert.equal(low.calls.recorder, 0, 'unsupported 4K must fail before any encoder or output file is allocated');
  await low.service.release();
  console.log('PASS: 9 camera capability/version/quality matrices; no device or codec calls');
})().catch(error => { console.error(error); process.exitCode = 1; });
