import { Store } from '../model/Store';
import { Entry, EntryKind, Member, MemberInfo, PeriodSum, SCOPE_ALL, ViewScope } from '../model/Types';
import { fmtDayLabel, fmtSigned, fmtTime, parseInput, fmtPlain, monthKey } from '../model/Fmt';
import { openingBalance, entriesOfMonth, sumPeriod, filterScope, netBalance } from '../model/Stats';
import {
  COL_ACCENT, COL_ACCENT_BG, COL_BG, COL_CARD, COL_EXPENSE, COL_INCOME,
  COL_SUB, COL_TEXT, FONT_BODY, FONT_SUB, PAD, RADIUS
} from './Theme';
import { SumCell } from './Cells';

/** 列表里除了账目，还要插日期小标题 */
interface ListRow {
  isDay: boolean;
  day: string;
  entry: Entry;
}

/**
 * 记账页：输入金额 -> 选分类 -> 入账；顶部为本月汇总，
 * 下面按天列出当月流水，可切到全部明细。
 * 视角归属由统计页和维护页管理，这里只跟随当前视角记录。
 */
@Component
export struct HomeView {
  @Link entries: Entry[];
  @Link cats: string[];
  @Link members: MemberInfo[];
  @Prop scope: ViewScope = SCOPE_ALL;
  /** 数据版本号：父级数据变化后自增，触发本页重算 */
  @Prop dataTick: number = 0;
  onScope: (v: ViewScope) => void = () => {
  };
  @State input: string = '';
  @State hint: string = '';
  @State selectedCat: string = '';
  @State range: string = 'month'; // month=当月 / all=全部明细
  @State lastMember: Member = '';
  @State toMember: Member = '';
  @State entryKind: EntryKind = 'expense';
  onEdit: (e: Entry) => void = () => {
  };
  /** 本地账目变更后通知父级刷新数据版本号 */
  onDataChanged: () => void = () => {
  };

  aboutToAppear(): void {
    if (this.selectedCat.length === 0 && this.cats.length > 0) {
      this.selectedCat = this.cats[0];
    }
    if (this.lastMember.length === 0) {
      this.lastMember = Store.defaultMemberId();
    }
    if (this.toMember.length === 0) {
      if (this.members.length > 1) {
        this.toMember = this.members[1].id;
      }
    }
  }

  private memberList(): MemberInfo[] {
    return this.members;
  }

  private currentMonth(): string {
    return monthKey(Date.now());
  }

  /** 按当前视角过滤后的账目 */
  private scoped(): Entry[] {
    return filterScope(this.entries, this.scope);
  }

  private opening(): number {
    return openingBalance(this.scoped(), this.currentMonth());
  }

  private monthSum(): PeriodSum {
    return sumPeriod(this.scoped(), this.currentMonth());
  }

  /** 本月期末结余 = 期初 + 本月收入 - 本月支出 */
  private endBalance(): number {
    return this.opening() + this.monthSum().income - this.monthSum().expense;
  }

  /** 备用金净额（含出资、转账） */
  private allBalance(): number {
    return netBalance(this.scoped());
  }

  /** 当前可见的明细：当月，或全部 */
  private visible(): Entry[] {
    if (this.range === 'all') {
      return this.scoped();
    }
    return entriesOfMonth(this.scoped(), this.currentMonth());
  }

  private submit(): void {
    const raw: string = this.input.trim();
    // 类型决定符号：收入/出资为正，支出/转出为负；转账按转出记负
    const positive: boolean = this.entryKind === 'income' || this.entryKind === 'capital';
    const signed: string = (positive ? '+' : '-') + raw;
    const r = parseInput(signed);
    if (!r.ok) {
      this.hint = r.err;
      return;
    }
    if (this.selectedCat.length === 0) {
      this.hint = '先在上面选个分类';
      return;
    }
    const mOut: Member = this.scope === SCOPE_ALL ? this.lastMember : this.scope;
    if (this.entryKind === 'transfer') {
      if (this.toMember.length === 0) {
        this.hint = '先选转给哪个合伙人';
        return;
      }
      if (this.toMember === mOut) {
        this.hint = '不能转给自己';
        return;
      }
      Store.add(-r.cents, this.selectedCat, r.note, Date.now(), mOut, 'transfer', this.toMember);
      Store.add(r.cents, this.selectedCat, r.note, Date.now(), this.toMember, 'transfer', mOut);
    } else {
      Store.add(r.cents, this.selectedCat, r.note, Date.now(), mOut, this.entryKind, '');
    }
    this.entries = Store.all().slice();
    this.onDataChanged();
    this.input = '';
    this.hint = '';
  }

  private removeEntry(e: Entry): void {
    Store.remove(e.id);
    this.entries = Store.all().slice();
    this.onDataChanged();
  }

  private kindLabel(k: EntryKind): string {
    if (k === 'income') {
      return '收入';
    }
    if (k === 'expense') {
      return '支出';
    }
    if (k === 'capital') {
      return '出资';
    }
    return '转账';
  }

  /** 把账目拍平成「日期头 + 记录」的连续列表 */
  private buildRows(): ListRow[] {
    const rows: ListRow[] = [];
    let lastDay: string = '';
    const list: Entry[] = this.visible();
    for (let i = 0; i < list.length; i++) {
      const e: Entry = list[i];
      const day: string = fmtDayLabel(e.ts);
      if (day !== lastDay) {
        rows.push({ isDay: true, day: day, entry: e });
        lastDay = day;
      }
      rows.push({ isDay: false, day: day, entry: e });
    }
    return rows;
  }

  @Builder
  KindTab(label: string, k: EntryKind) {
    Text(label)
      .fontSize(FONT_SUB)
      .fontColor(this.entryKind === k ? Color.White : COL_SUB)
      .backgroundColor(this.entryKind === k ? COL_ACCENT : COL_CARD)
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .borderRadius(12)
      .margin({ right: 8 })
      .onClick(() => {
        this.entryKind = k;
        this.hint = '';
      })
  }

  @Builder
  CatChip(name: string) {
    Text(name)
      .fontSize(FONT_BODY)
      .fontColor(this.selectedCat === name ? COL_ACCENT : COL_TEXT)
      .backgroundColor(this.selectedCat === name ? COL_ACCENT_BG : COL_CARD)
      .padding({ left: 14, right: 14, top: 7, bottom: 7 })
      .borderRadius(16)
      .margin({ right: 8 })
      .onClick(() => {
        this.selectedCat = name;
      })
  }

  @Builder
  ToMemberChip(mi: MemberInfo) {
    Text(mi.name)
      .fontSize(FONT_SUB)
      .fontColor(this.toMember === mi.id ? Color.White : COL_SUB)
      .backgroundColor(this.toMember === mi.id ? COL_ACCENT : COL_CARD)
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .borderRadius(12)
      .margin({ right: 8 })
      .onClick(() => {
        this.toMember = mi.id;
        this.hint = '';
      })
  }

  @Builder
  DeleteBtn(e: Entry) {
    Button('删除')
      .type(ButtonType.Normal)
      .fontSize(FONT_BODY)
      .fontColor('#FFFFFF')
      .backgroundColor(COL_EXPENSE)
      .height('100%')
      .width(76)
      .onClick(() => {
        this.removeEntry(e);
      })
  }

  build() {
    Column() {
      // ---- 本月汇总 ----
      Column() {
        Row() {
          Text('账目 · ' + Store.currentBookName())
            .fontSize(11)
            .fontColor(COL_SUB)
            .layoutWeight(1)
          Text('维护页可切换')
            .fontSize(11)
            .fontColor(COL_SUB)
        }
        .width('100%')
        .margin({ bottom: 6 })

        Row() {
          Column() {
            Text('本月期末结余')
              .fontSize(FONT_SUB)
              .fontColor(COL_SUB)
            Text(fmtPlain(this.endBalance()))
              .fontSize(30)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.endBalance() >= 0 ? COL_TEXT : COL_EXPENSE)
              .margin({ top: 2 })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Column() {
            Text('全部余额')
              .fontSize(FONT_SUB)
              .fontColor(COL_SUB)
            Text(fmtPlain(this.allBalance()))
              .fontSize(FONT_BODY + 4)
              .fontColor(this.allBalance() >= 0 ? COL_INCOME : COL_EXPENSE)
              .margin({ top: 2 })
          }
          .alignItems(HorizontalAlign.End)
        }
        .width('100%')

        Row() {
          SumCell({ label: '期初余额', value: fmtPlain(Math.abs(this.opening())), color: COL_TEXT, valueSize: FONT_BODY + 2 })
          SumCell({ label: '本月收入', value: fmtPlain(Math.abs(this.monthSum().income)), color: COL_INCOME, valueSize: FONT_BODY + 2 })
          SumCell({ label: '本月支出', value: fmtPlain(Math.abs(this.monthSum().expense)), color: COL_EXPENSE, valueSize: FONT_BODY + 2 })
        }
        .width('100%')
        .margin({ top: 12 })
      }
      .width('100%')
      .padding({ left: PAD + 2, right: PAD + 2, top: 16, bottom: 14 })
      .backgroundColor(COL_CARD)
      .borderRadius(RADIUS)
      .margin({ left: PAD, right: PAD, top: 12 })

      // ---- 输入区 ----
      Column() {
        // 流水类型
        Row() {
          Scroll() {
            Row() {
              this.KindTab('支出', 'expense')
              this.KindTab('收入', 'income')
              this.KindTab('出资', 'capital')
              this.KindTab('转账', 'transfer')
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .layoutWeight(1)
        }
        .width('100%')
        .margin({ bottom: 10 })

        if (this.entryKind === 'transfer') {
          Row() {
            Text('转给')
              .fontSize(FONT_SUB)
              .fontColor(COL_SUB)
              .margin({ right: 10 })
            Scroll() {
              Row() {
                ForEach(this.memberList(), (mi: MemberInfo) => {
                  this.ToMemberChip(mi);
                }, (mi: MemberInfo) => mi.id + '-' + mi.name)
              }
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .layoutWeight(1)
          }
          .width('100%')
          .margin({ bottom: 10 })
        }

        Row() {
          TextInput({ text: this.input, placeholder: '金额，如 100.50，可带备注' })
            .fontSize(FONT_BODY)
            .backgroundColor(COL_BG)
            .borderRadius(RADIUS)
            .padding({ left: 14, right: 14 })
            .height(46)
            .layoutWeight(1)
            .enterKeyType(EnterKeyType.Done)
            .onChange((v: string) => {
              this.input = v;
              this.hint = '';
            })
            .onSubmit(() => {
              this.submit();
            })
          Button('记一笔')
            .fontSize(FONT_BODY)
            .height(46)
            .margin({ left: 8 })
            .backgroundColor(COL_ACCENT)
            .onClick(() => {
              this.submit();
            })
        }
        .width('100%')

        if (this.hint.length > 0) {
          Text(this.hint)
            .fontSize(FONT_SUB)
            .fontColor(COL_EXPENSE)
            .width('100%')
            .margin({ top: 6, left: 4 })
        }

        // ---- 分类选择 ----
        Row() {
          Scroll() {
            Row() {
              ForEach(this.cats, (c: string) => {
                this.CatChip(c);
              }, (c: string) => c)
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .layoutWeight(1)
        }
        .width('100%')
        .margin({ top: 10 })
      }
      .padding({ left: PAD, right: PAD, top: 12, bottom: 12 })

      // ---- 明细范围切换 ----
      Row() {
        Text(this.range === 'month' ? '当月流水' : '全部明细')
          .fontSize(FONT_SUB)
          .fontColor(COL_SUB)
          .layoutWeight(1)

        Row() {
          Text('当月')
            .fontSize(FONT_SUB)
            .fontColor(this.range === 'month' ? COL_ACCENT : COL_SUB)
            .backgroundColor(this.range === 'month' ? COL_ACCENT_BG : COL_CARD)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .borderRadius(12)
            .onClick(() => {
              this.range = 'month';
            })
          Text('全部')
            .fontSize(FONT_SUB)
            .fontColor(this.range === 'all' ? COL_ACCENT : COL_SUB)
            .backgroundColor(this.range === 'all' ? COL_ACCENT_BG : COL_CARD)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .borderRadius(12)
            .margin({ left: 8 })
            .onClick(() => {
              this.range = 'all';
            })
        }
      }
      .width('100%')
      .padding({ left: PAD + 2, right: PAD + 2, top: 4, bottom: 6 })

      // ---- 记录列表 ----
      List() {
        ForEach(this.buildRows(), (row: ListRow) => {
          if (row.isDay) {
            ListItem() {
              Text(row.day)
                .fontSize(FONT_SUB)
                .fontColor(COL_SUB)
                .width('100%')
                .padding({ left: 4, top: 14, bottom: 6 })
            }
          } else {
            ListItem() {
              Row() {
                Column() {
                  Row() {
                    Text(row.entry.cat)
                      .fontSize(FONT_SUB)
                      .fontColor(COL_ACCENT)
                      .backgroundColor(COL_ACCENT_BG)
                      .borderRadius(6)
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    Text(Store.memberName(row.entry.member))
                      .fontSize(FONT_SUB)
                      .fontColor(COL_SUB)
                      .backgroundColor(COL_BG)
                      .borderRadius(6)
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .margin({ left: 6 })
                    Text(this.kindLabel(row.entry.kind))
                      .fontSize(FONT_SUB)
                      .fontColor(COL_SUB)
                      .borderRadius(6)
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .margin({ left: 6 })
                    if (row.entry.kind === 'transfer' && row.entry.toMember && row.entry.toMember.length > 0) {
                      Text('转 ' + Store.memberName(row.entry.toMember))
                        .fontSize(FONT_SUB)
                        .fontColor(COL_ACCENT)
                        .backgroundColor(COL_ACCENT_BG)
                        .borderRadius(6)
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .margin({ left: 6 })
                    }
                    Text(row.entry.note)
                      .fontSize(FONT_BODY)
                      .fontColor(COL_TEXT)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .margin({ left: 8 })
                      .layoutWeight(1)
                  }
                  .width('100%')

                  Text(fmtTime(row.entry.ts))
                    .fontSize(FONT_SUB)
                    .fontColor(COL_SUB)
                    .margin({ top: 4 })
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Text(fmtSigned(row.entry.cents))
                  .fontSize(18)
                  .fontColor(row.entry.cents >= 0 ? COL_INCOME : COL_EXPENSE)
                  .margin({ left: 8 })
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 12, bottom: 12 })
              .backgroundColor(COL_CARD)
              .borderRadius(RADIUS)
              .onClick(() => {
                this.onEdit(row.entry);
              })
            }
            .swipeAction({ end: this.DeleteBtn(row.entry) })
            .margin({ bottom: 8 })
          }
        }, (row: ListRow) => row.isDay
          ? ('d' + row.day)
          : ('e' + row.entry.id.toString() + '-' + row.entry.cents.toString() + '-' + row.entry.cat +
            '-' + row.entry.note + '-' + row.entry.ts.toString()))
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: PAD, right: PAD })
      .scrollBar(BarState.Off)

      if (this.visible().length === 0) {
        Text(this.range === 'all' ? '还没有账目。上面输一句，比如 -35 早饭' : '这个月还没有账目')
          .fontSize(FONT_SUB)
          .fontColor(COL_SUB)
          .margin({ bottom: 24 })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(COL_BG)
  }
}
