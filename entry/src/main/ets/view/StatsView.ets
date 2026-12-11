import { Store } from '../model/Store';
import { CatSum, Entry, MemberInfo, MonthTrend, PeriodStats, PeriodSum, ViewScope, YearSum } from '../model/Types';
import { fmtPlain, fmtSigned, fmtDay, monthKey } from '../model/Fmt';
import { allMonths, entriesOfCategory, filterScope, monthlyTrend, periodStats, shiftMonth, sumByCategory, sumByYear, sumPeriod } from '../model/Stats';
import {
  COL_ACCENT, COL_ACCENT_BG, COL_CARD, COL_EXPENSE, COL_INCOME,
  COL_SUB, COL_TEXT, FONT_BODY, FONT_SUB, PAD, RADIUS
} from './Theme';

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

  private memberList(): MemberInfo[] {
    return this.members;
  }

  private yearSums(): YearSum[] {
    return sumByYear(this.scoped());
  }

  private monthList(): string[] {
    return allMonths(this.scoped());
  }

  private scoped(): Entry[] {
    return filterScope(this.entries, this.scope);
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
    return monthlyTrend(this.scoped(), 6);
  }

  /** 趋势条形最大基数（收入/支出取大，避免除 0） */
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
    }
    return max;
  }

  private periodLabel(): string {
    return this.month.length === 0 ? '全部' : this.month;
  }

  private currentMonth(): string {
    return monthKey(Date.now());
  }

  @Builder
  SumCell(label: string, value: string, color: string) {
    Column() {
      Text(label)
        .fontSize(FONT_SUB)
        .fontColor(COL_SUB)
      Text(value)
        .fontSize(FONT_BODY + 3)
        .fontColor(color)
        .margin({ top: 4 })
    }
    .layoutWeight(1)
  }

  @Builder
  StatCell(label: string, value: string, color: string) {
    Column() {
      Text(label)
        .fontSize(FONT_SUB)
        .fontColor(COL_SUB)
      Text(value)
        .fontSize(FONT_BODY)
        .fontColor(color)
        .margin({ top: 4 })
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
  }

  private monthShort(m: string): string {
    const m2: RegExpExecArray | null = /^\d{4}-(\d{2})$/.exec(m);
    return m2 === null ? m : (Number.parseInt(m2[1]) + '月');
  }

  @Builder
  TrendItem(t: MonthTrend) {
    Column() {
      Row() {
        Text(this.monthShort(t.month))
          .fontSize(FONT_SUB)
          .fontColor(COL_SUB)
          .layoutWeight(1)
        Text('收 ' + fmtPlain(t.income))
          .fontSize(FONT_SUB)
          .fontColor(COL_INCOME)
          .margin({ left: 10 })
        Text('支 ' + fmtPlain(t.expense))
          .fontSize(FONT_SUB)
          .fontColor(COL_EXPENSE)
          .margin({ left: 10 })
      }
      .width('100%')
      Row() {
        Blank()
        Stack({ alignContent: Alignment.Start }) {
          Row()
            .width(this.barRatio(t.income))
            .height(8)
            .backgroundColor(COL_INCOME)
            .borderRadius(4)
        }
        .width('60%')
        .height(8)
        .backgroundColor('#EEF1F4')
        .borderRadius(4)
      }
      .width('100%')
      .margin({ top: 4 })
      Row() {
        Blank()
        Stack({ alignContent: Alignment.Start }) {
          Row()
            .width(this.barRatio(t.expense))
            .height(8)
            .backgroundColor(COL_EXPENSE)
            .borderRadius(4)
        }
        .width('60%')
        .height(8)
        .backgroundColor('#EEF1F4')
        .borderRadius(4)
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

  private barRatio(v: number): string {
    const r: number = this.trendMax() > 0 ? v / this.trendMax() : 0;
    return Math.round(r * 100).toString() + '%';
  }

  @Builder
  YearRow(y: YearSum) {
    Column() {
      Row() {
        Text(y.year + ' 年')
          .fontSize(FONT_BODY)
          .fontColor(COL_TEXT)
          .layoutWeight(1)
        Text(fmtSigned(y.net))
          .fontSize(FONT_BODY)
          .fontColor(y.net >= 0 ? COL_INCOME : COL_EXPENSE)
      }
      .width('100%')
      Row() {
        Text('收入 ' + fmtPlain(y.income))
          .fontSize(FONT_SUB)
          .fontColor(COL_INCOME)
          .layoutWeight(1)
        Text('支出 ' + fmtPlain(y.expense))
          .fontSize(FONT_SUB)
          .fontColor(COL_EXPENSE)
          .layoutWeight(1)
        Text(y.count + ' 笔')
          .fontSize(FONT_SUB)
          .fontColor(COL_SUB)
      }
      .width('100%')
      .margin({ top: 6 })
    }
    .width('100%')
    .padding(14)
    .backgroundColor(COL_CARD)
    .borderRadius(RADIUS)
    .margin({ bottom: 8 })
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
          }, (e: Entry) => 'x' + e.id.toString())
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

  build() {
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
          }, (mi: MemberInfo) => mi.id)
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
            })
          }, (m: string) => m)
        }
        .width('100%')
        .padding({ left: PAD, right: PAD, bottom: 4 })
      }

      // ---- 合计 ----
      Column() {
        Row() {
          this.SumCell('收入', fmtPlain(this.sum().income), COL_INCOME);
          this.SumCell('支出', fmtPlain(this.sum().expense), COL_EXPENSE);
          this.SumCell('结余', fmtPlain(this.sum().income - this.sum().expense),
            this.sum().income - this.sum().expense >= 0 ? COL_INCOME : COL_EXPENSE);
        }
        .width('100%')

        Text(this.sum().count.toString() + ' 笔')
          .fontSize(FONT_SUB)
          .fontColor(COL_SUB)
          .margin({ top: 8 })
      }
      .width('100%')
      .padding(14)
      .backgroundColor(COL_CARD)
      .borderRadius(RADIUS)
      .margin({ left: PAD, right: PAD, bottom: 12 })

      // ---- 支出概览 ----
      Column() {
        Row() {
          this.StatCell('平均每笔支出', fmtPlain(this.stats().avgExpense), COL_TEXT)
          this.StatCell('日均支出', fmtPlain(this.stats().dailyAvg), COL_EXPENSE)
        }
        .width('100%')
        .margin({ bottom: 12 })
        Row() {
          this.StatCell('最大单笔支出', fmtPlain(this.stats().maxExpense), COL_EXPENSE)
          this.StatCell('支出笔数', this.stats().expenseCount.toString() + ' 笔', COL_SUB)
        }
        .width('100%')
      }
      .width('100%')
      .padding(14)
      .backgroundColor(COL_CARD)
      .borderRadius(RADIUS)
      .margin({ left: PAD, right: PAD, bottom: 12 })

      // ---- 近 6 个月收支趋势 ----
      Column() {
        Row() {
          Text('近 6 个月收支')
            .fontSize(FONT_BODY)
            .fontColor(COL_TEXT)
            .layoutWeight(1)
          Row() {
            Row().width(8).height(8).backgroundColor(COL_INCOME).borderRadius(4).margin({ right: 4 })
            Text('收入').fontSize(FONT_SUB).fontColor(COL_SUB)
            Row().width(8).height(8).backgroundColor(COL_EXPENSE).borderRadius(4).margin({ left: 10, right: 4 })
            Text('支出').fontSize(FONT_SUB).fontColor(COL_SUB)
          }
        }
        .width('100%')
        .margin({ bottom: 10 })

        ForEach(this.trend(), (t: MonthTrend) => {
          this.TrendItem(t);
        }, (t: MonthTrend) => t.month)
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
            this.YearRow(y);
          }, (y: YearSum) => y.year)
        }
        .width('100%')
        .padding({ left: PAD, right: PAD, bottom: 4 })
      }

      // ---- 分类汇总 ----
      List() {
        ForEach(this.catSums(), (s: CatSum) => {
          ListItem() {
            this.CatRow(s);
          }
        }, (s: CatSum) => 'c' + s.cat + '-' + s.income.toString() + '-' + s.expense.toString() +
          '-' + s.count.toString())
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: PAD, right: PAD })
      .scrollBar(BarState.Off)

      if (this.catSums().length === 0) {
        Text('这个时间段还没有账目')
          .fontSize(FONT_SUB)
          .fontColor(COL_SUB)
          .margin({ bottom: 24 })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#F2F3F5')
  }
}
