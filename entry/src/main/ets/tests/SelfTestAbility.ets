import { UIAbility, Want, AbilityConstant } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { fileIo } from '@kit.CoreFileKit';
import compositor from 'libsplitlens.so';
import { Repository } from '../model/Repository';
import { runMediaSelfTest } from './MediaSelfTest';

export default class SelfTestAbility extends UIAbility {
  private scenario: string = '';
  onCreate(want: Want, _launch: AbilityConstant.LaunchParam): void {
    this.scenario = (want.parameters?.scenario as string) || '';
  }
  private async seedLibrary(separate: boolean = false): Promise<string> {
    const repository = new Repository();
    await repository.initialize(this.context);
    const existing = await repository.loadWorks();
    for (const item of existing) { if (item.note === '合成测试素材（非相机实拍）') { await repository.deleteWork(item.id); } }
    const dir = this.context.filesDir + '/selftest';
    const source = dir + '/repository-photo.jpg';
    const copy = dir + '/library-photo.jpg';
    await fileIo.copyFile(source, copy);
    const photoPaths: string[] = [copy];
    if (separate) {
      const backPhoto = dir + '/library-back.jpg';
      await fileIo.copyFile(dir + '/fixture-back.jpg', backPhoto); photoPaths.push(backPhoto);
    }
    await repository.addWork('photo', separate ? 'separate' : 'merged', photoPaths, 320, 240, 0, '合成测试素材（非相机实拍）');
    const video = dir + '/fixture.mp4';
    if (await fileIo.access(video)) {
      const copyVideo = dir + '/library-video.mp4';
      await fileIo.copyFile(video, copyVideo);
      const videoPaths: string[] = [copyVideo];
      if (separate) {
        const backVideo = dir + '/library-back.mp4';
        await fileIo.copyFile(dir + '/fixture-back.mp4', backVideo); videoPaths.push(backVideo);
      }
      await repository.addWork('video', separate ? 'separate' : 'merged', videoPaths, 320, 240, 3, '合成测试素材（非相机实拍）');
    }
    return 'library seeded with explicitly labelled synthetic fixtures';
  }
  private async runTests(): Promise<string> {
    if (this.scenario === 'seed') { return this.seedLibrary(); }
    if (this.scenario === 'seed-pair') { return this.seedLibrary(true); }
    const dir = this.context.filesDir + '/selftest';
    if (!await fileIo.access(dir)) { await fileIo.mkdir(dir); }
    const operation: Promise<string> = compositor.runGpuTests();
    const gpu: string = await operation;
    const file = await fileIo.open(dir + '/gpu-result.json', fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
    try { await fileIo.write(file.fd, gpu); } finally { await fileIo.close(file); }
    return runMediaSelfTest(this.context);
  }
  onWindowStageCreate(stage: window.WindowStage): void {
    if (!this.context.applicationInfo.debug) { void this.context.terminateSelf(); return; }
    stage.loadContent('pages/SelfTest', () => {
      void this.runTests().then((path: string) => {
        hilog.info(0x0000, 'SplitLensSelfTest', 'RESULT %{public}s', path);
      }).catch((error: Error) => {
        hilog.error(0x0000, 'SplitLensSelfTest', 'FAILED %{public}s', error.message);
      });
    });
  }
}
