import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import compositor from 'libsplitlens.so';
import { CameraService, CapabilityResult } from '../services/CameraService';
import { CameraSettings, normalizeSettings, outputSize, PresetRecord } from '../model/Models';
import { Repository } from '../model/Repository';

@ObservedV2
export class PresetViewModel {
  @Trace id: string = '';
  @Trace name: string = '';
  constructor(id: string, name: string) { this.id = id; this.name = name; }
}

@ObservedV2
export class CameraViewModel {
  @Trace state: string = 'idle';
  @Trace reason: string = '正在检测相机';
  @Trace message: string = '';
  @Trace layout: number = 0;
  @Trace ratio: number = 0.5;
  @Trace aspect: string = '9:16';
  @Trace saveMode: string = 'merged';
  @Trace photoMode: boolean = true;
  @Trace swapped: boolean = false;
  @Trace mirror: boolean = true;
  @Trace audio: boolean = true;
  @Trace border: number = 2;
  @Trace borderColor: string = '#FFFFFF';
  @Trace pipX: number = 0.60;
  @Trace pipY: number = 0.07;
  @Trace pipSize: number = 0.32;
  @Trace quality: number = 720;
  @Trace zoom: number = 1;
  @Trace zoomLevels: number[] = [1];
  @Trace elapsed: number = 0;
  @Trace presets: PresetViewModel[] = [];
  @Trace lastThumbnail: string = '';
  @Trace photoNoticeAccepted: boolean = false;
  @Trace canHD: boolean = false;
  @Trace canSeparate: boolean = false;
  @Trace permissionDenied: boolean = false;
  readonly repository: Repository = new Repository();
  private service: CameraService = new CameraService();
  private context?: common.UIAbilityContext;
  private surfaceId: string = '';
  private ready: boolean = false;
  private nativeReady: boolean = false;
  private operation: boolean = false;
  private desiredActive: boolean = true;
  private timer: number = -1;
  private startedAt: number = 0;
  private capability?: CapabilityResult;
  private savedPresets: PresetRecord[] = [];
  private settingsTimer: number = -1;

  @Computed get recording(): boolean { return this.state === 'recording'; }
  @Computed get busy(): boolean { return this.state === 'starting' || this.state === 'saving'; }
  @Computed get available(): boolean { return this.state === 'ready' || this.state === 'recording'; }
  @Computed get aspectRatio(): number {
    const parts = this.aspect.split(':'); return Number(parts[0]) / Number(parts[1]);
  }
  @Computed get layoutName(): string { return ['上下分屏', '左右分屏', '画中画', '圆形画中画', '左上对角', '右上对角'][this.layout]; }
  @Computed get recordingTime(): string {
    return Math.floor(this.elapsed / 60).toString().padStart(2, '0') + ':' + (this.elapsed % 60).toString().padStart(2, '0');
  }

  async initialize(context: common.UIAbilityContext): Promise<void> {
    if (this.ready) { await this.activate(); return; }
    this.context = context;
    try {
      await this.repository.initialize(context);
      this.applySettings(await this.repository.loadSettings());
      this.savedPresets = await this.repository.loadPresets();
      this.updatePresetList();
      const works = await this.repository.loadWorks();
      this.lastThumbnail = works.length > 0 ? works[0].thumbnail : '';
      this.ready = true;
      this.service.onError = (message: string): void => { this.handleServiceError(message); };
      await this.activate();
    } catch (error) { this.fail('初始化失败，请重新打开应用', error); }
  }

  async attachSurface(id: string): Promise<void> {
    this.surfaceId = id;
    await this.activate();
  }

  private async permission(permission: Permissions): Promise<boolean> {
    if (!this.context) { return false; }
    const result = await abilityAccessCtrl.createAtManager().requestPermissionsFromUser(this.context, [permission]);
    return result.authResults.length > 0 && result.authResults[0] === 0;
  }

  async activate(): Promise<void> {
    if (!this.ready || !this.context || !this.surfaceId || this.operation || !this.desiredActive || this.nativeReady) { return; }
    this.operation = true;
    this.state = 'starting';
    this.reason = '正在检测前后双摄';
    try {
      this.capability = await this.service.probe(this.context);
      this.canSeparate = this.capability.separateRecordingSupported;
      this.canHD = Math.min(this.capability.frontWidth, this.capability.frontHeight,
        this.capability.backWidth, this.capability.backHeight) >= 1080;
      if (!this.capability.available) {
        this.state = 'unavailable'; this.reason = this.capability.reason; return;
      }
      if (!await this.permission('ohos.permission.CAMERA')) {
        this.permissionDenied = true; this.state = 'unavailable';
        this.reason = '未获得相机权限'; return;
      }
      this.permissionDenied = false;
      if (!this.desiredActive) { this.state = 'idle'; return; }
      if (!this.canHD) { this.quality = 720; }
      const size = outputSize(this.toSettings());
      const surfaces = await compositor.initialize(this.surfaceId, size[0], size[1]);
      this.nativeReady = true;
      compositor.setInputSize(this.capability.frontWidth, this.capability.frontHeight,
        this.capability.backWidth, this.capability.backHeight);
      compositor.setSourceTransform(this.capability.frontRotation, this.capability.backRotation);
      this.updateLayout();
      await this.service.open(this.context, surfaces.frontSurfaceId, surfaces.backSurfaceId);
      const zoomRange = this.service.getZoomRange();
      this.zoomLevels = [0.5, 1, 2, 3].filter((level: number) => level >= zoomRange[0] && level <= zoomRange[1]);
      if (this.zoomLevels.length === 0) { this.zoomLevels = [1]; }
      this.zoom = this.service.setZoom(Math.max(zoomRange[0], Math.min(zoomRange[1], 1)));
      this.state = 'ready'; this.reason = '';
      if (!this.desiredActive) { await this.closeResources(); this.state = 'idle'; }
    } catch (error) {
      await this.closeResources(); this.fail('相机暂时不可用，请关闭其他相机应用后重试', error);
    } finally { await this.finishOperation(); }
  }

  async retry(): Promise<void> {
    this.desiredActive = true;
    this.message = '';
    await this.closeResources();
    await this.activate();
  }

  async openPermissionSettings(): Promise<void> {
    if (!this.context) { return; }
    try {
      await abilityAccessCtrl.createAtManager().requestPermissionOnSetting(this.context, ['ohos.permission.CAMERA']);
      await this.retry();
    } catch (_) { this.message = '请在系统设置 → 应用 → 双景相机中允许相机权限'; }
  }

  private handleServiceError(message: string): void {
    this.reason = message;
    this.message = message;
    void this.suspend();
  }

  async shutter(): Promise<void> {
    if (this.operation || this.busy) { return; }
    if (this.recording) { await this.stopRecording(); return; }
    if (!this.available) { this.message = this.reason || '当前设备暂不支持拍摄'; return; }
    if (this.photoMode) { await this.takePhoto(); } else { await this.startRecording(); }
  }

  private async takePhoto(): Promise<void> {
    if (!this.photoNoticeAccepted) { this.message = '照片从前后预览画面取帧，画质受预览分辨率限制'; this.photoNoticeAccepted = true; }
    this.operation = true; this.state = 'saving';
    const paths: string[] = [];
    try {
      await this.assertRealFrames();
      const pair = this.saveMode === 'separate' ? await compositor.snapshotPair() : undefined;
      const snapshot = pair ? pair.front : await compositor.snapshot(0);
      paths.push(await this.repository.writePhoto(snapshot.data, snapshot.width, snapshot.height));
      if (pair) {
        paths.push(await this.repository.writePhoto(pair.back.data, pair.back.width, pair.back.height));
      }
      const work = await this.repository.addWork('photo', this.saveMode, paths, snapshot.width, snapshot.height, 0,
        '双路预览画面取帧');
      this.lastThumbnail = work.thumbnail; this.message = '已保存到作品';
    } catch (error) {
      for (const path of paths) { await this.repository.removeFile(path); }
      this.message = '照片保存失败：' + this.errorText(error);
    } finally { this.state = this.nativeReady ? 'ready' : 'unavailable'; await this.finishOperation(); }
  }

  private async startRecording(): Promise<void> {
    if (!this.context) { return; }
    if (this.saveMode === 'separate' && !this.canSeparate) { this.message = '当前设备不支持双路分轨录像'; return; }
    this.operation = true; this.state = 'starting';
    try {
      await this.assertRealFrames();
      let audioEnabled = false;
      if (this.audio) {
        audioEnabled = await this.permission('ohos.permission.MICROPHONE');
        if (!audioEnabled) { this.message = '未获得麦克风权限，本次录制为静音'; }
      }
      if (!this.desiredActive) { this.state = 'ready'; return; }
      const size = outputSize(this.toSettings());
      const session = await this.service.prepareRecording(this.context, {
        mode: this.saveMode === 'separate' ? 'separate' : 'merged', width: size[0], height: size[1],
        frameRate: Math.min(30, this.capability?.frameRate ?? 30), audioEnabled: audioEnabled
      });
      await this.service.startRecording();
      if (session.mode === 'merged') {
        await compositor.setRecordingSurface(session.recordSurfaceId, session.width, session.height);
      }
      if (session.audioNote) { this.message = session.audioNote; }
      this.startedAt = Date.now(); this.elapsed = 0; this.state = 'recording';
      this.timer = setInterval(() => { this.elapsed = Math.floor((Date.now() - this.startedAt) / 1000); }, 500);
    } catch (error) {
      try { await compositor.clearRecordingSurface(); } catch (_) {}
      try { await this.service.stopRecording(); } catch (_) {}
      await this.closeResources();
      this.state = 'unavailable'; this.reason = '录像未能启动，请重新检测相机';
      this.message = '无法开始录像：' + this.errorText(error);
    } finally { await this.finishOperation(); }
  }

  async stopRecording(): Promise<void> {
    if (this.operation || !this.recording) { return; }
    this.operation = true; this.state = 'saving';
    clearInterval(this.timer); this.timer = -1;
    try {
      if (this.saveMode === 'merged') { await compositor.clearRecordingSurface(); }
      const result = await this.service.stopRecording();
      const status = await compositor.getStatus();
      if (result.mode === 'merged' && status.recordedFrames < 1) {
        for (const path of result.paths) { await this.repository.removeFile(path); }
        throw new Error('录制没有收到有效画面');
      }
      const work = await this.repository.addWork('video', result.mode, result.paths, result.width, result.height, result.durationMs / 1000, result.audioNote);
      this.lastThumbnail = work.thumbnail; this.message = '录像已保存到作品';
    } catch (error) {
      this.message = '录像保存失败：' + this.errorText(error);
      await this.closeResources(); this.reason = '录制已中断，请重新检测相机';
    }
    finally { this.state = this.nativeReady ? 'ready' : 'unavailable'; await this.finishOperation(); }
  }

  async suspend(): Promise<void> {
    this.desiredActive = false;
    while (this.operation) { await new Promise<void>((resolve) => { setTimeout(resolve, 30); }); }
    if (this.recording) { await this.stopRecording(); }
    await this.closeResources();
    this.state = 'idle';
  }

  private async finishOperation(): Promise<void> {
    this.operation = false;
    if (!this.desiredActive && !this.recording) { await this.closeResources(); this.state = 'idle'; }
  }

  private async assertRealFrames(): Promise<void> {
    const status = await compositor.getStatus();
    if (status.testFrames || status.frontFrames < 1 || status.backFrames < 1 || status.frontAgeMs > 1500 || status.backAgeMs > 1500) {
      throw new Error('前后画面尚未准备好，请稍后重试');
    }
  }

  async resume(): Promise<void> { this.desiredActive = true; await this.activate(); }

  private async closeResources(): Promise<void> {
    clearInterval(this.timer); this.timer = -1;
    try { await compositor.clearRecordingSurface(); } catch (_) {}
    try { await this.service.release(); } catch (_) {}
    if (this.nativeReady) {
      try { await compositor.release(); } catch (_) {}
      this.nativeReady = false;
    }
  }

  setLayout(mode: number): void { this.layout = mode; this.updateLayout(); this.persistSoon(); }
  setRatio(value: number): void { this.ratio = Math.max(0.2, Math.min(0.8, value)); this.updateLayout(); this.persistSoon(); }
  swap(): void { this.swapped = !this.swapped; this.updateLayout(); }
  movePip(x: number, y: number): void {
    this.pipX = Math.max(0, Math.min(1 - this.pipSize, x));
    this.pipY = Math.max(0, Math.min(0.78, y));
    this.updateLayout(); this.persistSoon();
  }
  changeBorder(value: number): void { this.border = value; this.updateLayout(); this.persistSoon(); }
  changeColor(value: string): void { this.borderColor = value; this.updateLayout(); this.persistSoon(); }
  changeMirror(value: boolean): void { this.mirror = value; this.updateLayout(); this.persistSoon(); }
  changeAudio(value: boolean): void { this.audio = value; this.persistSoon(); }
  changePipSize(value: number): void { this.pipSize = value; this.updateLayout(); this.persistSoon(); }
  changeSaveMode(value: string): void {
    if (this.recording || this.busy) { return; }
    this.saveMode = value; this.persistSoon();
  }
  async changeAspect(value: string): Promise<void> {
    if (this.recording || this.busy) { return; }
    this.aspect = value; await this.resize(); this.persistSoon();
  }
  async changeQuality(value: number): Promise<void> {
    if (this.recording || this.busy) { return; }
    if (value === 1080 && !this.canHD) { this.message = '当前双摄组合不支持此画质'; return; }
    this.quality = value; await this.resize(); this.persistSoon();
  }
  setZoom(value: number): void {
    if (!this.available) { return; }
    try { this.zoom = this.service.setZoom(value); } catch (_) { this.message = '当前相机不支持该焦段'; }
  }
  private async resize(): Promise<void> {
    if (!this.nativeReady) { return; }
    const size = outputSize(this.toSettings());
    try { await compositor.resize(size[0], size[1]); } catch (error) { this.message = this.errorText(error); }
  }
  private updateLayout(): void {
    if (!this.nativeReady) { return; }
    compositor.setLayout(this.layout, this.ratio, this.swapped, this.pipX, this.pipY, this.pipSize,
      this.border, 0xFF000000 + parseInt(this.borderColor.substring(1), 16), this.mirror);
  }
  private toSettings(): CameraSettings {
    const settings = new CameraSettings();
    settings.layout = this.layout; settings.ratio = this.ratio; settings.aspect = this.aspect;
    settings.saveMode = this.saveMode; settings.border = this.border; settings.borderColor = this.borderColor;
    settings.mirror = this.mirror; settings.audio = this.audio; settings.pipX = this.pipX;
    settings.pipY = this.pipY; settings.pipSize = this.pipSize; settings.quality = this.quality;
    return settings;
  }
  private applySettings(value: CameraSettings): void {
    const settings = normalizeSettings(value);
    this.layout = settings.layout; this.ratio = settings.ratio; this.aspect = settings.aspect;
    this.saveMode = settings.saveMode; this.border = settings.border; this.borderColor = settings.borderColor;
    this.mirror = settings.mirror; this.audio = settings.audio; this.pipX = settings.pipX;
    this.pipY = settings.pipY; this.pipSize = settings.pipSize; this.quality = settings.quality;
  }
  private persistSoon(): void {
    clearTimeout(this.settingsTimer);
    this.settingsTimer = setTimeout(() => {
      void this.repository.saveSettings(this.toSettings()).catch(() => { this.message = '设置保存失败'; });
    }, 250);
  }
  async savePreset(name: string): Promise<void> {
    const record = new PresetRecord();
    record.id = Date.now().toString(); record.name = name.trim() || '我的构图 ' + (this.savedPresets.length + 1).toString();
    record.settings = this.toSettings();
    const next = [record, ...this.savedPresets].slice(0, 20);
    try { await this.repository.savePresets(next); this.savedPresets = next; this.updatePresetList(); this.message = '预设已保存'; }
    catch (_) { this.message = '预设保存失败'; }
  }
  async usePreset(id: string): Promise<void> {
    if (this.recording || this.busy) { return; }
    const record = this.savedPresets.find((item: PresetRecord) => item.id === id);
    if (!record) { return; }
    this.applySettings(record.settings);
    if (!this.canHD) { this.quality = 720; }
    this.updateLayout(); await this.resize(); this.persistSoon(); this.message = '已应用预设';
  }
  async deletePreset(id: string): Promise<void> {
    const next = this.savedPresets.filter((item: PresetRecord) => item.id !== id);
    try { await this.repository.savePresets(next); this.savedPresets = next; this.updatePresetList(); }
    catch (_) { this.message = '预设删除失败'; }
  }
  private updatePresetList(): void {
    this.presets = this.savedPresets.map((item: PresetRecord) => new PresetViewModel(item.id, item.name));
  }
  private errorText(error: Object): string { return error instanceof Error ? error.message : '请重试'; }
  private fail(message: string, error: Object): void {
    hilog.error(0x0000, 'SplitLens', '%{public}s: %{public}s', message, JSON.stringify(error));
    this.state = 'unavailable'; this.reason = message; this.message = message;
  }
}

export const cameraViewModel: CameraViewModel = new CameraViewModel();
