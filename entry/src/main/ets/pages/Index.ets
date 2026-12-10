import { common } from '@kit.AbilityKit';
import { Store } from '../model/Store';
import { Entry, MemberInfo, SCOPE_ALL, ViewScope } from '../model/Types';
import { HomeView } from '../view/HomeView';
import { StatsView } from '../view/StatsView';
import { MaintainView } from '../view/MaintainView';
import { AccountView } from '../view/AccountView';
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
  @State agreed: boolean = false;

  aboutToAppear(): void {
    Store.init(getContext(this));
    this.agreed = Store.isPrivacyAgreed();
    if (Store.presetSampleOnEmpty()) {
      Store.fillSampleData();
    }
    this.entries = Store.all().slice();
    this.cats = Store.categories().slice();
    this.members = Store.members().slice();
    this.scope = Store.defaultMemberId();
  }

  private agreeAndEnter(): void {
    Store.agreePrivacy();
    this.agreed = true;
  }

  private exitApp(): void {
    const ctx = getContext(this) as common.UIAbilityContext;
    ctx.terminateSelf();
  }

  private openEdit(e: Entry): void {
    this.draft = { id: e.id, cents: e.cents, cat: e.cat, note: e.note, ts: e.ts, member: e.member, kind: e.kind, toMember: e.toMember };
    this.isNew = false;
    this.sheetKind = 1;
  }

  private submitEdit(e: Entry): void {
    if (this.isNew) {
      Store.add(e.cents, e.cat, e.note, e.ts, e.member, e.kind);
    } else {
      Store.update(e);
    }
    this.entries = Store.all().slice();
    this.cats = Store.categories().slice();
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

  @Builder
  PrivacyDialog() {
    Column() {
      Text('隐私政策')
        .fontSize(FONT_BIG)
        .fontWeight(FontWeight.Bold)
        .fontColor(COL_TEXT)
        .margin({ top: PAD * 2, bottom: PAD })

      Scroll() {
        Text('阿三记账本是一款纯本地记账工具。您的账目、分类、备注等全部数据仅保存在本机应用沙箱内，应用不收集、不上传、不共享任何个人信息，也不申请通讯录、定位、麦克风等敏感权限。\n\n详细规则请见《隐私政策》。点击「同意并进入」即表示您已阅读并同意该政策；若不同意，将无法使用本应用。')
          .fontSize(FONT_BODY)
          .fontColor(COL_SUB)
          .lineHeight(22)
      }
      .layoutWeight(1)
      .width('100%')
      .padding({ left: PAD, right: PAD })

      Column() {
        Button('同意并进入')
          .width('100%')
          .height(48)
          .backgroundColor(COL_ACCENT)
          .fontColor(Color.White)
          .borderRadius(RADIUS)
          .onClick(() => this.agreeAndEnter())

        Button('不同意退出')
          .width('100%')
          .height(48)
          .margin({ top: 12 })
          .backgroundColor(COL_CARD)
          .fontColor(COL_SUB)
          .borderRadius(RADIUS)
          .onClick(() => this.exitApp())
      }
      .width('100%')
      .padding(PAD)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(COL_BG)
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (!this.agreed) {
        this.PrivacyDialog();
      } else {
      Column() {
        Tabs({ index: this.tab, barPosition: BarPosition.End }) {
          TabContent() {
            HomeView({
              entries: $entries,
              cats: $cats,
              members: $members,
              scope: this.scope,
              onScope: (v: ViewScope) => {
                this.scope = v;
              },
              onEdit: (e: Entry) => {
                this.openEdit(e);
              }
            })
          }
          .tabBar(this.TabBarItem('记账', 0))

          TabContent() {
            StatsView({
              entries: $entries,
              members: $members,
              scope: this.scope,
              onScope: (v: ViewScope) => {
                this.scope = v;
              }
            })
          }
          .tabBar(this.TabBarItem('统计', 1))

          TabContent() {
            MaintainView({
              entries: $entries,
              cats: $cats,
              members: $members,
              scope: this.scope,
              onScope: (v: ViewScope) => {
                this.scope = v;
              },
              onManageCats: () => {
                this.sheetKind = 2;
              },
              onDataChanged: () => {
                this.entries = Store.all().slice();
                this.cats = Store.categories().slice();
                this.members = Store.members().slice();
                const ids: string[] = Store.members().map((m) => m.id);
                if (ids.indexOf(this.scope) < 0) {
                  this.scope = ids.length > 0 ? ids[0] : SCOPE_ALL;
                }
              }
            })
          }
          .tabBar(this.TabBarItem('维护', 2))

          TabContent() {
            AccountView()
          }
          .tabBar(this.TabBarItem('账号', 3))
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
    }
    .width('100%')
    .height('100%')
  }
}
