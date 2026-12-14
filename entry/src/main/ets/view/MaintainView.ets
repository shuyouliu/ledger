import { Store } from '../model/Store';
import { Entry, MemberInfo, ViewScope } from '../model/Types';
import { filterScope, netBalance } from '../model/Stats';
import { fmtSigned } from '../model/Fmt';
import { fileIo, fileUri, picker } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import {
  COL_ACCENT, COL_ACCENT_BG, COL_BG, COL_CARD, COL_EXPENSE, COL_INCOME,
  COL_LINE, COL_SUB, COL_TEXT, FONT_BODY, FONT_SUB, PAD, RADIUS
} from './Theme';

/**
 * 维护页：合伙人管理、分类维护、账目备份与导入导出。
 * 记账、统计不承担这些低频操作，主界面只留记账和列表。
 */
@Component
export struct MaintainView {
  @Link entries: Entry[];
  @Link cats: string[];
  @Link members: MemberInfo[];
  @Prop scope: ViewScope = '';
  /** 数据版本号：父级数据变化后自增，触发本页重算 */
  @Prop dataTick: number = 0;
  onScope: (v: ViewScope) => void = () => {
  };
  onManageCats: () => void = () => {
  };
  onDataChanged: () => void = () => {
  };

  @State newName: string = '';
  @State renaming: string = '';
  @State renameText: string = '';
  @State err: string = '';
  @State backups: string[] = [];
  @State toast: string = '';
  /** 是否留有填示例数据之前的正式账本，用于显示「恢复正式数据」 */
  @State hasSampleBackup: boolean = false;

  aboutToAppear(): void {
    this.backups = Store.listBackups();
    this.hasSampleBackup = Store.hasSampleSnapshot();
  }

  private refresh(): void {
    this.entries = Store.all().slice();
    this.cats = Store.categories().slice();
    this.members = Store.members().slice();
    this.onDataChanged();
  }

  /** 某成员名下备用金净额 */
  private memberNet(id: string): number {
    return netBalance(filterScope(this.entries, id));
  }

  private stamp(): string {
    const d: Date = new Date();
    const p = (n: number): string => n < 10 ? '0' + n.toString() : n.toString();
    return d.getFullYear().toString() + p(d.getMonth() + 1) + p(d.getDate()) +
      '-' + p(d.getHours()) + p(d.getMinutes()) + p(d.getSeconds());
  }

  // ---- 合伙人增删改 ----

  private addMember(): void {
    const mi: MemberInfo | null = Store.addMember(this.newName);
    if (mi === null) {
      this.err = '名字为空，或已有同名合伙人';
      return;
    }
    this.newName = '';
    this.err = '';
    this.refresh();
  }

  private startRename(mi: MemberInfo): void {
    this.renaming = mi.id;
    this.renameText = mi.name;
    this.err = '';
  }

  private confirmRename(): void {
    if (!Store.renameMember(this.renaming, this.renameText)) {
      this.err = '名字为空，或跟别的合伙人重名';
      return;
    }
    this.renaming = '';
    this.renameText = '';
    this.err = '';
    this.refresh();
  }

  private removeMember(mi: MemberInfo): void {
    const used: number = Store.memberEntryCount(mi.id);
    if (used > 0) {
      this.err = '「' + mi.name + '」名下还有 ' + used.toString() + ' 笔账目，先改到别的合伙人';
      return;
    }
    if (!Store.removeMember(mi.id)) {
      this.err = '至少要保留一个合伙人';
      return;
    }
    this.err = '';
    this.refresh();
  }

  // ---- 备份 / 导入 / 导出 ----

  private doExport(): void {
    const r = Store.exportFiles();
    this.toast = '已导出 ' + r.json + '、' + r.csv;
  }

  private enterImport(): void {
    this.backups = Store.listBackups();
  }

  private pickBackup(name: string): void {
    const ok: boolean = Store.importBackup(name);
    if (ok) {
      this.refresh();
      this.toast = '已导入 ' + name;
    } else {
      this.toast = '导入失败，文件可能已损坏';
    }
  }

  private backupToDownload(): void {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const documentPicker = new picker.DocumentViewPicker(ctx);
    const opts = new picker.DocumentSaveOptions();
    opts.pickerMode = picker.DocumentPickerMode.DOWNLOAD;
    documentPicker.save(opts).then((uris: string[]) => {
      if (uris.length === 0) {
        return;
      }
      const dirUri: string = uris[0];
      const fileName: string = '阿三记账本备份-' + this.stamp() + '.json';
      const fullPath: string = new fileUri.FileUri(dirUri + '/' + fileName).path;
      const f = fileIo.openSync(fullPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE);
      const bytes: Uint8Array = util.TextEncoder.create('utf-8').encodeInto(Store.backupJsonText());
      fileIo.writeSync(f.fd, bytes.buffer);
      fileIo.fsyncSync(f.fd);
      fileIo.closeSync(f);
      this.toast = '已备份到下载目录';
    }).catch((err: BusinessError) => {
      this.toast = '备份已取消或失败';
    });
  }

  private pickImportFromPhone(): void {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const documentPicker = new picker.DocumentViewPicker(ctx);
    const opts = new picker.DocumentSelectOptions();
    opts.selectMode = picker.DocumentSelectMode.FILE;
    opts.fileSuffixFilters = ['JSON 备份|.json'];
    documentPicker.select(opts).then((uris: string[]) => {
      if (uris.length === 0) {
        return;
      }
      const uri: string = uris[0];
      const f = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
      const size: number = fileIo.statSync(f.fd).size;
      const buf: ArrayBuffer = new ArrayBuffer(size);
      const read: number = fileIo.readSync(f.fd, buf);
      fileIo.closeSync(f);
      const bytes: Uint8Array = new Uint8Array(buf.slice(0, read));
      const text: string = util.TextDecoder.create('utf-8', { fatal: false })
        .decodeWithStream(bytes, { stream: false });
      const ok: boolean = Store.restoreFromText(text);
      if (ok) {
        this.refresh();
        this.toast = '导入成功';
      } else {
        this.toast = '导入失败，文件格式不正确';
      }
    }).catch((err: BusinessError) => {
      this.toast = '导入已取消';
    });
  }

  private doSample(): void {
    Store.fillSampleData();
    this.refresh();
    this.hasSampleBackup = Store.hasSampleSnapshot();
    this.toast = '已填入示例数据，可在下方「恢复正式数据」切回';
  }

  /** 从示例数据切回填入前的正式账本 */
  private doRestoreSample(): void {
    if (Store.restoreSampleSnapshot()) {
      this.refresh();
      this.hasSampleBackup = false;
      this.toast = '已恢复正式数据';
    } else {
      this.toast = '没有可恢复的正式数据快照';
    }
  }

  @Builder
  SectionTitle(text: string) {
    Text(text)
      .fontSize(FONT_BODY)
      .fontWeight(FontWeight.Bold)
      .fontColor(COL_TEXT)
      .width('100%')
      .margin({ left: 4, bottom: 10 })
  }

  @Builder
  ActionRow(label: string, desc: string, action: () => void, danger: boolean) {
    Row() {
      Column() {
        Text(label)
          .fontSize(FONT_BODY)
          .fontColor(danger ? COL_EXPENSE : COL_TEXT)
        Text(desc)
          .fontSize(FONT_SUB)
          .fontColor(COL_SUB)
          .margin({ top: 3 })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Text('›')
        .fontSize(18)
        .fontColor(COL_SUB)
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 14, bottom: 14 })
    .backgroundColor(COL_CARD)
    .borderRadius(RADIUS)
    .margin({ bottom: 10 })
    .onClick(action)
  }

  @Builder
  MemberLine(mi: MemberInfo) {
    Column() {
      if (this.renaming === mi.id) {
        Row() {
          TextInput({ text: this.renameText, placeholder: mi.name })
            .fontSize(FONT_BODY)
            .backgroundColor(COL_BG)
            .borderRadius(8)
            .layoutWeight(1)
            .onChange((v: string) => {
              this.renameText = v;
            })
          Text('确定')
            .fontSize(FONT_SUB)
            .fontColor(COL_ACCENT)
            .margin({ left: 10 })
            .onClick(() => {
              this.confirmRename();
            })
          Text('取消')
            .fontSize(FONT_SUB)
            .fontColor(COL_SUB)
            .margin({ left: 10 })
            .onClick(() => {
              this.renaming = '';
              this.err = '';
            })
        }
        .width('100%')
        .padding({ top: 8, bottom: 8 })
      } else {
        Row() {
          Column() {
            Text(mi.name)
              .fontSize(FONT_BODY)
              .fontColor(COL_TEXT)
            Text(fmtSigned(this.memberNet(mi.id)))
              .fontSize(FONT_SUB)
              .fontColor(this.memberNet(mi.id) >= 0 ? COL_INCOME : COL_EXPENSE)
              .margin({ top: 3 })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Text('改名')
            .fontSize(FONT_SUB)
            .fontColor(COL_ACCENT)
            .margin({ right: 14 })
            .onClick(() => {
              this.startRename(mi);
            })
          Text('删除')
            .fontSize(FONT_SUB)
            .fontColor(COL_EXPENSE)
            .onClick(() => {
              this.removeMember(mi);
            })
        }
        .width('100%')
        .padding({ top: 12, bottom: 12 })
      }
      Divider().color(COL_LINE)
    }
    .width('100%')
  }

  build() {
    Column() {
      Scroll() {
        Column() {
          // ---- 当前视角 ----
          this.SectionTitle('当前视角')
          Column() {
            Row() {
              ForEach(this.members, (mi: MemberInfo) => {
                Text(mi.name)
                  .fontSize(FONT_SUB)
                  .fontColor(this.scope === mi.id ? Color.White : COL_SUB)
                  .backgroundColor(this.scope === mi.id ? COL_ACCENT : COL_CARD)
                  .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                  .borderRadius(12)
                  .margin({ right: 8 })
                  .onClick(() => {
                    this.onScope(mi.id);
                  })
              }, (mi: MemberInfo) => mi.id + '-' + mi.name)
            }
            .width('100%')
            Text('选哪位合伙人，记账和统计就只看哪位的账目。')
              .fontSize(FONT_SUB)
              .fontColor(COL_SUB)
              .width('100%')
              .margin({ top: 8 })
          }
          .width('100%')
          .padding(14)
          .backgroundColor(COL_CARD)
          .borderRadius(RADIUS)
          .margin({ bottom: 16 })

          // ---- 合伙人 ----
          this.SectionTitle('合伙人')
          Row() {
            TextInput({ text: this.newName, placeholder: '新合伙人称呼，如 张三' })
              .fontSize(FONT_BODY)
              .backgroundColor(COL_BG)
              .borderRadius(10)
              .layoutWeight(1)
              .onChange((v: string) => {
                this.newName = v;
                this.err = '';
              })
              .onSubmit(() => {
                this.addMember();
              })
            Text('添加')
              .fontSize(FONT_BODY)
              .fontColor(COL_ACCENT)
              .margin({ left: 12 })
              .onClick(() => {
                this.addMember();
              })
          }
          .width('100%')
          .margin({ bottom: 6 })

          Column() {
            ForEach(this.members, (mi: MemberInfo) => {
              this.MemberLine(mi);
            }, (mi: MemberInfo) => mi.id + '-' + mi.name)
          }
          .width('100%')
          .padding({ left: 14, right: 14 })
          .backgroundColor(COL_CARD)
          .borderRadius(RADIUS)

          if (this.err.length > 0) {
            Text(this.err)
              .fontSize(FONT_SUB)
              .fontColor(COL_EXPENSE)
              .width('100%')
              .margin({ top: 6, left: 4 })
          }

          // ---- 分类 ----
          this.SectionTitle('分类')
          this.ActionRow('分类维护', '新增、改名或删除收支分类', () => {
            this.onManageCats();
          }, false)

          // ---- 数据备份 ----
          this.SectionTitle('账目备份与导入')
          this.ActionRow('备份到手机下载', '存一份 JSON 到系统下载目录，卸载换机不丢', () => {
            this.backupToDownload();
          }, false)
          this.ActionRow('从手机导入', '选择手机里的备份 JSON 恢复账目', () => {
            this.pickImportFromPhone();
          }, false)
          this.ActionRow('导出 JSON / CSV', '导出全部账目到应用沙箱目录', () => {
            this.doExport();
          }, false)
          this.ActionRow('沙箱备份恢复', '从沙箱内的备份 JSON 恢复账目', () => {
            this.enterImport();
          }, false)

          if (this.backups.length > 0) {
            Column() {
              ForEach(this.backups, (b: string) => {
                Row() {
                  Text(b)
                    .fontSize(FONT_BODY)
                    .fontColor(COL_TEXT)
                    .layoutWeight(1)
                  Text('导入')
                    .fontSize(FONT_SUB)
                    .fontColor(COL_ACCENT)
                }
                .width('100%')
                .padding(14)
                .backgroundColor(COL_BG)
                .borderRadius(RADIUS)
                .margin({ bottom: 8 })
                .onClick(() => {
                  this.pickBackup(b);
                })
              }, (b: string) => b)
            }
            .width('100%')
            .margin({ top: 4 })
          }

          this.ActionRow('示例数据', '填入一套演示账目，覆盖当前记录', () => {
            this.doSample();
          }, true)

          if (this.hasSampleBackup) {
            this.ActionRow('恢复正式数据', '把示例数据换回填入之前的正式账本', () => {
              this.doRestoreSample();
            }, false)
          }

          if (this.toast.length > 0) {
            Text(this.toast)
              .fontSize(FONT_SUB)
              .fontColor(COL_INCOME)
              .width('100%')
              .margin({ top: 6, left: 4 })
          }
        }
        .width('100%')
        .padding({ left: PAD, right: PAD, top: 12, bottom: PAD })
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(COL_BG)
  }
}
