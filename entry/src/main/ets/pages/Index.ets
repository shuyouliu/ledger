import { Store } from '../model/Store';
import { Entry, entryTags, MemberInfo, SCOPE_ALL, ViewScope } from '../model/Types';
import { HomeView } from '../view/HomeView';
import { StatsView } from '../view/StatsView';
import { MaintainView } from '../view/MaintainView';
import { AccountView } from '../view/AccountView';
import { BillView } from '../view/BillView';
import { PresaleView } from '../view/PresaleView';
import { EditSheet } from '../view/EditSheet';
import { CategorySheet } from '../view/CategorySheet';
import {
  COL_ACCENT, COL_BG, COL_CARD,
  COL_SUB, COL_TEXT, FONT_BIG, FONT_BODY, FONT_SUB, PAD, RADIUS
} from '../view/Theme';

@Entry
@Component
struct Index {
  @State entries: Entry[] = [];
  @State cats: string[] = [];
  @State members: MemberInfo[] = [];
  @State tab: number = 0;
  @State scope: ViewScope = '';
  // 0=不开浮层 1=编辑账目 2=维护分类
  @State sheetKind: number = 0;
  @State draft: Entry = { id: 0, cents: 0, cat: '', note: '', ts: 0, member: 'A', kind: 'expense', toMember: '' };
  @State isNew: boolean = false;
  /** 数据版本号：每次账目/分类/成员变化自增，下发给各子页面强制重算 */
  @State dataTick: number = 0;
  /** 当前账目名：切账目后要刷新首页标题 */
  @State bookName: string = '';

  aboutToAppear(): void {
    Store.init(getContext(this));
    if (Store.presetSampleOnEmpty()) {
      Store.fillSampleData();
    }
    this.refreshData();
    this.scope = Store.defaultMemberId();
    // 数据库接管（首次迁移完成 / 从库读回）后，界面再刷新一次
    Store.onDataReady(() => {
      this.refreshData();
      if (this.scope.length === 0) {
        this.scope = Store.defaultMemberId();
      }
    });
  }

  /** 从数据层重拉全量数据并自增版本号，驱动各页面刷新 */
  private refreshData(): void {
    this.entries = Store.all().slice();
    this.cats = Store.categories().slice();
    this.members = Store.members().slice();
    const ids: string[] = Store.members().map((m) => m.id);
    if (ids.indexOf(this.scope) < 0) {
      this.scope = ids.length > 0 ? ids[0] : SCOPE_ALL;
    }
    this.bookName = Store.currentBookName();
    this.dataTick++;
  }

  private openEdit(e: Entry): void {
    this.draft = {
      id: e.id, cents: e.cents, cat: e.cat, note: e.note, ts: e.ts,
      member: e.member, kind: e.kind, toMember: e.toMember,
      tags: entryTags(e).slice()
    };
    this.isNew = false;
    this.sheetKind = 1;
  }

  private submitEdit(e: Entry): void {
    if (this.isNew) {
      const to: string = (typeof e.toMember === 'string') ? e.toMember : '';
      Store.add(e.cents, e.cat, e.note, e.ts, e.member, e.kind, e.kind === 'transfer' ? to : '');
    } else {
      Store.update(e);
    }
    this.refreshData();
    this.sheetKind = 0;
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
        Tabs({ index: this.tab, barPosition: BarPosition.End }) {
          TabContent() {
            HomeView({
              entries: $entries,
              cats: $cats,
              members: $members,
              scope: this.scope,
              dataTick: this.dataTick,
              bookName: this.bookName,
              onScope: (v: ViewScope) => {
                this.scope = v;
              },
              onEdit: (e: Entry) => {
                this.openEdit(e);
              },
              onDataChanged: () => {
                this.refreshData();
              }
            })
          }
          .tabBar(this.TabBarItem('记账', 0))

          TabContent() {
            StatsView({
              entries: $entries,
              members: $members,
              scope: this.scope,
              dataTick: this.dataTick,
              onScope: (v: ViewScope) => {
                this.scope = v;
              }
            })
          }
          .tabBar(this.TabBarItem('统计', 1))

          TabContent() {
            PresaleView({
              member: this.scope,
              dataTick: this.dataTick,
              onDataChanged: () => {
                this.refreshData();
              }
            })
          }
          .tabBar(this.TabBarItem('预收', 2))

          TabContent() {
            MaintainView({
              entries: $entries,
              cats: $cats,
              members: $members,
              scope: this.scope,
              dataTick: this.dataTick,
              onScope: (v: ViewScope) => {
                this.scope = v;
              },
              onManageCats: () => {
                this.sheetKind = 2;
              },
              onDataChanged: () => {
                this.refreshData();
              }
            })
          }
          .tabBar(this.TabBarItem('维护', 3))

          TabContent() {
            AccountView({ dataTick: this.dataTick })
          }
          .tabBar(this.TabBarItem('账号', 4))

          TabContent() {
            BillView({})
          }
          .tabBar(this.TabBarItem('开单', 5))
        }
        .barHeight(50)
        .onChange((i: number) => {
          this.tab = i;
          // 切页时统一刷一次数据：回收站条数、余额等跨页状态跟着更新
          this.dataTick++;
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
                this.refreshData();
              },
              onChanged: () => {
                this.refreshData();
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
