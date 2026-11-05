import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import compositor from 'libsplitlens.so';
import { CameraService, CapabilityResult } from '../services/CameraService';
import { CameraSettings, normalizeSettings, nextPresetName, outputSize, pipBounds, PresetRecord, WorkRecord } from '../model/Models';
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
  @Trace menu: string = '';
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
  @Trace supportedQualities: number[] = [];
  @Trace separateQualities: number[] = [];
  @Trace canSeparate: boolean = false;
  @Trace permissionDenied: boolean = false;
  readonly repository: Repository = new Repository();
  private service: CameraService = new CameraService();
  private context?: common.UIAbilityContext;
  private surfaceId: string = '';
  private ready: boolean = false;
  private closing?: Promise<void>;
  private nativeReady: boolean = false;
  private operation: boolean = false;
  private desiredActive: boolean = true;
  private timer: number = -1;
  private startedAt: number = 0;
  private healthChecking: boolean = false;
  private capability?: CapabilityResult;
  private savedPresets: PresetRecord[] = [];
  private presetQueue: Promise<void> = Promise.resolve();
  private settingsTimer: number = -1;
  private presetSequence: number = 0;
  private recovering: boolean = false;
  private cameraInterrupted: boolean = false;

  @Computed get qualityChoices(): number[] { return !this.photoMode && this.saveMode === 'separate' ? this.separateQualities : this.supportedQualities; }
  @Computed get canHD(): boolean { return this.qualityChoices.includes(1080); }
  @Computed get can4K(): boolean { return this.qualityChoices.includes(2160); }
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
      this.service.onRecordingError = (message: string): void => {
        this.message = message;
        if (this.recording && !this.operation) { void this.stopRecording(); }
      };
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
    if (this.closing) { await this.closing; }
    if (!this.ready || !this.context || !this.surfaceId || this.operation || !this.desiredActive || this.nativeReady) { return; }
    this.operation = true;
    this.cameraInterrupted = false;
    this.state = 'starting';
    this.reason = '正在检测前后双摄';
    try {
      this.capability = await this.service.probe(this.context, this.quality);
      this.canSeparate = this.capability.separateRecordingSupported;
      this.supportedQualities = this.capability.supportedQualities;
      this.separateQualities = this.capability.separateQualities;
      if (!this.capability.available) {
        this.state = 'unavailable'; this.reason = this.capability.reason; return;
      }
      if (!await this.permission('ohos.permission.CAMERA')) {
        this.permissionDenied = true; this.state = 'unavailable';
        this.reason = '未获得相机权限'; return;
      }
      this.permissionDenied = false;
      if (!this.desiredActive) { this.state = 'idle'; return; }
      if (this.photoMode || this.saveMode === 'merged' || !this.separateQualities.includes(this.quality)) {
        this.quality = this.capability.selectedQuality;
      }
      const size = this.previewSize();
      const surfaces = await compositor.initialize(this.surfaceId, size[0], size[1]);
      this.nativeReady = true;
      compositor.setInputSize(this.capability.frontWidth, this.capability.frontHeight,
        this.capability.backWidth, this.capability.backHeight);
      compositor.setSourceTransform(this.capability.frontRotation, this.capability.backRotation);
      this.updateLayout();
      await this.service.open(this.context, surfaces.frontSurfaceId, surfaces.backSurfaceId);
      if (this.cameraInterrupted) { throw new Error(this.reason); }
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
    if (!this.ready && this.context) { await this.initialize(this.context); return; }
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
    this.cameraInterrupted = true;
    // A camera error is not a navigation/background request. Do not clear desiredActive
    // or race teardown against a recording operation that is already finalizing.
    if (!this.operation) { void this.recoverPreview(); }
  }

  private async recoverPreview(): Promise<void> {
    if (this.recovering) { return; }
    this.recovering = true;
    try {
      if (this.recording) { await this.stopRecording(); }
      else { await this.closeResources(); this.state = 'unavailable'; }
      if (this.desiredActive) { await this.activate(); }
    } finally { this.recovering = false; }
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
        '双路预览画面取帧', pair ? [[pair.front.width, pair.front.height], [pair.back.width, pair.back.height]] : [[snapshot.width, snapshot.height]]);
      this.lastThumbnail = work.thumbnail; this.message = '已保存到作品';
    } catch (error) {
      for (const path of paths) { await this.repository.removeFile(path); }
      this.message = '照片保存失败：' + this.errorText(error);
    } finally { this.state = this.nativeReady ? 'ready' : 'unavailable'; await this.finishOperation(); }
    if (this.cameraInterrupted && this.desiredActive) { await this.recoverPreview(); }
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
        await this.waitForRecordedFrame();
      }
      if (session.audioNote) { this.message = session.audioNote; }
      this.startedAt = Date.now(); this.elapsed = 0; this.state = 'recording';
      this.timer = setInterval(() => { this.elapsed = Math.floor((Date.now() - this.startedAt) / 1000); void this.checkRecordingHealth(); }, 500);
    } catch (error) {
      try { await compositor.clearRecordingSurface(); } catch (_) {}
      try { await this.service.stopRecording(); } catch (_) {}
      await this.closeResources();
      this.state = 'unavailable'; this.reason = '录像未能启动，请重新检测相机';
      this.message = '无法开始录像：' + this.errorText(error);
    } finally { await this.finishOperation(); }
    if (!this.recording && this.desiredActive) { await this.activate(); }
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
      const work = await this.repository.addWork('video', result.mode, result.paths, result.width, result.height, result.durationMs / 1000, result.audioNote, result.files.map((file) => [file.width, file.height]));
      this.lastThumbnail = work.thumbnail; this.message = '录像已保存到作品';
      // Rebuild preview-only sessions after removing separate VideoOutputs. A device
      // may accept removal yet leave its concurrent session unable to supply frames.
      if (result.mode === 'separate') { await this.closeResources(); }
    } catch (error) {
      this.message = '录像保存失败：' + this.errorText(error);
      await this.closeResources(); this.reason = '录制已中断，请重新检测相机';
    }
    finally { this.state = this.nativeReady ? 'ready' : 'unavailable'; await this.finishOperation(); }
    if (this.desiredActive && !this.recovering) { await this.activate(); }
  }

  async suspend(): Promise<void> {
    this.desiredActive = false;
    while (this.operation) { await new Promise<void>((resolve) => { setTimeout(resolve, 30); }); }
    if (this.recording) { await this.stopRecording(); }
    await this.closeResources();
    this.state = 'idle';
    if (this.desiredActive) { await this.activate(); }
  }

  private async finishOperation(): Promise<void> {
    this.operation = false;
    if (!this.desiredActive && !this.recording) { await this.closeResources(); this.state = 'idle'; }
  }

  private async checkRecordingHealth(): Promise<void> {
    if (!this.recording || this.healthChecking || this.operation || this.saveMode !== 'merged') { return; }
    this.healthChecking = true;
    try {
      const status = await compositor.getStatus();
      if (this.recording && (status.error !== '' || status.frontAgeMs > 2500 || status.backAgeMs > 2500)) {
        console.error(`SplitLens recording health: ${JSON.stringify(status)}`);
        await this.stopRecording();
        await this.recoverPreview();
      }
    } catch (_) { /* camera service also reports input interruptions */ }
    finally { this.healthChecking = false; }
  }
  private async waitForRecordedFrame(): Promise<void> {
    for (let attempt = 0; attempt < 20; attempt++) {
      if (!this.desiredActive) { throw new Error('录像已取消'); }
      const status = await compositor.getStatus();
      if (status.error !== '') {
        console.error(`SplitLens merged recording: ${status.error}`);
        throw new Error('合成录像输出失败，请降低画质或改用分轨视频');
      }
      if (status.recordedFrames > 0) { return; }
      await new Promise<void>((resolve) => { setTimeout(resolve, 100); });
    }
    throw new Error('未收到有效录像画面，请降低画质后重试');
  }
  private async assertRealFrames(): Promise<void> {
    const status = await compositor.getStatus();
    if (!status.initialized || status.testFrames || status.frontFrames < 1 || status.backFrames < 1 || status.frontAgeMs > 1500 || status.backAgeMs > 1500) {
      throw new Error('前后画面尚未准备好，请稍后重试');
    }
  }

  async resume(): Promise<void> { this.desiredActive = true; await this.activate(); }

  private async closeResources(): Promise<void> {
    if (this.closing) { await this.closing; return; }
    this.closing = this.releaseResources();
    try { await this.closing; } finally { this.closing = undefined; }
  }
  private async releaseResources(): Promise<void> {
    clearInterval(this.timer); this.timer = -1;
    const releaseNative = this.nativeReady;
    this.nativeReady = false;
    try { await compositor.clearRecordingSurface(); } catch (_) {}
    try { await this.service.release(); } catch (_) {}
    if (releaseNative) { try { await compositor.release(); } catch (_) {} }
  }

  setLayout(mode: number): void { this.layout = mode; this.clampPip(); this.updateLayout(); this.persistSoon(); }
  setRatio(value: number): void { this.ratio = Math.max(0.2, Math.min(0.8, value)); this.updateLayout(); this.persistSoon(); }
  swap(): void { this.swapped = !this.swapped; this.updateLayout(); this.persistSoon(); }
  movePip(x: number, y: number): void {
    this.pipX = x; this.pipY = y; this.clampPip();
    this.updateLayout(); this.persistSoon();
  }
  private clampPip(): void {
    const bounds: number[] = pipBounds(this.layout, this.aspectRatio, this.pipSize);
    this.pipX = Math.max(0, Math.min(bounds[0], this.pipX));
    this.pipY = Math.max(0, Math.min(bounds[1], this.pipY));
  }
  changeBorder(value: number): void { this.border = value; this.updateLayout(); this.persistSoon(); }
  changeColor(value: string): void { this.borderColor = value; this.updateLayout(); this.persistSoon(); }
  changeMirror(value: boolean): void { this.mirror = value; this.updateLayout(); this.persistSoon(); }
  changeAudio(value: boolean): void { this.audio = value; this.persistSoon(); }
  changePipSize(value: number): void { this.pipSize = value; this.clampPip(); this.updateLayout(); this.persistSoon(); }
  changeSaveMode(value: string): void {
    if (this.recording || this.busy) { return; }
    this.saveMode = value; this.fitQuality(); this.persistSoon();
  }
  async changeAspect(value: string): Promise<void> {
    if (this.recording || this.busy) { return; }
    this.aspect = value; this.clampPip(); await this.resize(); this.updateLayout(); this.persistSoon();
  }
  async changeQuality(value: number): Promise<void> {
    if (this.recording || this.busy) { return; }
    if (!this.qualityChoices.includes(value)) { this.message = '当前双摄组合不支持此画质'; return; }
    this.quality = value; this.persistSoon();
    await this.closeResources(); await this.activate();
  }
  setZoom(value: number): void {
    if (!this.available) { return; }
    try { this.zoom = this.service.setZoom(value); this.persistSoon(); } catch (_) { this.message = '当前相机不支持该焦段'; }
  }
  private async resize(): Promise<void> {
    if (!this.nativeReady) { return; }
    const size = this.previewSize();
    try { await compositor.resize(size[0], size[1]); } catch (error) { this.message = this.errorText(error); }
  }
  setPhotoMode(value: boolean): void {
    if (this.recording || this.busy) { return; }
    this.photoMode = value; this.fitQuality(); this.persistSoon();
  }
  private fitQuality(): void {
    if (this.qualityChoices.length > 0 && !this.qualityChoices.includes(this.quality)) {
      this.quality = this.qualityChoices[0];
      this.message = '已切换到当前拍摄方式支持的画质';
    }
    void this.resize();
  }
  private previewSize(): number[] {
    const settings = this.toSettings();
    settings.quality = Math.min(this.quality, this.capability?.selectedQuality || this.quality);
    return outputSize(settings);
  }
  private updateLayout(): void {
    if (!this.nativeReady) { return; }
    compositor.setLayout(this.layout, this.ratio, this.swapped, this.pipX, this.pipY, this.pipSize,
      this.border, 0xFF000000 + parseInt(this.borderColor.substring(1), 16), this.mirror);
  }
  private toSettings(): CameraSettings {
    const settings = new CameraSettings();
    settings.swapped = this.swapped; settings.zoom = this.zoom;
    settings.layout = this.layout; settings.ratio = this.ratio; settings.aspect = this.aspect;
    settings.saveMode = this.saveMode; settings.border = this.border; settings.borderColor = this.borderColor;
    settings.mirror = this.mirror; settings.audio = this.audio; settings.pipX = this.pipX;
    settings.pipY = this.pipY; settings.pipSize = this.pipSize; settings.quality = this.quality;
    return settings;
  }
  private applySettings(value: CameraSettings): void {
    const settings = normalizeSettings(value);
    this.swapped = settings.swapped; this.zoom = settings.zoom;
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
  savePreset(name: string): Promise<void> {
    const operation = this.presetQueue.then(() => this.savePresetNow(name));
    this.presetQueue = operation.catch(() => {});
    return operation;
  }
  private async savePresetNow(name: string): Promise<void> {
    const record = new PresetRecord();
    record.id = Date.now().toString() + '_' + (this.presetSequence++).toString();
    record.name = name.trim() || nextPresetName(this.savedPresets);
    record.settings = this.toSettings();
    const next = [record, ...this.savedPresets].slice(0, 20);
    try { await this.repository.savePresets(next); this.savedPresets = next; this.updatePresetList(); this.message = '预设已保存'; }
    catch (_) { this.message = '预设保存失败'; }
  }
  async usePreset(id: string): Promise<void> {
    await this.presetQueue;
    if (this.recording || this.busy) { return; }
    const record = this.savedPresets.find((item: PresetRecord) => item.id === id);
    if (!record) { return; }
    this.applySettings(record.settings);
    if (this.supportedQualities.length > 0 && !this.supportedQualities.includes(this.quality)) { this.quality = this.supportedQualities[0]; }
    this.updateLayout(); await this.resize(); this.persistSoon(); this.message = '已应用预设';
  }
  deletePreset(id: string): Promise<void> {
    const operation = this.presetQueue.then(() => this.deletePresetNow(id));
    this.presetQueue = operation.catch(() => {});
    return operation;
  }
  private async deletePresetNow(id: string): Promise<void> {
    const next = this.savedPresets.filter((item: PresetRecord) => item.id !== id);
    try { await this.repository.savePresets(next); this.savedPresets = next; this.updatePresetList(); }
    catch (_) { this.message = '预设删除失败'; }
  }
  private updatePresetList(): void {
    this.presets = this.savedPresets.map((item: PresetRecord) => new PresetViewModel(item.id, item.name));
  }
  async refreshLastThumbnail(): Promise<void> {
    const works = await this.repository.loadWorks().catch(() => [] as WorkRecord[]);
    this.lastThumbnail = works.length > 0 ? works[0].thumbnail : '';
  }
  private errorText(error: Object): string { return error instanceof Error ? error.message : '请重试'; }
  private fail(message: string, error: Object): void {
    hilog.error(0x0000, 'SplitLens', '%{public}s: %{public}s', message, JSON.stringify(error));
    this.state = 'unavailable'; this.reason = message; this.message = message;
  }
}

export const cameraViewModel: CameraViewModel = new CameraViewModel();
