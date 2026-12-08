import { Store } from '../model/Store';
import { Entry, PeriodSum } from '../model/Types';
import { fmtPlain } from '../model/Fmt';
import { sumPeriod } from '../model/Stats';
import { HomeView } from '../view/HomeView';
import { StatsView } from '../view/StatsView';
import { EditSheet } from '../view/EditSheet';
import { CategorySheet } from '../view/CategorySheet';
import {
  COL_ACCENT, COL_BG, COL_EXPENSE, COL_INCOME,
  COL_SUB, COL_TEXT, FONT_SUB, PAD
} from '../view/Theme';

@Entry
@Component
struct Index {
  @State entries: Entry[] = [];
  @State cats: string[] = [];
  @State tab: number = 0;
  // 0=不开浮层 1=编辑账目 2=维护分类
  @State sheetKind: number = 0;
  @State draft: Entry = { id: 0, cents: 0, cat: '', note: '', ts: 0 };
  @State isNew: boolean = false;

  aboutToAppear(): void {
    Store.init(getContext(this));
    this.entries = Store.all().slice();
    this.cats = Store.categories().slice();
  }

  private total(): PeriodSum {
    return sumPeriod(this.entries, '');
  }

  private openEdit(e: Entry): void {
    this.draft = { id: e.id, cents: e.cents, cat: e.cat, note: e.note, ts: e.ts };
    this.isNew = false;
    this.sheetKind = 1;
  }

  private submitEdit(e: Entry): void {
    if (this.isNew) {
      Store.add(e.cents, e.cat, e.note, e.ts);
    } else {
      Store.update(e);
    }
    this.entries = Store.all().slice();
    this.cats = Store.categories().slice();
    this.sheetKind = 0;
  }

  @Builder
  Header() {
    Row() {
      Column() {
        Text('净额')
          .fontSize(FONT_SUB)
          .fontColor(COL_SUB)
        Text(fmtPlain(this.total().income - this.total().expense))
          .fontSize(34)
          .fontColor(this.total().income - this.total().expense >= 0 ? COL_TEXT : COL_EXPENSE)
          .margin({ top: 2 })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Column() {
        Text('收入 ' + fmtPlain(this.total().income))
          .fontSize(FONT_SUB)
          .fontColor(COL_INCOME)
        Text('支出 ' + fmtPlain(this.total().expense))
          .fontSize(FONT_SUB)
          .fontColor(COL_EXPENSE)
          .margin({ top: 6 })
        Text(this.total().count.toString() + ' 笔')
          .fontSize(FONT_SUB)
          .fontColor(COL_SUB)
          .margin({ top: 6 })
      }
      .alignItems(HorizontalAlign.End)
    }
    .width('100%')
    .padding({ left: PAD + 2, right: PAD + 2, top: 18, bottom: 16 })
  }

  @Builder
  TabBarItem(title: string, idx: number) {
    Column() {
      Text(title)
        .fontSize(FONT_SUB + 1)
        .fontColor(this.tab === idx ? COL_ACCENT : COL_SUB)
    }
    .width('100%')
    .height(50)
    .justifyContent(FlexAlign.Center)
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
        this.Header()

        Tabs({ index: this.tab, barPosition: BarPosition.End }) {
          TabContent() {
            HomeView({
              entries: $entries,
              cats: $cats,
              onEdit: (e: Entry) => {
                this.openEdit(e);
              },
              onManageCats: () => {
                this.sheetKind = 2;
              }
            })
          }
          .tabBar(this.TabBarItem('记账', 0))

          TabContent() {
            StatsView({ entries: $entries })
          }
          .tabBar(this.TabBarItem('统计', 1))
        }
        .barHeight(50)
        .onChange((i: number) => {
          this.tab = i;
        })
        .layoutWeight(1)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(COL_BG)

      // ---- 浮层 ----
      if (this.sheetKind !== 0) {
        Column() {
          // 点空白处收起
          Blank()
            .layoutWeight(1)
            .onClick(() => {
              this.sheetKind = 0;
            })

          if (this.sheetKind === 1) {
            EditSheet({
              src: this.draft,
              cats: this.cats,
              isNew: this.isNew,
              onSave: (e: Entry) => {
                this.submitEdit(e);
              },
              onCancel: () => {
                this.sheetKind = 0;
              }
            })
          } else {
            CategorySheet({
              cats: $cats,
              onClose: () => {
                this.sheetKind = 0;
                this.entries = Store.all().slice();
              },
              onChanged: () => {
                this.entries = Store.all().slice();
              }
            })
          }
        }
        .width('100%')
        .height('100%')
        .backgroundColor('#55000000')
      }
    }
    .width('100%')
    .height('100%')
  }
}
