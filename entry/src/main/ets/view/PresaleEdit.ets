import { fmtIsoDate, fmtMoneyGroup, parseIsoDate } from '../model/BillFmt';
import { PresaleDb } from '../model/PresaleDb';
import { Presale, PresaleItem, PresaleState, emptyItem } from '../model/PresaleTypes';
import {
  COL_ACCENT, COL_ACCENT_BG, COL_BG, COL_CARD, COL_INCOME, COL_LINE, COL_SUB, COL_TEXT, COL_WARN,
  FONT_BIG, FONT_BODY, FONT_SUB, PAD, RADIUS
} from './Theme';

/** 编辑时的一期，key 只给列表用，避免删中间一行后输入框内容串位 */
interface Draft {
  key: number;
  dueText: string;
  amountText: string;
  seq: number;
  state: PresaleState;
  /** 已收金额（分），部分收款时小于应收 */
  paid: number;
  /** 这期收到的流水 id 列表 */
  entryList: number[];
  entryId: number;
}

/**
 * 新建 / 编辑一张预收单。
 *
 * 一期一行：日期 + 金额。日期直接按 2026-12-26 打，也可以点「明天 / 下月 / 下下月」快填；
 * 手机上不弹日历选择器，少一层兼容风险，也快。
 */
@Component
export struct PresaleEdit {
  /** 空表示新建 */
  srcId: number = 0;
  onBack: () => void = () => {
  };
  onSaved: (id: number, isNew: boolean) => void = () => {
  };
  @State customer: string = '';
  @State note: string = '';
  @State items: Draft[] = [];
  @State err: string = '';
  @State totalText: string = '0.00';
  private keySeq: number = 1;

  aboutToAppear(): void {
    if (this.srcId > 0) {
      const p: Presale | null = PresaleDb.get(this.srcId);
      if (p !== null) {
        this.customer = p.customer;
        this.note = p.note;
        const out: Draft[] = [];
        for (let i = 0; i < p.items.length; i++) {
          const it: PresaleItem = p.items[i];
          out.push({
            key: this.keySeq++,
            dueText: fmtIsoDate(it.due),
            amountText: PresaleEdit.centsToText(it.cents),
            seq: it.seq,
            state: it.state,
            paid: it.paid,
            entryList: it.entryList,
            entryId: it.entryId
          });
        }
        this.items = out;
      }
      this.recalc();
    } else {
      this.items = [
        this.fresh(1, Date.now() + 86400000),
        this.fresh(2, PresaleEdit.nextMonth(1)),
        this.fresh(3, PresaleEdit.nextMonth(2))
      ];
    }
  }

  private fresh(seq: number, ts: number): Draft {
    return {
      key: this.keySeq++, dueText: fmtIsoDate(ts), amountText: '', seq: seq,
      state: 'pending', paid: 0, entryList: [], entryId: 0
    };
  }

  /** 往后 n 个月的今天，取当月 1 号再加，避免 31 号溢出 */
  private static nextMonth(n: number): number {
    const d: Date = new Date();
    const y: number = d.getFullYear();
    const m: number = d.getMonth() + n;
    const day: number = d.getDate();
    const last: number = new Date(y, m + 1, 0).getDate();
    return new Date(y, m, Math.min(day, last), 12, 0, 0, 0).getTime();
  }

  private static centsToText(cents: number): string {
    if (cents <= 0) {
      return '';
    }
    const yuan: number = Math.floor(cents / 100);
    const fen: number = cents % 100;
    return fen === 0 ? yuan.toString() : yuan.toString() + '.' + (fen < 10 ? '0' + fen.toString() : fen.toString());
  }

  /** "7000" / "7000.5" → 分；非法返回 -1 */
  private static textToCents(s: string): number {
    const t: string = s.trim();
    if (t.length === 0) {
      return 0;
    }
    const m: RegExpExecArray | null = /^(\d+)(?:\.(\d{1,2}))?$/.exec(t);
    if (m === null) {
      return -1;
    }
    const yuan: number = Number.parseInt(m[1]);
    let fen: number = 0;
    if (m[2] !== undefined) {
      const f: string = m[2].length === 1 ? m[2] + '0' : m[2];
      fen = Number.parseInt(f);
    }
    return yuan * 100 + fen;
  }

  private recalc(): void {
    let sum: number = 0;
    for (let i = 0; i < this.items.length; i++) {
      // 作废的那期不算进合计，和列表上的口径保持一致
      if (this.items[i].state === 'void') {
        continue;
      }
      const c: number = PresaleEdit.textToCents(this.items[i].amountText);
      if (c > 0) {
        sum += c;
      }
    }
    const yuan: number = Math.floor(sum / 100);
    const fen: number = sum % 100;
    this.totalText = yuan.toString() + '.' + (fen < 10 ? '0' + fen.toString() : fen.toString());
  }

  private setAmount(i: number, v: string): void {
    const out: Draft[] = this.items.slice();
    const d: Draft = out[i];
    d.amountText = v;
    out[i] = d;
    this.items = out;
    this.recalc();
  }

  private setDue(i: number, v: string): void {
    const out: Draft[] = this.items.slice();
    const d: Draft = out[i];
    d.dueText = v;
    out[i] = d;
    this.items = out;
  }

  /** 把某一期快填成「往后 n 个月」 */
  private quickDue(i: number, n: number): void {
    this.setDue(i, fmtIsoDate(PresaleEdit.nextMonth(n)));
  }

  private addItem(): void {
    let maxSeq: number = 0;
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].seq > maxSeq) {
        maxSeq = this.items[i].seq;
      }
    }
    const out: Draft[] = this.items.slice();
    out.push(this.fresh(maxSeq + 1, PresaleEdit.nextMonth(out.length + 1)));
    this.items = out;
  }

  private removeItem(i: number): void {
    if (this.items.length <= 1) {
      this.err = '至少留一期';
      return;
    }
    const old: Draft = this.items[i];
    if (old.paid > 0) {
      this.err = '这一期已经收过钱，先到列表里改成待收再删';
      return;
    }
    const out: Draft[] = [];
    for (let k = 0; k < this.items.length; k++) {
      if (k !== i) {
        out.push(this.items[k]);
      }
    }
    this.items = out;
    this.err = '';
    this.recalc();
  }

  private save(): void {
    if (this.items.length === 0) {
      this.err = '至少填一期';
      return;
    }
    const list: PresaleItem[] = [];
    for (let i = 0; i < this.items.length; i++) {
      const d: Draft = this.items[i];
      const cents: number = PresaleEdit.textToCents(d.amountText);
      if (cents < 0) {
        this.err = '第 ' + (i + 1).toString() + ' 期金额格式不对，只能填数字';
        return;
      }
      let due: number = parseIsoDate(d.dueText);
      if (due < 0) {
        if (d.dueText.trim().length === 0) {
          due = Date.now();
        } else {
          this.err = '第 ' + (i + 1).toString() + ' 期日期不对，按 2026-12-26 这样填';
          return;
        }
      }
      // 带上原来的期号，保存时按它对回已收/作废状态
      list.push({
        seq: d.seq, due: due, cents: cents, state: d.state,
        paid: d.paid > cents ? cents : d.paid, entryList: d.entryList, entryId: d.entryId
      });
    }
    let zero: boolean = true;
    for (let i = 0; i < list.length; i++) {
      if (list[i].cents > 0) {
        zero = false;
      }
    }
    if (zero) {
      this.err = '每期金额都是 0，先填个金额';
      return;
    }
    const isNew: boolean = this.srcId === 0;
    if (isNew) {
      const id: number = PresaleDb.create(this.customer.trim(), this.note.trim(), '', list);
      if (id === 0) {
        this.err = '保存失败，库还没准备好';
        return;
      }
      this.onSaved(id, true);
    } else {
      const ok: boolean = PresaleDb.save(this.srcId, this.customer.trim(), this.note.trim(), '', list);
      if (!ok) {
        this.err = '保存失败';
        return;
      }
      this.onSaved(this.srcId, false);
    }
  }

  @Builder
  Field(label: string, value: string, hint: string, onChange: (v: string) => void) {
    Row({ space: 8 }) {
      Text(label)
        .fontSize(FONT_SUB)
        .fontColor(COL_SUB)
        .width(56)
      TextInput({ text: value, placeholder: hint })
        .fontSize(FONT_BODY)
        .layoutWeight(1)
        .height(40)
        .backgroundColor(COL_BG)
        .borderRadius(8)
        .onChange((v: string) => {
          onChange(v);
        })
    }
    .width('100%')
    .padding({ top: 6, bottom: 6 })
  }

  @Builder
  ItemRow(d: Draft, idx: number) {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Text('第 ' + (idx + 1).toString() + ' 期')
          .fontSize(FONT_SUB)
          .fontColor(COL_SUB)
          .width(52)
        TextInput({ text: d.dueText, placeholder: '2026-12-26' })
          .fontSize(FONT_SUB + 1)
          .width(108)
          .height(38)
          .backgroundColor(COL_BG)
          .borderRadius(8)
          .onChange((v: string) => {
            this.setDue(idx, v);
          })
        TextInput({ text: d.amountText, placeholder: '金额' })
          .type(InputType.Number)
          .fontSize(FONT_BODY)
          .layoutWeight(1)
          .height(38)
          .backgroundColor(COL_BG)
          .borderRadius(8)
          .onChange((v: string) => {
            this.setAmount(idx, v);
          })
        Text('删')
          .fontSize(FONT_SUB)
          .fontColor(d.paid > 0 ? COL_SUB : COL_WARN)
          .padding({ left: 4, right: 2, top: 8, bottom: 8 })
          .onClick(() => {
            this.removeItem(idx);
          })
      }
      .width('100%')

      Row({ space: 6 }) {
        Text('明天')
          .fontSize(FONT_SUB - 1)
          .fontColor(COL_ACCENT)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .backgroundColor(COL_ACCENT_BG)
          .borderRadius(6)
          .onClick(() => {
            this.setDue(idx, fmtIsoDate(Date.now() + 86400000));
          })
        Text('下月')
          .fontSize(FONT_SUB - 1)
          .fontColor(COL_ACCENT)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .backgroundColor(COL_ACCENT_BG)
          .borderRadius(6)
          .onClick(() => {
            this.quickDue(idx, 1);
          })
        Text('下下月')
          .fontSize(FONT_SUB - 1)
          .fontColor(COL_ACCENT)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .backgroundColor(COL_ACCENT_BG)
          .borderRadius(6)
          .onClick(() => {
            this.quickDue(idx, 2);
          })
        Blank()
        if (d.state !== 'pending') {
          Text(d.state === 'received' ? '已收' : (d.state === 'partial'
            ? ('部分收 ¥' + fmtMoneyGroup(d.paid)) : '作废'))
            .fontSize(FONT_SUB - 1)
            .fontColor(d.state === 'void' ? COL_SUB : COL_INCOME)
        }
      }
      .width('100%')
      .padding({ left: 52 })
    }
    .width('100%')
    .padding({ top: 8, bottom: 8 })
    .border({ width: { bottom: 1 }, color: COL_LINE })
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        Text('‹')
          .fontSize(FONT_BIG + 4)
          .fontColor(COL_TEXT)
          .padding({ right: 6, top: 2, bottom: 6 })
          .onClick(() => {
            this.onBack();
          })
        Text(this.srcId === 0 ? '新建预收' : '改预收')
          .fontSize(FONT_BIG - 2)
          .fontColor(COL_TEXT)
          .fontWeight(FontWeight.Medium)
          .layoutWeight(1)
        Button(this.srcId === 0 ? '保存' : '存下')
          .height(34)
          .fontSize(FONT_SUB + 1)
          .backgroundColor(COL_ACCENT)
          .fontColor(Color.White)
          .onClick(() => {
            this.save();
          })
      }
      .width('100%')
      .padding({ left: PAD, right: PAD, top: 12, bottom: 8 })

      Scroll() {
        Column({ space: 10 }) {
          Column() {
            this.Field('客户', this.customer, '不填就用「未填客户」', (v: string) => {
              this.customer = v;
            })
            this.Field('备注', this.note, '比如 预售订金 / 货到付款', (v: string) => {
              this.note = v;
            })
          }
          .width('100%')
          .padding(PAD)
          .backgroundColor(COL_CARD)
          .borderRadius(RADIUS)

          Column() {
            Row() {
              Text('分期')
                .fontSize(FONT_SUB + 1)
                .fontColor(COL_TEXT)
                .fontWeight(FontWeight.Medium)
                .layoutWeight(1)
              Text('合计 ¥' + this.totalText)
                .fontSize(FONT_SUB + 1)
                .fontColor(COL_TEXT)
                .fontWeight(FontWeight.Medium)
            }
            .width('100%')
            .padding({ bottom: 4 })

            ForEach(this.items, (d: Draft, idx: number) => {
              this.ItemRow(d, idx)
            }, (d: Draft) => d.key.toString())

            Row() {
              Text('＋ 加一期')
                .fontSize(FONT_SUB + 1)
                .fontColor(COL_ACCENT)
                .onClick(() => {
                  this.addItem();
                })
              Blank()
            }
            .width('100%')
            .padding({ top: 10 })
          }
          .width('100%')
          .padding(PAD)
          .backgroundColor(COL_CARD)
          .borderRadius(RADIUS)

          if (this.err.length > 0) {
            Text(this.err)
              .fontSize(FONT_SUB)
              .fontColor(COL_WARN)
              .width('100%')
              .textAlign(TextAlign.Center)
          }

          Text('列表里点「收款」会自动记一笔收入，进余额和统计；收不满就是部分收款，余额继续挂在这期。')
            .fontSize(FONT_SUB - 1)
            .fontColor(COL_SUB)
            .width('100%')
            .padding({ left: 4, right: 4, bottom: 20 })
        }
        .width('100%')
        .padding({ left: PAD, right: PAD })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(COL_BG)
  }
}
