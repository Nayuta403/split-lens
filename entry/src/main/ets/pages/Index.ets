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
  private initialized: boolean = false;
  private navigationPending: boolean = false;
  private paths: NavPathStack = new NavPathStack();

  onPageShow(): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    if (!this.initialized) { this.initialized = true; void this.vm.initialize(context); }
    else if (this.paths.size() === 0) { void this.vm.resume(); }
  }
  onBackPress(): boolean {
    if (this.paths.size() === 0 && this.vm.menu !== '') { this.vm.menu = ''; return true; }
    return false;
  }
  onPageHide(): void { void this.vm.suspend(); }

  private async openPage(name: string): Promise<void> {
    if (this.navigationPending || this.paths.size() > 0 || this.vm.recording) { return; }
    this.navigationPending = true;
    this.vm.menu = '';
    // Navigate immediately; camera shutdown may take hundreds of milliseconds.
    const closing: Promise<void> = this.vm.suspend();
    this.paths.pushPathByName(name, undefined);
    try {
      if (name === 'library') { await this.library.reload(); }
      await closing;
    } finally { this.navigationPending = false; }
  }
  private returnToCamera(): void {
    if (this.paths.size() === 0) { return; }
    this.paths.pop(); void this.vm.refreshLastThumbnail(); void this.vm.resume();
  }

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
