import { promptAction } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { Store } from '../model/Store';
import { Entry } from '../model/Types';
import { fmtIsoDate, fmtMoneyGroup } from '../model/BillFmt';
import { PresaleDb } from '../model/PresaleDb';
import { PresaleItem, PresaleState, PresaleSummary, stateLabel } from '../model/PresaleTypes';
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

  /**
   * 改某一期的状态。
   * 已收 → 别的：先把当初记的那笔收入删掉；
   * 别的 → 已收：现在记一笔收入，把 id 存回这一期。
   */
  private setState(p: PresaleSummary, it: PresaleItem, target: PresaleState): void {
    if (it.state === target) {
      return;
    }
    if (it.state === 'received' && it.entryId > 0) {
      Store.remove(it.entryId);
    }
    let entryId: number = 0;
    if (target === 'received') {
      const cus: string = p.customer.length > 0 ? p.customer : '未填客户';
      const note: string = '预收 · ' + cus + ' · 第' + it.seq.toString() + '期' +
        (it.cents > 0 ? (' ¥' + fmtMoneyGroup(it.cents)) : '');
      const e: Entry = Store.add(it.cents, '', note, Date.now(), this.memberFor(), 'income', '');
      entryId = e.id;
    }
    const ok: boolean = PresaleDb.setItemState(p.id, it.seq, target, entryId);
    if (!ok) {
      this.toast = '状态没存上，库可能没就绪';
    } else {
      if (target === 'received') {
        this.toast = '已记一笔收入 ¥' + fmtMoneyGroup(it.cents);
      } else if (it.state === 'received') {
        this.toast = '已撤销这期的收入';
      } else {
        this.toast = '已改为' + stateLabel(target);
      }
    }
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
    if (it.state !== 'received') {
      out.push({
        value: '标记已收（记一笔收入）',
        action: () => {
          this.setState(p, it, 'received');
        }
      });
    }
    if (it.state !== 'pending') {
      out.push({
        value: '改回待收',
        action: () => {
          this.setState(p, it, 'pending');
        }
      });
    }
    if (it.state !== 'void') {
      out.push({
        value: '这一期作废',
        action: () => {
          this.setState(p, it, 'void');
        }
      });
    }
    return out;
  }

  private stateColor(s: PresaleState): string {
    if (s === 'received') {
      return COL_INCOME;
    }
    if (s === 'void') {
      return COL_SUB;
    }
    return COL_WARN;
  }

  @Builder
  ItemLine(p: PresaleSummary, it: PresaleItem, idx: number) {
    Row({ space: 8 }) {
      Text('第' + (idx + 1).toString() + '期')
        .fontSize(FONT_SUB)
        .fontColor(COL_SUB)
        .width(46)
      Text(fmtIsoDate(it.due))
        .fontSize(FONT_SUB + 1)
        .fontColor(COL_TEXT)
        .width(92)
      Text('¥' + fmtMoneyGroup(it.cents))
        .fontSize(FONT_BODY)
        .fontColor(it.state === 'void' ? COL_SUB : COL_TEXT)
        .decoration({ type: it.state === 'void' ? TextDecorationType.LineThrough : TextDecorationType.None })
        .layoutWeight(1)
      Text(stateLabel(it.state))
        .fontSize(FONT_SUB - 1)
        .fontColor(this.stateColor(it.state))
        .padding({ left: 7, right: 7, top: 2, bottom: 2 })
        .backgroundColor(it.state === 'received' ? '#E7F6EE' : (it.state === 'void' ? '#F0F1F3' : '#FDF3E3'))
        .borderRadius(6)
      Text('改')
        .fontSize(FONT_SUB)
        .fontColor(COL_ACCENT)
        .padding({ left: 6 })
    }
    .width('100%')
    .padding({ top: 7, bottom: 7 })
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
            Text('比如预售 7000：明天 3000、下个月 2000、下下个月 2000。每期到账点一下「已收」，会自动记一笔收入。')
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
    }
  }
}
