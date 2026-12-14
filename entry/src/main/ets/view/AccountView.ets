import { Store } from '../model/Store';
import { Account } from '../model/Types';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { promptAction } from '@kit.ArkUI';
import { fileIo, fileUri, picker } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import {
  COL_ACCENT, COL_ACCENT_BG, COL_BG, COL_CARD, COL_EXPENSE, COL_INCOME, COL_LINE,
  COL_SUB, COL_TEXT, FONT_BODY, FONT_SUB, FONT_TITLE, PAD, RADIUS
} from './Theme';
import { AccountSheet } from './AccountSheet';

/**
 * 账号页：列表常驻，未卖在前、已卖在后。
 * 短按查看详情，长按复制账号密码；右上「选择」可多选导出。
 */
@Component
export struct AccountView {
  /** 父级数据版本号；切换账目后自增，触发本页重读账号 */
  @Prop @Watch('onDataTick') dataTick: number = 0;
  @State accounts: Account[] = [];
  @State fAccount: string = '';
  @State fPassword: string = '';
  @State fNote: string = '';
  @State fErr: string = '';
  @State openId: number = -1;
  @State showAdd: boolean = false;
  /** 多选导出模式 */
  @State selecting: boolean = false;
  @State picked: number[] = [];

  aboutToAppear(): void {
    this.refresh();
  }

  /** 切换账目后重读账号，顺手退出多选与详情，避免残留旧账本的选中项 */
  private onDataTick(): void {
    this.selecting = false;
    this.picked = [];
    this.openId = -1;
    this.showAdd = false;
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

  // ---- 多选导出 ----

  private toggleSelect(): void {
    this.selecting = !this.selecting;
    if (!this.selecting) {
      this.picked = [];
    }
  }

  private isPicked(id: number): boolean {
    return this.picked.indexOf(id) >= 0;
  }

  private togglePick(id: number): void {
    const out: number[] = [];
    let removed: boolean = false;
    for (let i = 0; i < this.picked.length; i++) {
      if (this.picked[i] === id) {
        removed = true;
      } else {
        out.push(this.picked[i]);
      }
    }
    if (!removed) {
      out.push(id);
    }
    this.picked = out;
  }

  private allPicked(): boolean {
    return this.accounts.length > 0 && this.picked.length === this.accounts.length;
  }

  private togglePickAll(): void {
    if (this.allPicked()) {
      this.picked = [];
      return;
    }
    const out: number[] = [];
    for (let i = 0; i < this.accounts.length; i++) {
      out.push(this.accounts[i].id);
    }
    this.picked = out;
  }

  private stamp(ts: number): string {
    const d: Date = new Date(ts);
    const p = (n: number): string => n < 10 ? '0' + n.toString() : n.toString();
    return d.getFullYear().toString() + p(d.getMonth() + 1) + p(d.getDate()) +
      '-' + p(d.getHours()) + p(d.getMinutes()) + p(d.getSeconds());
  }

  /** 导出用文本：制表符分隔，Excel 也能直接打开 */
  private exportText(list: Account[]): string {
    const lines: string[] = ['账号\t密码\t备注\t状态\t创建时间'];
    for (let i = 0; i < list.length; i++) {
      const a: Account = list[i];
      const note: string = a.note.replace(/\t/g, ' ').replace(/\r?\n/g, ' ');
      lines.push([a.account, a.password, note, a.sold ? '已卖' : '未卖',
        this.stamp(a.createdAt)].join('\t'));
    }
    return lines.join('\r\n');
  }

  /** 把勾选的账号导出成 txt 存到手机下载目录 */
  private exportPicked(): void {
    const list: Account[] = [];
    for (let i = 0; i < this.accounts.length; i++) {
      if (this.isPicked(this.accounts[i].id)) {
        list.push(this.accounts[i]);
      }
    }
    if (list.length === 0) {
      promptAction.showToast({ message: '先勾选要导出的账号', duration: 1500 });
      return;
    }
    const fileName: string = '账号导出-' + this.stamp(Date.now()) + '.txt';
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const documentPicker = new picker.DocumentViewPicker(ctx);
      const opts = new picker.DocumentSaveOptions();
      opts.pickerMode = picker.DocumentPickerMode.DOWNLOAD;
      documentPicker.save(opts).then((uris: string[]) => {
        if (uris.length === 0) {
          promptAction.showToast({ message: '没有可用的保存位置，未导出', duration: 2000 });
          return;
        }
        const fullPath: string = new fileUri.FileUri(uris[0] + '/' + fileName).path;
        const f = fileIo.openSync(fullPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE);
        const bytes: Uint8Array = util.TextEncoder.create('utf-8').encodeInto(this.exportText(list));
        fileIo.writeSync(f.fd, bytes.buffer);
        fileIo.fsyncSync(f.fd);
        fileIo.closeSync(f);
        promptAction.showToast({
          message: '已导出 ' + list.length.toString() + ' 个账号\n文件管理 - 下载/阿三记账本/\n' + fileName,
          duration: 3000
        });
        // 导出完成即退出多选，回到普通列表
        this.selecting = false;
        this.picked = [];
      }).catch((err: BusinessError) => {
        promptAction.showToast({ message: '已取消，未导出文件', duration: 2000 });
      });
    } catch (e) {
      promptAction.showToast({ message: '导出失败', duration: 1500 });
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
            // ---- 顶部：添加 / 多选 ----
            Row() {
              Text('＋ 添加账号')
                .fontSize(FONT_BODY)
                .fontColor(COL_ACCENT)
                .layoutWeight(1)
                .onClick(() => {
                  this.openAdd();
                })
              Text(this.selecting ? '完成' : '选择')
                .fontSize(FONT_SUB)
                .fontColor(COL_ACCENT)
                .padding({ left: 10, right: 2, top: 4, bottom: 4 })
                .onClick(() => {
                  this.toggleSelect();
                })
              if (this.selecting) {
                Text(this.allPicked() ? '取消全选' : '全选')
                  .fontSize(FONT_SUB)
                  .fontColor(COL_ACCENT)
                  .padding({ left: 10, right: 2, top: 4, bottom: 4 })
                  .margin({ left: 6 })
                  .onClick(() => {
                    this.togglePickAll();
                  })
              }
            }
            .width('100%')
            .padding(14)
            .backgroundColor(COL_CARD)
            .borderRadius(RADIUS)
            .margin({ bottom: 14 })

            // ---- 列表 ----
            if (this.accounts.length > 0) {
              Text(this.selecting ? '勾选要导出的账号' : '短按查看详情，长按复制账号密码')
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
                if (this.selecting) {
                  Text(this.isPicked(a.id) ? '✓' : '')
                    .fontSize(FONT_SUB)
                    .fontColor(Color.White)
                    .textAlign(TextAlign.Center)
                    .width(20)
                    .height(20)
                    .borderRadius(10)
                    .backgroundColor(this.isPicked(a.id) ? COL_ACCENT : COL_CARD)
                    .border({ width: 1, color: this.isPicked(a.id) ? COL_ACCENT : COL_LINE })
                    .margin({ right: 10 })
                }
                Column() {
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

                  if (a.note.length > 0) {
                    Text(a.note)
                      .fontSize(FONT_SUB)
                      .fontColor(COL_SUB)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                      .margin({ top: 4 })
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .padding(14)
              .backgroundColor(COL_CARD)
              .borderRadius(RADIUS)
              .margin({ bottom: 10 })
              .onClick(() => {
                if (this.selecting) {
                  this.togglePick(a.id);
                } else {
                  this.openId = a.id;
                }
              })
              .gesture(LongPressGesture().onAction(() => {
                if (!this.selecting) {
                  this.copyRow(a);
                }
              }))
            }, (a: Account) => 'acct-' + a.id.toString() + '-' + a.sold.toString() + '-' + a.note)
          }
          .width('100%')
          .padding(PAD)
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Off)

        if (this.selecting) {
          Row() {
            Text(this.picked.length.toString() + ' 个已选')
              .fontSize(FONT_SUB)
              .fontColor(COL_SUB)
              .layoutWeight(1)
            Button('导出选中')
              .fontSize(FONT_BODY)
              .height(40)
              .backgroundColor(this.picked.length > 0 ? COL_ACCENT : COL_LINE)
              .onClick(() => {
                this.exportPicked();
              })
          }
          .width('100%')
          .padding({ left: PAD, right: PAD, top: 10, bottom: 12 })
          .backgroundColor(COL_CARD)
        }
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
