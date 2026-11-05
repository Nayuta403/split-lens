import { common } from '@kit.AbilityKit';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { camera } from '@kit.CameraKit';
import { fileIo } from '@kit.CoreFileKit';
import { media } from '@kit.MediaKit';
import { RecordedMediaInfo, validateRecordedFiles } from './RecordedMediaValidator';

export type RecordingMode = 'merged' | 'separate';

export interface CapabilityResult {
  available: boolean;
  reason: string;
  sdkApiVersion: number;
  frontWidth: number;
  frontHeight: number;
  backWidth: number;
  backHeight: number;
  frontRotation: number;
  backRotation: number;
  separateRecordingSupported: boolean;
  mergedRecordingSupported: boolean;
  frameRate: number;
  supportedQualities: number[];
  mergedQualities: number[];
  separateQualities: number[];
  selectedQuality: number;
}

export interface RecordingOptions {
  mode: RecordingMode;
  width: number;
  height: number;
  frameRate: number;
  audioEnabled: boolean;
}

export interface RecordingSession {
  mode: RecordingMode;
  recordSurfaceId: string;
  width: number;
  height: number;
  frameRate: number;
  paths: string[];
  audioNote: string;
}

export interface RecordedFiles {
  mode: RecordingMode;
  paths: string[];
  audioNote: string;
  width: number;
  height: number;
  durationMs: number;
  files: RecordedMediaInfo[];
}

class CameraChoice {
  device: camera.CameraDevice;
  preview: camera.Profile;
  videos: camera.VideoProfile[] = [];
  mode: camera.SceneMode;
  concurrentType: camera.CameraConcurrentType;

  constructor(device: camera.CameraDevice, preview: camera.Profile, mode: camera.SceneMode,
    concurrentType: camera.CameraConcurrentType) {
    this.device = device;
    this.preview = preview;
    this.mode = mode;
    this.concurrentType = concurrentType;
  }
}

class CameraChannel {
  choice: CameraChoice;
  input?: camera.CameraInput;
  preview?: camera.PreviewOutput;
  session?: camera.VideoSession | camera.PhotoSession;
  started: boolean = false;

  constructor(choice: CameraChoice) {
    this.choice = choice;
  }
}

class RecorderChannel {
  path: string;
  file?: fileIo.File;
  recorder?: media.AVRecorder;
  output?: camera.VideoOutput;
  cameraChannel?: CameraChannel;
  surfaceId: string = '';
  started: boolean = false;
  outputStarted: boolean = false;
  outputAdded: boolean = false;
  acceptingErrors: boolean = true;

  constructor(path: string) {
    this.path = path;
  }
}

/** Camera ownership is serialized here; the caller owns permissions and native EGL surfaces. */
export class CameraService {
  onError?: (message: string) => void;
  onRecordingError?: (message: string) => void;
  private manager?: camera.CameraManager;
  private choices: CameraChoice[] = [];
  private channels: CameraChannel[] = [];
  private recorders: RecorderChannel[] = [];
  private capability: CapabilityResult = CameraService.unavailable('相机尚未就绪');
  private recording?: RecordingSession;
  private failure: string = '';
  private recordingFailure: string = '';
  private generation: number = 0;
  private sequence: number = 0;
  private preferredQuality: number = 720;
  private queue: Promise<void> = Promise.resolve();

  private static unavailable(reason: string): CapabilityResult {
    return {
      available: false, reason: reason, sdkApiVersion: deviceInfo.sdkApiVersion,
      frontWidth: 0, frontHeight: 0, backWidth: 0, backHeight: 0,
      frontRotation: 0, backRotation: 0, separateRecordingSupported: false, frameRate: 30,
      mergedRecordingSupported: false, supportedQualities: [], mergedQualities: [], separateQualities: [], selectedQuality: 0
    };
  }

  private serialize<T>(operation: () => Promise<T>): Promise<T> {
    const result: Promise<T> = this.queue.then(operation);
    this.queue = result.then(() => {}, () => {});
    return result;
  }

  probe(context: common.Context, preferredQuality: number = 720): Promise<CapabilityResult> {
    return this.serialize(async (): Promise<CapabilityResult> => {
      if (this.channels.length > 0) {
        return this.capability;
      }
      return this.probeInternal(context, preferredQuality);
    });
  }

  private probeInternal(context: common.Context, preferredQuality: number): CapabilityResult {
    this.choices = [];
    this.manager = undefined;
    this.preferredQuality = Number.isFinite(preferredQuality) ? Math.max(720, Math.min(2160, preferredQuality)) : 720;
    if (deviceInfo.sdkApiVersion < 18) {
      this.capability = CameraService.unavailable('当前系统不支持前后双摄同开，请升级系统后重试');
      return this.capability;
    }
    if (!canIUse('SystemCapability.Multimedia.Camera.Core')) {
      this.capability = CameraService.unavailable('当前设备未提供相机能力');
      return this.capability;
    }
    try {
      const manager: camera.CameraManager = camera.getCameraManager(context);
      // API 18 calls are reached only after the version and system capability guards above.
      const front: camera.CameraDevice = manager.getCameraDevice(camera.CameraPosition.CAMERA_POSITION_FRONT,
        camera.CameraType.CAMERA_TYPE_DEFAULT);
      const back: camera.CameraDevice = manager.getCameraDevice(camera.CameraPosition.CAMERA_POSITION_BACK,
        camera.CameraType.CAMERA_TYPE_DEFAULT);
      if (!front || !back || front.cameraId === back.cameraId) {
        throw new Error('当前设备没有可用的前后摄像头组合');
      }
      const infos: camera.CameraConcurrentInfo[] = manager.getCameraConcurrentInfos([front, back]);
      let frontInfo: camera.CameraConcurrentInfo | undefined = undefined;
      let backInfo: camera.CameraConcurrentInfo | undefined = undefined;
      for (const info of infos) {
        if (info.device.cameraId === front.cameraId) {
          frontInfo = info;
        } else if (info.device.cameraId === back.cameraId) {
          backInfo = info;
        }
      }
      if (!frontInfo || !backInfo) {
        throw new Error('当前设备不支持可用的前后双摄并发预览');
      }
      const qualities: number[] = [];
      let frontChoice: CameraChoice | undefined = undefined;
      let backChoice: CameraChoice | undefined = undefined;
      let selectedQuality: number = 0;
      for (const quality of [720, 1080, 2160]) {
        const frontCandidate: CameraChoice | undefined = this.chooseCamera(frontInfo, quality);
        const backCandidate: CameraChoice | undefined = this.chooseCamera(backInfo, quality);
        if (!frontCandidate || !backCandidate) {
          continue;
        }
        if (!this.supportsQuality(frontCandidate.preview, quality) || !this.supportsQuality(backCandidate.preview, quality)) {
          continue;
        }
        qualities.push(quality);
        if (quality <= this.preferredQuality) {
          frontChoice = frontCandidate;
          backChoice = backCandidate;
          selectedQuality = quality;
        }
      }
      if (!frontChoice || !backChoice) {
        this.capability = CameraService.unavailable(qualities.length > 0 ?
          '当前设备没有所选画质的双摄预览，请切换可用画质' : '当前设备没有可用画质的双摄并发预览');
        this.capability.supportedQualities = qualities;
        this.capability.mergedQualities = qualities;
        return this.capability;
      }
      this.choices = [frontChoice, backChoice];
      this.manager = manager;
      const selectedFront: CameraChoice = frontChoice;
      const selectedBack: CameraChoice = backChoice;
      const separateQualities: number[] = [720, 1080, 2160].filter((quality: number): boolean =>
        this.chooseVideoPair(selectedFront.videos, selectedBack.videos, quality).length === 2);
      const videos: camera.VideoProfile[] = this.chooseVideoPair(frontChoice.videos, backChoice.videos,
        separateQualities.includes(this.preferredQuality) ? this.preferredQuality : selectedQuality);
      const fps: number = videos.length === 2 ? this.commonVideoFrameRate(videos[0], videos[1]) : 0;
      this.capability = {
        available: true, reason: '', sdkApiVersion: deviceInfo.sdkApiVersion,
        frontWidth: frontChoice.preview.size.width, frontHeight: frontChoice.preview.size.height,
        backWidth: backChoice.preview.size.width, backHeight: backChoice.preview.size.height,
        frontRotation: front.cameraOrientation, backRotation: back.cameraOrientation,
        separateRecordingSupported: separateQualities.includes(this.preferredQuality), frameRate: fps > 0 ? fps : 30,
        mergedRecordingSupported: qualities.includes(this.preferredQuality),
        supportedQualities: qualities, mergedQualities: qualities, separateQualities: separateQualities,
        selectedQuality: selectedQuality
      };
    } catch (error) {
      const err: BusinessError = error as BusinessError;
      console.error(`SplitLens probe: ${err.code ?? 0} ${err.message}`);
      this.capability = CameraService.unavailable(err.code ? this.errorMessage(err) : err.message);
    }
    return this.capability;
  }

  private shortEdge(profile: camera.Profile): number {
    return Math.min(profile.size.width, profile.size.height);
  }

  private supportsQuality(profile: camera.Profile, quality: number): boolean {
    return this.shortEdge(profile) >= quality && Math.max(profile.size.width, profile.size.height) >= quality * 16 / 9;
  }

  private usableProfile(profile: camera.Profile, quality: number = 2160): boolean {
    const width: number = profile.size.width;
    const height: number = profile.size.height;
    return width > 0 && height > 0 && Math.max(width, height) <= quality * 16 / 9 && this.shortEdge(profile) <= quality &&
      (profile.format === camera.CameraFormat.CAMERA_FORMAT_YUV_420_SP ||
        profile.format === camera.CameraFormat.CAMERA_FORMAT_RGBA_8888);
  }

  private profileScore(profile: camera.Profile, quality: number): number {
    const ratio: number = Math.max(profile.size.width, profile.size.height) /
      Math.min(profile.size.width, profile.size.height);
    return (quality - this.shortEdge(profile)) * 100000000 + Math.abs(ratio - 16 / 9) * 1000000 +
      Math.abs(profile.size.width * profile.size.height - quality * quality * 16 / 9);
  }

  private choosePreview(profiles: camera.Profile[], quality: number): camera.Profile | undefined {
    let selected: camera.Profile | undefined = undefined;
    for (const profile of profiles) {
      if (!this.usableProfile(profile, quality)) {
        continue;
      }
      if (!selected || this.profileScore(profile, quality) < this.profileScore(selected, quality)) {
        selected = profile;
      }
    }
    return selected;
  }

  private chooseCamera(info: camera.CameraConcurrentInfo, quality: number): CameraChoice | undefined {
    let selected: CameraChoice | undefined = undefined;
    for (let i: number = 0; i < Math.min(info.modes.length, info.outputCapabilities.length); i++) {
      const mode: camera.SceneMode = info.modes[i];
      if (mode !== camera.SceneMode.NORMAL_VIDEO && mode !== camera.SceneMode.NORMAL_PHOTO) {
        continue;
      }
      const output: camera.CameraOutputCapability = info.outputCapabilities[i];
      const preview: camera.Profile | undefined = this.choosePreview(output.previewProfiles, quality);
      if (!preview) {
        continue;
      }
      const choice: CameraChoice = new CameraChoice(info.device, preview, mode, info.type);
      if (mode === camera.SceneMode.NORMAL_VIDEO) {
        const selectedRatio: number = preview.size.width / preview.size.height;
        choice.videos = output.videoProfiles.filter((profile: camera.VideoProfile): boolean => {
          return this.usableProfile(profile) && profile.frameRateRange.min > 0 &&
            profile.frameRateRange.min <= 30 && profile.frameRateRange.max >= profile.frameRateRange.min &&
            Math.abs(profile.size.width / profile.size.height - selectedRatio) < 0.01;
        });
      }
      const score: number = this.profileScore(preview, quality);
      if (!selected || score < this.profileScore(selected.preview, quality) ||
        (score === this.profileScore(selected.preview, quality) && choice.videos.length > selected.videos.length)) {
        selected = choice;
      }
    }
    return selected;
  }

  private commonVideoFrameRate(front?: camera.VideoProfile, back?: camera.VideoProfile): number {
    if (!front || !back) {
      return 0;
    }
    const min: number = Math.max(front.frameRateRange.min, back.frameRateRange.min);
    const max: number = Math.min(front.frameRateRange.max, back.frameRateRange.max, 30);
    return max >= min ? Math.floor(max) : 0;
  }

  private recordingProfiles(shortEdge: number): camera.VideoProfile[] {
    if (this.channels.length !== 2) {
      return [];
    }
    return this.chooseVideoPair(this.channels[0].choice.videos, this.channels[1].choice.videos, shortEdge);
  }

  private chooseVideoPair(frontProfiles: camera.VideoProfile[], backProfiles: camera.VideoProfile[],
    shortEdge: number): camera.VideoProfile[] {
    let selected: camera.VideoProfile[] = [];
    let bestPixels: number = 0;
    for (const front of frontProfiles) {
      if (!this.usableProfile(front, shortEdge) || !this.supportsQuality(front, shortEdge)) {
        continue;
      }
      for (const back of backProfiles) {
        if (!this.usableProfile(back, shortEdge) || !this.supportsQuality(back, shortEdge) ||
          this.commonVideoFrameRate(front, back) <= 0) {
          continue;
        }
        const pixels: number = front.size.width * front.size.height + back.size.width * back.size.height;
        if (pixels > bestPixels) {
          selected = [front, back];
          bestPixels = pixels;
        }
      }
    }
    return selected;
  }

  open(context: common.Context, frontSurface: string, backSurface: string, preferredQuality?: number): Promise<void> {
    return this.serialize(async (): Promise<void> => {
      await this.releaseInternal();
      const capability: CapabilityResult = this.probeInternal(context, preferredQuality ?? this.preferredQuality);
      if (!capability.available || !this.manager) {
        throw new Error(capability.reason);
      }
      if (!frontSurface || !backSurface || frontSurface === backSurface) {
        throw new Error('相机预览窗口尚未就绪');
      }
      this.failure = '';
      const surfaces: string[] = [frontSurface, backSurface];
      try {
        for (let i: number = 0; i < this.choices.length; i++) {
          const channel: CameraChannel = new CameraChannel(this.choices[i]);
          this.channels.push(channel);
          await this.openChannel(channel, surfaces[i]);
        }
        this.requireHealthy();
      } catch (error) {
        await this.releaseInternal();
        const err: BusinessError = error as BusinessError;
        console.error(`SplitLens open: ${err.code ?? 0} ${err.message}`);
        throw new Error(err.code ? this.errorMessage(err) : err.message);
      }
    });
  }

  private async openChannel(channel: CameraChannel, surfaceId: string): Promise<void> {
    const manager: camera.CameraManager | undefined = this.manager;
    if (!manager || deviceInfo.sdkApiVersion < 18) {
      throw new Error('当前系统不支持前后双摄同开');
    }
    const generation: number = this.generation;
    const onError: (error: BusinessError) => void = (error: BusinessError): void => {
      this.reportError(error, generation);
    };
    channel.input = manager.createCameraInput(channel.choice.device);
    channel.input.on('error', channel.choice.device, onError);
    await channel.input.open(channel.choice.concurrentType);
    channel.preview = manager.createPreviewOutput(channel.choice.preview, surfaceId);
    channel.preview.on('error', onError);
    if (channel.choice.mode === camera.SceneMode.NORMAL_VIDEO) {
      channel.session = manager.createSession<camera.VideoSession>(camera.SceneMode.NORMAL_VIDEO);
    } else {
      channel.session = manager.createSession<camera.PhotoSession>(camera.SceneMode.NORMAL_PHOTO);
    }
    channel.session.on('error', onError);
    channel.session.beginConfig();
    if (!channel.session.canAddInput(channel.input)) {
      throw new Error('当前设备无法建立双摄输入');
    }
    channel.session.addInput(channel.input);
    if (!channel.session.canAddOutput(channel.preview)) {
      throw new Error('当前设备无法同时输出两路预览');
    }
    channel.session.addOutput(channel.preview);
    await channel.session.commitConfig();
    // NativeImage V2 includes the producer transform. Lock the producer to raw
    // sensor orientation so the compositor's sensor rotation is applied exactly once.
    channel.preview.setPreviewRotation(camera.ImageRotation.ROTATION_0, true);
    console.info(`SplitLens input ${channel.choice.device.cameraId}: orientation=${channel.choice.device.cameraOrientation}, ` +
      `type=${channel.choice.device.cameraType}, preview=${channel.choice.preview.size.width}x${channel.choice.preview.size.height}`);
    await channel.session.start();
    channel.started = true;
  }

  prepareRecording(context: common.Context, options: RecordingOptions): Promise<RecordingSession> {
    return this.serialize(async (): Promise<RecordingSession> => {
      this.requireHealthy();
      if (this.channels.length !== 2 || this.recording) {
        throw new Error(this.recording ? '请先结束当前录像' : '双摄预览尚未就绪');
      }
      if (!canIUse('SystemCapability.Multimedia.Media.AVRecorder')) {
        throw new Error('当前设备不支持视频录制');
      }
      if (options.mode === 'separate' && this.capability.separateQualities.length === 0) {
        throw new Error('当前设备不支持双路分轨录像，可尝试合并保存');
      }
      let frameRate: number = options.mode === 'separate' ? this.capability.frameRate :
        Math.max(1, Math.min(30, Math.floor(options.frameRate)));
      const width: number = Math.floor(options.width / 2) * 2;
      const height: number = Math.floor(options.height / 2) * 2;
      if (!Number.isFinite(width) || !Number.isFinite(height) || !Number.isFinite(frameRate) ||
        width < 2 || height < 2 || width > 3840 || height > 3840 || width * height > 3840 * 2160) {
        throw new Error('当前录制尺寸不可用，请选择设备支持的画质');
      }
      const outputQuality: number = Math.min(width, height);
      const selectedQualities: number[] = options.mode === 'merged' ?
        this.capability.mergedQualities : this.capability.separateQualities;
      if (!selectedQualities.includes(outputQuality) || (options.mode === 'merged' &&
        (this.capability.selectedQuality < outputQuality ||
          this.channels.some((channel: CameraChannel): boolean => !this.supportsQuality(channel.choice.preview, outputQuality))))) {
        throw new Error('当前双摄输入不支持此输出画质，请重新选择设备支持的画质');
      }
      const stamp: string = `${Date.now()}_${this.sequence++}`;
      const audioNote: string = !options.audioEnabled ? '未启用麦克风，视频无声' :
        (options.mode === 'separate' ? '声音保存在前置视频中，后置视频为无声素材' : '');
      const recording: RecordingSession = {
        mode: options.mode, recordSurfaceId: '', width: width, height: height,
        frameRate: frameRate, paths: [], audioNote: audioNote
      };
      const videoProfiles: camera.VideoProfile[] = options.mode === 'separate' ?
        this.recordingProfiles(Math.min(width, height)) : [];
      if (options.mode === 'separate') {
        if (videoProfiles.length !== 2) {
          throw new Error('当前设备不支持所选画质的分轨录像，可尝试切换画质或合并保存');
        }
        frameRate = this.commonVideoFrameRate(videoProfiles[0], videoProfiles[1]);
        recording.frameRate = frameRate;
        const rotation: number = this.channels[0].choice.device.cameraOrientation;
        const sideways: boolean = rotation === 90 || rotation === 270;
        recording.width = sideways ? videoProfiles[0].size.height : videoProfiles[0].size.width;
        recording.height = sideways ? videoProfiles[0].size.width : videoProfiles[0].size.height;
      }
      this.recording = recording;
      this.recordingFailure = '';
      try {
        if (options.mode === 'merged') {
          const recorder: RecorderChannel = await this.createRecorder(
            `${context.filesDir}/splitlens_${stamp}_merged.mp4`, width, height, frameRate, options.audioEnabled, 0);
          recording.recordSurfaceId = recorder.surfaceId;
        } else {
          for (let i: number = 0; i < this.channels.length; i++) {
            const channel: CameraChannel = this.channels[i];
            const profile: camera.VideoProfile | undefined = videoProfiles[i];
            if (!profile) {
              throw new Error('当前设备没有可用的双路录像规格');
            }
            const recorder: RecorderChannel = await this.createRecorder(
              `${context.filesDir}/splitlens_${stamp}_${i === 0 ? 'front' : 'back'}.mp4`,
              profile.size.width, profile.size.height, frameRate, options.audioEnabled && i === 0,
              channel.choice.device.cameraOrientation);
            await this.attachVideoOutput(recorder, channel, profile);
          }
        }
        this.requireHealthy();
        recording.paths = this.recorders.map((recorder: RecorderChannel): string => recorder.path);
        return recording;
      } catch (error) {
        // Only separate recording mutates camera sessions. Merged recorder setup
        // failures must not destroy healthy camera inputs.
        if (options.mode === 'separate') { await this.releaseInternal(); }
        else { await this.cleanupRecorders(true); }
        const err: BusinessError = error as BusinessError;
        console.error(`SplitLens prepare: ${err.code ?? 0} ${err.message}`);
        throw new Error(err.code ? '当前设备无法使用此录像规格，请重新打开相机后重试' : err.message);
      }
    });
  }

  private async createRecorder(path: string, width: number, height: number, frameRate: number,
    audioEnabled: boolean, rotation: number): Promise<RecorderChannel> {
    const channel: RecorderChannel = new RecorderChannel(path);
    this.recorders.push(channel);
    channel.file = await fileIo.open(path, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
    channel.recorder = await media.createAVRecorder();
    const generation: number = this.generation;
    channel.recorder.on('error', (error: BusinessError): void => this.reportRecordingError(error, generation, channel));
    const profile: media.AVRecorderProfile = {
      fileFormat: media.ContainerFormatType.CFT_MPEG_4,
      videoCodec: media.CodecMimeType.VIDEO_AVC,
      videoFrameWidth: width, videoFrameHeight: height, videoFrameRate: frameRate,
      videoBitrate: Math.max(2000000, Math.min(40000000, Math.floor(width * height * frameRate * 0.15)))
    };
    const config: media.AVRecorderConfig = {
      // Raw Surface buffers; SURFACE_ES is reserved for already encoded elementary streams.
      videoSourceType: media.VideoSourceType.VIDEO_SOURCE_TYPE_SURFACE_YUV,
      profile: profile, url: `fd://${channel.file.fd}`, rotation: rotation
    };
    if (audioEnabled) {
      config.audioSourceType = media.AudioSourceType.AUDIO_SOURCE_TYPE_MIC;
      profile.audioCodec = media.CodecMimeType.AUDIO_AAC;
      profile.audioBitrate = 128000;
      profile.audioChannels = 1;
      profile.audioSampleRate = 48000;
    }
    await channel.recorder.prepare(config);
    channel.surfaceId = await channel.recorder.getInputSurface();
    return channel;
  }

  private async attachVideoOutput(recorder: RecorderChannel, channel: CameraChannel,
    profile: camera.VideoProfile): Promise<void> {
    const session: camera.VideoSession | camera.PhotoSession | undefined = channel.session;
    if (!session || !this.manager) {
      throw new Error('相机预览已中断');
    }
    recorder.cameraChannel = channel;
    recorder.output = this.manager.createVideoOutput(profile, recorder.surfaceId);
    const generation: number = this.generation;
    recorder.output.on('error', (error: BusinessError): void => this.reportRecordingError(error, generation, recorder));
    await session.stop();
    channel.started = false;
    session.beginConfig();
    if (!session.canAddOutput(recorder.output)) {
      throw new Error('当前设备无法在双摄预览时分轨录像');
    }
    session.addOutput(recorder.output);
    recorder.outputAdded = true;
    await session.commitConfig();
    await session.start();
    channel.started = true;
  }

  startRecording(): Promise<void> {
    return this.serialize(async (): Promise<void> => {
      this.requireHealthy();
      if (!this.recording || this.recorders.length === 0 || this.recorders.some(
        (recorder: RecorderChannel): boolean => recorder.started)) {
        throw new Error('录像未准备就绪');
      }
      try {
        // CameraKit's public recording lifecycle starts VideoOutput before AVRecorder.
        // Merged output is attached by the caller after the recorder starts.
        for (const channel of this.recorders) {
          if (channel.output) {
            await channel.output.start();
            channel.outputStarted = true;
          }
        }
        for (const channel of this.recorders) {
          if (!channel.recorder) {
            throw new Error('录像组件已释放');
          }
          await channel.recorder.start();
          channel.started = true;
        }
        this.requireHealthy();
        if (this.recordingFailure) { throw new Error(this.recordingFailure); }
      } catch (error) {
        await this.releaseInternal();
        const err: BusinessError = error as BusinessError;
        console.error(`SplitLens start: ${err.code ?? 0} ${err.message}`);
        throw new Error('录像未能启动，请重新打开相机后重试');
      }
    });
  }

  /** Caller MUST await native.clearRecordingSurface() before stopping merged recording. */
  stopRecording(): Promise<RecordedFiles> {
    return this.serialize(async (): Promise<RecordedFiles> => {
      const recording: RecordingSession | undefined = this.recording;
      if (!recording) {
        throw new Error('当前没有录像');
      }
      let stopError: string = this.failure || this.recordingFailure;
      for (const channel of this.recorders) {
        // Stop the recorder while its camera stream is still supplying frames.
        if (channel.started && channel.recorder) {
          try {
            await channel.recorder.stop();
          } catch (error) {
            stopError = '本次录像保存失败，请重试';
          }
          channel.started = false;
        } else {
          stopError = '录像尚未开始';
        }
        channel.acceptingErrors = false;
        if (channel.outputStarted && channel.output) {
          try { await channel.output.stop(); }
          catch (error) { console.warn(`SplitLens output stop after finalization: ${JSON.stringify(error)}`); }
          channel.outputStarted = false;
        }
      }
      if (this.failure || this.recordingFailure) {
        stopError = this.failure || this.recordingFailure;
      }
      if (stopError) {
        await this.releaseInternal();
        throw new Error(stopError);
      }
      const paths: string[] = this.recorders.map((channel: RecorderChannel): string => channel.path);
      await this.cleanupRecorders(false);
      let files: RecordedMediaInfo[] = [];
      try {
        files = await validateRecordedFiles(paths);
      } catch (error) {
        for (const path of paths) {
          await this.deleteFile(path);
        }
        throw new Error('没有收到有效视频数据，本次录像未保存');
      }
      return { mode: recording.mode, paths: paths, audioNote: recording.audioNote,
        width: files[0].width, height: files[0].height,
        durationMs: Math.max(...files.map((file: RecordedMediaInfo): number => file.durationMs)), files: files };
    });
  }

  getZoomRange(): number[] {
    const session: camera.VideoSession | camera.PhotoSession | undefined = this.channels[1]?.session;
    if (!session || this.failure) {
      return [1, 1];
    }
    try {
      const range: number[] = session.getZoomRatioRange();
      return range.length >= 2 ? [range[0], range[range.length - 1]] : [1, 1];
    } catch (error) {
      return [1, 1];
    }
  }

  setZoom(ratio: number): number {
    const session: camera.VideoSession | camera.PhotoSession | undefined = this.channels[1]?.session;
    if (!session || !Number.isFinite(ratio) || this.failure) {
      return 1;
    }
    const range: number[] = this.getZoomRange();
    const actual: number = Math.max(range[0], Math.min(range[1], ratio));
    try {
      session.setZoomRatio(actual);
      return actual;
    } catch (error) {
      try {
        return session.getZoomRatio();
      } catch (readError) {
        return 1;
      }
    }
  }

  /** Caller detaches native recording Surface first. In-flight operations finish before teardown. */
  release(): Promise<void> {
    return this.serialize(async (): Promise<void> => this.releaseInternal());
  }

  private async cleanupRecorders(discard: boolean): Promise<void> {
    for (const channel of this.recorders) {
      channel.acceptingErrors = false;
      if (channel.outputStarted && channel.output) {
        try { await channel.output.stop(); } catch (error) { /* Continue teardown of the other route. */ }
      }
      const cameraChannel: CameraChannel | undefined = channel.cameraChannel;
      if (channel.outputAdded && channel.output && cameraChannel?.session) {
        try {
          if (cameraChannel.started) {
            await cameraChannel.session.stop();
            cameraChannel.started = false;
          }
          cameraChannel.session.beginConfig();
          cameraChannel.session.removeOutput(channel.output);
          await cameraChannel.session.commitConfig();
          if (!discard) {
            await cameraChannel.session.start();
            cameraChannel.started = true;
          }
        } catch (error) {
          if (!discard) {
            console.error(`SplitLens preview restore: ${JSON.stringify(error)}`);
            this.failure = '相机预览已中断，请重新打开相机';
          }
        }
      }
      if (channel.output) {
        try { channel.output.off('error'); } catch (error) { /* Output may already be invalidated. */ }
        try { await channel.output.release(); } catch (error) { /* Continue releasing remaining resources. */ }
      }
      if (channel.recorder) {
        try { channel.recorder.off('error'); } catch (error) { /* Recorder may already be invalidated. */ }
        try { await channel.recorder.release(); } catch (error) { /* File descriptor is closed below. */ }
      }
      if (channel.file) {
        try { await fileIo.close(channel.file); } catch (error) { /* Recorder release was attempted first. */ }
      }
      if (discard) {
        await this.deleteFile(channel.path);
      }
    }
    this.recorders = [];
    this.recording = undefined;
    this.recordingFailure = '';
  }

  private async releaseInternal(): Promise<void> {
    this.generation++;
    await this.cleanupRecorders(true);
    for (let i: number = this.channels.length - 1; i >= 0; i--) {
      const channel: CameraChannel = this.channels[i];
      if (channel.session) {
        try { channel.session.off('error'); } catch (error) { /* Release all channels despite one failure. */ }
        if (channel.started) {
          try { await channel.session.stop(); } catch (error) { /* Continue release after interruption. */ }
        }
        try { await channel.session.release(); } catch (error) { /* Input still needs to be closed. */ }
      }
      if (channel.preview) {
        try { channel.preview.off('error'); } catch (error) { /* Callback may already be removed. */ }
        try { await channel.preview.release(); } catch (error) { /* Close input even after output failure. */ }
      }
      if (channel.input) {
        try { channel.input.off('error', channel.choice.device); } catch (error) { /* Teardown is best effort. */ }
        try { await channel.input.close(); } catch (error) { /* The camera service may already have closed it. */ }
      }
    }
    this.channels = [];
    this.choices = [];
    this.manager = undefined;
    this.failure = '';
  }

  private async deleteFile(path: string): Promise<void> {
    try { await fileIo.unlink(path); } catch (error) { /* A failed recorder may not have created a file. */ }
  }

  private requireHealthy(): void {
    if (this.failure) {
      throw new Error(this.failure);
    }
  }

  private errorMessage(error: BusinessError): string {
    if (error.code === 201 || error.code === 202) {
      return '请允许使用相机后重试';
    }
    if (error.code === 7400107) {
      return '相机正被其他应用使用，请关闭后重试';
    }
    if (error.code === 7400108) {
      return '相机已被系统禁用，请检查隐私设置';
    }
    return '当前设备的双摄功能不可用，请稍后重试';
  }

  private reportError(error: BusinessError, generation: number): void {
    if (generation !== this.generation || this.failure || !error || error.code === 0) {
      return;
    }
    console.error(`SplitLens camera/recorder: ${error.code} ${error.message}`);
    this.failure = this.errorMessage(error);
    // The caller clears the EGL output before release, preventing writes into a destroyed Surface.
    this.onError?.(this.failure);
  }

  private reportRecordingError(error: BusinessError, generation: number, channel: RecorderChannel): void {
    if (generation !== this.generation || !channel.acceptingErrors || !error || error.code === 0 || this.recordingFailure) {
      return;
    }
    console.error(`SplitLens recorder: ${error.code} ${error.message}`);
    this.recordingFailure = `录像组件出错（${error.code}），请重试或降低画质`;
    this.onRecordingError?.(this.recordingFailure);
  }
}
