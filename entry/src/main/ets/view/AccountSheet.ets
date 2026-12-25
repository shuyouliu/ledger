import { Store } from '../model/Store';
import { Account, AccountLog, accountCat, accountTags } from '../model/Types';
import { fmtDateTime } from '../model/Fmt';
import {
  COL_ACCENT, COL_ACCENT_BG, COL_BG, COL_CARD, COL_EXPENSE, COL_INCOME, COL_LINE,
  COL_SUB, COL_TEXT, FONT_BODY, FONT_SUB, FONT_TITLE, PAD, RADIUS
} from './Theme';

/**
 * 账号详情浮层：查看/编辑账号密码备注，切换卖状态（必填备注并写历史），
 * 查看该账号的变更历史时间线。
 */
@Component
export struct AccountSheet {
  accountId: number = -1;
  onClose: () => void = () => {
  };
  onChanged: () => void = () => {
  };

  @State account: string = '';
  @State password: string = '';
  @State note: string = '';
  @State cat: string = '';
  @State tagsIn: string = '';
  @State editing: boolean = false;
  @State showPwd: boolean = false;
  @State logNote: string = '';
  @State err: string = '';
  @State acct: Account | null = null;

  aboutToAppear(): void {
    this.reload();
  }

  private reload(): void {
    const a: Account | null = Store.accountById(this.accountId);
    this.acct = a;
    if (a !== null) {
      this.account = a.account;
      this.password = a.password;
      this.note = a.note;
      this.cat = accountCat(a);
      this.tagsIn = accountTags(a).join(' ');
    }
    this.err = '';
  }

  /** 标签输入支持空格、逗号、顿号分隔 */
  private splitTags(s: string): string[] {
    const parts: string[] = s.replace(/，/g, ' ').replace(/,/g, ' ').replace(/、/g, ' ').split(' ');
    const out: string[] = [];
    for (let i = 0; i < parts.length; i++) {
      const t: string = parts[i].trim();
      if (t.length > 0 && out.indexOf(t) < 0) {
        out.push(t);
      }
    }
    return out;
  }

  private saveInfo(): void {
    if (this.account.trim().length === 0) {
      this.err = '账号不能为空';
      return;
    }
    if (Store.accountTaken(this.account, this.accountId)) {
      this.err = '该账号已存在';
      return;
    }
    const ok: boolean = Store.updateAccount(this.accountId, this.account.trim(), this.password,
      this.note.trim(), this.cat.trim(), this.splitTags(this.tagsIn));
    if (!ok) {
      this.err = '该账号已存在';
      return;
    }
    this.editing = false;
    this.reload();
    this.onChanged();
  }

  private toggleSold(): void {
    if (this.acct === null) {
      return;
    }
    if (this.logNote.trim().length === 0) {
      this.err = '状态变更要填一条备注';
      return;
    }
    const next: boolean = !this.acct.sold;
    Store.changeSold(this.accountId, next, this.logNote.trim());
    this.logNote = '';
    this.reload();
    this.onChanged();
  }

  private logs(): AccountLog[] {
    if (this.acct === null) {
      return [];
    }
    return this.acct.logs.slice().sort((a: AccountLog, b: AccountLog): number => b.ts - a.ts);
  }

  private maskedPwd(): string {
    if (this.showPwd) {
      return this.password;
    }
    if (this.password.length === 0) {
      return '';
    }
    return '••••••';
  }

  @Builder
  FieldRow(label: string, value: string) {
    Row() {
      Text(label)
        .fontSize(FONT_SUB)
        .fontColor(COL_SUB)
        .width(56)
      Text(value)
        .fontSize(FONT_BODY)
        .fontColor(COL_TEXT)
        .layoutWeight(1)
    }
    .width('100%')
    .padding({ top: 10, bottom: 10 })
  }

  build() {
    Column() {
      Row() {
        Text('账号详情')
          .fontSize(FONT_TITLE)
          .fontColor(COL_TEXT)
          .layoutWeight(1)
        Text('关闭')
          .fontSize(FONT_SUB)
          .fontColor(COL_SUB)
          .onClick(() => {
            this.onClose();
          })
      }
      .width('100%')
      .margin({ bottom: 14 })

      if (this.acct === null) {
        Text('账号不存在')
          .fontSize(FONT_BODY)
          .fontColor(COL_SUB)
          .width('100%')
        Blank()
        Button('关闭')
          .width('100%')
          .backgroundColor(COL_BG)
          .fontColor(COL_SUB)
          .onClick(() => {
            this.onClose();
          })
      } else {
        Scroll() {
          Column() {
            // ---- 信息区 ----
            Column() {
              if (this.editing) {
                Row() {
                  Text('账号')
                    .fontSize(FONT_SUB)
                    .fontColor(COL_SUB)
                    .width(56)
                  TextInput({ text: this.account, placeholder: '账号' })
                    .fontSize(FONT_BODY)
                    .backgroundColor(COL_BG)
                    .borderRadius(10)
                    .layoutWeight(1)
                    .onChange((v: string) => {
                      this.account = v;
                      this.err = '';
                    })
                }
                .width('100%')
                .margin({ bottom: 10 })

                Row() {
                  Text('密码')
                    .fontSize(FONT_SUB)
                    .fontColor(COL_SUB)
                    .width(56)
                  TextInput({ text: this.password, placeholder: '密码' })
                    .fontSize(FONT_BODY)
                    .backgroundColor(COL_BG)
                    .borderRadius(10)
                    .layoutWeight(1)
                    .onChange((v: string) => {
                      this.password = v;
                    })
                }
                .width('100%')
                .margin({ bottom: 10 })

                Row() {
                  Text('备注')
                    .fontSize(FONT_SUB)
                    .fontColor(COL_SUB)
                    .width(56)
                  TextInput({ text: this.note, placeholder: '备注' })
                    .fontSize(FONT_BODY)
                    .backgroundColor(COL_BG)
                    .borderRadius(10)
                    .layoutWeight(1)
                    .onChange((v: string) => {
                      this.note = v;
                    })
                }
                .width('100%')
                .margin({ bottom: 10 })

                Row() {
                  Text('分类')
                    .fontSize(FONT_SUB)
                    .fontColor(COL_SUB)
                    .width(56)
                  TextInput({ text: this.cat, placeholder: '如 实名号 / 小号，可留空' })
                    .fontSize(FONT_BODY)
                    .backgroundColor(COL_BG)
                    .borderRadius(10)
                    .layoutWeight(1)
                    .onChange((v: string) => {
                      this.cat = v;
                    })
                }
                .width('100%')
                .margin({ bottom: 10 })

                Row() {
                  Text('标签')
                    .fontSize(FONT_SUB)
                    .fontColor(COL_SUB)
                    .width(56)
                  TextInput({ text: this.tagsIn, placeholder: '空格分隔，如 老号 稳定' })
                    .fontSize(FONT_BODY)
                    .backgroundColor(COL_BG)
                    .borderRadius(10)
                    .layoutWeight(1)
                    .onChange((v: string) => {
                      this.tagsIn = v;
                    })
                }
                .width('100%')
              } else {
                this.FieldRow('账号', this.acct.account)
                Row() {
                  Text('密码')
                    .fontSize(FONT_SUB)
                    .fontColor(COL_SUB)
                    .width(56)
                  Text(this.maskedPwd())
                    .fontSize(FONT_BODY)
                    .fontColor(COL_TEXT)
                    .layoutWeight(1)
                  Text(this.showPwd ? '隐藏' : '显示')
                    .fontSize(FONT_SUB)
                    .fontColor(COL_ACCENT)
                    .onClick(() => {
                      this.showPwd = !this.showPwd;
                    })
                }
                .width('100%')
                .padding({ top: 10, bottom: 10 })
                this.FieldRow('备注', this.note.length > 0 ? this.note : '—')
                this.FieldRow('分类', this.acct !== null && accountCat(this.acct).length > 0
                  ? accountCat(this.acct) : '—')
                this.FieldRow('标签', this.acct !== null && accountTags(this.acct).length > 0
                  ? accountTags(this.acct).join(' ') : '—')
              }
            }
            .width('100%')
            .padding(14)
            .backgroundColor(COL_CARD)
            .borderRadius(RADIUS)

            Row() {
              if (this.editing) {
                Button('保存修改')
                  .backgroundColor(COL_ACCENT)
                  .layoutWeight(1)
                  .onClick(() => {
                    this.saveInfo();
                  })
                Button('取消')
                  .type(ButtonType.Normal)
                  .backgroundColor(COL_BG)
                  .fontColor(COL_SUB)
                  .layoutWeight(1)
                  .margin({ left: 10 })
                  .onClick(() => {
                    this.editing = false;
                    this.reload();
                  })
              } else {
                Button('编辑信息')
                  .type(ButtonType.Normal)
                  .backgroundColor(COL_BG)
                  .fontColor(COL_ACCENT)
                  .layoutWeight(1)
                  .onClick(() => {
                    this.editing = true;
                    this.err = '';
                  })
              }
            }
            .width('100%')
            .margin({ top: 10, bottom: 14 })

            // ---- 状态切换 ----
            Column() {
              Row() {
                Text('卖状态')
                  .fontSize(FONT_BODY)
                  .fontColor(COL_TEXT)
                  .layoutWeight(1)
                Text(this.acct.sold ? '已卖出（是）' : '未卖出（否）')
                  .fontSize(FONT_BODY)
                  .fontColor(this.acct.sold ? COL_EXPENSE : COL_INCOME)
              }
              .width('100%')
              .margin({ bottom: 10 })

              TextInput({ text: this.logNote, placeholder: '变更备注，如：已卖给张三，收款 200' })
                .fontSize(FONT_BODY)
                .backgroundColor(COL_BG)
                .borderRadius(10)
                .width('100%')
                .margin({ bottom: 10 })
                .onChange((v: string) => {
                  this.logNote = v;
                  this.err = '';
                })

              Button(this.acct.sold ? '退回为未卖' : '标记为已卖')
                .backgroundColor(this.acct.sold ? COL_BG : COL_ACCENT)
                .fontColor(this.acct.sold ? COL_SUB : Color.White)
                .width('100%')
                .onClick(() => {
                  this.toggleSold();
                })
            }
            .width('100%')
            .padding(14)
            .backgroundColor(COL_CARD)
            .borderRadius(RADIUS)
            .margin({ bottom: 14 })

            // ---- 历史记录 ----
            Text('历史记录')
              .fontSize(FONT_BODY)
              .fontColor(COL_TEXT)
              .width('100%')
              .margin({ bottom: 10 })

            Column() {
              ForEach(this.logs(), (lg: AccountLog, idx: number) => {
                Column() {
                  Row() {
                    Text(lg.action)
                      .fontSize(FONT_BODY)
                      .fontColor(lg.sold ? COL_EXPENSE : COL_INCOME)
                      .layoutWeight(1)
                    Text(fmtDateTime(lg.ts))
                      .fontSize(FONT_SUB)
                      .fontColor(COL_SUB)
                  }
                  .width('100%')
                  if (lg.note.length > 0) {
                    Text(lg.note)
                      .fontSize(FONT_SUB)
                      .fontColor(COL_SUB)
                      .width('100%')
                      .margin({ top: 4 })
                  }
                }
                .width('100%')
                .padding(14)
                .backgroundColor(COL_CARD)
                .borderRadius(RADIUS)
                .margin({ bottom: 8 })
              }, (lg: AccountLog, idx: number) => 'log-' + lg.ts.toString() + '-' + idx.toString())
            }
            .width('100%')

            if (this.err.length > 0) {
              Text(this.err)
                .fontSize(FONT_SUB)
                .fontColor(COL_EXPENSE)
                .width('100%')
                .margin({ top: 6 })
            }
          }
          .width('100%')
          .padding({ left: 4, right: 4, bottom: 4 })
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .height('100%')
    .padding(PAD + 4)
    .backgroundColor(COL_CARD)
    .borderRadius({ topLeft: 20, topRight: 20 })
  }
}
