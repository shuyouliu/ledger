import { Store } from '../model/Store';
import { Account } from '../model/Types';
import { pasteboard } from '@kit.BasicServicesKit';
import { promptAction } from '@kit.ArkUI';
import {
  COL_ACCENT, COL_ACCENT_BG, COL_BG, COL_CARD, COL_EXPENSE, COL_INCOME, COL_LINE,
  COL_SUB, COL_TEXT, FONT_BODY, FONT_SUB, FONT_TITLE, PAD, RADIUS
} from './Theme';
import { AccountSheet } from './AccountSheet';

/**
 * 账号页：列表常驻，未卖在前、已卖在后；点行复制账号密码，长按进详情。
 * 新增账号是低频操作，点「添加账号」弹出录入浮层。
 */
@Component
export struct AccountView {
  @State accounts: Account[] = [];
  @State fAccount: string = '';
  @State fPassword: string = '';
  @State fNote: string = '';
  @State fErr: string = '';
  @State openId: number = -1;
  @State showAdd: boolean = false;

  aboutToAppear(): void {
    this.refresh();
  }

  private refresh(): void {
    this.accounts = Store.listAccounts();
  }

  private openAdd(): void {
    this.fAccount = '';
    this.fPassword = '';
    this.fNote = '';
    this.fErr = '';
    this.showAdd = true;
  }

  private add(): void {
    if (this.fAccount.trim().length === 0) {
      this.fErr = '账号不能为空';
      return;
    }
    if (Store.accountTaken(this.fAccount, -1)) {
      this.fErr = '该账号已存在';
      return;
    }
    const created: Account | null = Store.addAccount(this.fAccount.trim(), this.fPassword, this.fNote.trim());
    if (created === null) {
      this.fErr = '该账号已存在';
      return;
    }
    this.fAccount = '';
    this.fPassword = '';
    this.fNote = '';
    this.fErr = '';
    this.showAdd = false;
    this.refresh();
  }

  /** 单击复制账号 + 密码到剪贴板 */
  private copyRow(a: Account): void {
    const text: string = '账号：' + a.account + '\n密码：' + a.password;
    try {
      const pb = pasteboard.getSystemPasteboard();
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pb.setData(data);
      promptAction.showToast({ message: '已复制账号密码', duration: 1500 });
    } catch (e) {
      promptAction.showToast({ message: '复制失败', duration: 1500 });
    }
  }

  @Builder
  StatusTag(sold: boolean) {
    Text(sold ? '已卖' : '未卖')
      .fontSize(FONT_SUB)
      .fontColor(sold ? COL_EXPENSE : COL_INCOME)
      .backgroundColor(sold ? COL_ACCENT_BG : '#EAF7F0')
      .padding({ left: 8, right: 8, top: 3, bottom: 3 })
      .borderRadius(8)
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
        Scroll() {
          Column() {
            // ---- 添加入口 ----
            Row() {
              Text('＋ 添加账号')
                .fontSize(FONT_BODY)
                .fontColor(COL_ACCENT)
                .width('100%')
                .textAlign(TextAlign.Center)
            }
            .width('100%')
            .padding(14)
            .backgroundColor(COL_CARD)
            .borderRadius(RADIUS)
            .margin({ bottom: 14 })
            .onClick(() => {
              this.openAdd();
            })

            // ---- 列表 ----
            if (this.accounts.length > 0) {
              Text('点行复制账号密码，长按查看详情')
                .fontSize(FONT_SUB)
                .fontColor(COL_SUB)
                .width('100%')
                .margin({ bottom: 10 })
            }

            if (this.accounts.length === 0) {
              Text('还没有账号，点上方「添加账号」记录一条')
                .fontSize(FONT_SUB)
                .fontColor(COL_SUB)
                .width('100%')
                .textAlign(TextAlign.Center)
                .padding({ top: 40 })
            }

            ForEach(this.accounts, (a: Account) => {
              Row() {
                Text(a.account)
                  .fontSize(FONT_BODY)
                  .fontColor(COL_TEXT)
                  .maxLines(1)
                  .layoutWeight(1)
                Text(a.password)
                  .fontSize(FONT_BODY)
                  .fontColor(COL_SUB)
                  .maxLines(1)
                  .margin({ left: 10, right: 10 })
                this.StatusTag(a.sold)
              }
              .width('100%')
              .padding(14)
              .backgroundColor(COL_CARD)
              .borderRadius(RADIUS)
              .margin({ bottom: 10 })
              .onClick(() => {
                this.copyRow(a);
              })
              .gesture(LongPressGesture().onAction(() => {
                this.openId = a.id;
              }))
            }, (a: Account) => 'acct-' + a.id.toString())
          }
          .width('100%')
          .padding(PAD)
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(COL_BG)

      // ---- 录入浮层 ----
      if (this.showAdd) {
        Column() {
          Blank()
            .layoutWeight(1)
            .onClick(() => {
              this.showAdd = false;
            })
          Column() {
            Row() {
              Text('添加账号')
                .fontSize(FONT_TITLE)
                .fontColor(COL_TEXT)
                .layoutWeight(1)
              Text('取消')
                .fontSize(FONT_SUB)
                .fontColor(COL_SUB)
                .onClick(() => {
                  this.showAdd = false;
                })
            }
            .width('100%')
            .margin({ bottom: 14 })

            Row() {
              Text('账号')
                .fontSize(FONT_SUB)
                .fontColor(COL_SUB)
                .width(56)
              TextInput({ text: this.fAccount, placeholder: '如 123123' })
                .fontSize(FONT_BODY)
                .backgroundColor(COL_BG)
                .borderRadius(10)
                .layoutWeight(1)
                .onChange((v: string) => {
                  this.fAccount = v;
                  this.fErr = '';
                })
            }
            .width('100%')
            .margin({ bottom: 10 })

            Row() {
              Text('密码')
                .fontSize(FONT_SUB)
                .fontColor(COL_SUB)
                .width(56)
              TextInput({ text: this.fPassword, placeholder: '如 1234' })
                .fontSize(FONT_BODY)
                .backgroundColor(COL_BG)
                .borderRadius(10)
                .layoutWeight(1)
                .onChange((v: string) => {
                  this.fPassword = v;
                })
            }
            .width('100%')
            .margin({ bottom: 10 })

            Row() {
              Text('备注')
                .fontSize(FONT_SUB)
                .fontColor(COL_SUB)
                .width(56)
              TextInput({ text: this.fNote, placeholder: '内容说明' })
                .fontSize(FONT_BODY)
                .backgroundColor(COL_BG)
                .borderRadius(10)
                .layoutWeight(1)
                .onChange((v: string) => {
                  this.fNote = v;
                })
            }
            .width('100%')
            .margin({ bottom: 10 })

            if (this.fErr.length > 0) {
              Text(this.fErr)
                .fontSize(FONT_SUB)
                .fontColor(COL_EXPENSE)
                .width('100%')
                .margin({ bottom: 8 })
            }

            Button('保存')
              .backgroundColor(COL_ACCENT)
              .width('100%')
              .onClick(() => {
                this.add();
              })
          }
          .width('100%')
          .padding(14)
          .backgroundColor(COL_CARD)
          .borderRadius({ topLeft: 20, topRight: 20 })
        }
        .width('100%')
        .height('100%')
        .backgroundColor('#55000000')
      }

      // ---- 详情浮层 ----
      if (this.openId >= 0) {
        Column() {
          Blank()
            .layoutWeight(1)
            .onClick(() => {
              this.openId = -1;
            })
          AccountSheet({
            accountId: this.openId,
            onClose: () => {
              this.openId = -1;
            },
            onChanged: () => {
              this.refresh();
            }
          })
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
