import { Store } from '../model/Store';
import { Entry } from '../model/Types';
import { fmtDayLabel, fmtSigned, fmtTime, parseInput } from '../model/Fmt';
import {
  COL_ACCENT, COL_ACCENT_BG, COL_CARD, COL_EXPENSE, COL_INCOME,
  COL_SUB, COL_TEXT, FONT_BODY, FONT_SUB, PAD, RADIUS
} from './Theme';

/** 列表里除了账目，还要插日期小标题 */
interface ListRow {
  isDay: boolean;
  day: string;
  entry: Entry;
}

/**
 * 记账页：输入一行 -> 选分类 -> 入账；下面按天列出来，点了能改、左滑能删。
 */
@Component
export struct HomeView {
  @Link entries: Entry[];
  @Link cats: string[];
  @State input: string = '';
  @State hint: string = '';
  @State selectedCat: string = '';
  onEdit: (e: Entry) => void = () => {
  };
  onManageCats: () => void = () => {
  };

  aboutToAppear(): void {
    if (this.selectedCat.length === 0 && this.cats.length > 0) {
      this.selectedCat = this.cats[0];
    }
  }

  private submit(): void {
    const r = parseInput(this.input);
    if (!r.ok) {
      this.hint = r.err;
      return;
    }
    if (this.selectedCat.length === 0) {
      this.hint = '先在上面选个分类';
      return;
    }
    Store.add(r.cents, this.selectedCat, r.note, Date.now());
    this.entries = Store.all().slice();
    this.input = '';
    this.hint = '';
  }

  private removeEntry(e: Entry): void {
    Store.remove(e.id);
    this.entries = Store.all().slice();
  }

  /** 把账目拍平成「日期头 + 记录」的连续列表 */
  private buildRows(): ListRow[] {
    const rows: ListRow[] = [];
    let lastDay: string = '';
    for (let i = 0; i < this.entries.length; i++) {
      const e: Entry = this.entries[i];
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
      // ---- 输入区 ----
      Column() {
        Row() {
          TextInput({ text: this.input, placeholder: '-1000 买菜 周末' })
            .fontSize(FONT_BODY)
            .backgroundColor(COL_CARD)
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

          Text('分类')
            .fontSize(FONT_SUB)
            .fontColor(COL_SUB)
            .padding({ left: 8, right: 4 })
            .onClick(() => {
              this.onManageCats();
            })
        }
        .width('100%')
        .margin({ top: 10 })
      }
      .padding({ left: PAD, right: PAD, top: 12, bottom: 12 })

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
        }, (row: ListRow) => row.isDay ? ('d' + row.day) : ('e' + row.entry.id.toString()))
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: PAD, right: PAD })
      .scrollBar(BarState.Off)

      if (this.entries.length === 0) {
        Text('还没有账目。上面输一句，比如 -35 早饭')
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
