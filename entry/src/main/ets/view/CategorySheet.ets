import { Store } from '../model/Store';
import {
  COL_ACCENT, COL_BG, COL_CARD, COL_EXPENSE, COL_INCOME, COL_LINE,
  COL_SUB, COL_TEXT, COL_WARN, FONT_BODY, FONT_SUB, FONT_TITLE, PAD
} from './Theme';

/**
 * 分类维护浮层。分类很少改，所以入口藏在记账页右边的「分类」上。
 * 还有账目在用的分类不允许删，避免出现孤儿账目。
 */
@Component
export struct CategorySheet {
  @Link cats: string[];
  onClose: () => void = () => {
  };
  onChanged: () => void = () => {
  };
  @State newName: string = '';
  @State err: string = '';
  @State renaming: string = '';
  @State renameText: string = '';
  /** 等待二次确认删除的分类名 */
  @State pendingDel: string = '';
  @State toast: string = '';

  private add(): void {
    const n: string = this.newName.trim();
    if (n.length === 0) {
      this.err = '写个名字';
      return;
    }
    if (!Store.addCategory(n)) {
      this.err = '已经有同名分类了';
      return;
    }
    this.newName = '';
    this.err = '';
    this.cats = Store.categories().slice();
    this.onChanged();
  }

  private confirmRename(): void {
    if (!Store.renameCategory(this.renaming, this.renameText)) {
      this.err = '名字没变，或者跟别的分类重名';
      return;
    }
    this.renaming = '';
    this.renameText = '';
    this.err = '';
    this.cats = Store.categories().slice();
    this.onChanged();
  }

  private del(name: string): void {
    this.toast = '';
    const used: number = Store.countOfCategory(name);
    if (used > 0) {
      const fb: string = Store.fallbackCategory(name);
      // 第一次点只提示，第二次才真的删并改分类，避免误删把历史账目弄乱
      if (this.pendingDel !== name) {
        this.pendingDel = name;
        this.err = '「' + name + '」还有 ' + used.toString() + ' 笔在用。再点这个分类的「确认删」，' +
          used.toString() + ' 笔会改到「' + fb + '」，金额不变';
        return;
      }
      const moved: number = Store.removeCategoryForce(name, fb);
      if (moved < 0) {
        this.err = '至少要留一个分类';
        return;
      }
      this.pendingDel = '';
      this.err = '';
      this.toast = '已删除「' + name + '」，' + moved.toString() + ' 笔改到了「' + fb + '」';
      this.cats = Store.categories().slice();
      this.onChanged();
      return;
    }
    if (Store.removeCategory(name)) {
      this.pendingDel = '';
      this.err = '';
      this.toast = '已删除「' + name + '」';
      this.cats = Store.categories().slice();
      this.onChanged();
      return;
    }
    this.err = '至少要留一个分类';
  }

  @Builder
  CatLine(name: string) {
    Column() {
      if (this.renaming === name) {
        Row() {
          TextInput({ text: this.renameText, placeholder: name })
            .fontSize(FONT_BODY)
            .backgroundColor(COL_BG)
            .borderRadius(8)
            .layoutWeight(1)
            .id('rk_cat')
            .onAppear(() => {
              setTimeout(() => {
                this.getUIContext().getFocusController().requestFocus('rk_cat');
              }, 120);
            })
            .onChange((v: string) => {
              this.renameText = v;
            })
          Text('确定')
            .fontSize(FONT_SUB)
            .fontColor(COL_ACCENT)
            .margin({ left: 6 })
            .responseRegion({ x: '-25%', y: '-60%', width: '150%', height: '220%' })
            .onClick(() => {
              this.confirmRename();
            })
          Text('取消')
            .fontSize(FONT_SUB)
            .fontColor(COL_SUB)
            .margin({ left: 6 })
            .responseRegion({ x: '-25%', y: '-60%', width: '150%', height: '220%' })
            .onClick(() => {
              this.renaming = '';
              this.err = '';
            })
        }
        .width('100%')
        .padding({ top: 8, bottom: 8 })
      } else {
        Row() {
          Text(name)
            .fontSize(FONT_BODY)
            .fontColor(COL_TEXT)
            .layoutWeight(1)
          Text(Store.countOfCategory(name).toString() + ' 笔')
            .fontSize(FONT_SUB)
            .fontColor(COL_SUB)
            .margin({ right: 12 })
          Text('改名')
            .fontSize(FONT_SUB)
            .fontColor(COL_ACCENT)
            .margin({ right: 6 })
            .responseRegion({ x: '-30%', y: '-60%', width: '160%', height: '220%' })
            .onClick(() => {
              this.pendingDel = '';
              this.renaming = name;
              this.renameText = name;
              this.err = '';
            })
          Text(this.pendingDel === name ? '确认删' : '删除')
            .fontSize(FONT_SUB)
            .fontColor(this.pendingDel === name ? COL_CARD : COL_EXPENSE)
            .backgroundColor(this.pendingDel === name ? COL_EXPENSE : '#00000000')
            .borderRadius(6)
            .padding({
              left: this.pendingDel === name ? 10 : 0,
              right: this.pendingDel === name ? 10 : 0,
              top: this.pendingDel === name ? 3 : 0,
              bottom: this.pendingDel === name ? 3 : 0
            })
            .responseRegion({ x: '-20%', y: '-60%', width: '150%', height: '220%' })
            .onClick(() => {
              this.del(name);
            })
        }
        .width('100%')
        .padding({ top: 10, bottom: 10 })
      }
      Divider().color(COL_LINE)
    }
    .width('100%')
  }

  build() {
    Column() {
      Text('分类')
        .fontSize(FONT_TITLE)
        .fontColor(COL_TEXT)
        .width('100%')
        .margin({ bottom: 14 })

      Row() {
        TextInput({ text: this.newName, placeholder: '新分类名，比如 房租' })
          .fontSize(FONT_BODY)
          .backgroundColor(COL_BG)
          .borderRadius(10)
          .layoutWeight(1)
          .onChange((v: string) => {
            this.newName = v;
            this.err = '';
          })
          .onSubmit(() => {
            this.add();
          })
        Text('添加')
          .fontSize(FONT_BODY)
          .fontColor(COL_ACCENT)
          .margin({ left: 12 })
          .onClick(() => {
            this.add();
          })
      }
      .width('100%')
      .margin({ bottom: 6 })

      if (this.err.length > 0) {
        Text(this.err)
          .fontSize(FONT_SUB)
          .fontColor(this.pendingDel.length > 0 ? COL_WARN : COL_EXPENSE)
          .width('100%')
          .margin({ top: 4, bottom: 4 })
      }

      if (this.toast.length > 0) {
        Text(this.toast)
          .fontSize(FONT_SUB)
          .fontColor(COL_INCOME)
          .width('100%')
          .margin({ top: 4, bottom: 4 })
      }

      List() {
        ForEach(this.cats, (c: string) => {
          ListItem() {
            this.CatLine(c);
          }
        }, (c: string) => 'cat-' + c + '-' + Store.countOfCategory(c).toString())
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .margin({ top: 6 })

      Button('完成')
        .width('100%')
        .margin({ top: 12 })
        .backgroundColor(COL_ACCENT)
        .onClick(() => {
          this.onClose();
        })
    }
    .width('100%')
    .height('100%')
    .padding(PAD + 4)
    .backgroundColor(COL_CARD)
    .borderRadius({ topLeft: 20, topRight: 20 })
  }
}
