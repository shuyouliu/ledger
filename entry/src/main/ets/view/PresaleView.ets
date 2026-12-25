import { promptAction } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { Store } from '../model/Store';
import { Entry } from '../model/Types';
import { fmtIsoDate, fmtMoneyGroup } from '../model/BillFmt';
import { PresaleDb } from '../model/PresaleDb';
import { PresaleItem, PresaleState, PresaleSummary, restOf, stateLabel } from '../model/PresaleTypes';
import { PresaleEdit } from './PresaleEdit';
import {
  COL_ACCENT, COL_BG, COL_CARD, COL_INCOME, COL_LINE, COL_SUB, COL_TEXT, COL_WARN,
  FONT_BIG, FONT_BODY, FONT_SUB, PAD, RADIUS
} from './Theme';

/**
 * 预收页：一张预收单拆成若干期，每期单独到账。
 *
 * 标记「已收」时在这里顺手记一笔收入（走 Store，首页余额和统计立刻跟着变），
 * 撤销已收就把那笔收入删掉 —— 钱只有一套账，不在预收里另算一份。
 */
@Component
export struct PresaleView {
  /** 当前视角成员，生成收入流水时归到他名下 */
  member: string = '';
  dataTick: number = 0;
  onDataChanged: () => void = () => {
  };
  @State mode: number = 0;
  @State editId: number = 0;
  @State list: PresaleSummary[] = [];
  @State items: Map<number, PresaleItem[]> = new Map<number, PresaleItem[]>();
  @State toast: string = '';
  @State waiting: boolean = false;
  /** 收款浮层：这一期打算收多少 */
  @State payOpen: boolean = false;
  @State payPid: number = 0;
  @State paySeq: number = 0;
  @State payWho: string = '';
  @State payDueCents: number = 0;
  @State payPaidCents: number = 0;
  @State payText: string = '';

  aboutToAppear(): void {
    this.reload();
  }

  private itemsOf(id: number): PresaleItem[] {
    const v: PresaleItem[] | undefined = this.items.get(id);
    return v === undefined ? [] : v;
  }

  private reload(): void {
    this.list = PresaleDb.list();
    const m: Map<number, PresaleItem[]> = new Map<number, PresaleItem[]>();
    for (let i = 0; i < this.list.length; i++) {
      m.set(this.list[i].id, PresaleDb.itemsOf(this.list[i].id));
    }
    this.items = m;
    if (this.list.length === 0 && !PresaleDb.hasStore()) {
      this.waiting = true;
      setTimeout(() => {
        this.waiting = false;
        this.reload();
      }, 400);
    }
  }

  private memberFor(): string {
    const m: string = this.member.length > 0 ? this.member : Store.defaultMemberId();
    return m.length > 0 ? m : 'A';
  }

  /** 待收合计 / 已收合计 */
  private sumPending(): number {
    let s: number = 0;
    for (let i = 0; i < this.list.length; i++) {
      s += this.list[i].pending;
    }
    return s;
  }

  private sumReceived(): number {
    let s: number = 0;
    for (let i = 0; i < this.list.length; i++) {
      s += this.list[i].received;
    }
    return s;
  }

  private static yuanOf(cents: number): string {
    const v: number = cents / 100;
    return Number.isInteger(v) ? v.toString() : v.toFixed(2);
  }

  private static centsOf(s: string): number {
    const v: number = Number.parseFloat(s.trim());
    if (Number.isNaN(v) || v <= 0) {
      return 0;
    }
    return Math.round(v * 100);
  }

  /** 点「收款」：弹浮层，默认填这期还差的金额，改小就是部分收款 */
  private openPay(p: PresaleSummary, it: PresaleItem): void {
    if (it.state === 'void') {
      return;
    }
    this.payPid = p.id;
    this.paySeq = it.seq;
    this.payWho = p.customer.length > 0 ? p.customer : '未填客户';
    this.payDueCents = it.cents;
    this.payPaidCents = it.paid > 0 ? it.paid : 0;
    this.payText = PresaleView.yuanOf(restOf(it));
    this.payOpen = true;
  }

  private closePay(): void {
    this.payOpen = false;
    this.payText = '';
  }

  /** 确认收这一笔：默认收满；少于剩余就是部分收款，余额继续挂在这期 */
  private confirmPay(): void {
    const rest: number = this.payDueCents - this.payPaidCents;
    let add: number = PresaleView.centsOf(this.payText);
    if (rest <= 0) {
      this.closePay();
      return;
    }
    if (add <= 0) {
      this.toast = '金额要大于 0';
      return;
    }
    if (add > rest) {
      add = rest;
    }
    const part: boolean = add < rest;
    const note: string = '预收 · ' + this.payWho + ' · 第' + this.paySeq.toString() + '期' + (part ? '（部分收）' : '') +
      ' ¥' + fmtMoneyGroup(add);
    const e: Entry = Store.add(add, '', note, Date.now(), this.memberFor(), 'income', '');
    const ok: boolean = PresaleDb.addPayment(this.payPid, this.paySeq, add, e.id);
    if (!ok) {
      Store.remove(e.id);
      this.toast = '没存上，库可能没就绪';
      this.closePay();
      return;
    }
    const left: number = rest - add;
    if (left > 0) {
      this.toast = '已收 ¥' + fmtMoneyGroup(add) + '，这期还差 ¥' + fmtMoneyGroup(left);
    } else {
      this.toast = '这期已收清 ¥' + fmtMoneyGroup(add);
    }
    this.closePay();
    this.reload();
    this.onDataChanged();
  }

  /** 撤销这期收到的钱：这期可能收过好几笔，按流水列表逐条删 */
  private revokePay(p: PresaleSummary, it: PresaleItem): void {
    let n: number = 0;
    const ids: number[] = [];
    if (it.entryId > 0) {
      ids.push(it.entryId);
    }
    for (let i = 0; i < it.entryList.length; i++) {
      if (it.entryList[i] > 0 && ids.indexOf(it.entryList[i]) < 0) {
        ids.push(it.entryList[i]);
      }
    }
    for (let i = 0; i < ids.length; i++) {
      Store.remove(ids[i]);
      n++;
    }
    PresaleDb.resetItem(p.id, it.seq);
    this.toast = n > 0 ? ('已改回待收，撤掉 ' + n.toString() + ' 笔收入') : '已改回待收';
    this.reload();
    this.onDataChanged();
  }

  /** 作废这一期：已经收过钱的要先说明这笔收入会一起撤掉 */
  private voidItem(p: PresaleSummary, it: PresaleItem): void {
    if (it.state === 'void') {
      return;
    }
    if (it.paid > 0) {
      promptAction.showDialog({
        title: '作废这一期',
        message: '这期已收 ¥' + fmtMoneyGroup(it.paid) + '，作废会把这笔收入一起撤掉。',
        buttons: [
          { text: '取消', color: COL_SUB },
          { text: '作废', color: COL_WARN }
        ]
      }).then((res: promptAction.ShowDialogSuccessResponse) => {
        if (res.index !== 1) {
          return;
        }
        this.revokePay(p, it);
        PresaleDb.setItemState(p.id, it.seq, 'void', 0);
        this.toast = '这一期已作废';
        this.reload();
        this.onDataChanged();
      }).catch((err: BusinessError) => {
        // 弹窗被拦，不动
      });
      return;
    }
    PresaleDb.setItemState(p.id, it.seq, 'void', 0);
    this.toast = '这一期已作废';
    this.reload();
    this.onDataChanged();
  }

  private confirmRemove(p: PresaleSummary): void {
    const paid: number = p.received;
    const msg: string = (p.customer.length > 0 ? p.customer : '未填客户') +
      (paid > 0 ? ('，其中已收 ¥' + fmtMoneyGroup(paid) + ' 的流水会一起删掉') : '') +
      '。删了不能恢复。';
    promptAction.showDialog({
      title: '删掉这张预收单',
      message: msg,
      buttons: [
        { text: '取消', color: COL_SUB },
        { text: '删除', color: COL_WARN }
      ]
    }).then((res: promptAction.ShowDialogSuccessResponse) => {
      if (res.index !== 1) {
        return;
      }
      const its: PresaleItem[] | undefined = this.items.get(p.id);
      if (its !== undefined) {
        for (let i = 0; i < its.length; i++) {
          if (its[i].state === 'received' && its[i].entryId > 0) {
            Store.remove(its[i].entryId);
          }
        }
      }
      PresaleDb.remove(p.id);
      this.toast = '已删除';
      this.reload();
      this.onDataChanged();
    }).catch((err: BusinessError) => {
      // 弹窗被拦，不动
    });
  }

  private menuOf(p: PresaleSummary, it: PresaleItem): MenuElement[] {
    const out: MenuElement[] = [];
    if (it.state !== 'void' && restOf(it) > 0) {
      out.push({
        value: it.paid > 0 ? ('收剩下的 ¥' + fmtMoneyGroup(restOf(it))) : '收款（记一笔收入）',
        action: () => {
          this.openPay(p, it);
        }
      });
    }
    if (it.state !== 'void' && it.paid > 0) {
      out.push({
        value: '改回待收（撤销收入）',
        action: () => {
          this.revokePay(p, it);
        }
      });
    }
    if (it.state !== 'void') {
      out.push({
        value: '这一期作废',
        action: () => {
          this.voidItem(p, it);
        }
      });
    } else {
      out.push({
        value: '取消作废',
        action: () => {
          PresaleDb.setItemState(p.id, it.seq, 'pending', 0);
          this.reload();
          this.onDataChanged();
        }
      });
    }
    return out;
  }

  private stateColor(s: PresaleState): string {
    if (s === 'received' || s === 'partial') {
      return COL_INCOME;
    }
    if (s === 'void') {
      return COL_SUB;
    }
    return COL_WARN;
  }

  @Builder
  ItemLine(p: PresaleSummary, it: PresaleItem, idx: number) {
    Column() {
      Row({ space: 8 }) {
        Text('第' + (idx + 1).toString() + '期')
          .fontSize(FONT_SUB)
          .fontColor(COL_SUB)
          .width(40)
        Text(fmtIsoDate(it.due))
          .fontSize(FONT_SUB + 1)
          .fontColor(COL_TEXT)
          .width(84)
        Text('¥' + fmtMoneyGroup(it.cents))
          .fontSize(FONT_BODY)
          .fontColor(it.state === 'void' ? COL_SUB : COL_TEXT)
          .decoration({ type: it.state === 'void' ? TextDecorationType.LineThrough : TextDecorationType.None })
          .maxLines(1)
          .layoutWeight(1)
        Text(stateLabel(it.state))
          .fontSize(FONT_SUB - 1)
          .fontColor(this.stateColor(it.state))
          .padding({ left: 5, right: 5, top: 2, bottom: 2 })
          .backgroundColor(it.state === 'received' ? '#E7F6EE' :
            (it.state === 'void' ? '#F0F1F3' : (it.state === 'partial' ? '#E7F6EE' : '#FDF3E3')))
          .borderRadius(6)
        Text('改')
          .fontSize(FONT_SUB)
          .fontColor(COL_ACCENT)
          .padding({ left: 4 })
      }
      .width('100%')
      .padding({ top: 7, bottom: it.paid > 0 && it.state !== 'received' ? 1 : 7 })

      if (it.paid > 0 && it.state !== 'received') {
        Row() {
          Text('已收 ¥' + fmtMoneyGroup(it.paid) + ' · 余 ¥' + fmtMoneyGroup(restOf(it)))
            .fontSize(FONT_SUB - 1)
            .fontColor(COL_INCOME)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
        .padding({ left: 54, bottom: 7 })
      }
    }
    .width('100%')
    .bindMenu(this.menuOf(p, it))
  }

  @Builder
  PresaleCard(p: PresaleSummary) {
    Column() {
      Row({ space: 6 }) {
        Column({ space: 3 }) {
          Row({ space: 6 }) {
            Text(p.customer.length > 0 ? p.customer : '未填客户')
              .fontSize(FONT_BODY)
              .fontColor(COL_TEXT)
              .fontWeight(FontWeight.Medium)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (p.note.length > 0) {
              Text(p.note)
                .fontSize(FONT_SUB - 1)
                .fontColor(COL_SUB)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
          }
          Text('待收 ¥' + fmtMoneyGroup(p.pending) + (p.received > 0 ? (' · 已收 ¥' + fmtMoneyGroup(p.received)) : ''))
            .fontSize(FONT_SUB)
            .fontColor(COL_SUB)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (p.nextDue > 0) {
            Text('最近 ' + fmtIsoDate(p.nextDue))
              .fontSize(FONT_SUB - 1)
              .fontColor(COL_SUB)
              .maxLines(1)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Column({ space: 2 }) {
          Text('¥' + fmtMoneyGroup(p.total))
            .fontSize(FONT_BIG - 4)
            .fontColor(COL_TEXT)
            .fontWeight(FontWeight.Medium)
          Text('共 ' + p.itemCount.toString() + ' 期')
            .fontSize(FONT_SUB - 1)
            .fontColor(COL_SUB)
        }
        .alignItems(HorizontalAlign.End)

        Text('删')
          .fontSize(FONT_SUB)
          .fontColor(COL_SUB)
          .padding({ left: 8, top: 6, bottom: 6 })
          .onClick(() => {
            this.confirmRemove(p);
          })
      }
      .width('100%')
      .padding({ bottom: 8 })
      .onClick(() => {
        this.editId = p.id;
        this.mode = 1;
      })

      Divider().color(COL_LINE)

      if (this.itemsOf(p.id).length > 0) {
        ForEach(this.itemsOf(p.id), (it: PresaleItem, idx: number) => {
          this.ItemLine(p, it, idx)
        }, (it: PresaleItem) => p.id.toString() + '_' + it.seq.toString() + '_' + it.state + '_' + it.entryId.toString())
      }
    }
    .width('100%')
    .padding(PAD)
    .backgroundColor(COL_CARD)
    .borderRadius(RADIUS)
  }

  /** 收款浮层：金额默认是这期还差的，改小就是部分收款 */
  @Builder
  PaySheet() {
    Column() {
      // 点上方空白处收起；卡片本身不响应，免得点输入框就关掉
      Column()
        .width('100%')
        .layoutWeight(1)
        .onClick(() => {
          this.closePay();
        })

      Column({ space: 10 }) {
        Row() {
          Text('收款')
            .fontSize(FONT_BODY + 1)
            .fontColor(COL_TEXT)
            .fontWeight(FontWeight.Medium)
          Blank()
          Text('取消')
            .fontSize(FONT_SUB + 1)
            .fontColor(COL_SUB)
            .padding({ left: 12, top: 4, bottom: 4 })
            .onClick(() => {
              this.closePay();
            })
        }
        .width('100%')

        Text(this.payWho + ' · 第' + this.paySeq.toString() + '期 · 应收 ¥' + fmtMoneyGroup(this.payDueCents) +
          (this.payPaidCents > 0 ? (' · 已收 ¥' + fmtMoneyGroup(this.payPaidCents)) : ''))
          .fontSize(FONT_SUB)
          .fontColor(COL_SUB)
          .maxLines(2)
          .width('100%')

        Row({ space: 8 }) {
          Text('¥')
            .fontSize(FONT_BIG - 6)
            .fontColor(COL_SUB)
          TextInput({ text: this.payText, placeholder: '0.00' })
            .type(InputType.NUMBER_DECIMAL)
            .fontSize(FONT_BIG - 6)
            .fontColor(COL_TEXT)
            .backgroundColor(Color.Transparent)
            .borderRadius(0)
            .padding(0)
            .layoutWeight(1)
            .onChange((v: string) => {
              this.payText = v;
            })
          Text('收清')
            .fontSize(FONT_SUB + 1)
            .fontColor(COL_ACCENT)
            .padding({ left: 10, top: 6, bottom: 6 })
            .onClick(() => {
              const rest: number = this.payDueCents - this.payPaidCents;
              this.payText = PresaleView.yuanOf(rest > 0 ? rest : 0);
            })
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 4, bottom: 4 })
        .borderRadius(10)
        .backgroundColor('#F5F6F8')

        Button('确认收款')
          .width('100%')
          .height(44)
          .fontSize(FONT_BODY)
          .backgroundColor(COL_ACCENT)
          .fontColor(Color.White)
          .onClick(() => {
            this.confirmPay();
          })

        Text('少于应收就是先收一部分：这期变成「部分收」，剩下的继续挂在这期，' +
          '日期、期数都不变，下次点「收剩下的」接着收。')
          .fontSize(FONT_SUB - 1)
          .fontColor(COL_SUB)
          .width('100%')
      }
      .width('100%')
      .padding(PAD)
      .backgroundColor(COL_CARD)
      .borderRadius({ topLeft: RADIUS * 2, topRight: RADIUS * 2 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#66000000')
  }

  build() {
    if (this.mode === 1) {
      PresaleEdit({
        srcId: this.editId,
        onBack: () => {
          this.mode = 0;
          this.reload();
        },
        onSaved: (id: number, isNew: boolean) => {
          this.mode = 0;
          this.toast = isNew ? '已新建预收单' : '已保存';
          this.reload();
        }
      })
    } else {
      Stack({ alignContent: Alignment.Bottom }) {
        Column() {
          Row() {
            Column({ space: 2 }) {
              Text('预收')
                .fontSize(FONT_BIG)
                .fontColor(COL_TEXT)
                .fontWeight(FontWeight.Medium)
              Text(this.list.length > 0 ? ('待收 ¥' + fmtMoneyGroup(this.sumPending()) + ' · 已收 ¥' +
                fmtMoneyGroup(this.sumReceived())) : '把一张单拆成几期收')
                .fontSize(FONT_SUB)
                .fontColor(COL_SUB)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            Button('＋ 新建')
              .height(36)
              .fontSize(FONT_SUB + 1)
              .backgroundColor(COL_ACCENT)
              .fontColor(Color.White)
              .onClick(() => {
                this.editId = 0;
                this.mode = 1;
              })
          }
          .width('100%')
          .padding({ left: PAD, right: PAD, top: 12, bottom: 12 })

          if (this.list.length === 0) {
            Column({ space: 10 }) {
              Text(this.waiting ? '正在准备数据…' : '点右上角新建一张')
                .fontSize(FONT_BODY)
                .fontColor(COL_SUB)
              Text('比如预售 7000：明天 3000、下个月 2000、下下个月 2000。每期到账点一下「收款」，' +
                '收不满就是部分收款，剩下的继续挂在这期，会自动记一笔收入。')
                .fontSize(FONT_SUB)
                .fontColor(COL_SUB)
                .textAlign(TextAlign.Center)
                .padding({ left: PAD * 2, right: PAD * 2 })
            }
            .width('100%')
            .height('60%')
            .justifyContent(FlexAlign.Center)
          } else {
            List() {
              ForEach(this.list, (p: PresaleSummary) => {
                ListItem() {
                  this.PresaleCard(p)
                }
                .margin({ bottom: 8 })
              }, (p: PresaleSummary) => p.id.toString() + '_' + p.received.toString() + '_' +
                p.pending.toString() + '_' + p.itemCount.toString())
            }
            .layoutWeight(1)
            .width('100%')
            .padding({ left: PAD, right: PAD })
            .scrollBar(BarState.Off)
          }

          if (this.toast.length > 0) {
            Text(this.toast)
              .fontSize(FONT_SUB)
              .fontColor(COL_WARN)
              .width('100%')
              .textAlign(TextAlign.Center)
              .padding({ top: 6, bottom: 6 })
          }
        }
        .width('100%')
        .height('100%')
        .backgroundColor(COL_BG)

        if (this.payOpen) {
          this.PaySheet()
        }
      }
      .width('100%')
      .height('100%')
    }
  }
}
