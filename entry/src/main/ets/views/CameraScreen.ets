import { CameraViewModel, cameraViewModel } from '../viewmodel/CameraViewModel';

@ComponentV2
export struct CameraScreen {
  @Param vm: CameraViewModel = cameraViewModel;
  @Event openLibrary: () => void = () => {};
  @Event openSettings: () => void = () => {};
  @Local areaWidth: number = 360;
  @Local areaHeight: number = 550;
  private controller: XComponentController = new XComponentController();
  private dragRatio: number = 0.5;
  private dragX: number = 0;
  private dragY: number = 0;

  @Computed get previewWidth(): number { return Math.min(this.areaWidth, this.areaHeight * this.vm.aspectRatio); }
  @Computed get previewHeight(): number { return this.previewWidth / this.vm.aspectRatio; }

  @Builder
  ToolbarButton(label: string, id: string, panel: string) {
    Button() {
      Row({ space: 3 }) {
        if (panel === 'layout') { LayoutIcon({ mode: this.vm.layout, iconSize: 18 }) }
        else { Text(panel === 'aspect' ? this.vm.aspect : panel === 'save' ? (this.vm.saveMode === 'merged' ? '合并' : '分轨') : (this.vm.quality === 2160 ? '4K' : this.vm.quality === 1080 ? 'HD' : '720P')).fontSize(14).fontWeight(FontWeight.Medium).fontColor('#54534E') }
        Text('⌄').fontSize(12).fontColor('#9C9A91')
      }
    }.type(ButtonType.Normal).backgroundColor(Color.Transparent).height(42).layoutWeight(1)
      .id(id).accessibilityText(label).onClick(() => { this.vm.menu = this.vm.menu === panel ? '' : panel; })
      .enabled(!this.vm.busy && (!this.vm.recording || panel === 'layout'))
  }

  @Builder
  LayoutSymbol(mode: number, size: number) {
    LayoutIcon({ mode: mode, iconSize: size })
  }

  @Builder
  Unavailable() {
    Column({ space: this.previewHeight < 280 ? 8 : 16 }) {
      if (this.previewHeight >= 280) {
      Stack() {
        Circle().width(76).height(76).fill('#EBE7DB')
        LayoutIcon({ mode: this.vm.layout, iconSize: 29 })
      }
      }
      Text(this.vm.state === 'starting' ? '正在连接相机' : '双摄暂不可用')
        .fontSize(this.previewHeight < 280 ? 16 : 20).fontWeight(FontWeight.Medium).fontColor('#45443D').id('availability_title')
      Text(this.vm.reason || '返回拍摄页后将重新检测相机')
        .fontSize(this.previewHeight < 280 ? 11 : 13).fontColor('#858278').textAlign(TextAlign.Center).lineHeight(this.previewHeight < 280 ? 17 : 21).maxLines(2).id('availability_reason')
      if (this.vm.state !== 'starting') {
        Button(this.vm.permissionDenied ? '去授权' : '重新检测')
          .fontSize(14).fontColor('#51482B').backgroundColor('#E8D69B').height(this.previewHeight < 280 ? 32 : 40).padding({ left: 24, right: 24 })
          .id('retry_camera').onClick(() => {
            if (this.vm.permissionDenied) { void this.vm.openPermissionSettings(); } else { void this.vm.retry(); }
          })
        if (this.previewHeight >= 280) { Text('可继续查看构图、预设与已有作品').fontSize(11).fontColor('#A19D90') }
      } else { LoadingProgress().width(28).height(28).color('#AF984C') }
    }.width('100%').height('100%').padding(this.previewHeight < 280 ? 12 : 25).backgroundColor('#F1EEE5').justifyContent(FlexAlign.Center).id('unavailable_panel')
  }

  @Builder
  Viewfinder() {
    Stack({ alignContent: Alignment.Center }) {
      XComponent({ id: 'camera_surface', type: XComponentType.SURFACE, controller: this.controller })
        .width('100%').height('100%')
        .onLoad(() => { void this.vm.attachSurface(this.controller.getXComponentSurfaceId()); })
        .opacity(this.vm.available || this.vm.state === 'saving' ? 1 : 0)
      if (!this.vm.available && this.vm.state !== 'saving') { this.Unavailable() }
      if (this.vm.available) {
        Column() {
          if (this.vm.recording) {
            Text('●  ' + this.vm.recordingTime).fontSize(15).fontColor(Color.White)
              .backgroundColor('#CCB13030').padding({ left: 14, right: 14, top: 6, bottom: 6 }).borderRadius(20)
              .margin({ top: 16 }).id('recording_time')
          }
          Blank()
          Row({ space: 8 }) {
            ForEach(this.vm.zoomLevels, (level: number) => {
              Button(level.toString() + '×').fontSize(12).fontColor(this.vm.zoom === level ? '#FFD44A' : '#FFFFFF')
                .backgroundColor(this.vm.zoom === level ? '#CE222222' : '#70535249').width(43).height(36)
                .id('zoom_' + level.toString()).onClick(() => { this.vm.setZoom(level); })
            }, (level: number) => level.toString())
            Button('⇄').fontSize(24).width(39).height(39).fontColor(Color.White).backgroundColor('#70535249')
              .id('swap_cameras').accessibilityText('交换前后画面').onClick(() => { this.vm.swap(); })
          }.padding(5).borderRadius(30).margin({ bottom: 17 })
        }.width('100%').height('100%').hitTestBehavior(HitTestMode.Transparent)
      }
      if (this.vm.state === 'saving') {
        Column({ space: 8 }) {
          LoadingProgress().width(34).height(34).color('#FFD44A')
          Text('正在保存').fontSize(13).fontColor(Color.White)
        }.backgroundColor('#AA292820').padding(22).borderRadius(18)
      }
    }.width(this.previewWidth).height(this.previewHeight).backgroundColor('#F1EEE5').borderRadius(24).clip(true)
      .id('viewfinder')
      .gesture(PanGesture({ direction: PanDirection.All }).onActionStart(() => {
        this.dragRatio = this.vm.ratio; this.dragX = this.vm.pipX; this.dragY = this.vm.pipY;
      }).onActionUpdate((event: GestureEvent) => {
        if (this.vm.busy) { return; }
        if (this.vm.layout === 2 || this.vm.layout === 3) {
          this.vm.movePip(this.dragX + event.offsetX / this.previewWidth, this.dragY + event.offsetY / this.previewHeight);
        } else {
          const delta = this.vm.layout === 1 ? event.offsetX / this.previewWidth : event.offsetY / this.previewHeight;
          this.vm.setRatio(this.dragRatio + delta);
        }
      }))
  }

  @Builder
  Option(label: string, detail: string, selected: boolean, action: () => void, id: string) {
    Button() {
      Row({ space: 12 }) {
        Column({ space: 4 }) {
          Text(label).fontSize(15).fontColor('#32322D').fontWeight(selected ? FontWeight.Medium : FontWeight.Normal)
          if (detail !== '') { Text(detail).fontSize(11).fontColor('#929084') }
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        if (selected) { Text('✓').fontSize(18).fontColor('#A77C16') }
      }.width('100%').padding(14)
    }.backgroundColor(selected ? '#FBF2D5' : Color.Transparent).borderRadius(12).width('100%')
      .id(id).onClick(() => { action(); this.vm.menu = ''; })
  }

  @Builder
  MenuPanel() {
    Stack({ alignContent: Alignment.Top }) {
      Column().width('100%').height('100%').backgroundColor('#26000000').onClick(() => { this.vm.menu = ''; })
      Column({ space: 4 }) {
        Row() {
          Text(this.vm.menu === 'layout' ? '构图方式' : this.vm.menu === 'save' ? '保存方式' : this.vm.menu === 'aspect' ? '画面比例' : '画质')
            .fontSize(17).fontWeight(FontWeight.Medium).layoutWeight(1)
          Button('×').padding(0).fontSize(25).width(32).height(32).backgroundColor(Color.Transparent).fontColor('#888579')
            .id('close_menu').accessibilityText('关闭菜单').onClick(() => { this.vm.menu = ''; })
        }.padding(12)
        if (this.vm.menu === 'layout') {
          ForEach([0, 1, 4, 5, 2, 3], (mode: number) => {
            Button() {
              Row({ space: 14 }) {
                this.LayoutSymbol(mode, 23)
                Text(['上下分屏', '左右分屏', '画中画', '圆形画中画', '对角线 ↘', '对角线 ↙'][mode])
                  .fontSize(15).fontColor('#45443D').layoutWeight(1)
                if (mode === this.vm.layout) { Text('✓').fontColor('#A77C16') }
              }.height(49).padding({ left: 14, right: 14 })
            }.width('100%').type(ButtonType.Normal).borderRadius(11)
              .backgroundColor(mode === this.vm.layout ? '#FBF2D5' : Color.Transparent)
              .id('layout_' + mode.toString()).onClick(() => { this.vm.setLayout(mode); this.vm.menu = ''; })
          }, (mode: number) => mode.toString())
        } else if (this.vm.menu === 'save') {
          this.Option('合并保存', '所见即所得 · 一个完整画面', this.vm.saveMode === 'merged', () => { this.vm.changeSaveMode('merged'); }, 'save_merged')
          this.Option('分轨保存', '前后各一个文件 · 保留原始构图', this.vm.saveMode === 'separate', () => { this.vm.changeSaveMode('separate'); }, 'save_separate')
          Text('分轨视频仅前摄文件包含录音').fontSize(11).fontColor('#8E8979').padding(12)
        } else if (this.vm.menu === 'aspect') {
          ForEach(['9:16', '3:4', '1:1', '16:9'], (aspect: string) => {
            this.Option(aspect, '', this.vm.aspect === aspect, () => { void this.vm.changeAspect(aspect); }, 'aspect_' + aspect.replace(':', '_'))
          }, (aspect: string) => aspect)
        } else {
          this.Option('720P', '适合日常记录', this.vm.quality === 720, () => { void this.vm.changeQuality(720); }, 'quality_720')
          this.Option('HD · 1080P', this.vm.canHD ? '当前双摄组合支持' : '当前双摄组合不可用', this.vm.quality === 1080,
            () => { void this.vm.changeQuality(1080); }, 'quality_1080')
          this.Option('4K · 2160P', this.vm.can4K ? '当前双摄组合支持' : '当前双摄组合不可用', this.vm.quality === 2160,
            () => { void this.vm.changeQuality(2160); }, 'quality_2160')
          Text('画质由系统开放的双摄能力决定').fontSize(11).fontColor('#8E8979').padding(12)
        }
      }.padding(8).width('90%').constraintSize({ maxWidth: 420 }).backgroundColor('#FFFDF7').borderRadius(22)
        .margin({ top: 56 }).shadow({ radius: 18, color: '#20000000', offsetY: 5 })
    }.width('100%').height('100%').id('camera_menu')
  }

  build() {
    Stack() {
      Column() {
        Row() {
          this.ToolbarButton(this.vm.quality === 2160 ? '4K' : this.vm.quality === 1080 ? 'HD' : '720P', 'quality_menu', 'quality')
          this.ToolbarButton(this.vm.aspect, 'aspect_menu', 'aspect')
          this.ToolbarButton('构图', 'layout_menu', 'layout')
          this.ToolbarButton(this.vm.saveMode === 'merged' ? '合并' : '分轨', 'save_menu', 'save')
          Circle().width(6).height(6).fill(this.vm.available ? '#6A976A' : '#C9C5BA').margin({ right: 16 })
        }.height(54).width('100%')
        Stack() { this.Viewfinder() }.width('100%').layoutWeight(1).padding({ left: 14, right: 14 })
          .onAreaChange((_old: Area, area: Area) => {
            this.areaWidth = Math.max(100, Number(area.width) - 28);
            this.areaHeight = Math.max(160, Number(area.height));
          })
        Text(this.vm.message || (this.vm.available ? (this.vm.photoMode ? '照片为双路画面取帧' : '拖动分割线，随心构图') : '双景相机  ·  记录眼前，也记录你'))
          .fontSize(11).fontColor('#959082').maxLines(2).textAlign(TextAlign.Center).height(35).padding({ left: 20, right: 20 })
          .id('camera_message')
        Row() {
          Button() {
            if (this.vm.lastThumbnail) { Image('file://' + this.vm.lastThumbnail).width(44).height(44).objectFit(ImageFit.Cover).borderRadius(12) }
            else { Image($r('app.media.icon_library')).width(26).height(26) }
          }.width(54).height(54).backgroundColor('#EEEAE0').borderRadius(14).id('open_library').accessibilityText('查看作品')
            .enabled(!this.vm.busy && !this.vm.recording).onClick(() => { this.openLibrary(); })
          Blank()
          Button() {
            Stack() {
              Circle().width(78).height(78).fill(Color.Transparent).stroke(this.vm.available ? '#CDC7B8' : '#DDD8CC').strokeWidth(2)
              if (this.vm.recording) { Rect().width(29).height(29).radius(7).fill('#D94B42') }
              else { Circle().width(66).height(66).fill(this.vm.photoMode ? '#FFFFFF' : '#D94B42') }
            }
          }.width(86).height(86).backgroundColor(Color.Transparent).id('shutter').accessibilityText(this.vm.recording ? '停止录像' : this.vm.photoMode ? '拍照' : '开始录像')
            .enabled(this.vm.available && !this.vm.busy).opacity(this.vm.available ? 1 : 0.42).onClick(() => { void this.vm.shutter(); })
          Blank()
          Button() { Image($r('app.media.icon_settings')).width(25).height(25) }.width(54).height(54).backgroundColor(Color.Transparent)
            .id('open_settings').accessibilityText('设置与预设').enabled(!this.vm.busy && !this.vm.recording).onClick(() => { this.openSettings(); })
        }.padding({ left: 32, right: 32 }).height(90).width('100%')
        Row({ space: 26 }) {
          Button('照片').fontSize(14).fontColor(this.vm.photoMode ? '#393223' : '#929083')
            .backgroundColor(this.vm.photoMode ? '#F3D46A' : Color.Transparent).padding({ left: 20, right: 20 }).height(33)
            .enabled(!this.vm.recording && !this.vm.busy).id('mode_photo').onClick(() => { this.vm.setPhotoMode(true); })
          Button('视频').fontSize(14).fontColor(!this.vm.photoMode ? '#393223' : '#929083')
            .backgroundColor(!this.vm.photoMode ? '#F3D46A' : Color.Transparent).padding({ left: 20, right: 20 }).height(33)
            .enabled(!this.vm.recording && !this.vm.busy).id('mode_video').onClick(() => { this.vm.setPhotoMode(false); })
        }.height(49).padding({ bottom: 12 })
      }.width('100%').height('100%').constraintSize({ maxWidth: 720 }).backgroundColor('#FAF8F1')
      if (this.vm.menu !== '') { this.MenuPanel() }
    }.width('100%').height('100%').backgroundColor('#FAF8F1')
  }
}

@ComponentV2
struct LayoutIcon {
  @Param mode: number = 0;
  @Param iconSize: number = 24;
  build() {
    Image(this.mode === 0 ? $r('app.media.layout_0') : this.mode === 1 ? $r('app.media.layout_1') : this.mode === 2 ? $r('app.media.layout_2') : this.mode === 3 ? $r('app.media.layout_3') : this.mode === 4 ? $r('app.media.layout_4') : $r('app.media.layout_5')).width(this.iconSize).height(this.iconSize * 1.12)
  }
}
