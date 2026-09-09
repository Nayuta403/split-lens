import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { media } from '@kit.MediaKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { CameraSettings, normalizeSettings, PresetRecord, WorkRecord } from './Models';

export class Repository {
  private store?: preferences.Preferences;
  private context?: common.UIAbilityContext;
  private directory: string = '';
  private storageName: string;
  private directoryName: string;
  constructor(storageName: string = 'splitlens-v1', directoryName: string = 'works') {
    this.storageName = storageName; this.directoryName = directoryName;
  }

  async initialize(context: common.UIAbilityContext): Promise<void> {
    if (this.store !== undefined) { return; }
    this.context = context;
    this.directory = context.filesDir + '/' + this.directoryName;
    if (!await fileIo.access(this.directory)) { await fileIo.mkdir(this.directory); }
    this.store = await preferences.getPreferences(context, { name: this.storageName });
  }

  async loadSettings(): Promise<CameraSettings> {
    const text = await this.store?.get('settings', '');
    try { return text ? normalizeSettings(JSON.parse(text as string) as CameraSettings) : new CameraSettings(); }
    catch (_) { return new CameraSettings(); }
  }

  async saveSettings(settings: CameraSettings): Promise<void> {
    await this.store?.put('settings', JSON.stringify(settings));
    await this.store?.flush();
  }

  async loadPresets(): Promise<PresetRecord[]> {
    const text = await this.store?.get('presets', '[]');
    try { return JSON.parse(text as string) as PresetRecord[]; } catch (_) { return []; }
  }

  async savePresets(presets: PresetRecord[]): Promise<void> {
    await this.store?.put('presets', JSON.stringify(presets));
    await this.store?.flush();
  }

  async loadWorks(): Promise<WorkRecord[]> {
    const text = await this.store?.get('works', '[]');
    try { return JSON.parse(text as string) as WorkRecord[]; } catch (_) { return []; }
  }

  private async saveWorks(works: WorkRecord[]): Promise<void> {
    await this.store?.put('works', JSON.stringify(works));
    await this.store?.flush();
  }

  async writePhoto(data: ArrayBuffer, width: number, height: number): Promise<string> {
    if (data.byteLength !== width * height * 4 || width < 1 || height < 1) {
      throw new Error('照片画面尚未准备好');
    }
    const pixelMap = await image.createPixelMap(data, {
      size: { width: width, height: height }, srcPixelFormat: image.PixelMapFormat.RGBA_8888,
      pixelFormat: image.PixelMapFormat.RGBA_8888, editable: false
    });
    try { return await this.writePixelMap(pixelMap); } finally { pixelMap.release(); }
  }

  private async writePixelMap(pixelMap: image.PixelMap): Promise<string> {
    const path = this.directory + '/' + Date.now().toString() + '-' + Math.floor(Math.random() * 100000).toString() + '.jpg';
    const packer = image.createImagePacker();
    let file: fileIo.File | undefined;
    try {
      file = await fileIo.open(path, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      await packer.packToFile(pixelMap, file.fd, { format: 'image/jpeg', quality: 95 });
      return path;
    } catch (error) {
      await this.removeFile(path);
      throw new Error(error instanceof Error ? error.message : '文件写入失败');
    } finally {
      if (file) { await fileIo.close(file); }
      packer.release();
    }
  }

  async addWork(kind: string, mode: string, paths: string[], width: number, height: number,
    duration: number, note: string, dimensions: number[][] = []): Promise<WorkRecord> {
    if (paths.length === 0) { throw new Error('没有可保存的作品'); }
    const record = new WorkRecord();
    record.id = Date.now().toString() + '-' + Math.floor(Math.random() * 100000).toString();
    record.createdAt = Date.now();
    record.kind = kind;
    record.mode = mode;
    record.width = width;
    record.height = height;
    record.duration = duration;
    record.note = note;
    record.dimensions = dimensions.length > 0 ? dimensions : paths.map(() => [width, height]);
    try {
      for (let i = 0; i < paths.length; i++) {
        const stat = await fileIo.stat(paths[i]);
        if (stat.size < 64) { throw new Error('录制文件不完整，请重新拍摄'); }
        const target = this.directory + '/' + record.id + '-' + i.toString() + (kind === 'video' ? '.mp4' : '.jpg');
        await fileIo.copyFile(paths[i], target);
        record.paths.push(target);
      }
      record.thumbnail = kind === 'photo' ? record.paths[0] : await this.videoThumbnail(record.paths[0]);
      const works = await this.loadWorks();
      await this.saveWorks([record, ...works]);
      for (const path of paths) { await this.removeFile(path); }
      return record;
    } catch (error) {
      for (const path of record.paths) { await this.removeFile(path); }
      if (kind === 'video') { await this.removeFile(record.thumbnail); }
      throw new Error(error instanceof Error ? error.message : '文件写入失败');
    }
  }

  private async videoThumbnail(path: string): Promise<string> {
    let generator: media.AVImageGenerator | undefined;
    let file: fileIo.File | undefined;
    try {
      file = await fileIo.open(path, fileIo.OpenMode.READ_ONLY);
      generator = await media.createAVImageGenerator();
      generator.fdSrc = { fd: file.fd, offset: 0, length: (await fileIo.stat(path)).size };
      const pixelMap = await generator.fetchFrameByTime(0, media.AVImageQueryOptions.AV_IMAGE_QUERY_CLOSEST_SYNC,
        { width: 360, height: 480 });
      try { return await this.writePixelMap(pixelMap); } finally { pixelMap.release(); }
    } catch (_) { return ''; }
    finally {
      if (generator) { await generator.release(); }
      if (file) { await fileIo.close(file); }
    }
  }

  async deleteWork(id: string): Promise<void> {
    const works = await this.loadWorks();
    const record = works.find((work: WorkRecord) => work.id === id);
    await this.saveWorks(works.filter((work: WorkRecord) => work.id !== id));
    if (record) {
      for (const path of record.paths) { await this.removeFile(path); }
      if (record.kind === 'video') { await this.removeFile(record.thumbnail); }
    }
  }

  async saveToGallery(record: WorkRecord): Promise<number> {
    if (!this.context) { throw new Error('相册尚未就绪'); }
    const helper = photoAccessHelper.getPhotoAccessHelper(this.context);
    const sources = record.paths.map((path: string) => fileUri.getUriFromPath(path));
    const configs = record.paths.map((_path: string, index: number): photoAccessHelper.PhotoCreationConfig => {
      return { title: '双景_' + record.id + '_' + index.toString(),
        fileNameExtension: record.kind === 'video' ? 'mp4' : 'jpg',
        photoType: record.kind === 'video' ? photoAccessHelper.PhotoType.VIDEO : photoAccessHelper.PhotoType.IMAGE };
    });
    try {
      const uris = await helper.showAssetsCreationDialog(sources, configs);
      if (uris.length === 0) { return 0; }
      if (uris.length !== record.paths.length) { throw new Error('系统相册返回的文件数量不完整'); }
      for (let i = 0; i < uris.length; i++) {
        const input = await fileIo.open(record.paths[i], fileIo.OpenMode.READ_ONLY);
        try {
          const output = await fileIo.open(uris[i], fileIo.OpenMode.WRITE_ONLY);
          try { await fileIo.copyFile(input.fd, output.fd); } finally { await fileIo.close(output); }
        } finally { await fileIo.close(input); }
      }
      return uris.length;
    } finally { helper.release(); }
  }

  async removeFile(path: string): Promise<void> {
    if (!path) { return; }
    try { if (await fileIo.access(path)) { await fileIo.unlink(path); } } catch (_) {}
  }
}
