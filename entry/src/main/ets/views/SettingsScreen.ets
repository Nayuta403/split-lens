import { CameraViewModel, cameraViewModel, PresetViewModel } from '../viewmodel/CameraViewModel';

@ComponentV2
export struct SettingsScreen {
  @Param vm: CameraViewModel = cameraViewModel;
  @Event back: () => void = () => {};
  @Local presetName: string = '';

  private confirmDeletePreset(preset: PresetViewModel): void {
    this.getUIContext().showAlertDialog({ title: '删除这套预设？', message: '“' + preset.name + '”将从预设列表移除，当前构图保持不变。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '删除', action: () => { void this.vm.deletePreset(preset.id); } } });
  }

  @Builder
  SectionTitle(text: string) { Text(text).fontSize(13).fontWeight(FontWeight.Medium).fontColor('#716C60').margin({ top: 22, bottom: 10 }).width('100%') }

  build() {
    Column() {
      Row() {
        Button('‹').padding(0).fontSize(32).width(48).height(48).backgroundColor(Color.Transparent).fontColor('#615B4F')
          .accessibilityText('返回拍摄').id('settings_back').onClick(() => { this.back(); })
        Text('设置与预设').fontColor('#302E27').fontSize(22).fontWeight(FontWeight.Medium).layoutWeight(1)
      }.height(60).padding({ left: 6, right: 20 }).width('100%')
      Scroll() {
        Column() {
          Column({ space: 8 }) {
            Text('当前构图').fontSize(12).fontColor('#716C60')
            Text(this.vm.layoutName + '  ·  ' + this.vm.aspect).fontSize(20).fontWeight(FontWeight.Medium).fontColor('#302E27').id('current_composition')
            Text(this.vm.saveMode === 'merged' ? '合并保存 · 构图、边框与镜像写入成片' : '分轨保存 · 照片按构图区裁切，视频保留原始素材')
              .fontSize(12).fontColor('#716C60').lineHeight(20)
          }.alignItems(HorizontalAlign.Start).width('100%').padding(20).backgroundColor('#F5EBCB').borderRadius(20).margin({ top: 12 })
          this.SectionTitle('拍摄偏好')
          Row() {
            Column({ space: 5 }) {
              Text('前摄镜像').fontSize(16).fontColor('#454238')
              Text('合并画面保持你熟悉的自拍方向').fontSize(12).fontColor('#716C60')
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.vm.mirror }).selectedColor('#D5B653')
              .accessibilityText('前摄镜像，照片与合并视频生效').id('mirror_toggle').onChange((value: boolean) => { this.vm.changeMirror(value); })
          }.padding(17).backgroundColor('#FFFFFF').borderRadius(16).width('100%')
          Row() {
            Column({ space: 5 }) {
              Text('录制声音').fontSize(16).fontColor('#454238')
              Text('开始录像时申请麦克风权限').fontSize(12).fontColor('#716C60')
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.vm.audio }).selectedColor('#D5B653')
              .accessibilityText('录制声音').id('audio_toggle').onChange((value: boolean) => { this.vm.changeAudio(value); })
          }.padding(17).backgroundColor('#FFFFFF').borderRadius(16).margin({ top: 8 }).width('100%')
          this.SectionTitle('构图微调')
          Column({ space: 12 }) {
            Row() { Text('边框宽度').fontSize(15).layoutWeight(1); Text(this.vm.border.toFixed(0) + ' px').fontSize(14).fontColor('#80651F') }
            Slider({ value: this.vm.border, min: 0, max: 12, step: 1 }).selectedColor('#CFB75E').blockColor('#FFFFFF')
              .accessibilityText('边框宽度').id('border_slider').onChange((value: number) => { this.vm.changeBorder(value); })
            Row({ space: 10 }) {
              Text('边框颜色').fontSize(15).layoutWeight(1)
              ForEach(['#FFFFFF', '#FFD44A', '#242424'], (color: string) => {
                Button() {
                  Column().width(28).height(28).backgroundColor(color)
                    .border({ color: this.vm.borderColor === color ? '#957528' : '#D7D0C0', width: this.vm.borderColor === color ? 3 : 1 }).borderRadius(14)
                }.width(44).height(44).backgroundColor(Color.Transparent)
                  .id('border_color_' + color.substring(1)).accessibilityText(color === '#FFFFFF' ? '白色边框' : color === '#FFD44A' ? '黄色边框' : '黑色边框')
                  .onClick(() => { this.vm.changeColor(color); })
              }, (color: string) => color)
            }
            if (this.vm.layout === 2 || this.vm.layout === 3) {
              Row() { Text('画中画大小').fontSize(15).fontColor('#302E27').layoutWeight(1); Text(Math.round(this.vm.pipSize * 100).toString() + '%').fontSize(14).fontColor('#80651F') }
              Slider({ value: this.vm.pipSize, min: 0.2, max: 0.55, step: 0.01 }).selectedColor('#CFB75E')
                .accessibilityText('画中画大小').id('pip_size_slider').onChange((value: number) => { this.vm.changePipSize(value); })
              Text('回到取景画面，拖动小窗调整位置').fontSize(12).fontColor('#716C60').width('100%')
            } else {
              Row() { Text('分屏比例').fontSize(15).fontColor('#302E27').layoutWeight(1); Text(Math.round(this.vm.ratio * 100).toString() + '%').fontSize(14).fontColor('#80651F') }
              Slider({ value: this.vm.ratio, min: 0.2, max: 0.8, step: 0.01 }).selectedColor('#CFB75E')
                .accessibilityText('分屏比例').id('split_ratio_slider').onChange((value: number) => { this.vm.setRatio(value); })
              Text('回到取景画面，拖动分割线调整比例').fontSize(12).fontColor('#716C60').width('100%')
            }
          }.padding(18).backgroundColor('#FFFFFF').borderRadius(16).width('100%')
          this.SectionTitle('我的构图预设')
          Column({ space: 10 }) {
            TextInput({ placeholder: '给这套构图起个名字', text: this.presetName }).fontSize(14).height(44)
              .backgroundColor('#F6F4ED').maxLength(24).id('preset_name').onChange((value: string) => { this.presetName = value; })
            Button('保存当前构图').height(48).width('100%').fontSize(14).backgroundColor('#F0D57B').fontColor('#53482A')
              .id('save_preset').onClick(() => { void this.vm.savePreset(this.presetName); this.presetName = ''; })
            if (this.vm.presets.length === 0) { Text('保存比例、布局与边框，下次一键使用').fontSize(12).fontColor('#716C60').padding(8) }
            ForEach(this.vm.presets, (preset: PresetViewModel) => {
              Column({ space: 4 }) {
                Text(preset.name).fontSize(16).fontColor('#302E27').fontWeight(FontWeight.Medium).width('100%')
                Row({ space: 10 }) {
                  Button('应用这套构图').fontSize(13).height(44).fontColor('#635021').backgroundColor('#F7EDCF').layoutWeight(1)
                    .accessibilityText('应用预设，' + preset.name).id('preset_use_' + preset.id).onClick(() => { void this.vm.usePreset(preset.id); })
                  Button('删除').fontSize(13).height(44).width(64).fontColor('#98604F').backgroundColor(Color.Transparent)
                    .accessibilityText('删除预设，' + preset.name).id('preset_delete_' + preset.id).onClick(() => { this.confirmDeletePreset(preset); })
                }.width('100%')
              }.width('100%').padding({ top: 12, bottom: 4 })
            }, (preset: PresetViewModel) => preset.id)
          }.padding(16).backgroundColor('#FFFFFF').borderRadius(16).width('100%')
          Text(this.vm.message).fontSize(12).fontColor('#80651F').padding(8).id('settings_message')
          this.SectionTitle('兼容与拍摄说明')
          Column({ space: 13 }) {
            Text('双摄是否可用，以当前设备为准').fontSize(15).fontWeight(FontWeight.Medium)
            Text('需要原生鸿蒙 API 18 及以上，并且设备向应用开放前后双摄。系统版本较低、无双摄组合或资源不足时，拍摄功能会显示不可用。').fontSize(12).fontColor('#716C60').lineHeight(20)
            Text('照片使用真实前后预览画面取帧，并非两颗相机同时曝光的原始照片。画质受当前双摄预览能力限制。').fontSize(12).fontColor('#716C60').lineHeight(20)
            Text('合并保存记录构图、边框与镜像。分轨照片保留各自构图区裁切与前摄镜像；圆形、斜分导出各自的矩形素材，不带遮罩和边框。分轨视频保留原始画面，仅前摄文件带录音。').fontSize(12).fontColor('#716C60').lineHeight(20)
            Text('切到后台会结束录像并释放相机。作品先保存在本机应用内，可在作品页另存系统相册；卸载应用会删除尚未另存的作品。').fontSize(12).fontColor('#716C60').lineHeight(20)
          }.alignItems(HorizontalAlign.Start)
            .padding(18).backgroundColor('#EFEBDF').borderRadius(16).width('100%').id('compatibility_help')
          Text('双景相机  ·  SplitLens  1.1\n本地处理，无需账号').fontSize(11).fontColor('#716C60').textAlign(TextAlign.Center).padding(25)
        }.alignItems(HorizontalAlign.Start).padding({ left: 22, right: 22, bottom: 20 }).width('100%').constraintSize({ maxWidth: 720 })
      }.width('100%').layoutWeight(1).scrollBar(BarState.Off)
    }.width('100%').height('100%').backgroundColor('#FAF8F1')
  }
}
