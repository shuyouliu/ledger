import { Store } from '../model/Store';
import { Entry, EntryKind, Member, MemberInfo, PeriodSum, SCOPE_ALL, ViewScope } from '../model/Types';
import { fmtDayLabel, fmtSigned, fmtTime, parseInput, fmtPlain, monthKey } from '../model/Fmt';
import {
  entriesOfMonth, sumPeriod, filterScopeList, capitalTotal,
  memberBalance, poolBalance, openingMember, openingPool
} from '../model/Stats';
import {
  COL_ACCENT, COL_ACCENT_BG, COL_BG, COL_CARD, COL_EXPENSE, COL_INCOME,
  COL_LINE, COL_SUB, COL_TEXT, FONT_BODY, FONT_SUB, PAD, RADIUS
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
  @Link @Watch('onCatsChanged') cats: string[];
  @Link members: MemberInfo[];
  @Prop @Watch('onScopeChanged') scope: ViewScope = SCOPE_ALL;
  /** 数据版本号：父级数据变化后自增，触发本页重算 */
  @Prop dataTick: number = 0;
  onScope: (v: ViewScope) => void = () => {
  };
  @State input: string = '';
  @State hint: string = '';
  @State selectedCat: string = '';
  @State range: string = 'month'; // month=当月 / all=全部明细
  /** 这条账记在谁名下：支出/收入=记账人，出资=出资人，转账=转出方 */
  @State payer: Member = '';
  @State toMember: Member = '';
  @State entryKind: EntryKind = 'expense';
  /** 「更多」抽屉：出资、转账这类低频动作收在里面 */
  @State drawer: boolean = false;
  onEdit: (e: Entry) => void = () => {
  };
  /** 本地账目变更后通知父级刷新数据版本号 */
  onDataChanged: () => void = () => {
  };

  aboutToAppear(): void {
    if (this.selectedCat.length === 0 && this.cats.length > 0) {
      this.selectedCat = this.cats[0];
    }
    if (this.payer.length === 0) {
      this.payer = Store.defaultMemberId();
    }
    if (this.toMember.length === 0) {
      if (this.members.length > 1) {
        this.toMember = this.members[1].id;
      }
    }
  }

  /** 分类被删掉后，选中项要跟着换，否则会继续用已删除的分类记账 */
  onCatsChanged(): void {
    if (this.selectedCat.length === 0 || this.cats.indexOf(this.selectedCat) < 0) {
      this.selectedCat = this.cats.length > 0 ? this.cats[0] : '';
    }
  }

  /** 切视角时归属跟着切过去，记谁的账就默认记在谁名下 */
  onScopeChanged(): void {
    if (this.scope !== SCOPE_ALL) {
      this.payer = this.scope;
    }
  }

  private memberList(): MemberInfo[] {
    return this.members;
  }

  private currentMonth(): string {
    return monthKey(Date.now());
  }

  /** 按当前视角过滤后的账目（列表用，转账收方也能看到） */
  private scoped(): Entry[] {
    return filterScopeList(this.entries, this.scope);
  }

  /** 期初余额：看总账时是全体期初，看某人时是这个人的期初 */
  private opening(): number {
    if (this.scope === SCOPE_ALL) {
      return openingPool(this.entries, this.currentMonth());
    }
    return openingMember(this.entries, this.scope, this.currentMonth());
  }

  /** 本月收支：看某人时只算这个人的收入与支出 */
  private monthSum(): PeriodSum {
    if (this.scope === SCOPE_ALL) {
      return sumPeriod(this.entries, this.currentMonth());
    }
    const mine: Entry[] = [];
    for (let i = 0; i < this.entries.length; i++) {
      const e: Entry = this.entries[i];
      if (e.kind !== 'transfer' && e.member === this.scope) {
        mine.push(e);
      }
    }
    return sumPeriod(mine, this.currentMonth());
  }

  /** 我看到的余额：看总账时等于总余额，看某人时是这个人的余额 */
  private myBalance(): number {
    if (this.scope === SCOPE_ALL) {
      return poolBalance(this.entries);
    }
    return memberBalance(this.entries, this.scope);
  }

  /** 总余额：全部合伙人的合计，转账不影响 */
  private totalBalance(): number {
    return poolBalance(this.entries);
  }

  /** 当前视角的名字，用于标题 */
  private scopeName(): string {
    if (this.scope === SCOPE_ALL) {
      return '总余额';
    }
    return Store.memberName(this.scope) + ' 的余额';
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
    // 类型决定符号：收入/出资为正，支出/转账（钱被取走）为负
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
    if (this.payer.length === 0) {
      this.hint = this.entryKind === 'capital' ? '先选是谁出资' :
        (this.entryKind === 'transfer' ? '先选从谁那里转出' : '先选这条记在谁名下');
      return;
    }
    if (this.entryKind === 'transfer') {
      if (this.toMember.length === 0) {
        this.hint = '先选转给谁';
        return;
      }
      if (this.toMember === this.payer) {
        this.hint = '转出和转入不能是同一个人';
        return;
      }
      // 只记一条：钱从共用资金池里被转出方取走，余额随之减少
      Store.add(-r.cents, this.selectedCat, r.note, Date.now(), this.payer, 'transfer', this.toMember);
    } else {
      Store.add(r.cents, this.selectedCat, r.note, Date.now(), this.payer, this.entryKind, '');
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

  /** 归属行的标题：支出/收入=记在，出资=出资人，转账=从 */
  private payerLabel(): string {
    if (this.entryKind === 'capital') {
      return '出资人';
    }
    if (this.entryKind === 'transfer') {
      return '从';
    }
    return '记在';
  }

  /** 当前视角下这条账是不是「别人转给我的」 */
  private isIncoming(e: Entry): boolean {
    return e.kind === 'transfer' && this.scope !== SCOPE_ALL &&
      e.member !== this.scope && e.toMember === this.scope;
  }

  /** 列表里显示的金额：转入视角看成「收到」，其余按原符号 */
  private rowCents(e: Entry): number {
    return this.isIncoming(e) ? -e.cents : e.cents;
  }

  /** 转账标签：转出方看「转给 X」，收方看「来自 X」 */
  private transferLabel(e: Entry): string {
    if (this.isIncoming(e)) {
      return '来自 ' + Store.memberName(e.member);
    }
    const to: string = (typeof e.toMember === 'string') ? e.toMember : '';
    return '转给 ' + Store.memberName(to);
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

  /** 收支按钮：只占一个符号的位置，红底减、绿底加 */
  @Builder
  SignBtn(sign: string, k: EntryKind) {
    Text(sign)
      .fontSize(22)
      .fontWeight(FontWeight.Bold)
      .width(42)
      .height(46)
      .textAlign(TextAlign.Center)
      .fontColor(this.entryKind === k ? Color.White : (k === 'income' ? COL_INCOME : COL_EXPENSE))
      .backgroundColor(this.entryKind === k ? (k === 'income' ? COL_INCOME : COL_EXPENSE) : '#E6E8EC')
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
  PayerChip(mi: MemberInfo) {
    Text(mi.name)
      .fontSize(FONT_SUB)
      .fontColor(this.payer === mi.id ? Color.White : COL_SUB)
      .backgroundColor(this.payer === mi.id ? COL_ACCENT : COL_CARD)
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .borderRadius(12)
      .margin({ right: 8 })
      .onClick(() => {
        this.payer = mi.id;
        this.hint = '';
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
    Stack({ alignContent: Alignment.Bottom }) {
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
            Text(this.scopeName())
              .fontSize(FONT_SUB)
              .fontColor(COL_SUB)
            Text(fmtPlain(this.myBalance()))
              .fontSize(30)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.myBalance() >= 0 ? COL_TEXT : COL_EXPENSE)
              .margin({ top: 2 })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Column() {
            Text(this.scope === SCOPE_ALL ? '累计出资' : '总余额')
              .fontSize(FONT_SUB)
              .fontColor(COL_SUB)
            Text(fmtPlain(this.scope === SCOPE_ALL ? capitalTotal(this.entries) : this.totalBalance()))
              .fontSize(FONT_BODY + 4)
              .fontColor(COL_INCOME)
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
        // 收支用符号切换，出资/转账收进「更多」
        Row() {
          this.SignBtn('−', 'expense')
          this.SignBtn('+', 'income')
          if (this.entryKind === 'capital' || this.entryKind === 'transfer') {
            Text(this.kindLabel(this.entryKind))
              .fontSize(FONT_SUB)
              .fontColor(COL_ACCENT)
              .backgroundColor(COL_ACCENT_BG)
              .borderRadius(10)
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          }
          Blank()
          Text('出资 · 转账')
            .fontSize(FONT_SUB)
            .fontColor(COL_SUB)
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .backgroundColor('#E6E8EC')
            .borderRadius(10)
            .onClick(() => {
              this.drawer = true;
            })
        }
        .width('100%')
        .margin({ bottom: 10 })

        // 这条账记在谁名下：支出/收入=记账人，出资=出资人，转账=转出方
        // 只有一个合伙人时没有选的必要，整行省掉
        if (this.memberList().length > 1) {
          Row() {
            Text(this.payerLabel())
              .fontSize(FONT_SUB)
              .fontColor(COL_SUB)
              .margin({ right: 10 })
            Scroll() {
              Row() {
                ForEach(this.memberList(), (mi: MemberInfo) => {
                  this.PayerChip(mi);
                }, (mi: MemberInfo) => 'p' + mi.id + '-' + mi.name)
              }
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .layoutWeight(1)
          }
          .width('100%')
          .margin({ bottom: 8 })
        }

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
                }, (mi: MemberInfo) => 't' + mi.id + '-' + mi.name)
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
                    if (row.entry.kind === 'transfer') {
                      Text(this.transferLabel(row.entry))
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

                Text(fmtSigned(this.rowCents(row.entry)))
                  .fontSize(19)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.rowCents(row.entry) >= 0 ? COL_INCOME : COL_EXPENSE)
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

      // ---- 低频动作抽屉：出资 / 转账 ----
      if (this.drawer) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('#66000000')
          .onClick(() => {
            this.drawer = false;
          })

        Column() {
          Row() {
            Text('其他记账动作')
              .fontSize(FONT_BODY)
              .fontWeight(FontWeight.Medium)
              .fontColor(COL_TEXT)
              .layoutWeight(1)
            Text('关闭')
              .fontSize(FONT_SUB)
              .fontColor(COL_SUB)
              .onClick(() => {
                this.drawer = false;
              })
          }
          .width('100%')
          .padding({ left: PAD, right: PAD, top: 18, bottom: 10 })

          Row() {
            Column() {
              Text('出资')
                .fontSize(FONT_BODY)
                .fontColor(this.entryKind === 'capital' ? COL_ACCENT : COL_TEXT)
              Text('把钱投进共同资金池，要选是谁出的')
                .fontSize(FONT_SUB)
                .fontColor(COL_SUB)
                .margin({ top: 4 })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            if (this.entryKind === 'capital') {
              Text('已选')
                .fontSize(FONT_SUB)
                .fontColor(COL_ACCENT)
            }
          }
          .width('100%')
          .padding({ left: PAD, right: PAD, top: 16, bottom: 16 })
          .onClick(() => {
            this.entryKind = 'capital';
            this.drawer = false;
            this.hint = '';
          })

          Divider().color(COL_LINE).margin({ left: PAD, right: PAD })

          Row() {
            Column() {
              Text('转账')
                .fontSize(FONT_BODY)
                .fontColor(this.entryKind === 'transfer' ? COL_ACCENT : COL_TEXT)
              Text('合伙人之间划转，钱没离开这个盘子')
                .fontSize(FONT_SUB)
                .fontColor(COL_SUB)
                .margin({ top: 4 })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            if (this.entryKind === 'transfer') {
              Text('已选')
                .fontSize(FONT_SUB)
                .fontColor(COL_ACCENT)
            }
          }
          .width('100%')
          .padding({ left: PAD, right: PAD, top: 16, bottom: 16 })
          .onClick(() => {
            this.entryKind = 'transfer';
            this.drawer = false;
            this.hint = '';
          })

          Text('选好后回到上面填金额、选分类，点「记一笔」入账')
            .fontSize(FONT_SUB)
            .fontColor(COL_SUB)
            .width('100%')
            .padding({ left: PAD, right: PAD, top: 4, bottom: 24 })
        }
        .width('100%')
        .backgroundColor(COL_CARD)
        .borderRadius({ topLeft: 20, topRight: 20 })
      }
    }
    .width('100%')
    .height('100%')
  }
}
