import { CameraViewModel, cameraViewModel, PresetViewModel } from '../viewmodel/CameraViewModel';

@ComponentV2
export struct SettingsScreen {
  @Param vm: CameraViewModel = cameraViewModel;
  @Event back: () => void = () => {};
  @Local presetName: string = '';

  @Builder
  SectionTitle(text: string) { Text(text).fontSize(13).fontColor('#969082').margin({ top: 22, bottom: 10 }).width('100%') }

  build() {
    Column() {
      Row() {
        Button('‹').padding(0).fontSize(32).width(42).height(46).backgroundColor(Color.Transparent).fontColor('#615B4F')
          .accessibilityText('返回拍摄').id('settings_back').onClick(() => { this.back(); })
        Text('设置与预设').fontSize(20).fontWeight(FontWeight.Medium).layoutWeight(1)
      }.height(60).padding({ left: 6, right: 20 }).width('100%')
      Scroll() {
        Column() {
          this.SectionTitle('拍摄偏好')
          Row() {
            Column({ space: 5 }) {
              Text('前摄镜像').fontSize(16).fontColor('#454238')
              Text('合并画面保持你熟悉的自拍方向').fontSize(12).fontColor('#939083')
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.vm.mirror }).selectedColor('#D5B653')
              .id('mirror_toggle').onChange((value: boolean) => { this.vm.changeMirror(value); })
          }.padding(17).backgroundColor('#FFFFFF').borderRadius(16).width('100%')
          Row() {
            Column({ space: 5 }) {
              Text('录制声音').fontSize(16).fontColor('#454238')
              Text('开始录像时申请麦克风权限').fontSize(12).fontColor('#939083')
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.vm.audio }).selectedColor('#D5B653')
              .id('audio_toggle').onChange((value: boolean) => { this.vm.changeAudio(value); })
          }.padding(17).backgroundColor('#FFFFFF').borderRadius(16).margin({ top: 8 }).width('100%')
          this.SectionTitle('边框与画中画')
          Column({ space: 12 }) {
            Row() { Text('边框宽度').fontSize(15).layoutWeight(1); Text(this.vm.border.toFixed(0)).fontSize(14).fontColor('#9D8545') }
            Slider({ value: this.vm.border, min: 0, max: 12, step: 1 }).selectedColor('#CFB75E').blockColor('#FFFFFF')
              .id('border_slider').onChange((value: number) => { this.vm.changeBorder(value); })
            Row({ space: 18 }) {
              Text('边框颜色').fontSize(15).layoutWeight(1)
              ForEach(['#FFFFFF', '#FFD44A', '#242424'], (color: string) => {
                Button().width(30).height(30).backgroundColor(color)
                  .border({ width: this.vm.borderColor === color ? 3 : 1, color: this.vm.borderColor === color ? '#B19A58' : '#E4E0D6' })
                  .id('border_color_' + color.substring(1)).accessibilityText(color === '#FFFFFF' ? '白色边框' : color === '#FFD44A' ? '黄色边框' : '黑色边框')
                  .onClick(() => { this.vm.changeColor(color); })
              }, (color: string) => color)
            }
            Row() { Text('画中画大小').fontSize(15).layoutWeight(1); Text(Math.round(this.vm.pipSize * 100).toString() + '%').fontSize(14).fontColor('#9D8545') }
            Slider({ value: this.vm.pipSize, min: 0.2, max: 0.55, step: 0.01 }).selectedColor('#CFB75E')
              .id('pip_size_slider').onChange((value: number) => { this.vm.changePipSize(value); })
            Row() { Text('分屏比例').fontSize(15).layoutWeight(1); Text(Math.round(this.vm.ratio * 100).toString() + '%').fontSize(14).fontColor('#9D8545') }
            Slider({ value: this.vm.ratio, min: 0.2, max: 0.8, step: 0.01 }).selectedColor('#CFB75E')
              .id('split_ratio_slider').onChange((value: number) => { this.vm.setRatio(value); })
          }.padding(18).backgroundColor('#FFFFFF').borderRadius(16).width('100%')
          this.SectionTitle('我的构图预设')
          Column({ space: 10 }) {
            TextInput({ placeholder: '给这套构图起个名字', text: this.presetName }).fontSize(14).height(44)
              .backgroundColor('#F6F4ED').maxLength(24).id('preset_name').onChange((value: string) => { this.presetName = value; })
            Button('保存当前构图').height(42).width('100%').fontSize(14).backgroundColor('#F0D57B').fontColor('#53482A')
              .id('save_preset').onClick(() => { void this.vm.savePreset(this.presetName); this.presetName = ''; })
            if (this.vm.presets.length === 0) { Text('保存比例、布局与边框，下次一键使用').fontSize(12).fontColor('#A39A85').padding(8) }
            ForEach(this.vm.presets, (preset: PresetViewModel) => {
              Row() {
                Button(preset.name).fontSize(14).fontColor('#605B4D').backgroundColor(Color.Transparent).layoutWeight(1)
                  .id('preset_use_' + preset.id).onClick(() => { void this.vm.usePreset(preset.id); })
                Button('删除').fontSize(12).fontColor('#A89D87').backgroundColor(Color.Transparent)
                  .id('preset_delete_' + preset.id).onClick(() => { void this.vm.deletePreset(preset.id); })
              }.width('100%')
            }, (preset: PresetViewModel) => preset.id)
          }.padding(16).backgroundColor('#FFFFFF').borderRadius(16).width('100%')
          Text(this.vm.message).fontSize(12).fontColor('#9D8545').padding(8).id('settings_message')
          this.SectionTitle('兼容与拍摄说明')
          Column({ space: 13 }) {
            Text('双摄是否可用，以当前设备为准').fontSize(15).fontWeight(FontWeight.Medium)
            Text('需要原生鸿蒙 API 18 及以上，并且设备向应用开放前后双摄。系统版本较低、无双摄组合或资源不足时，拍摄功能会显示不可用。').fontSize(12).fontColor('#878173').lineHeight(20)
            Text('照片使用真实前后预览画面取帧，并非两颗相机同时曝光的原始照片。画质受当前双摄预览能力限制。').fontSize(12).fontColor('#878173').lineHeight(20)
            Text('合并保存会记录分屏、边框与前摄镜像；分轨保存前后各一份原始素材，不应用分屏构图。分轨视频仅前摄文件带录音。').fontSize(12).fontColor('#878173').lineHeight(20)
            Text('切到后台会结束录像并释放相机。作品先保存在本机应用内，可在作品页另存系统相册；卸载应用会删除尚未另存的作品。').fontSize(12).fontColor('#878173').lineHeight(20)
          }.alignItems(HorizontalAlign.Start)
            .padding(18).backgroundColor('#EFEBDF').borderRadius(16).width('100%').id('compatibility_help')
          Text('双景相机  ·  SplitLens  1.0\n本地处理，无需账号').fontSize(11).fontColor('#B1A996').textAlign(TextAlign.Center).padding(25)
        }.alignItems(HorizontalAlign.Start).padding({ left: 22, right: 22, bottom: 20 }).width('100%').constraintSize({ maxWidth: 720 })
      }.width('100%').layoutWeight(1).scrollBar(BarState.Off)
    }.width('100%').height('100%').backgroundColor('#FAF8F1')
  }
}
