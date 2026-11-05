const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const ts = require('/Applications/DevEco-Studio.app/Contents/tools/hvigor/hvigor-ohos-plugin/node_modules/typescript');
function compile(file, modules, extra = {}) {
  const source = fs.readFileSync(path.join(__dirname, '../entry/src/main/ets/', file), 'utf8')
    .replace(/@(ObservedV2|Trace|Computed)\s*/g, '');
  const context = { exports:{}, console, setTimeout, clearTimeout, setInterval:()=>1, clearInterval:()=>{},
    canIUse:()=>true, ...extra, require: name => {
      if (!(name in modules)) throw Error('Unexpected import '+name);
      return modules[name];
    }};
  vm.runInNewContext(ts.transpileModule(source,{compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2020}}).outputText, context);
  return context.exports;
}
function serviceFixture() {
  const events=[], recorders=[], outputs=[];
  const devices=[{cameraId:'front',cameraOrientation:270},{cameraId:'back',cameraOrientation:90}];
  const profile={format:1003,size:{width:1280,height:720},frameRateRange:{min:30,max:30}};
  const manager={
    getCameraDevice:p=>devices[p===1?0:1],
    getCameraConcurrentInfos:()=>devices.map(device=>({device,type:0,modes:[2],outputCapabilities:[{previewProfiles:[profile],videoProfiles:[profile]}]})),
    createCameraInput:()=>({on(){},off(){},async open(){},async close(){}}),
    createPreviewOutput:()=>({on(){},off(){},setPreviewRotation(){},async release(){}}),
    createSession:()=>({on(){},off(){},beginConfig(){},canAddInput:()=>true,addInput(){},canAddOutput:()=>true,addOutput(){},removeOutput(){},
      async commitConfig(){},async start(){},async stop(){},async release(){}}),
    createVideoOutput:()=>{ const i=outputs.length;const o={on(_e,cb){this.cb=cb;},off(){},async start(){events.push('output.start'+i);},async stop(){events.push('output.stop'+i);},async release(){events.push('output.release'+i);}};outputs.push(o);return o;}
  };
  const media={ContainerFormatType:{CFT_MPEG_4:'mp4'},CodecMimeType:{VIDEO_AVC:'avc',AUDIO_AAC:'aac'},
    VideoSourceType:{VIDEO_SOURCE_TYPE_SURFACE_YUV:0},AudioSourceType:{AUDIO_SOURCE_TYPE_MIC:1},
    async createAVRecorder(){const i=recorders.length;const r={on(_e,cb){this.cb=cb;},off(){},async prepare(){},async getInputSurface(){return 'surface'+i;},
      async start(){events.push('recorder.start'+i);},async stop(){events.push('recorder.stop'+i);},async release(){events.push('recorder.release'+i);}};recorders.push(r);return r;}};
  const {CameraService}=compile('services/CameraService.ets',{
    '@kit.AbilityKit':{},'@kit.BasicServicesKit':{deviceInfo:{sdkApiVersion:26}},
    '@kit.CameraKit':{camera:{CameraPosition:{CAMERA_POSITION_FRONT:1,CAMERA_POSITION_BACK:0},CameraType:{CAMERA_TYPE_DEFAULT:0},
      ImageRotation:{ROTATION_0:0},SceneMode:{NORMAL_VIDEO:2,NORMAL_PHOTO:1},CameraFormat:{CAMERA_FORMAT_YUV_420_SP:1003,CAMERA_FORMAT_RGBA_8888:3},getCameraManager:()=>manager}},
    '@kit.CoreFileKit':{fileIo:{OpenMode:{CREATE:1,READ_WRITE:2,TRUNC:4},open:async()=>({fd:1}),close:async()=>{},unlink:async()=>{}}},
    '@kit.MediaKit':{media},'./RecordedMediaValidator':{validateRecordedFiles:async paths=>paths.map(path=>({path,width:720,height:1280,durationMs:5000,hasAudio:false}))}
  });
  return {service:new CameraService(),events,recorders,outputs};
}
async function serviceTests() {
  const f=serviceFixture();const errors=[];const recordingErrors=[];
  f.service.onError=e=>errors.push(e);f.service.onRecordingError=e=>recordingErrors.push(e);
  await f.service.open({},'front','back',720);
  await f.service.prepareRecording({filesDir:'/fixture'},{mode:'separate',width:720,height:1280,frameRate:30,audioEnabled:false});
  await f.service.startRecording();
  f.recorders[0].cb({code:0,message:'success'});
  assert.equal(recordingErrors.length,0,'success callbacks must not turn into recording errors');
  const result=await f.service.stopRecording();assert.equal(result.paths.length,2);
  for(let i=0;i<2;i++) {
    assert(f.events.indexOf('output.start'+i)<f.events.indexOf('recorder.start'+i));
    assert(f.events.indexOf('recorder.stop'+i)<f.events.indexOf('output.stop'+i));
    assert(f.events.indexOf('output.stop'+i)<f.events.indexOf('output.release'+i));
  }
  f.recorders[0].cb({code:5400105,message:'late recorder release callback'});
  f.outputs[0].cb({code:7400201,message:'late removed output callback'});
  assert.equal(errors.length,0);assert.equal(recordingErrors.length,0,'retired channels cannot poison a new camera session');
  await f.service.prepareRecording({filesDir:'/fixture'},{mode:'merged',width:720,height:1280,frameRate:30,audioEnabled:false});
  f.recorders[2].cb({code:5400105,message:'encoder failure'});
  assert.equal(recordingErrors.length,1);assert.equal(errors.length,0,'encoder error must not masquerade as camera unavailable');
  await assert.rejects(f.service.startRecording());
  await f.service.release();
  console.log('PASS: actual CameraService start/stop order, late callbacks, recorder/camera error isolation');
}
async function viewModelTests() {
  const models=compile('model/Models.ets',{});
  const status={initialized:true,testFrames:false,frontFrames:10,backFrames:10,frontAgeMs:0,backAgeMs:0,recordedFrames:10,error:''};
  const native={getStatus:async()=>status,initialize:async()=>({frontSurfaceId:'1',backSurfaceId:'2'}),setInputSize(){},setSourceTransform(){},setLayout(){},
    setRecordingSurface:async()=>{},clearRecordingSurface:async()=>{},release:async()=>{},resize:async()=>{}};
  class Service {
    async probe(){return {available:true,frontWidth:1280,frontHeight:720,backWidth:1280,backHeight:720,frontRotation:270,backRotation:90,
      supportedQualities:[720],separateQualities:[720],separateRecordingSupported:true,selectedQuality:720};}
    async open(){} getZoomRange(){return [1,3];}setZoom(v){assert.equal(v,1);return v;} async release(){}
    async prepareRecording(_c,o){if(this.fail)throw Error('fixture encoder failure');return {mode:o.mode,recordSurfaceId:'3',width:720,height:1280};}
    async startRecording(){}
    async stopRecording(){return {mode:'separate',paths:['front.mp4','back.mp4'],width:720,height:1280,durationMs:5000,files:[{width:720,height:1280},{width:720,height:1280}]};}
  }
  class Repository {async addWork(){return {thumbnail:'photo.jpg'};}async savePresets(p){this.presets=p;}async removeFile(){} }
  const {CameraViewModel}=compile('viewmodel/CameraViewModel.ets',{
    '@kit.AbilityKit':{},'@kit.PerformanceAnalysisKit':{hilog:{error(){}}},'libsplitlens.so':{default:native},
    '../services/CameraService':{CameraService:Service},'../model/Models':models,'../model/Repository':{Repository}
  });
  const v=new CameraViewModel();v.ready=true;v.context={};v.surfaceId='surface';v.audio=false;v.permission=async()=>true;
  await v.activate();assert.equal(v.state,'ready');v.photoMode=false;v.service.fail=true;
  await v.shutter();assert.equal(v.state,'ready','failed encoder setup must restore live camera');assert.equal(v.desiredActive,true);
  v.service.fail=false;v.saveMode='separate';await v.shutter();assert.equal(v.state,'recording');
  await v.shutter();assert.equal(v.state,'ready','separate recording stop must rebuild preview');assert.equal(v.lastThumbnail,'photo.jpg');
  v.operation=true;v.handleServiceError('temporary session failure');assert.equal(v.desiredActive,true,'camera errors must not impersonate backgrounding');v.operation=false;
  await v.recoverPreview();assert.equal(v.state,'ready');
  v.savedPresets=[{id:'a',name:'测试1'},{id:'b',name:'测试2'},{id:'c',name:'测试3'}];
  await Promise.all([v.savePreset(''),v.savePreset('')]);
  assert.equal(v.savedPresets[0].name,'我的构图 2');assert.equal(v.savedPresets[1].name,'我的构图 1');
  assert.notEqual(v.savedPresets[0].id,v.savedPresets[1].id);
  await v.deletePreset(v.savedPresets[1].id);await v.savePreset('');assert.equal(v.savedPresets[0].name,'我的构图 1');
  console.log('PASS: actual ViewModel encoder recovery, saved clip preservation, preview restart, serialized unique presets');
}
async function navigationTests() {
  const page=fs.readFileSync(path.join(__dirname,'../entry/src/main/ets/pages/Index.ets'),'utf8');
  const methods=page.slice(page.indexOf('  private async openPage'),page.indexOf('  @Builder'));
  const context={exports:{}};
  vm.runInNewContext(ts.transpileModule('export class Route { navigationPending=false; vm; library; paths; '+methods+'}',
    {compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2020}}).outputText,context);
  const route=new context.exports.Route();let finish;let suspended=0;const stack=[];
  route.vm={recording:false,menu:'layout',suspend(){suspended++;return new Promise(r=>finish=r);}};
  route.paths={size:()=>stack.length,pushPathByName:name=>stack.push(name)};
  route.library={reload:async()=>{}};
  const first=route.openPage('settings');
  assert.equal(stack.length,1,'navigation must be visible before slow camera shutdown finishes');
  await route.openPage('settings');await route.openPage('library');assert.equal(stack.length,1);assert.equal(suspended,1);
  finish();await first;assert.equal(route.navigationPending,false);
  await route.openPage('settings');assert.equal(stack.length,1,'an existing destination cannot be pushed again');
  console.log('PASS: actual Index routing methods with delayed camera shutdown and repeated taps');
}
(async()=>{await serviceTests();await viewModelTests();await navigationTests();})().catch(e=>{console.error(e);process.exitCode=1;});
