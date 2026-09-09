import { common } from '@kit.AbilityKit';
import { cameraViewModel, CameraViewModel } from '../viewmodel/CameraViewModel';
import { LibraryViewModel } from '../viewmodel/LibraryViewModel';
import { CameraScreen } from '../views/CameraScreen';
import { SettingsScreen } from '../views/SettingsScreen';
import { LibraryScreen } from '../views/LibraryScreen';

@Entry
@ComponentV2
struct Index {
  @Local vm: CameraViewModel = cameraViewModel;
  @Local library: LibraryViewModel = new LibraryViewModel(cameraViewModel.repository);
  private paths: NavPathStack = new NavPathStack();

  onPageShow(): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    void this.vm.initialize(context);
  }
  onPageHide(): void { void this.vm.suspend(); }

  private async openPage(name: string): Promise<void> {
    await this.vm.suspend();
    if (name === 'library') { await this.library.reload(); }
    this.paths.pushPathByName(name, undefined);
  }
  private returnToCamera(): void { this.paths.pop(); void this.vm.resume(); }

  @Builder
  destination(name: string) {
    if (name === 'settings') {
      NavDestination() { SettingsScreen({ vm: this.vm, back: () => { this.returnToCamera(); } }) }
        .hideTitleBar(true).onBackPressed(() => { this.returnToCamera(); return true; })
    } else {
      NavDestination() { LibraryScreen({ vm: this.library, back: () => { this.returnToCamera(); } }) }
        .hideTitleBar(true).onBackPressed(() => {
          if (this.library.selected) { this.library.selected = undefined; }
          else { this.returnToCamera(); }
          return true;
        })
    }
  }

  build() {
    Navigation(this.paths) {
      CameraScreen({ vm: this.vm, openLibrary: () => { void this.openPage('library'); },
        openSettings: () => { void this.openPage('settings'); } })
    }.hideTitleBar(true).mode(NavigationMode.Stack).navDestination(this.destination)
      .width('100%').height('100%').backgroundColor('#FAF8F1')
  }
}
