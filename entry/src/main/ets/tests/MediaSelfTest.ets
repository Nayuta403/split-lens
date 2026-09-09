import { common } from '@kit.AbilityKit';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { media } from '@kit.MediaKit';
import compositor, { CompositorStatus, FrameSnapshot } from 'libsplitlens.so';
import { Repository } from '../model/Repository';
import { RecordedMediaInfo, validateRecordedFiles } from '../services/RecordedMediaValidator';

interface ColorMean {
  red: number;
  green: number;
  blue: number;
  samples: number;
}

interface ColorCheck {
  passed: boolean;
  width: number;
  height: number;
  left: ColorMean;
  right: ColorMean;
}

interface SelfTestStep {
  name: string;
  passed: boolean;
  detail: string;
  error: string;
  outcome?: string;
}

interface MediaSelfTestResult {
  schema: number;
  sourceIsSynthetic: boolean;
  scope: string;
  apiVersion: number;
  stage: string;
  startedAt: number;
  completedAt: number;
  passed: boolean;
  outcome: string;
  blockedReason: string;
  encoderCapabilities: media.EncoderInfo[];
  injectedPairs: number;
  nativeStatus?: CompositorStatus;
  mediaInfo: RecordedMediaInfo[];
  referenceColors?: ColorCheck;
  decodedColors?: ColorCheck;
  jpegColors?: ColorCheck;
  steps: SelfTestStep[];
}

const WIDTH: number = 320;
const HEIGHT: number = 240;

/** Debug SelfTestAbility only. Never import or invoke from the production camera UI. */
export async function runMediaSelfTest(context: common.UIAbilityContext): Promise<string> {
  const directory: string = `${context.filesDir}/selftest`;
  if (!await fileIo.access(directory)) {
    await fileIo.mkdir(directory);
  }
  const reportPath: string = `${directory}/result.json`;
  const result: MediaSelfTestResult = {
    schema: 1, sourceIsSynthetic: true,
    scope: '离屏测试图经真实合成、编码、解码、JPEG与作品存储；不证明摄像头功能',
    apiVersion: deviceInfo.sdkApiVersion, stage: 'starting', startedAt: Date.now(), completedAt: 0,
    passed: false, outcome: 'running', blockedReason: '', encoderCapabilities: [],
    injectedPairs: 0, mediaInfo: [], steps: []
  };
  await writeReport(reportPath, result);
  await testSurfaceRecorder(directory, reportPath, result);
  // Separate preferences and directory; this never reads or writes the user's production works.
  await testRepository(context, directory, reportPath, result);
  result.stage = 'complete';
  result.completedAt = Date.now();
  result.passed = result.steps.length >= 4 && result.steps.every((step: SelfTestStep): boolean => step.passed);
  const failed: boolean = result.steps.some((step: SelfTestStep): boolean => !step.passed && step.outcome !== 'blocked');
  result.outcome = result.passed ? 'passed' : (failed ? 'failed' : (result.blockedReason ? 'blocked' : 'failed'));
  await writeReport(reportPath, result);
  return reportPath;
}

async function testSurfaceRecorder(directory: string, reportPath: string, result: MediaSelfTestResult): Promise<void> {
  let recorder: media.AVRecorder | undefined = undefined;
  let file: fileIo.File | undefined = undefined;
  let started: boolean = false;
  let nativeInitialized: boolean = false;
  let completedFile: boolean = false;
  let stage: string = 'native-offscreen';
  let recorderError: string = '';
  const videoPath: string = `${directory}/surface-yuv-recording.mp4`;
  const red: ArrayBuffer = solidFrame(255, 0, 0);
  const blue: ArrayBuffer = solidFrame(0, 0, 255);
  try {
    result.stage = stage;
    await writeReport(reportPath, result);
    await compositor.initialize('', WIDTH, HEIGHT);
    nativeInitialized = true;
    compositor.setInputSize(WIDTH, HEIGHT, WIDTH, HEIGHT);
    compositor.setSourceTransform(0, 0);
    // Production defaults to rear-first. Swap here so the controlled reference remains left-red/right-blue.
    compositor.setLayout(1, 0.5, true, 0.6, 0.1, 0.3, 0, 0xFFFFFFFF, false);
    await injectPair(red, blue);
    const snapshot: FrameSnapshot = await compositor.snapshot(0);
    result.referenceColors = checkPixels(snapshot.data, snapshot.width, snapshot.height, snapshot.width * 4);
    await writeRgbaImage(`${directory}/reference.png`, snapshot.data, snapshot.width, snapshot.height, 'image/png');
    if (!result.referenceColors.passed) {
      throw new Error('离屏参考图没有得到左红右蓝，停止编码管线测试');
    }
    result.steps.push({ name: stage, passed: true, detail: '320×240离屏真实GPU合成图为左红右蓝', error: '' });

    stage = 'surface-yuv-record';
    result.stage = 'recorder-prepare';
    await writeReport(reportPath, result);
    file = await fileIo.open(videoPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
    recorder = await media.createAVRecorder();
    recorder.on('error', (error: BusinessError): void => {
      recorderError = `${error.code}: ${error.message}`;
    });
    result.stage = 'encoder-capability-probe';
    await writeReport(reportPath, result);
    result.encoderCapabilities = await recorder.getAvailableEncoder();
    const hasAvc: boolean = result.encoderCapabilities.some((encoder: media.EncoderInfo): boolean =>
      encoder.type === 'video' && encoder.mimeType === media.CodecMimeType.VIDEO_AVC);
    if (!hasAvc) {
      result.blockedReason = '平台未提供可用的H.264视频编码器；录像管线未执行，不能判定通过';
      result.steps.push({ name: stage, passed: false, outcome: 'blocked',
        detail: 'AVRecorder.getAvailableEncoder未返回video/avc；完整能力数组保存在encoderCapabilities',
        error: result.blockedReason });
      return;
    }
    const config: media.AVRecorderConfig = {
      videoSourceType: media.VideoSourceType.VIDEO_SOURCE_TYPE_SURFACE_YUV,
      profile: {
        fileFormat: media.ContainerFormatType.CFT_MPEG_4,
        videoCodec: media.CodecMimeType.VIDEO_AVC,
        videoFrameWidth: WIDTH, videoFrameHeight: HEIGHT, videoFrameRate: 30, videoBitrate: 2000000
      },
      url: `fd://${file.fd}`, rotation: 0
    };
    await recorder.prepare(config);
    const surfaceId: string = await recorder.getInputSurface();
    await recorder.start();
    started = true;
    result.stage = 'attach-recording-surface';
    await writeReport(reportPath, result);
    // Recorder initialization can take longer than the freshness window on an emulator.
    await injectPair(red, blue);
    await compositor.setRecordingSurface(surfaceId, WIDTH, HEIGHT);
    result.stage = 'recording-synthetic-frames';
    await writeReport(reportPath, result);
    const deadline: number = Date.now() + 2000;
    while (Date.now() < deadline) {
      if (recorderError) {
        throw new Error(recorderError);
      }
      await injectPair(red, blue);
      result.injectedPairs++;
      await delay(33);
    }
    result.nativeStatus = await compositor.getStatus();
    result.stage = 'recorder-stop';
    await writeReport(reportPath, result);
    await compositor.clearRecordingSurface();
    await recorder.stop();
    started = false;
    completedFile = true;
    await recorder.release();
    recorder = undefined;
    await fileIo.close(file);
    file = undefined;
    if (recorderError || result.nativeStatus.error || !result.nativeStatus.testFrames ||
      result.nativeStatus.recordedFrames < 10) {
      throw new Error(recorderError || result.nativeStatus.error ||
        `录制统计不正确: testFrames=${result.nativeStatus.testFrames}, frames=${result.nativeStatus.recordedFrames}`);
    }
    result.steps.push({ name: stage, passed: true,
      detail: `注入${result.injectedPairs}组测试帧，native输出${result.nativeStatus.recordedFrames}帧；无音轨`, error: '' });
    stage = 'recorded-video-colors';
    result.stage = stage;
    await writeReport(reportPath, result);
    result.mediaInfo = await validateRecordedFiles([videoPath]);
    const info: RecordedMediaInfo = result.mediaInfo[0];
    if (info.encodedWidth !== WIDTH || info.encodedHeight !== HEIGHT || info.hasAudio ||
      info.durationMs < 1500 || info.durationMs > 6000) {
      throw new Error(`视频元数据不符: ${JSON.stringify(info)}`);
    }
    result.decodedColors = await decodeVideoColors(videoPath, `${directory}/decoded-first.png`);
    if (!result.decodedColors.passed) {
      throw new Error(`编码后颜色不符: ${JSON.stringify(result.decodedColors)}`);
    }
    result.steps.push({ name: stage, passed: true,
      detail: `真实MP4 ${info.durationMs}ms，首帧解码与左右中心区域红蓝均值检查通过`, error: '' });
  } catch (error) {
    result.steps.push({ name: stage, passed: false,
      outcome: 'failed',
      detail: completedFile ? '保留失败录像供分析' : '录制未完整结束，保留当前文件供分析', error: errorText(error) });
  } finally {
    if (nativeInitialized) {
      try { await compositor.clearRecordingSurface(); } catch (error) { /* Recorder must still be released. */ }
    }
    if (recorder) {
      if (started) {
        try { await recorder.stop(); } catch (error) { /* Keep partial evidence; never add it to works. */ }
      }
      try { await recorder.release(); } catch (error) { /* Close the descriptor independently. */ }
    }
    if (file) {
      try { await fileIo.close(file); } catch (error) { /* Descriptor may have been invalidated. */ }
    }
    if (nativeInitialized) {
      try { await compositor.release(); } catch (error) { /* Persist the result even after native failure. */ }
    }
    await writeReport(reportPath, result);
  }
}

async function testRepository(context: common.UIAbilityContext, directory: string, reportPath: string,
  result: MediaSelfTestResult): Promise<void> {
  const repository: Repository = new Repository('splitlens-selftest', 'selftest/works');
  let createdId: string = '';
  let sourcePath: string = '';
  let storedPath: string = '';
  const cleanupFailures: string[] = [];
  try {
    result.stage = 'repository-jpeg-and-index';
    await writeReport(reportPath, result);
    await repository.initialize(context);
    for (const old of await repository.loadWorks()) {
      await repository.deleteWork(old.id);
    }
    if ((await repository.loadWorks()).length !== 0) {
      throw new Error('隔离测试索引未能清空');
    }
    sourcePath = await repository.writePhoto(splitFrame(), WIDTH, HEIGHT);
    const evidenceJpeg: string = `${directory}/repository-photo.jpg`;
    await fileIo.copyFile(sourcePath, evidenceJpeg);
    result.jpegColors = await decodeImageColors(evidenceJpeg);
    if (!result.jpegColors.passed) {
      throw new Error(`JPEG保存后红蓝颜色检查失败: ${JSON.stringify(result.jpegColors)}`);
    }
    const work = await repository.addWork('photo', 'merged', [sourcePath], WIDTH, HEIGHT, 0, '测试图：不是摄像头画面');
    sourcePath = '';
    createdId = work.id;
    storedPath = work.paths[0];
    const reopened: Repository = new Repository('splitlens-selftest', 'selftest/works');
    await reopened.initialize(context);
    const loaded = await reopened.loadWorks();
    if (loaded.length !== 1 || loaded[0].id !== work.id || loaded[0].width !== WIDTH ||
      loaded[0].height !== HEIGHT || loaded[0].kind !== 'photo' || loaded[0].paths[0] !== storedPath ||
      !await fileIo.access(storedPath)) {
      throw new Error('JPEG作品索引回读或文件存续检查失败');
    }
    const source: image.ImageSource = image.createImageSource(storedPath);
    try {
      const metadata: image.ImageInfo = await source.getImageInfo();
      if (metadata.size.width !== WIDTH || metadata.size.height !== HEIGHT) {
        throw new Error('作品索引尺寸与真实JPEG尺寸不匹配');
      }
    } finally {
      source.release();
    }
    await reopened.deleteWork(createdId);
    createdId = '';
    if ((await reopened.loadWorks()).length !== 0 || await fileIo.access(storedPath)) {
      throw new Error('测试作品清理失败');
    }
    result.steps.push({ name: 'repository-jpeg-and-index', passed: true,
      detail: '独立preferences：真实JPEG编解码/颜色、作品写入回读、真实尺寸与索引一致、删除后索引与文件均清空', error: '' });
  } catch (error) {
    result.steps.push({ name: 'repository-jpeg-and-index', passed: false,
      detail: '仅使用splitlens-selftest索引和selftest/works目录', error: errorText(error) });
  } finally {
    if (createdId) {
      try { await repository.deleteWork(createdId); } catch (error) { cleanupFailures.push(errorText(error)); }
    }
    if (sourcePath) {
      await repository.removeFile(sourcePath);
    }
    if (storedPath) {
      await repository.removeFile(storedPath);
    }
    if (cleanupFailures.length > 0) {
      result.steps.push({ name: 'repository-cleanup', passed: false, detail: '', error: cleanupFailures.join('; ') });
    }
    await writeReport(reportPath, result);
  }
}

async function decodeVideoColors(path: string, pngPath: string): Promise<ColorCheck> {
  const file: fileIo.File = await fileIo.open(path, fileIo.OpenMode.READ_ONLY);
  let generator: media.AVImageGenerator | undefined = undefined;
  try {
    generator = await media.createAVImageGenerator();
    generator.fdSrc = { fd: file.fd, offset: 0, length: (await fileIo.stat(path)).size };
    const pixelMap: image.PixelMap = await generator.fetchFrameByTime(0,
      media.AVImageQueryOptions.AV_IMAGE_QUERY_CLOSEST_SYNC, { width: WIDTH, height: HEIGHT });
    try {
      await writePixelMap(pngPath, pixelMap, 'image/png');
      return await inspectPixelMap(pixelMap);
    } finally {
      await pixelMap.release();
    }
  } finally {
    if (generator) {
      try { await generator.release(); } catch (error) { /* Close the fd independently. */ }
    }
    await fileIo.close(file);
  }
}

async function decodeImageColors(path: string): Promise<ColorCheck> {
  const source: image.ImageSource = image.createImageSource(path);
  try {
    const pixelMap: image.PixelMap = await source.createPixelMap({ desiredPixelFormat: image.PixelMapFormat.RGBA_8888 });
    try { return await inspectPixelMap(pixelMap); } finally { await pixelMap.release(); }
  } finally {
    source.release();
  }
}

async function inspectPixelMap(pixelMap: image.PixelMap): Promise<ColorCheck> {
  const before: image.ImageInfo = await pixelMap.getImageInfo();
  if (before.pixelFormat !== image.PixelMapFormat.RGBA_8888) {
    await pixelMap.convertPixelFormat(image.PixelMapFormat.RGBA_8888);
  }
  const info: image.ImageInfo = await pixelMap.getImageInfo();
  const pixels: ArrayBuffer = new ArrayBuffer(pixelMap.getPixelBytesNumber());
  await pixelMap.readPixelsToBuffer(pixels);
  return checkPixels(pixels, info.size.width, info.size.height, pixelMap.getBytesNumberPerRow());
}

function checkPixels(data: ArrayBuffer, width: number, height: number, rowBytes: number): ColorCheck {
  const pixels: Uint8Array = new Uint8Array(data);
  const left: ColorMean = meanRegion(pixels, width, height, rowBytes, 0.25);
  const right: ColorMean = meanRegion(pixels, width, height, rowBytes, 0.75);
  // Lossy H.264/JPEG and limited-range conversion are tolerated; red/blue swaps or grey are rejected.
  const passed: boolean = width === WIDTH && height === HEIGHT && left.samples > 0 && right.samples > 0 &&
    left.red >= 170 && left.green <= 90 && left.blue <= 90 &&
    right.blue >= 170 && right.green <= 90 && right.red <= 90;
  return { passed: passed, width: width, height: height, left: left, right: right };
}

function meanRegion(pixels: Uint8Array, width: number, height: number, rowBytes: number, xFraction: number): ColorMean {
  const color: ColorMean = { red: 0, green: 0, blue: 0, samples: 0 };
  const cx: number = Math.floor(width * xFraction);
  const cy: number = Math.floor(height / 2);
  for (let y: number = Math.max(0, cy - 10); y < Math.min(height, cy + 10); y++) {
    for (let x: number = Math.max(0, cx - 10); x < Math.min(width, cx + 10); x++) {
      const offset: number = y * rowBytes + x * 4;
      if (offset + 3 >= pixels.length) { continue; }
      color.red += pixels[offset];
      color.green += pixels[offset + 1];
      color.blue += pixels[offset + 2];
      color.samples++;
    }
  }
  if (color.samples > 0) {
    color.red = Math.round(color.red / color.samples);
    color.green = Math.round(color.green / color.samples);
    color.blue = Math.round(color.blue / color.samples);
  }
  return color;
}

function solidFrame(red: number, green: number, blue: number): ArrayBuffer {
  const pixels: Uint8Array = new Uint8Array(WIDTH * HEIGHT * 4);
  for (let offset: number = 0; offset < pixels.length; offset += 4) {
    pixels[offset] = red; pixels[offset + 1] = green; pixels[offset + 2] = blue; pixels[offset + 3] = 255;
  }
  return pixels.buffer;
}

function splitFrame(): ArrayBuffer {
  const pixels: Uint8Array = new Uint8Array(WIDTH * HEIGHT * 4);
  for (let y: number = 0; y < HEIGHT; y++) {
    for (let x: number = 0; x < WIDTH; x++) {
      const offset: number = (y * WIDTH + x) * 4;
      pixels[offset] = x < WIDTH / 2 ? 255 : 0;
      pixels[offset + 2] = x < WIDTH / 2 ? 0 : 255;
      pixels[offset + 3] = 255;
    }
  }
  return pixels.buffer;
}

async function injectPair(red: ArrayBuffer, blue: ArrayBuffer): Promise<void> {
  await compositor.injectTestFrame(1, red, WIDTH, HEIGHT);
  await compositor.injectTestFrame(2, blue, WIDTH, HEIGHT);
}

async function writeRgbaImage(path: string, data: ArrayBuffer, width: number, height: number,
  format: string): Promise<void> {
  const pixelMap: image.PixelMap = await image.createPixelMap(data, {
    size: { width: width, height: height }, srcPixelFormat: image.PixelMapFormat.RGBA_8888,
    pixelFormat: image.PixelMapFormat.RGBA_8888, editable: false
  });
  try { await writePixelMap(path, pixelMap, format); } finally { await pixelMap.release(); }
}

async function writePixelMap(path: string, pixelMap: image.PixelMap, format: string): Promise<void> {
  const packer: image.ImagePacker = image.createImagePacker();
  const file: fileIo.File = await fileIo.open(path, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
  try { await packer.packToFile(pixelMap, file.fd, { format: format, quality: 95 }); }
  finally {
    await fileIo.close(file);
    packer.release();
  }
}

async function writeReport(path: string, result: MediaSelfTestResult): Promise<void> {
  const file: fileIo.File = await fileIo.open(path, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
  try { await fileIo.write(file.fd, JSON.stringify(result, null, 2)); } finally { await fileIo.close(file); }
}

function delay(milliseconds: number): Promise<void> {
  return new Promise<void>((resolve: () => void): void => { setTimeout(resolve, milliseconds); });
}

function errorText(error: Object): string {
  if (error instanceof Error) {
    const business: BusinessError = error as BusinessError;
    return `${business.code ?? 0}: ${error.message}`;
  }
  return JSON.stringify(error);
}
