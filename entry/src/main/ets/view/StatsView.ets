import { CatSum, Entry, PeriodSum } from '../model/Types';
import { fmtPlain, fmtSigned, fmtDay, monthKey } from '../model/Fmt';
import { entriesOfCategory, shiftMonth, sumByCategory, sumPeriod } from '../model/Stats';
import {
  COL_ACCENT, COL_CARD, COL_EXPENSE, COL_INCOME,
  COL_SUB, COL_TEXT, FONT_BODY, FONT_SUB, PAD, RADIUS
} from './Theme';

/**
 * 统计页：先按月看（或者切到「全部」），下面是分类汇总，
 * 点一个分类能展开它在这个月的明细。
 */
@Component
export struct StatsView {
  @Link entries: Entry[];
  @State month: string = monthKey(Date.now()); // 空字符串表示「全部」
  @State expanded: string = '';

  private sum(): PeriodSum {
    return sumPeriod(this.entries, this.month);
  }

  private catSums(): CatSum[] {
    return sumByCategory(this.entries, this.month);
  }

  private periodLabel(): string {
    return this.month.length === 0 ? '全部' : this.month;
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
          ForEach(entriesOfCategory(this.entries, s.cat, this.month), (e: Entry) => {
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
      // ---- 时间段切换 ----
      Row() {
        Text('全部')
          .fontSize(FONT_SUB)
          .fontColor(this.month.length === 0 ? COL_ACCENT : COL_SUB)
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .backgroundColor(this.month.length === 0 ? '#EAF0FF' : COL_CARD)
          .borderRadius(12)
          .onClick(() => {
            this.month = '';
          })

        Blank()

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

      // ---- 分类汇总 ----
      List() {
        ForEach(this.catSums(), (s: CatSum) => {
          ListItem() {
            this.CatRow(s);
          }
        }, (s: CatSum) => 'c' + s.cat)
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
