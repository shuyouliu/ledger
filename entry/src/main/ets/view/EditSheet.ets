import { Store } from '../model/Store';
import { Entry, entryTags, EntryKind, Member, MemberInfo } from '../model/Types';
import { fmtDateTime, parseDateTimeText, parseInput } from '../model/Fmt';
import {
  COL_ACCENT, COL_ACCENT_BG, COL_BG, COL_CARD, COL_EXPENSE, COL_INCOME, COL_LINE,
  COL_SUB, COL_TEXT, FONT_BODY, FONT_SUB, FONT_TITLE, PAD
} from './Theme';

/**
 * 编辑浮层：金额、分类、备注、时间四项都能改。
 * 新建一条时也复用它（isNew = true）。
 * 金额由「收入 / 支出」分段按钮定符号，输入框只填数字。
 */
@Component
export struct EditSheet {
  src: Entry = { id: 0, cents: 0, cat: '', note: '', ts: 0, member: 'A', kind: 'expense' };
  cats: string[] = [];
  isNew: boolean = false;
  onSave: (e: Entry) => void = () => {
  };
  onCancel: () => void = () => {
  };
  @State amount: string = '';
  @State note: string = '';
  @State cat: string = '';
  @State time: string = '';
  @State err: string = '';
  @State member: Member = 'A';
  @State toMember: Member = '';
  @State entryKind: EntryKind = 'expense';
  /** 这条账挂的标签 */
  @State tags: string[] = [];
  /** 标签输入框里的临时内容 */
  @State tagDraft: string = '';
  /** 用户是否主动改过时间；没改就沿用原始秒级时间 */
  @State timeTouched: boolean = false;

  private pad2(n: number): string {
    return n < 10 ? '0' + n.toString() : n.toString();
  }

  aboutToAppear(): void {
    const abs: number = Math.abs(this.src.cents);
    const yuan: number = Math.floor(abs / 100);
    const fen: number = abs % 100;
    this.amount = this.isNew ? '' : (fen > 0 ? yuan + '.' + this.pad2(fen) : yuan.toString());
    this.member = this.src.member;
    this.toMember = (typeof this.src.toMember === 'string') ? this.src.toMember : '';
    this.entryKind = this.src.kind;
    this.note = this.src.note;
    this.cat = this.src.cat.length > 0 ? this.src.cat : (this.cats.length > 0 ? this.cats[0] : '');
    this.time = fmtDateTime(this.src.ts);
    this.tags = entryTags(this.src).slice();
    this.tagDraft = '';
    this.err = '';
  }

  private hasTag(t: string): boolean {
    return this.tags.indexOf(t) >= 0;
  }

  /** 点一下切换：有就去掉，没有就加上 */
  private toggleTag(t: string): void {
    const out: string[] = [];
    let had: boolean = false;
    for (let i = 0; i < this.tags.length; i++) {
      if (this.tags[i] === t) {
        had = true;
        continue;
      }
      out.push(this.tags[i]);
    }
    if (!had) {
      out.push(t);
    }
    this.tags = out;
  }

  private addTagDraft(): void {
    const name: string = this.tagDraft.trim();
    if (name.length === 0) {
      return;
    }
    if (this.tags.indexOf(name) < 0) {
      const out: string[] = this.tags.slice();
      out.push(name);
      this.tags = out;
    }
    this.tagDraft = '';
  }

  /** 可选的标签：全账目用过的 + 这条自己带的，去重 */
  private tagOptions(): string[] {
    const out: string[] = [];
    const used: string[] = Store.allTags();
    for (let i = 0; i < used.length; i++) {
      out.push(used[i]);
    }
    for (let i = 0; i < this.tags.length; i++) {
      if (out.indexOf(this.tags[i]) < 0) {
        out.push(this.tags[i]);
      }
    }
    return out;
  }

  /** 分类候选：当前分类若不在列表里（历史数据），补在最前，保证能选中 */
  private catOptions(): string[] {
    const out: string[] = [];
    if (this.cat.length > 0 && this.cats.indexOf(this.cat) < 0) {
      out.push(this.cat);
    }
    for (let i = 0; i < this.cats.length; i++) {
      if (out.indexOf(this.cats[i]) < 0) {
        out.push(this.cats[i]);
      }
    }
    return out;
  }

  private memberList(): MemberInfo[] {
    return Store.members();
  }

  /** 归属行标题 */
  private payerLabel(): string {
    if (this.entryKind === 'capital') {
      return '出资人';
    }
    if (this.entryKind === 'transfer') {
      return '从';
    }
    return '记在';
  }

  /** 输入框只留数字和一个小数点，符号由分段按钮控制 */
  private cleanAmount(v: string): string {
    let clean: string = v.replace(/[^0-9.]/g, '');
    const parts: string[] = clean.split('.');
    if (parts.length > 2) {
      clean = parts[0] + '.' + parts.slice(1).join('');
    }
    return clean;
  }

  private save(): void {
    const positive: boolean = this.entryKind === 'income' || this.entryKind === 'capital';
    const signed: string = (positive ? '+' : '-') + this.amount;
    const r = parseInput(signed);
    if (!r.ok) {
      this.err = r.err;
      return;
    }
    if (this.cat.length === 0) {
      this.err = '选一个分类';
      return;
    }
    // 时间只有用户主动改过才重新解析；否则沿用原记录的秒级时间，避免「改金额把秒改掉」
    let ts: number = this.src.ts;
    if (this.timeTouched) {
      ts = parseDateTimeText(this.time);
      if (ts < 0) {
        this.err = '时间写成 2026-12-08 14:05 这样';
        return;
      }
    }
    if (this.entryKind === 'transfer') {
      if (this.toMember.length === 0) {
        this.err = '选转给哪个合伙人';
        return;
      }
      if (this.toMember === this.member) {
        this.err = '不能转给自己';
        return;
      }
    }
    this.onSave({
      id: this.src.id,
      cents: r.cents,
      cat: this.cat,
      note: this.note.trim(),
      ts: ts,
      member: this.member,
      kind: this.entryKind,
      toMember: this.entryKind === 'transfer' ? this.toMember : '',
      tags: this.tags.slice()
    });
  }

  @Builder
  FieldLabel(text: string) {
    Text(text)
      .fontSize(FONT_SUB)
      .fontColor(COL_SUB)
      .width(52)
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

  /** 流水类型分段 */
  @Builder
  KindTab(label: string, k: EntryKind) {
    Text(label)
      .fontSize(FONT_BODY)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.entryKind === k ? Color.White : COL_SUB)
      .backgroundColor(this.entryKind === k ? COL_ACCENT : COL_BG)
      .layoutWeight(1)
      .height(38)
      .textAlign(TextAlign.Center)
      .borderRadius(10)
      .onClick(() => {
        this.entryKind = k;
        this.err = '';
      })
  }

  /** 常用金额快捷点选 */
  @Builder
  AmountChip(v: number) {
    Text(v.toString())
      .fontSize(FONT_SUB)
      .fontColor(COL_TEXT)
      .backgroundColor(COL_BG)
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .borderRadius(12)
      .margin({ right: 8, bottom: 8 })
      .onClick(() => {
        this.amount = v.toString();
        this.err = '';
      })
  }

  /** 标签：点一下加上/去掉；标签前面带井号，跟分类区分开 */
  @Builder
  TagChip(t: string) {
    Text('#' + t)
      .fontSize(FONT_SUB)
      .fontColor(this.hasTag(t) ? Color.White : COL_SUB)
      .backgroundColor(this.hasTag(t) ? COL_ACCENT : COL_BG)
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .borderRadius(12)
      .margin({ right: 8, bottom: 8 })
      .onClick(() => {
        this.toggleTag(t);
      })
  }

  /** 转账：转入合伙人选择 */
  @Builder
  ToMemberChip(mi: MemberInfo) {
    Text(mi.name)
      .fontSize(FONT_SUB)
      .fontColor(this.toMember === mi.id ? Color.White : COL_SUB)
      .backgroundColor(this.toMember === mi.id ? COL_ACCENT : COL_BG)
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .borderRadius(12)
      .margin({ right: 8 })
      .onClick(() => {
        this.toMember = mi.id;
        this.err = '';
      })
  }

  /** 归属选择：支出/收入=记在谁名下，出资=出资人，转账=转出方 */
  @Builder
  PayerChip(mi: MemberInfo) {
    Text(mi.name)
      .fontSize(FONT_SUB)
      .fontColor(this.member === mi.id ? Color.White : COL_SUB)
      .backgroundColor(this.member === mi.id ? COL_ACCENT : COL_BG)
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .borderRadius(12)
      .margin({ right: 8 })
      .onClick(() => {
        this.member = mi.id;
        this.err = '';
      })
  }

  build() {
    Column() {
      Text(this.isNew ? '记一笔' : '改一笔')
        .fontSize(FONT_TITLE)
        .fontColor(COL_TEXT)
        .width('100%')
        .margin({ bottom: 14 })

      // 流水类型
      Scroll() {
        Row() {
          this.KindTab('支出', 'expense')
          this.KindTab('收入', 'income')
          this.KindTab('出资', 'capital')
          this.KindTab('转账', 'transfer')
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .width('100%')
      .margin({ bottom: 12 })

      // 归属：记账人 / 出资人 / 转出方
      Row() {
        this.FieldLabel(this.payerLabel())
        Scroll() {
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(this.memberList(), (mi: MemberInfo) => {
              this.PayerChip(mi);
            }, (mi: MemberInfo) => 'p' + mi.id + '-' + mi.name)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .layoutWeight(1)
      }
      .width('100%')
      .margin({ bottom: 8 })

      if (this.entryKind === 'transfer') {
        Row() {
          this.FieldLabel('转给')
          Scroll() {
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(this.memberList(), (mi: MemberInfo) => {
                this.ToMemberChip(mi);
              }, (mi: MemberInfo) => mi.id + '-' + mi.name)
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .layoutWeight(1)
        }
        .width('100%')
        .margin({ bottom: 8 })
      }

      Row() {
        this.FieldLabel('金额')
        TextInput({ text: this.amount, placeholder: '金额，如 100.50' })
          .type(InputType.NUMBER_DECIMAL)
          .fontSize(FONT_BODY)
          .backgroundColor(COL_BG)
          .borderRadius(10)
          .layoutWeight(1)
          .onChange((v: string) => {
            this.amount = this.cleanAmount(v);
            this.err = '';
          })
      }
      .width('100%')
      .margin({ bottom: 8 })

      // 常用金额
      Scroll() {
        Flex({ wrap: FlexWrap.Wrap }) {
          this.AmountChip(10)
          this.AmountChip(20)
          this.AmountChip(50)
          this.AmountChip(100)
          this.AmountChip(200)
          this.AmountChip(500)
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .width('100%')
      .margin({ bottom: 12 })

      Row() {
        this.FieldLabel('分类')
        Scroll() {
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(this.catOptions(), (c: string) => {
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
        this.FieldLabel('标签')
        Column() {
          if (this.tagOptions().length > 0) {
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(this.tagOptions(), (t: string) => {
                this.TagChip(t);
              }, (t: string) => 'et-' + t + '-' + (this.hasTag(t) ? '1' : '0'))
            }
            .width('100%')
          }
          Row() {
            TextInput({ text: this.tagDraft, placeholder: '新标签，如 载具' })
              .fontSize(FONT_SUB)
              .backgroundColor(COL_BG)
              .borderRadius(10)
              .height(38)
              .layoutWeight(1)
              .enterKeyType(EnterKeyType.Done)
              .onChange((v: string) => {
                this.tagDraft = v;
              })
              .onSubmit(() => {
                this.addTagDraft();
              })
            Text('加上')
              .fontSize(FONT_SUB)
              .fontColor(COL_ACCENT)
              .padding({ left: 12, right: 4, top: 8, bottom: 8 })
              .onClick(() => {
                this.addTagDraft();
              })
          }
          .width('100%')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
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
            this.timeTouched = v !== fmtDateTime(this.src.ts);
            this.err = '';
          })
        Text('现在')
          .fontSize(FONT_SUB)
          .fontColor(COL_ACCENT)
          .margin({ left: 10 })
          .onClick(() => {
            this.time = fmtDateTime(Date.now());
            this.timeTouched = true;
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
