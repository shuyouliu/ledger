import { fmtPlain, fmtSigned } from '../model/Fmt';
import {
  COL_CARD, COL_EXPENSE, COL_INCOME, COL_SUB, COL_TEXT,
  FONT_BODY, FONT_SUB, RADIUS
} from './Theme';

/**
 * 汇总数字格。
 * 为什么不用 @Builder：ArkUI 中 @Builder 的参数是按值传递的，
 * 父级状态变了、参数值变了，@Builder 内部的 UI 也不会刷新
 * （记账后「本月收入/支出/结余」纹丝不动就是这个原因）。
 * 改成 @Component + @Prop，父级重建时属性同步，数字才会跟着变。
 */
@Component
export struct SumCell {
  @Prop label: string = '';
  @Prop value: string = '';
  @Prop color: string = '';
  @Prop valueSize: number = FONT_BODY + 3;
  @Prop alignStart: boolean = true;

  build() {
    Column() {
      Text(this.label)
        .fontSize(FONT_SUB)
        .fontColor(COL_SUB)
      Text(this.value)
        .fontSize(this.valueSize)
        .fontColor(this.color)
        .margin({ top: 4 })
    }
    .layoutWeight(1)
    .alignItems(this.alignStart ? HorizontalAlign.Start : HorizontalAlign.Center)
  }
}

/** 统计页支出概览里的一个小格，同样要独立成组件才好刷新 */
@Component
export struct StatCell {
  @Prop label: string = '';
  @Prop value: string = '';
  @Prop color: string = '';

  build() {
    Column() {
      Text(this.label)
        .fontSize(FONT_SUB)
        .fontColor(COL_SUB)
      Text(this.value)
        .fontSize(FONT_BODY)
        .fontColor(this.color)
        .margin({ top: 4 })
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
  }
}

/** 近 6 个月趋势里的一行：条形宽度由调用方算好传进来 */
@Component
export struct TrendItem {
  @Prop monthLabel: string = '';
  @Prop income: number = 0;
  @Prop expense: number = 0;
  @Prop incomeRatio: string = '0%';
  @Prop expenseRatio: string = '0%';

  build() {
    Column() {
      Row() {
        Text(this.monthLabel)
          .fontSize(FONT_SUB)
          .fontColor(COL_SUB)
          .layoutWeight(1)
        Text('收 ' + fmtPlain(this.income))
          .fontSize(FONT_SUB)
          .fontColor(COL_INCOME)
          .margin({ left: 10 })
        Text('支 ' + fmtPlain(this.expense))
          .fontSize(FONT_SUB)
          .fontColor(COL_EXPENSE)
          .margin({ left: 10 })
      }
      .width('100%')

      Row() {
        Blank()
        Stack({ alignContent: Alignment.Start }) {
          Row()
            .width(this.incomeRatio)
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
            .width(this.expenseRatio)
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
}

/** 年度汇总的一行 */
@Component
export struct YearRow {
  @Prop year: string = '';
  @Prop net: number = 0;
  @Prop income: number = 0;
  @Prop expense: number = 0;
  @Prop count: number = 0;

  build() {
    Column() {
      Row() {
        Text(this.year + ' 年')
          .fontSize(FONT_BODY)
          .fontColor(COL_TEXT)
          .layoutWeight(1)
        Text(fmtSigned(this.net))
          .fontSize(FONT_BODY)
          .fontColor(this.net >= 0 ? COL_INCOME : COL_EXPENSE)
      }
      .width('100%')

      Row() {
        Text('收入 ' + fmtPlain(this.income))
          .fontSize(FONT_SUB)
          .fontColor(COL_INCOME)
          .layoutWeight(1)
        Text('支出 ' + fmtPlain(this.expense))
          .fontSize(FONT_SUB)
          .fontColor(COL_EXPENSE)
          .layoutWeight(1)
        Text(this.count.toString() + ' 笔')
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
}
