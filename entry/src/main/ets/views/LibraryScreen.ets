import { LibraryViewModel, WorkViewModel } from '../viewmodel/LibraryViewModel';
import { cameraViewModel } from '../viewmodel/CameraViewModel';

@ComponentV2
export struct LibraryScreen {
  @Param vm: LibraryViewModel = new LibraryViewModel(cameraViewModel.repository);
  @Event back: () => void = () => {};
  private videoController: VideoController = new VideoController();

  private goBack(): void {
    if (this.vm.selected) { this.vm.selected = undefined; }
    else { this.back(); }
  }
  private confirmDelete(): void {
    this.getUIContext().showAlertDialog({ title: '删除这组作品？', message: '将删除应用内的文件，已经另存到系统相册的副本不受影响。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '删除', action: () => { void this.vm.remove(); } } });
  }

  @Builder
  Gallery() {
    if (this.vm.works.length === 0) {
      Column({ space: 15 }) {
        Text('▧').fontSize(56).fontColor('#C5BB9F')
        Text('还没有作品').fontSize(21).fontColor('#5F594C')
        Text('你与眼前的故事，会一起留在这里').fontSize(13).fontColor('#A19987')
        Button('返回拍摄').fontSize(14).fontColor('#62532D').backgroundColor('#F0D57B').height(42)
          .padding({ left: 26, right: 26 }).margin({ top: 12 }).id('empty_back').onClick(() => { this.back(); })
      }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center).id('library_empty')
    } else {
      Grid() {
        ForEach(this.vm.works, (work: WorkViewModel) => {
          GridItem() {
            Column({ space: 6 }) {
              Stack({ alignContent: Alignment.BottomStart }) {
                if (work.thumbnail) { Image(work.thumbnail).width('100%').height('100%').objectFit(ImageFit.Cover) }
                else { Text('▶').fontSize(30).fontColor('#AE9C6A') }
                Text(work.title).fontSize(11).fontColor(Color.White).backgroundColor('#70000000').padding(6).borderRadius(6).margin(7)
              }.width('100%').aspectRatio(0.8).backgroundColor('#EAE4D6').borderRadius(14).clip(true)
              Text(work.date).fontSize(10).fontColor('#A39A88').maxLines(1)
            }.width('100%').id('work_' + work.id).onClick(() => { this.vm.select(work); })
          }
        }, (work: WorkViewModel) => work.id)
      }.columnsTemplate('1fr 1fr 1fr').columnsGap(9).rowsGap(15).padding(15).layoutWeight(1).width('100%')
    }
  }

  @Builder
  Detail() {
    if (this.vm.selected) {
      Column({ space: 12 }) {
        if (this.vm.selected.sources.length > 1) {
          Row({ space: 8 }) {
            ForEach([0, 1], (index: number) => {
              Button(index === 0 ? '前摄素材' : '后摄素材').fontSize(13).height(35)
                .backgroundColor(this.vm.sourceIndex === index ? '#F0D57B' : '#EEEAE0').fontColor('#605540')
                .id('source_' + index.toString()).onClick(() => { this.vm.sourceIndex = index; })
            }, (index: number) => index.toString())
          }
        }
        Stack() {
          if (this.vm.selected.kind === 'photo') {
            Image(this.vm.selected.sources[this.vm.sourceIndex]).width('100%').height('100%').objectFit(ImageFit.Contain).id('photo_detail')
          } else {
            if (this.vm.sourceIndex === 0) {
              Video({ src: this.vm.selected.sources[0], controller: this.videoController })
                .width('100%').height('100%').controls(true).autoPlay(false).objectFit(ImageFit.Contain).id('video_detail_front')
                .onError(() => { this.vm.message = '视频无法播放，请检查文件是否完整'; })
            } else {
              Video({ src: this.vm.selected.sources[1], controller: this.videoController })
                .width('100%').height('100%').controls(true).autoPlay(false).objectFit(ImageFit.Contain).id('video_detail_back')
                .onError(() => { this.vm.message = '视频无法播放，请检查文件是否完整'; })
            }
          }
        }.width('100%').layoutWeight(1).backgroundColor('#23231F').borderRadius(18).clip(true)
        Text(this.vm.selected.descriptions[this.vm.sourceIndex] || this.vm.selected.description).fontSize(12).fontColor('#8C836E')
        Text(this.vm.selected.note).fontSize(11).fontColor('#9E9684').textAlign(TextAlign.Center)
        Row({ space: 12 }) {
          Button('保存到系统相册').fontSize(14).backgroundColor('#F0D57B').fontColor('#574725').layoutWeight(1).height(44)
            .enabled(!this.vm.busy).id('save_gallery').onClick(() => { void this.vm.save(); })
          Button('删除').fontSize(14).backgroundColor('#EEE9DF').fontColor('#A17764').height(44).width(80)
            .enabled(!this.vm.busy).id('delete_work').onClick(() => { this.confirmDelete(); })
        }
      }.width('100%').layoutWeight(1).padding({ left: 16, right: 16, bottom: 12 })
    }
  }

  build() {
    Column() {
      Row() {
        Button('‹').padding(0).fontSize(32).width(42).height(46).fontColor('#615B4F').backgroundColor(Color.Transparent)
          .id('library_back').accessibilityText('返回').onClick(() => { this.goBack(); })
        Text(this.vm.selected ? this.vm.selected.title : '我的作品').fontSize(20).fontWeight(FontWeight.Medium).layoutWeight(1)
        if (!this.vm.selected) { Text(this.vm.works.length.toString() + ' 组').fontSize(12).fontColor('#A89B80').margin({ right: 20 }) }
      }.height(60).width('100%').padding({ left: 6 })
      if (this.vm.selected) { this.Detail() } else { this.Gallery() }
      if (this.vm.message) { Text(this.vm.message).fontSize(12).fontColor('#9D8545').padding(12).id('library_message') }
    }.width('100%').height('100%').backgroundColor('#FAF8F1')
  }
}
