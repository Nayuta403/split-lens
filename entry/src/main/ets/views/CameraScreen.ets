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
  ToolbarButton(panel: string) {
    Button() {
      Column({ space: 4 }) {
        Text(panel === 'quality' ? '画质' : panel === 'aspect' ? '画幅' : panel === 'layout' ? '构图' : '保存')
          .fontSize(11).fontColor('#716C60')
        Row({ space: 4 }) {
          if (panel === 'layout') { LayoutIcon({ mode: this.vm.layout, iconSize: 15 }) }
          Text(panel === 'aspect' ? this.vm.aspect : panel === 'save' ? (this.vm.saveMode === 'merged' ? '合并' : '分轨') :
            panel === 'layout' ? ['上下', '左右', '画中画', '圆形', '斜分', '反斜分'][this.vm.layout] :
            (this.vm.quality === 2160 ? '4K' : this.vm.quality === 1080 ? '1080P' : '720P'))
            .fontSize(14).fontWeight(FontWeight.Medium).fontColor('#302E27')
          Text('⌄').fontSize(12).fontColor('#716C60')
        }
      }
    }.type(ButtonType.Normal).backgroundColor(this.vm.menu === panel ? '#F7E8B0' : '#F0EDE4')
      .borderRadius(14).height(58).layoutWeight(1).padding(4)
      .id(panel + '_menu').accessibilityText(panel === 'layout' ? '构图，' + this.vm.layoutName :
        panel === 'quality' ? '画质，' + this.vm.quality.toString() + 'P' : panel === 'aspect' ? '画幅，' + this.vm.aspect :
        '保存方式，' + (this.vm.saveMode === 'merged' ? '合并保存' : '分轨保存'))
      .onClick(() => { this.vm.menu = this.vm.menu === panel ? '' : panel; })
      .enabled(!this.vm.busy && (!this.vm.recording || panel === 'layout'))
  }

  @Builder
  Unavailable() {
    Scroll() {
      Column({ space: this.previewHeight < 280 ? 10 : 18 }) {
        if (this.previewHeight >= 280) {
          Stack() {
            Rect().width(76).height(76).radius(25).fill('#E7E0CB')
            LayoutIcon({ mode: this.vm.layout, iconSize: 32 })
          }
        }
        Text(this.vm.state === 'starting' ? '正在连接相机' : this.vm.permissionDenied ? '允许相机访问，开始同框' : '双摄暂不可用')
          .fontSize(this.previewHeight < 280 ? 17 : 22).fontWeight(FontWeight.Medium).fontColor('#302E27')
          .textAlign(TextAlign.Center).id('availability_title')
        Text(this.vm.reason || '返回拍摄页后将重新检测相机')
          .fontSize(13).fontColor('#716C60').textAlign(TextAlign.Center).lineHeight(21).id('availability_reason')
        if (this.vm.state !== 'starting') {
          Button(this.vm.permissionDenied ? '允许相机访问' : '重新检测')
            .fontSize(14).fontColor('#423820').backgroundColor('#F3D46A').height(44).padding({ left: 28, right: 28 })
            .id('retry_camera').onClick(() => {
              if (this.vm.permissionDenied) { void this.vm.openPermissionSettings(); } else { void this.vm.retry(); }
            })
          if (this.previewHeight >= 280) {
            Button('先选一套构图  ›').height(44).fontSize(13).fontColor('#655A38').backgroundColor(Color.Transparent)
              .id('explore_layouts').onClick(() => { this.vm.menu = 'layout'; })
            Text('构图与预设仍可使用，拍摄需设备支持').fontSize(12).fontColor('#716C60').textAlign(TextAlign.Center)
          }
        } else { LoadingProgress().width(28).height(28).color('#8C7125') }
      }.width('100%').padding(this.previewHeight < 280 ? 14 : 26)
    }.width('100%').height('100%').scrollBar(BarState.Off).backgroundColor('#F0EDE3').id('unavailable_panel')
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
              Button() {
                Text(level.toString() + '×').fontSize(12).maxLines(1)
                  .fontColor(this.vm.zoom === level ? '#FFD44A' : '#FFFFFF').textAlign(TextAlign.Center)
              }.padding(0).type(ButtonType.Circle)
                .backgroundColor(this.vm.zoom === level ? '#CE222222' : '#70535249').width(44).height(44)
                .id('zoom_' + level.toString()).accessibilityText('后置变焦 ' + level.toString() + ' 倍')
                .onClick(() => { this.vm.setZoom(level); })
            }, (level: number) => level.toString())
            Button('⇄').fontSize(24).width(44).height(44).fontColor(Color.White).backgroundColor('#70535249')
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
    }.width(this.previewWidth).height(this.previewHeight).backgroundColor('#F1EEE5').clip(true)
      .id('viewfinder')
      .gesture(PanGesture({ direction: PanDirection.All }).onActionStart(() => {
        this.dragRatio = this.vm.ratio; this.dragX = this.vm.pipX; this.dragY = this.vm.pipY;
      }).onActionUpdate((event: GestureEvent) => {
        if (this.vm.busy || !this.vm.available) { return; }
        if (this.vm.layout === 2 || this.vm.layout === 3) {
          this.vm.movePip(this.dragX + event.offsetX / this.previewWidth, this.dragY + event.offsetY / this.previewHeight);
        } else {
          const dx: number = event.offsetX / this.previewWidth;
          const dy: number = event.offsetY / this.previewHeight;
          const delta: number = this.vm.layout === 1 ? dx : this.vm.layout === 4 ? (dy - dx) / 2 :
            this.vm.layout === 5 ? (dx + dy) / 2 : dy;
          this.vm.setRatio(this.dragRatio + delta);
        }
      }))
  }

  @Builder
  MenuPanel() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column().width('100%').height('100%').backgroundColor('#66000000').id('dismiss_menu')
        .onClick(() => { this.vm.menu = ''; })
      Scroll() {
        Column({ space: 12 }) {
          Row() {
            Column({ space: 5 }) {
              Text(this.vm.menu === 'layout' ? '选择构图' : this.vm.menu === 'save' ? '保存方式' : this.vm.menu === 'aspect' ? '画面比例' : '画质')
                .fontSize(22).fontWeight(FontWeight.Medium).fontColor('#302E27')
              Text(this.vm.menu === 'layout' ? '让你和眼前，各有一席' : this.vm.menu === 'save' ? '按成片用途选择' :
                this.vm.menu === 'aspect' ? (!this.vm.photoMode && this.vm.saveMode === 'separate' ? '分轨视频保留原始比例，照片按构图区裁切' : '预览与照片使用相同画幅') :
                (this.vm.photoMode ? '照片从双路预览取帧，受设备能力限制' : '仅可选择当前双摄组合支持的画质'))
                .fontSize(12).fontColor('#716C60').lineHeight(18)
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            Button('×').padding(0).fontSize(27).width(44).height(44).backgroundColor('#F0EDE4').fontColor('#625C50')
              .id('close_menu').accessibilityText('关闭菜单').onClick(() => { this.vm.menu = ''; })
          }.width('100%').margin({ bottom: 8 })
          if (this.vm.menu === 'layout') {
            ForEach([[0, 1], [4, 5], [2, 3]], (row: number[]) => {
              Row({ space: 12 }) {
                ForEach(row, (mode: number) => {
                  Button() {
                    Column({ space: 10 }) {
                      Row() {
                        LayoutIcon({ mode: mode, iconSize: 32 })
                        Blank()
                        Text(mode === this.vm.layout ? '✓' : '').fontSize(19).fontColor('#7B5B0C')
                      }.width('100%')
                      Text(['上下分屏', '左右分屏', '矩形画中画', '圆形画中画', '对角线 ↘', '对角线 ↙'][mode])
                        .fontSize(14).fontColor('#302E27').fontWeight(mode === this.vm.layout ? FontWeight.Medium : FontWeight.Normal)
                    }.width('100%').alignItems(HorizontalAlign.Start).padding(15)
                  }.layoutWeight(1).type(ButtonType.Normal)
                    .border({ width: 1.5, color: mode === this.vm.layout ? '#B49336' : '#E6E0D3' }).borderRadius(16)
                    .backgroundColor(mode === this.vm.layout ? '#FBF0C8' : '#FFFFFF')
                    .id('layout_' + mode.toString()).accessibilityText(['上下分屏', '左右分屏', '矩形画中画', '圆形画中画', '对角线向右', '对角线向左'][mode] + (mode === this.vm.layout ? '，已选中' : ''))
                    .onClick(() => { this.vm.setLayout(mode); this.vm.menu = ''; })
                }, (mode: number) => mode.toString())
              }.width('100%')
            }, (row: number[]) => row[0].toString())
            Text(this.vm.saveMode === 'separate' ? (this.vm.photoMode ? '分轨照片保留各自构图区的裁切，去除分割遮罩与边框' : '分轨视频保留原始素材，构图仅影响预览') : '拍摄时可拖动分割线或小窗，微调构图')
              .fontSize(12).fontColor('#716C60').lineHeight(19).width('100%').padding({ top: 6 })
          } else if (this.vm.menu === 'save') {
            CameraOption({ label: '合并保存', detail: '一份同框成片，保留构图、边框与镜像', selected: this.vm.saveMode === 'merged',
              optionId: 'save_merged', action: () => { this.vm.changeSaveMode('merged'); this.vm.menu = ''; } })
            CameraOption({ label: '分轨保存', detail: this.vm.photoMode ? '前后各一张，按构图区裁切，不加遮罩与边框' : '前后各一份原始视频，不应用构图裁切与边框', selected: this.vm.saveMode === 'separate',
              available: this.vm.photoMode || this.vm.canSeparate, optionId: 'save_separate', action: () => { this.vm.changeSaveMode('separate'); this.vm.menu = ''; } })
            if (!this.vm.photoMode) {
              Text(this.vm.canSeparate ? '分轨视频仅前摄文件包含录音' : '当前设备未提供可用的分轨录像能力')
                .fontSize(12).fontColor('#716C60').lineHeight(19).width('100%')
            }
          } else if (this.vm.menu === 'aspect') {
            ForEach(['9:16', '3:4', '1:1', '16:9'], (aspect: string) => {
              CameraOption({ label: aspect, detail: aspect === '9:16' ? '竖屏 · 全屏记录' : aspect === '3:4' ? '经典 · 日常照片' :
                aspect === '1:1' ? '方形 · 简洁构图' : '横幅 · 宽阔场景', selected: this.vm.aspect === aspect,
                optionId: 'aspect_' + aspect.replace(':', '_'), action: () => { void this.vm.changeAspect(aspect); this.vm.menu = ''; } })
            }, (aspect: string) => aspect)
          } else {
            ForEach([720, 1080, 2160], (quality: number) => {
              CameraOption({ label: quality === 2160 ? '4K · 2160P' : quality.toString() + 'P',
                detail: this.vm.qualityChoices.includes(quality) ? (quality === 720 ? '日常记录 · 文件更小' : '更多细节 · 文件更大') :
                  (this.vm.supportedQualities.length === 0 ? '双摄连接后检测可用画质' : '当前拍摄方式不支持'),
                selected: this.vm.quality === quality, available: this.vm.qualityChoices.includes(quality),
                optionId: 'quality_' + quality.toString(), action: () => { void this.vm.changeQuality(quality); this.vm.menu = ''; } })
            }, (quality: number) => quality.toString())
          }
        }.width('100%').padding(22)
      }.width('100%').constraintSize({ maxWidth: 560, maxHeight: '78%' }).scrollBar(BarState.Off)
        .backgroundColor('#FFFDF7').borderRadius({ topLeft: 28, topRight: 28 }).clip(true)
    }.width('100%').height('100%').id('camera_menu')
  }

  build() {
    Stack() {
      Column() {
        Row() {
          Text('双景').fontSize(23).fontWeight(FontWeight.Medium).fontColor('#302E27')
          Text('SPLITLENS').fontSize(10).letterSpacing(2).fontColor('#716C60').margin({ left: 10 }).layoutWeight(1)
          Text(this.vm.recording ? '正在录像' : this.vm.available ? '双摄已就绪' : this.vm.busy ? '连接中' : '等待双摄')
            .fontSize(11).fontColor(this.vm.available ? '#3F674C' : '#716C60')
        }.height(38).width('100%').padding({ left: 22, right: 22 })
        Row({ space: 8 }) {
          this.ToolbarButton('quality')
          this.ToolbarButton('aspect')
          this.ToolbarButton('layout')
          this.ToolbarButton('save')
        }.width('100%').padding({ left: 16, right: 16, bottom: 12 })
        Stack() { this.Viewfinder() }.width('100%').layoutWeight(1).padding({ left: 16, right: 16 })
          .onAreaChange((_old: Area, area: Area) => {
            this.areaWidth = Math.max(100, Number(area.width) - 32);
            this.areaHeight = Math.max(100, Number(area.height));
          })
        Text(!this.vm.photoMode && this.vm.saveMode === 'separate' && !this.vm.canSeparate ? '当前设备不支持分轨录像，请选择合并保存' : this.vm.message || (this.vm.saveMode === 'separate' ? (this.vm.photoMode ? '分轨照片 · 按构图区分别保存' : '分轨视频 · 前后各一份原始素材') :
          this.vm.available ? (this.vm.photoMode ? '双路预览取帧 · 画质受预览能力限制' : '拖动分割线或小窗，调整构图') : '记录眼前，也记录你'))
          .fontSize(12).fontColor('#716C60').maxLines(2).textAlign(TextAlign.Center).constraintSize({ minHeight: 38 })
          .padding({ left: 20, right: 20, top: 7, bottom: 7 }).id('camera_message')
        Row({ space: 4 }) {
          Button('照片').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.vm.photoMode ? '#302E27' : '#716C60')
            .backgroundColor(this.vm.photoMode ? '#F3D46A' : Color.Transparent).width(80).height(44)
            .enabled(!this.vm.recording && !this.vm.busy).id('mode_photo').onClick(() => { this.vm.setPhotoMode(true); })
          Button('视频').fontSize(14).fontWeight(FontWeight.Medium).fontColor(!this.vm.photoMode ? '#302E27' : '#716C60')
            .backgroundColor(!this.vm.photoMode ? '#F3D46A' : Color.Transparent).width(80).height(44)
            .enabled(!this.vm.recording && !this.vm.busy).id('mode_video').onClick(() => { this.vm.setPhotoMode(false); })
        }.padding(4).backgroundColor('#F0EDE4').borderRadius(30)
        Row() {
          Button() {
            Column({ space: 7 }) {
              if (this.vm.lastThumbnail) { Image('file://' + this.vm.lastThumbnail).width(32).height(32).objectFit(ImageFit.Cover).borderRadius(9) }
              else { Image($r('app.media.icon_library')).width(25).height(25) }
              Text('作品').fontSize(12).fontColor('#625C50')
            }
          }.width(64).height(72).backgroundColor(Color.Transparent).id('open_library').accessibilityText('查看作品')
            .enabled(!this.vm.busy && !this.vm.recording).onClick(() => { this.openLibrary(); })
          Blank()
          Button() {
            Stack() {
              Column().width(78).height(78).border({ width: 2, color: this.vm.available ? '#95804A' : '#C9C2B1' }).borderRadius(39)
              if (this.vm.recording) { Rect().width(29).height(29).radius(7).fill('#D94B42') }
              else { Column().width(64).height(64).backgroundColor(this.vm.photoMode ? '#FFFFFF' : '#D94B42').borderRadius(32) }
            }
          }.width(88).height(88).backgroundColor(Color.Transparent).id('shutter').accessibilityText(this.vm.recording ? '停止录像' : this.vm.photoMode ? '拍照' : '开始录像')
            .enabled(this.vm.available && !this.vm.busy && (this.vm.recording || this.vm.photoMode || this.vm.saveMode === 'merged' || this.vm.canSeparate)).opacity(this.vm.available ? 1 : 0.5).onClick(() => { void this.vm.shutter(); })
          Blank()
          Button() {
            Column({ space: 7 }) {
              Image($r('app.media.icon_settings')).width(25).height(25)
              Text('设置').fontSize(12).fontColor('#625C50')
            }
          }.width(64).height(72).backgroundColor(Color.Transparent).id('open_settings').accessibilityText('设置与预设')
            .enabled(!this.vm.busy && !this.vm.recording).onClick(() => { this.openSettings(); })
        }.padding({ left: 28, right: 28 }).height(100).width('100%')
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


@ComponentV2
struct CameraOption {
  @Param label: string = '';
  @Param detail: string = '';
  @Param selected: boolean = false;
  @Param available: boolean = true;
  @Param optionId: string = '';
  @Event action: () => void = () => {};

  @Builder
  Content() {
    Row({ space: 12 }) {
      Column({ space: 6 }) {
        Text(this.label).fontSize(16).fontWeight(this.selected ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.available ? '#302E27' : '#716C60')
        if (this.detail !== '') { Text(this.detail).fontSize(12).fontColor('#716C60').lineHeight(19) }
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      if (!this.available) { Text('不可用').fontSize(11).fontColor('#716C60') }
      else if (this.selected) { Text('✓').fontSize(20).fontColor('#7B5B0C') }
    }.width('100%').padding(16)
  }

  build() {
    if (this.available) {
      Button() { this.Content() }
        .type(ButtonType.Normal).backgroundColor(this.selected ? '#FBF0C8' : '#F2EFE7')
        .border({ width: 1, color: this.selected ? '#B49336' : Color.Transparent })
        .borderRadius(16).width('100%').constraintSize({ minHeight: 58 })
        .id(this.optionId).accessibilityText(this.label + '，' + this.detail + (this.selected ? '，已选中' : ''))
        .onClick(() => { this.action(); })
    } else {
      // Non-interactive explanatory row keeps the reason readable instead of Button's disabled opacity.
      Column() { this.Content() }
        .backgroundColor('#F2EFE7').borderRadius(16).width('100%').constraintSize({ minHeight: 58 })
        .id(this.optionId).accessibilityText(this.label + '，' + this.detail + '，不可用')
    }
  }
}
