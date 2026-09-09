import { fileUri } from '@kit.CoreFileKit';
import { Repository } from '../model/Repository';
import { WorkRecord } from '../model/Models';

@ObservedV2
export class WorkViewModel {
  @Trace id: string = '';
  @Trace kind: string = '';
  @Trace title: string = '';
  @Trace date: string = '';
  @Trace thumbnail: string = '';
  @Trace sources: string[] = [];
  @Trace description: string = '';
  @Trace note: string = '';
  @Trace descriptions: string[] = [];
  constructor(record: WorkRecord) {
    this.id = record.id; this.kind = record.kind;
    this.title = (record.kind === 'photo' ? '照片' : '视频') + (record.mode === 'separate' ? ' · 分轨' : ' · 合并');
    this.date = new Date(record.createdAt).toLocaleString();
    this.thumbnail = record.thumbnail ? fileUri.getUriFromPath(record.thumbnail) : '';
    this.sources = record.paths.map((path: string) => fileUri.getUriFromPath(path));
    this.description = record.width.toString() + ' × ' + record.height.toString() +
      (record.kind === 'video' ? ' · ' + Math.round(record.duration).toString() + ' 秒' : '');
    this.note = record.note;
    this.descriptions = (record.dimensions && record.dimensions.length > 0 ? record.dimensions : [[record.width, record.height]]).map((size: number[]) => size[0].toString() + ' × ' + size[1].toString());
  }
}

@ObservedV2
export class LibraryViewModel {
  @Trace works: WorkViewModel[] = [];
  @Trace selected?: WorkViewModel = undefined;
  @Trace sourceIndex: number = 0;
  @Trace busy: boolean = false;
  @Trace message: string = '';
  private records: WorkRecord[] = [];
  private repository: Repository;
  constructor(repository: Repository) { this.repository = repository; }
  async reload(): Promise<void> {
    try {
      this.records = await this.repository.loadWorks();
      this.works = this.records.map((record: WorkRecord) => new WorkViewModel(record));
    } catch (_) { this.message = '作品读取失败，请返回重试'; }
  }
  select(work: WorkViewModel): void { this.selected = work; this.sourceIndex = 0; this.message = ''; }
  async save(): Promise<void> {
    if (!this.selected || this.busy) { return; }
    const record = this.records.find((item: WorkRecord) => item.id === this.selected?.id);
    if (!record) { return; }
    this.busy = true;
    try {
      const count = await this.repository.saveToGallery(record);
      this.message = count > 0 ? '已保存 ' + count.toString() + ' 个文件到系统相册' : '已取消保存';
    } catch (_) { this.message = '保存到系统相册失败，本地作品仍保留，可重试'; }
    finally { this.busy = false; }
  }
  async remove(): Promise<void> {
    if (!this.selected || this.busy) { return; }
    this.busy = true;
    try { await this.repository.deleteWork(this.selected.id); this.selected = undefined; await this.reload(); }
    catch (_) { this.message = '删除失败，请重试'; }
    finally { this.busy = false; }
  }
}
