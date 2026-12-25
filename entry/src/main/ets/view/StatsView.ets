import { Store } from '../model/Store';
import {
  CatSum, Entry, entryTags, KindSum, MemberInfo, MonthTrend, PeriodStats, PeriodSum, TagSum, ViewScope, YearSum
} from '../model/Types';
import { fmtPlain, fmtSigned, fmtDay, monthKey } from '../model/Fmt';
import {
  allMonths, allTagsOf, entriesOfCategory, entriesOfMonth, filterKind, filterScope, filterTag, monthlyTrend,
  periodStats, shiftMonth, sumByCategory, sumByTag, sumByYear, sumKind, sumPeriod
} from '../model/Stats';
import {
  COL_ACCENT, COL_ACCENT_BG, COL_CARD, COL_EXPENSE, COL_INCOME, COL_WARN,
  COL_SUB, COL_TEXT, FONT_BODY, FONT_SUB, PAD, RADIUS
} from './Theme';
import { SumCell, StatCell, TrendItem, YearRow } from './Cells';

/**
 * 统计页：先按月看（或者切到「全部」），下面是分类汇总，
 * 点一个分类能展开它在这个月的明细。
 */
@Component
export struct StatsView {
  @Link entries: Entry[];
  @Link members: MemberInfo[];
  @Prop scope: ViewScope = '';
  /** 数据版本号：父级数据变化后自增，触发本页重算 */
  @Prop dataTick: number = 0;
  onScope: (v: ViewScope) => void = () => {
  };
  @State month: string = monthKey(Date.now()); // 空字符串表示「全部」
  @State expanded: string = '';
  @State showMonthList: boolean = false;
  /** 流水类型筛选：all / expense / income / capital / transfer */
  @State kindFilter: string = 'all';
  /** 标签筛选：空字符串表示不按标签筛 */
  @State tagFilter: string = '';
  /** 趋势区间：6 个月或 12 个月（1 年） */
  @State trendMonths: number = 6;
  /** 明细列表一次渲染多少条，避免几千笔时首帧卡顿 */
  @State detailLimit: number = 200;

  private memberList(): MemberInfo[] {
    return this.members;
  }

  private kindName(k: string): string {
    if (k === 'expense') {
      return '支出';
    }
    if (k === 'income') {
      return '收入';
    }
    if (k === 'capital') {
      return '出资';
    }
    if (k === 'transfer') {
      return '转账';
    }
    return '全部';
  }

  private kindColor(k: string): string {
    if (k === 'expense') {
      return COL_EXPENSE;
    }
    if (k === 'income' || k === 'capital') {
      return COL_INCOME;
    }
    return COL_ACCENT;
  }

  /** 当前筛选类型的合计与笔数 */
  private kindSum(): KindSum {
    return sumKind(this.scoped(), this.month, this.kindFilter);
  }

  /** 明细列表：当前视角 + 当前时间段 + 当前类型，Store 已是新的在前 */
  private detailAll(): Entry[] {
    return filterKind(entriesOfMonth(this.scoped(), this.month), this.kindFilter);
  }

  /** 只渲染前 detailLimit 条，其余点「加载更多」 */
  private detailList(): Entry[] {
    const list: Entry[] = this.detailAll();
    if (list.length > this.detailLimit) {
      return list.slice(0, this.detailLimit);
    }
    return list;
  }

  private detailMeta(e: Entry): string {
    let s: string = fmtDay(e.ts);
    if (e.cat.length > 0) {
      s += ' · ' + e.cat;
    }
    if (e.kind === 'transfer') {
      s += ' · 转给 ' + this.memberLabel(e.toMember === undefined ? '' : e.toMember);
    }
    return s;
  }

  /** 明细行里那串 #标签 */
  private tagLine(e: Entry): string {
    const tags: string[] = entryTags(e);
    let s: string = '';
    for (let i = 0; i < tags.length; i++) {
      s += (i > 0 ? ' ' : '') + '#' + tags[i];
    }
    return s;
  }

  /** 按 id 取名：查本组件的 members（响应式），改名/导入后跟着变 */
  private memberLabel(id: string): string {
    for (let i = 0; i < this.members.length; i++) {
      if (this.members[i].id === id) {
        return this.members[i].name;
      }
    }
    return id;
  }

  /** 筛选条的顺序 */
  private kindTabs(): string[] {
    return ['all', 'expense', 'income', 'capital', 'transfer'];
  }

  private yearSums(): YearSum[] {
    return sumByYear(this.scoped());
  }

  private monthList(): string[] {
    return allMonths(this.scoped());
  }

  private scoped(): Entry[] {
    // 先按视角，再按标签；标签为空时 filterTag 原样返回
    return filterTag(filterScope(this.entries, this.scope), this.tagFilter);
  }

  /** 当前视角下用过的标签，给筛选条用 */
  private tagOptions(): string[] {
    return allTagsOf(filterScope(this.entries, this.scope));
  }

  private tagSums(): TagSum[] {
    return sumByTag(filterScope(this.entries, this.scope), this.month);
  }

  /** 标签汇总里的收入合计（分） */
  private tagIncome(): number {
    let v: number = 0;
    const t: TagSum[] = this.tagSums();
    for (let i = 0; i < t.length; i++) {
      v += t[i].income;
    }
    return v;
  }

  /** 标签汇总里的支出合计（分，正数） */
  private tagExpense(): number {
    let v: number = 0;
    const t: TagSum[] = this.tagSums();
    for (let i = 0; i < t.length; i++) {
      v += t[i].expense;
    }
    return v;
  }

  private sum(): PeriodSum {
    return sumPeriod(this.scoped(), this.month);
  }

  private catSums(): CatSum[] {
    return sumByCategory(this.scoped(), this.month);
  }

  private stats(): PeriodStats {
    return periodStats(this.scoped(), this.month);
  }

  private trend(): MonthTrend[] {
    return monthlyTrend(this.scoped(), this.trendMonths);
  }

  /** 趋势条形最大基数（四个维度取大，避免除 0） */
  private trendMax(): number {
    let max: number = 1;
    const t: MonthTrend[] = this.trend();
    for (let i = 0; i < t.length; i++) {
      if (t[i].income > max) {
        max = t[i].income;
      }
      if (t[i].expense > max) {
        max = t[i].expense;
      }
      if (t[i].capital > max) {
        max = t[i].capital;
      }
      if (t[i].transfer > max) {
        max = t[i].transfer;
      }
    }
    return max;
  }

  private periodLabel(): string {
    return this.month.length === 0 ? '全部' : this.month;
  }

  private currentMonth(): string {
    return monthKey(Date.now());
  }

  private monthShort(m: string): string {
    const m2: RegExpExecArray | null = /^\d{4}-(\d{2})$/.exec(m);
    return m2 === null ? m : (Number.parseInt(m2[1]) + '月');
  }

  private barRatio(v: number): string {
    const r: number = this.trendMax() > 0 ? v / this.trendMax() : 0;
    return Math.round(r * 100).toString() + '%';
  }

  @Builder
  LegendDot(color: string, label: string) {
    Row() {
      Row()
        .width(8)
        .height(8)
        .backgroundColor(color)
        .borderRadius(4)
        .margin({ right: 4 })
      Text(label)
        .fontSize(FONT_SUB)
        .fontColor(COL_SUB)
    }
    .margin({ right: 12 })
  }

  @Builder
  CatRow(s: CatSum) {
    Column() {
      Row() {
        Column() {
          Text(s.cat)
            .fontSize(FONT_BODY)
            .fontColor(COL_TEXT)
          Text(s.count.toString() + ' 笔')
            .fontSize(FONT_SUB)
            .fontColor(COL_SUB)
            .margin({ top: 3 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Column() {
          if (s.expense > 0) {
            Text(fmtSigned(-s.expense))
              .fontSize(FONT_BODY)
              .fontColor(COL_EXPENSE)
          }
          if (s.income > 0) {
            Text(fmtSigned(s.income))
              .fontSize(FONT_BODY)
              .fontColor(COL_INCOME)
              .margin({ top: s.expense > 0 ? 3 : 0 })
          }
        }
        .alignItems(HorizontalAlign.End)
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 12, bottom: 12 })

      // 展开：这条分类在该时间段的明细
      if (this.expanded === s.cat) {
        Column() {
          ForEach(entriesOfCategory(this.scoped(), s.cat, this.month), (e: Entry) => {
            Row() {
              Text(fmtDay(e.ts) + ' ' + (e.note.length > 0 ? e.note : '-'))
                .fontSize(FONT_SUB)
                .fontColor(COL_SUB)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
              Text(fmtSigned(e.cents))
                .fontSize(FONT_SUB)
                .fontColor(e.cents >= 0 ? COL_INCOME : COL_EXPENSE)
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 6, bottom: 6 })
          }, (e: Entry) => 'x' + e.id.toString() + '-' + e.cents.toString() + '-' + e.note)
        }
        .width('100%')
        .padding({ bottom: 8 })
        .backgroundColor('#FAFBFC')
      }
    }
    .width('100%')
    .backgroundColor(COL_CARD)
    .borderRadius(RADIUS)
    .margin({ bottom: 8 })
    .onClick(() => {
      this.expanded = (this.expanded === s.cat) ? '' : s.cat;
    })
  }

  /** 明细里显示的金额：站在当前视角，「别人转给我的」看成收到，其余按原符号 */
  private rowCents(e: Entry): number {
    if (e.kind === 'transfer' && this.scope !== 'ALL' &&
      e.member !== this.scope && e.toMember === this.scope) {
      return -e.cents;
    }
    return e.cents;
  }

  @Builder
  DetailRow(e: Entry) {    Column() {
      Row() {
        Text(e.note.length > 0 ? e.note : '（无备注）')
          .fontSize(FONT_BODY)
          .fontColor(e.note.length > 0 ? COL_TEXT : COL_SUB)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(fmtSigned(this.rowCents(e)))
          .fontSize(FONT_BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.rowCents(e) >= 0 ? COL_INCOME : COL_EXPENSE)
          .margin({ left: 8 })
      }
      .width('100%')

      Row() {
        Text(this.detailMeta(e))
          .fontSize(FONT_SUB)
          .fontColor(COL_SUB)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        if (e.tags !== undefined && e.tags.length > 0) {
          Text(this.tagLine(e))
            .fontSize(FONT_SUB)
            .fontColor(COL_ACCENT)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ left: 8 })
        }
        Text(this.kindName(e.kind))
          .fontSize(FONT_SUB)
          .fontColor(COL_SUB)
          .margin({ left: 8 })
      }
      .width('100%')
      .margin({ top: 4 })
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 12, bottom: 12 })
    .backgroundColor(COL_CARD)
    .borderRadius(RADIUS)
    .margin({ bottom: 8 })
  }

  build() {
    Scroll() {
      Column() {
      // ---- 视角 + 时间段切换 ----
      Row() {
        Row() {
          ForEach(this.memberList(), (mi: MemberInfo) => {
            Text(mi.name)
              .fontSize(FONT_SUB)
              .fontColor(this.scope === mi.id ? Color.White : COL_SUB)
              .backgroundColor(this.scope === mi.id ? COL_ACCENT : COL_CARD)
              .padding({ left: 10, right: 10, top: 6, bottom: 6 })
              .borderRadius(12)
              .margin({ right: 6 })
              .onClick(() => {
                this.onScope(mi.id);
              })
          }, (mi: MemberInfo) => mi.id + '-' + mi.name)
        }
        .layoutWeight(1)

        Text('<')
          .fontSize(18)
          .fontColor(COL_TEXT)
          .padding({ left: 12, right: 12, top: 4, bottom: 4 })
          .onClick(() => {
            this.month = shiftMonth(this.month.length === 0 ? monthKey(this.entries.length > 0 ? this.entries[0].ts : Date.now()) : this.month, -1);
            this.expanded = '';
          })
        Text(this.periodLabel())
          .fontSize(FONT_BODY)
          .fontColor(COL_TEXT)
          .onClick(() => {
            this.showMonthList = !this.showMonthList;
          })
        Text('>')
          .fontSize(18)
          .fontColor(COL_TEXT)
          .padding({ left: 12, right: 12, top: 4, bottom: 4 })
          .onClick(() => {
            this.month = shiftMonth(this.month.length === 0 ? monthKey(this.entries.length > 0 ? this.entries[0].ts : Date.now()) : this.month, 1);
            this.expanded = '';
          })
      }
      .width('100%')
      .padding({ left: PAD, right: PAD, top: 8, bottom: 8 })

      // ---- 月份选择 ----
      if (this.showMonthList) {
        Column() {
          Row() {
            Text('全部时间段')
              .fontSize(FONT_BODY)
              .fontColor(this.month.length === 0 ? COL_ACCENT : COL_TEXT)
              .layoutWeight(1)
            Text('查看')
              .fontSize(FONT_SUB)
              .fontColor(COL_ACCENT)
          }
          .width('100%')
          .padding(14)
          .backgroundColor(this.month.length === 0 ? COL_ACCENT_BG : COL_CARD)
          .borderRadius(RADIUS)
          .margin({ bottom: 8 })
          .onClick(() => {
            this.month = '';
            this.showMonthList = false;
            this.expanded = '';
            this.detailLimit = 200;
          })

          ForEach(this.monthList(), (m: string) => {
            Row() {
              Text(m === this.currentMonth() ? m + '（本月）' : m)
                .fontSize(FONT_BODY)
                .fontColor(this.month === m ? COL_ACCENT : COL_TEXT)
                .layoutWeight(1)
              Text('查看')
                .fontSize(FONT_SUB)
                .fontColor(COL_ACCENT)
            }
            .width('100%')
            .padding(14)
            .backgroundColor(this.month === m ? COL_ACCENT_BG : COL_CARD)
            .borderRadius(RADIUS)
            .margin({ bottom: 8 })
            .onClick(() => {
              this.month = m;
              this.showMonthList = false;
              this.expanded = '';
              this.detailLimit = 200;
            })
          }, (m: string) => m)
        }
        .width('100%')
        .padding({ left: PAD, right: PAD, bottom: 4 })
      }

      // ---- 流水类型筛选：全部 / 支出 / 收入 / 出资 / 转账 ----
      Scroll() {
        Row() {
          ForEach(this.kindTabs(), (k: string) => {
            Text(this.kindName(k))
              .fontSize(FONT_SUB)
              .fontColor(this.kindFilter === k ? Color.White : COL_SUB)
              .backgroundColor(this.kindFilter === k ? COL_ACCENT : COL_CARD)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(12)
              .margin({ right: 6 })
              .onClick(() => {
                this.kindFilter = k;
                this.expanded = '';
                this.detailLimit = 200;
              })
          }, (k: string) => 'k' + k)
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .padding({ left: PAD, right: PAD, bottom: 10 })

      // ---- 标签筛选：只列这个视角下真用过的标签 ----
      if (this.tagOptions().length > 0) {
        Scroll() {
          Row() {
            Text('标签')
              .fontSize(FONT_SUB)
              .fontColor(COL_SUB)
              .margin({ right: 8 })
            Text('全部')
              .fontSize(FONT_SUB)
              .fontColor(this.tagFilter.length === 0 ? Color.White : COL_SUB)
              .backgroundColor(this.tagFilter.length === 0 ? COL_ACCENT : COL_CARD)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(12)
              .margin({ right: 6 })
              .onClick(() => {
                this.tagFilter = '';
                this.expanded = '';
                this.detailLimit = 200;
              })
            ForEach(this.tagOptions(), (t: string) => {
              Text('#' + t)
                .fontSize(FONT_SUB)
                .fontColor(this.tagFilter === t ? Color.White : COL_ACCENT)
                .backgroundColor(this.tagFilter === t ? COL_ACCENT : COL_ACCENT_BG)
                .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                .borderRadius(12)
                .margin({ right: 6 })
                .onClick(() => {
                  this.tagFilter = t;
                  this.expanded = '';
                  this.detailLimit = 200;
                })
            }, (t: string) => 'tf-' + t + '-' + (this.tagFilter === t ? '1' : '0'))
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
        .padding({ left: PAD, right: PAD, bottom: 10 })
      }

      // ---- 合计 ----
      Column() {
        if (this.kindFilter === 'all') {
          Row() {
            SumCell({ label: '收入', value: fmtPlain(this.sum().income), color: COL_INCOME })
            SumCell({ label: '支出', value: fmtPlain(this.sum().expense), color: COL_EXPENSE })
            SumCell({
              label: '收支结余',
              value: fmtPlain(this.sum().income - this.sum().expense),
              color: this.sum().income - this.sum().expense >= 0 ? COL_INCOME : COL_EXPENSE
            })
          }
          .width('100%')

          Row() {
            Text('收支 ' + this.sum().count.toString() + ' 笔')
              .fontSize(FONT_SUB)
              .fontColor(COL_SUB)
              .layoutWeight(1)
            Text('余额见记账页顶部')
              .fontSize(FONT_SUB)
              .fontColor(COL_SUB)
          }
          .width('100%')
          .margin({ top: 8 })
        } else {
          Row() {
            SumCell({
              label: this.kindName(this.kindFilter) + '合计',
              value: fmtPlain(this.kindSum().total),
              color: this.kindColor(this.kindFilter)
            })
            SumCell({
              label: '笔数',
              value: this.kindSum().count.toString() + ' 笔',
              color: COL_TEXT
            })
            SumCell({
              label: '平均每笔',
              value: fmtPlain(this.kindSum().count > 0 ? Math.round(this.kindSum().total / this.kindSum().count) : 0),
              color: COL_SUB
            })
          }
          .width('100%')

          Row() {
            Text(this.periodLabel() + ' · 按时间从新到旧')
              .fontSize(FONT_SUB)
              .fontColor(COL_SUB)
              .layoutWeight(1)
          }
          .width('100%')
          .margin({ top: 8 })
        }
      }
      .width('100%')
      .padding(14)
      .backgroundColor(COL_CARD)
      .borderRadius(RADIUS)
      .margin({ left: PAD, right: PAD, bottom: 12 })

      // 支出概览、趋势、年度只在「全部」时显示；筛到单一类型时整屏让给明细
      if (this.kindFilter === 'all') {
      // ---- 支出概览 ----
      Column() {
        Row() {
          StatCell({ label: '平均每笔支出', value: fmtPlain(this.stats().avgExpense), color: COL_TEXT })
          StatCell({ label: '日均支出', value: fmtPlain(this.stats().dailyAvg), color: COL_EXPENSE })
        }
        .width('100%')
        .margin({ bottom: 12 })
        Row() {
          StatCell({ label: '最大单笔支出', value: fmtPlain(this.stats().maxExpense), color: COL_EXPENSE })
          StatCell({ label: '支出笔数', value: this.stats().expenseCount.toString() + ' 笔', color: COL_SUB })
        }
        .width('100%')
      }
      .width('100%')
      .padding(14)
      .backgroundColor(COL_CARD)
      .borderRadius(RADIUS)
      .margin({ left: PAD, right: PAD, bottom: 12 })

      // ---- 近 6 个月 / 近 1 年收支趋势（含出资、转账） ----
      Column() {
        Row() {
          Text(this.trendMonths === 12 ? '近 1 年收支' : '近 6 个月收支')
            .fontSize(FONT_BODY)
            .fontColor(COL_TEXT)
            .layoutWeight(1)
          Text('6个月')
            .fontSize(FONT_SUB)
            .fontColor(this.trendMonths === 6 ? Color.White : COL_SUB)
            .backgroundColor(this.trendMonths === 6 ? COL_ACCENT : '#EDEFF2')
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(10)
            .onClick(() => {
              this.trendMonths = 6;
            })
          Text('1年')
            .fontSize(FONT_SUB)
            .fontColor(this.trendMonths === 12 ? Color.White : COL_SUB)
            .backgroundColor(this.trendMonths === 12 ? COL_ACCENT : '#EDEFF2')
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(10)
            .margin({ left: 6 })
            .onClick(() => {
              this.trendMonths = 12;
            })
        }
        .width('100%')
        .margin({ bottom: 8 })

        Row() {
          this.LegendDot(COL_INCOME, '收入')
          this.LegendDot(COL_EXPENSE, '支出')
          this.LegendDot(COL_ACCENT, '出资')
          this.LegendDot(COL_WARN, '转账')
        }
        .width('100%')
        .margin({ bottom: 8 })

        Column() {
          ForEach(this.trend(), (t: MonthTrend) => {
            TrendItem({
              monthLabel: this.monthShort(t.month),
              income: t.income,
              expense: t.expense,
              capital: t.capital,
              transfer: t.transfer
            })
          }, (t: MonthTrend) => t.month + '-' + t.income.toString() + '-' + t.expense.toString() +
            '-' + t.capital.toString() + '-' + t.transfer.toString())
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: PAD, right: PAD, bottom: 4 })

      // ---- 年度汇总 ----
      if (this.yearSums().length > 0) {
        Column() {
          Text('年度汇总')
            .fontSize(FONT_BODY)
            .fontColor(COL_TEXT)
            .width('100%')
            .margin({ bottom: 10 })
          ForEach(this.yearSums(), (y: YearSum) => {
            YearRow({ year: y.year, net: y.net, income: y.income, expense: y.expense, count: y.count })
          }, (y: YearSum) => y.year + '-' + y.net.toString() + '-' + y.income.toString() +
            '-' + y.expense.toString() + '-' + y.count.toString())
        }
        .width('100%')
        .padding({ left: PAD, right: PAD, bottom: 4 })
      }
      }

      // ---- 标签汇总：一条账挂多个标签时会在每个标签下各算一次 ----
      if (this.kindFilter === 'all' && this.tagSums().length > 0) {
        Column() {
          Row() {
            Text('标签汇总')
              .fontSize(FONT_BODY)
              .fontColor(COL_TEXT)
              .layoutWeight(1)
            Text('多标签的账会重复计入')
              .fontSize(FONT_SUB)
              .fontColor(COL_SUB)
          }
          .width('100%')
          .margin({ bottom: 6 })

          ForEach(this.tagSums(), (s: TagSum) => {
            Row() {
              Text('#' + s.tag)
                .fontSize(FONT_BODY)
                .fontColor(this.tagFilter === s.tag ? COL_ACCENT : COL_TEXT)
                .layoutWeight(1)
              Text(s.expense > 0 ? '支 ' + fmtPlain(s.expense) : '')
                .fontSize(FONT_SUB)
                .fontColor(COL_EXPENSE)
                .margin({ right: 8 })
              Text(s.income > 0 ? '收 ' + fmtPlain(s.income) : '')
                .fontSize(FONT_SUB)
                .fontColor(COL_INCOME)
                .margin({ right: 8 })
              Text(s.count.toString() + ' 笔')
                .fontSize(FONT_SUB)
                .fontColor(COL_SUB)
            }
            .width('100%')
            .padding({ top: 11, bottom: 11 })
            .onClick(() => {
              // 点一行就把这个标签当成筛选条件，回到上面的口径
              this.tagFilter = s.tag;
              this.expanded = '';
              this.detailLimit = 200;
            })
          }, (s: TagSum) => 'ts' + s.tag + '-' + s.income.toString() + '-' + s.expense.toString() +
            '-' + s.count.toString() + '-' + (this.tagFilter === s.tag ? '1' : '0'))

          // 合计：收入 - 支出 = 净额；口径同上，多标签的账会重复计入
          Row() {
            Text('合计')
              .fontSize(FONT_BODY)
              .fontColor(COL_TEXT)
              .layoutWeight(1)
            Text('收 ' + fmtPlain(this.tagIncome()))
              .fontSize(FONT_SUB)
              .fontColor(COL_INCOME)
              .margin({ right: 8 })
            Text('支 ' + fmtPlain(this.tagExpense()))
              .fontSize(FONT_SUB)
              .fontColor(COL_EXPENSE)
              .margin({ right: 8 })
            Text('净 ' + fmtSigned(this.tagIncome() - this.tagExpense()))
              .fontSize(FONT_BODY)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.tagIncome() - this.tagExpense() >= 0 ? COL_INCOME : COL_EXPENSE)
          }
          .width('100%')
          .padding({ top: 11, bottom: 11 })
          .border({ width: { top: 1 }, color: '#EEF0F3' })
        }
        .width('100%')
        .padding({ left: PAD, right: PAD, bottom: 10 })
      }

      // ---- 分类汇总 ----
      if (this.kindFilter === 'all') {
        Column() {
          ForEach(this.catSums(), (s: CatSum) => {
            this.CatRow(s);
          }, (s: CatSum) => 'c' + s.cat + '-' + s.income.toString() + '-' + s.expense.toString() +
            '-' + s.count.toString())
        }
        .width('100%')
        .padding({ left: PAD, right: PAD })

        if (this.catSums().length === 0) {
          Text('这个时间段还没有账目')
            .fontSize(FONT_SUB)
            .fontColor(COL_SUB)
            .margin({ bottom: 24 })
        }
      } else {
        // ---- 单一类型明细：备注、分类、日期、金额 ----
        Column() {
          ForEach(this.detailList(), (e: Entry) => {
            this.DetailRow(e);
          }, (e: Entry) => 'q' + e.id.toString() + '-' + e.cents.toString() + '-' + e.note + '-' + e.cat)
        }
        .width('100%')
        .padding({ left: PAD, right: PAD })

        if (this.detailAll().length > this.detailLimit) {
          Text('已显示 ' + this.detailLimit.toString() + ' / ' + this.detailAll().length.toString() +
            ' 条，点这里再加载 200 条')
            .fontSize(FONT_SUB)
            .fontColor(COL_ACCENT)
            .textAlign(TextAlign.Center)
            .width('100%')
            .padding({ top: 10, bottom: 18 })
            .onClick(() => {
              this.detailLimit += 200;
            })
        }

        if (this.detailAll().length === 0) {
          Text('这个时间段没有' + this.kindName(this.kindFilter) + '记录')
            .fontSize(FONT_SUB)
            .fontColor(COL_SUB)
            .margin({ bottom: 24 })
        }
      }
      }
      .width('100%')
      // 内容不足一屏时也从顶部排，避免筛选后整页缩到中间留白
      .constraintSize({ minHeight: '100%' })
      .padding({ bottom: 24 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#F2F3F5')
    .scrollBar(BarState.Off)
    // 数据一变就整页重建，避免 ForEach 复用旧节点导致金额停在旧值
    .id('stats-' + this.dataTick.toString() + '-' + this.entries.length.toString())
  }
}
