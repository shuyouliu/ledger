import { Entry } from '../model/Types';
import { fmtDateTime, fmtSigned, parseDateTimeText, parseInput } from '../model/Fmt';
import {
  COL_ACCENT, COL_ACCENT_BG, COL_BG, COL_CARD, COL_EXPENSE, COL_LINE,
  COL_SUB, COL_TEXT, FONT_BODY, FONT_SUB, FONT_TITLE, PAD
} from './Theme';

/**
 * 编辑浮层：金额、分类、备注、时间四项都能改。
 * 新建一条时也复用它（isNew = true）。
 */
@Component
export struct EditSheet {
  @Prop src: Entry;
  @Prop cats: string[];
  @Prop isNew: boolean;
  onSave: (e: Entry) => void = () => {
  };
  onCancel: () => void = () => {
  };
  @State amount: string = '';
  @State note: string = '';
  @State cat: string = '';
  @State time: string = '';
  @State err: string = '';

  aboutToAppear(): void {
    this.amount = this.isNew ? '' : fmtSigned(this.src.cents);
    this.note = this.src.note;
    this.cat = this.src.cat.length > 0 ? this.src.cat : (this.cats.length > 0 ? this.cats[0] : '');
    this.time = fmtDateTime(this.src.ts);
    this.err = '';
  }

  private save(): void {
    const r = parseInput(this.amount);
    if (!r.ok) {
      this.err = r.err;
      return;
    }
    if (this.cat.length === 0) {
      this.err = '选一个分类';
      return;
    }
    const ts: number = parseDateTimeText(this.time);
    if (ts < 0) {
      this.err = '时间写成 2026-12-08 14:05 这样';
      return;
    }
    this.onSave({
      id: this.src.id,
      cents: r.cents,
      cat: this.cat,
      note: this.note.trim(),
      ts: ts
    });
  }

  @Builder
  FieldLabel(text: string) {
    Text(text)
      .fontSize(FONT_SUB)
      .fontColor(COL_SUB)
      .width(44)
  }

  @Builder
  CatChip(name: string) {
    Text(name)
      .fontSize(FONT_BODY)
      .fontColor(this.cat === name ? COL_ACCENT : COL_TEXT)
      .backgroundColor(this.cat === name ? COL_ACCENT_BG : COL_BG)
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .borderRadius(14)
      .margin({ right: 8, bottom: 8 })
      .onClick(() => {
        this.cat = name;
      })
  }

  build() {
    Column() {
      Text(this.isNew ? '记一笔' : '改一笔')
        .fontSize(FONT_TITLE)
        .fontColor(COL_TEXT)
        .width('100%')
        .margin({ bottom: 14 })

      Row() {
        this.FieldLabel('金额')
        TextInput({ text: this.amount, placeholder: '-1000 或 +100' })
          .fontSize(FONT_BODY)
          .backgroundColor(COL_BG)
          .borderRadius(10)
          .layoutWeight(1)
          .onChange((v: string) => {
            this.amount = v;
            this.err = '';
          })
      }
      .width('100%')
      .margin({ bottom: 12 })

      Row() {
        this.FieldLabel('分类')
        Scroll() {
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(this.cats, (c: string) => {
              this.CatChip(c);
            }, (c: string) => c)
          }
        }
        .scrollable(ScrollDirection.Vertical)
        .constraintSize({ maxHeight: 120 })
        .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .margin({ bottom: 4 })

      Row() {
        this.FieldLabel('备注')
        TextInput({ text: this.note, placeholder: '可以带空格' })
          .fontSize(FONT_BODY)
          .backgroundColor(COL_BG)
          .borderRadius(10)
          .layoutWeight(1)
          .onChange((v: string) => {
            this.note = v;
          })
      }
      .width('100%')
      .margin({ bottom: 12 })

      Row() {
        this.FieldLabel('时间')
        TextInput({ text: this.time, placeholder: '2026-12-08 14:05' })
          .fontSize(FONT_BODY)
          .backgroundColor(COL_BG)
          .borderRadius(10)
          .layoutWeight(1)
          .onChange((v: string) => {
            this.time = v;
            this.err = '';
          })
        Text('现在')
          .fontSize(FONT_SUB)
          .fontColor(COL_ACCENT)
          .margin({ left: 10 })
          .onClick(() => {
            this.time = fmtDateTime(Date.now());
            this.err = '';
          })
      }
      .width('100%')
      .margin({ bottom: 8 })

      if (this.err.length > 0) {
        Text(this.err)
          .fontSize(FONT_SUB)
          .fontColor(COL_EXPENSE)
          .width('100%')
          .margin({ bottom: 8 })
      }

      Divider().color(COL_LINE).margin({ top: 4, bottom: 12 })

      Row() {
        Button('取消')
          .type(ButtonType.Normal)
          .fontColor(COL_SUB)
          .backgroundColor(COL_BG)
          .layoutWeight(1)
          .onClick(() => {
            this.onCancel();
          })
        Button('保存')
          .backgroundColor(COL_ACCENT)
          .layoutWeight(1)
          .margin({ left: 10 })
          .onClick(() => {
            this.save();
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding(PAD + 4)
    .backgroundColor(COL_CARD)
    .borderRadius({ topLeft: 20, topRight: 20 })
  }
}
