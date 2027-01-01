import { Tokens } from '../../common/Tokens';

@CustomDialog
export struct HomeKeywordDialog {
  controller: CustomDialogController;
  onSave: (word: string) => boolean = () => false;
  @State private draft: string = '';

  private submit(): void {
    const word: string = this.draft.trim();
    if (word !== '' && this.onSave(word)) {
      this.controller.close();
    }
  }

  build() {
    Column({ space: 14 }) {
      Text('屏蔽关键词')
        .fontSize(20).fontWeight(FontWeight.Bold).fontColor(Tokens.fg)
      Text('按标题过滤推荐，支持 /正则/。可在「首页筛选」中管理。')
        .fontSize(14).fontColor(Tokens.dim).textAlign(TextAlign.Center)
      TextInput({ placeholder: '输入关键词', text: this.draft })
        .id('home_keyword_input')
        .backgroundColor(Tokens.surface2).fontColor(Tokens.fg).placeholderColor(Tokens.dim)
        .onChange((value: string) => { this.draft = value; })
        .onSubmit(() => { this.submit(); })
      Row({ space: 12 }) {
        Button('取消')
          .id('home_keyword_cancel')
          .layoutWeight(1).backgroundColor(Tokens.surface2).fontColor(Tokens.fg)
          .onClick(() => { this.controller.close(); })
        Button('确定')
          .id('home_keyword_confirm')
          .layoutWeight(1).backgroundColor(Tokens.accentStrong).fontColor(Tokens.accentInk)
          .enabled(this.draft.trim() !== '')
          .onClick(() => { this.submit(); })
      }.width('100%')
    }
    .padding(20).width('90%').constraintSize({ maxWidth: 400 })
    .borderRadius(24).backgroundColor(Tokens.surface)
  }
}
