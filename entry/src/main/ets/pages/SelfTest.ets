@Entry
@ComponentV2
struct SelfTest {
  build() {
    Column({ space: 15 }) {
      Text('媒体管线自检').fontSize(23)
      Text('使用合成色块验证 GPU、编码、解码与存储。\n这不是摄像头实拍。').fontSize(15).textAlign(TextAlign.Center)
      Text('结果写入 selftest/result.json').fontSize(12)
    }.width('100%').height('100%').justifyContent(FlexAlign.Center).backgroundColor('#FAF8F1')
  }
}
