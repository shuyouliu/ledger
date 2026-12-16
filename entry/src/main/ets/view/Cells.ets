import { fmtPlain, fmtSigned } from '../model/Fmt';
import {
  COL_ACCENT, COL_CARD, COL_EXPENSE, COL_INCOME, COL_SUB, COL_TEXT, COL_WARN,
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

/** 逐月趋势里的一行：收入/支出/出资/转账四个维度，紧凑单行 */
@Component
export struct TrendItem {
  @Prop monthLabel: string = '';
  @Prop income: number = 0;
  @Prop expense: number = 0;
  @Prop capital: number = 0;
  @Prop transfer: number = 0;

  build() {
    Row() {
      Text(this.monthLabel)
        .fontSize(FONT_SUB)
        .fontColor(COL_SUB)
        .width(48)
      Blank()
      Text('收 ' + fmtPlain(this.income))
        .fontSize(FONT_SUB)
        .fontColor(COL_INCOME)
        .margin({ left: 6 })
      Text('支 ' + fmtPlain(this.expense))
        .fontSize(FONT_SUB)
        .fontColor(COL_EXPENSE)
        .margin({ left: 6 })
      // 出资和转账平时是 0，有数才显示，避免整屏都是 0
      if (this.capital > 0) {
        Text('资 ' + fmtPlain(this.capital))
          .fontSize(FONT_SUB)
          .fontColor(COL_ACCENT)
          .margin({ left: 6 })
      }
      if (this.transfer > 0) {
        Text('转 ' + fmtPlain(this.transfer))
          .fontSize(FONT_SUB)
          .fontColor(COL_WARN)
          .margin({ left: 6 })
      }
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 10, bottom: 10 })
    .backgroundColor(COL_CARD)
    .borderRadius(RADIUS)
    .margin({ bottom: 6 })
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
