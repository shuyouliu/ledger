import { Store, ArchiveResult, TrashItem } from '../model/Store';
import { Db } from '../model/Db';
import { BookInfo, Entry, MemberInfo, ViewScope } from '../model/Types';
import { BillTpls } from '../model/BillTpl';
import { capitalOf, memberBalance } from '../model/Stats';
import { fmtPlain, fmtDay, fmtSigned, fmtDateTime } from '../model/Fmt';
import { fileIo, fileUri, picker } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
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
  @Prop @Watch('onTick') dataTick: number = 0;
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
  @State toast: string = '';
  /** 全部账目，界面按顺序展示 */
  @State books: BookInfo[] = [];
  @State curBookId: string = '';
  @State newBookName: string = '';
  /** 正在改名的账目 id，空串表示没有在改名 */
  @State renamingBook: string = '';
  @State bookRenameText: string = '';
  /** 待二次确认删除的账目 id（有数据的账目删两次才生效） */
  @State pendingRemove: string = '';
  /** 当前单据版式模板名，导入后就地显示 */
  @State tplName: string = '';
  /** 最近删除是否展开；trashTick 变化时列表重画 */
  @State trashOpen: boolean = false;
  @State trashTick: number = 0;
  @State trashCount: number = 0;

  aboutToAppear(): void {
    this.refreshBooks();
    this.refreshTpl();
    this.trashCount = Store.trashCount();
  }

  private onTick(): void {
    this.trashCount = Store.trashCount();
  }

  private refreshTpl(): void {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.tplName = BillTpls.current(ctx).name;
    } catch (err) {
      this.tplName = '241×140 二联纸';
    }
  }

  /** 选一个模板 JSON 导入，失败保留原版式 */
  private importTpl(): void {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const documentPicker = new picker.DocumentViewPicker(ctx);
    const opts = new picker.DocumentSelectOptions();
    opts.selectMode = picker.DocumentSelectMode.FILE;
    opts.maxSelectNumber = 1;
    opts.fileSuffixFilters = ['单据模板|.json'];
    documentPicker.select(opts).then((uris: string[]) => {
      if (uris.length === 0) {
        return;
      }
      const r: string = BillTpls.importFrom(ctx, uris[0]);
      if (r.startsWith('OK:')) {
        this.tplName = r.substring(3);
        this.toast = '版式已换成「' + this.tplName + '」，导一张单看看效果';
      } else {
        const seg: string[] = uris[0].split('/');
        const fn: string = seg[seg.length - 1];
        this.toast = '模板没导入（' + fn + '）：' + r.substring(4);
      }
    }).catch((err: BusinessError) => {
      this.toast = '导入已取消';
    });
  }

  private resetTpl(): void {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    BillTpls.reset(ctx);
    this.refreshTpl();
    this.toast = '已恢复出厂版式：' + this.tplName;
  }

  private refreshBooks(): void {
    this.books = Store.listBooks();
    this.curBookId = Store.currentBookId();
  }

  private refresh(): void {
    this.entries = Store.all().slice();
    this.cats = Store.categories().slice();
    this.members = Store.members().slice();
    this.onDataChanged();
  }

  /** 某成员累计出资 */
  private memberCapital(id: string): number {
    return capitalOf(this.entries, id);
  }

  /** 某成员当前余额（出资 + 自己收支 + 转入 - 转出） */
  private memberNow(id: string): number {
    return memberBalance(this.entries, id);
  }

  /** 是否已经有归档账目：有的话「出资」只是当前账目这一段的累计 */
  private hasArchiveBook(): boolean {
    const list: BookInfo[] = Store.listBooks();
    for (let i = 0; i < list.length; i++) {
      if (list[i].name.indexOf('前归档') >= 0) {
        return true;
      }
    }
    return false;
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

  // ---- 账目增删改切换 ----

  private switchTo(b: BookInfo): void {
    if (b.current) {
      return;
    }
    if (!Store.switchBook(b.id)) {
      this.toast = '切换失败，账目可能已被删除';
      return;
    }
    this.refreshBooks();
    this.refresh();
    this.toast = '已切换到「' + b.name + '」';
  }

  private addBook(): void {
    const id: string = Store.addBook(this.newBookName);
    if (id.length === 0) {
      this.err = '账目名为空，或已有同名账目';
      return;
    }
    this.newBookName = '';
    this.err = '';
    this.pendingRemove = '';
    this.refreshBooks();
    this.toast = '已新建账目，点一下账目名切换过去';
  }

  private startRenameBook(b: BookInfo): void {
    this.renamingBook = b.id;
    this.bookRenameText = b.name;
    this.err = '';
  }

  private confirmRenameBook(): void {
    if (!Store.renameBook(this.renamingBook, this.bookRenameText)) {
      this.err = '账目名为空，或跟别的账目重名';
      return;
    }
    this.renamingBook = '';
    this.bookRenameText = '';
    this.err = '';
    this.refreshBooks();
  }

  private removeBook(b: BookInfo): void {
    if (this.books.length <= 1) {
      this.err = '至少要保留一本账目';
      this.pendingRemove = '';
      return;
    }
    const used: string = b.entryCount.toString() + ' 笔账目、' + b.accountCount.toString() + ' 个账号';
    if (this.pendingRemove !== b.id && (b.entryCount > 0 || b.accountCount > 0)) {
      this.pendingRemove = b.id;
      this.err = '「' + b.name + '」里有 ' + used + '，确认整本删除请再点一次「删除」';
      return;
    }
    if (!Store.removeBook(b.id)) {
      this.err = '删除失败，至少要保留一本账目';
      return;
    }
    this.pendingRemove = '';
    this.err = '';
    this.refreshBooks();
    this.refresh();
    this.toast = '已删除账目「' + b.name + '」';
  }

  // ---- 最近删除 ----

  /** 回收站一行的说明：日期 备注 金额 */
  private trashDesc(t: TrashItem): string {
    const e: Entry = t.entry;
    const what: string = e.note.length > 0 ? e.note : e.cat;
    return fmtDay(e.ts) + ' ' + what + ' ' + fmtSigned(e.cents);
  }

  private restoreTrashAt(i: number): void {
    if (Store.restoreTrashAt(i)) {
      this.refresh();
      this.onDataChanged();
      this.toast = '已恢复 1 条账单';
    } else {
      this.toast = '恢复失败：这条所在的账目已经不存在';
    }
    this.trashTick++;
    this.trashCount = Store.trashCount();
  }

  private dropTrashAt(i: number): void {
    Store.dropTrashAt(i);
    this.trashTick++;
    this.trashCount = Store.trashCount();
  }

  private clearTrashAll(): void {
    promptAction.showDialog({
      title: '清空最近删除？',
      message: '回收站里的账单会被彻底删掉，之后无法恢复。',
      buttons: [
        { text: '取消', color: COL_SUB },
        { text: '彻底清空', color: COL_EXPENSE }
      ]
    }).then((res: promptAction.ShowDialogSuccessResponse) => {
      if (res.index === 1) {
        Store.clearTrash();
        this.trashTick++;
        this.trashCount = Store.trashCount();
        this.toast = '回收站已清空';
      }
    }).catch((err: BusinessError) => {
    });
  }

  // ---- 备份 / 导入 ----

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
      this.toast = '已备份全部账目\n文件管理 - 下载/阿三记账本/\n' + fileName;
    }).catch((err: BusinessError) => {
      this.toast = '备份已取消或失败';
    });
  }

  /**
   * 导入前先确认：导入是「全部账目整体替换」，不是合并。
   * 让用户知道会覆盖本机数据，并提示先做一份备份。
   */
  private confirmImport(): void {
    promptAction.showDialog({
      title: '导入会覆盖本机全部账目',
      message: '备份文件里的全部账目、账号、合伙人和分类，会整体替换本机现有的数据，不是合并。\n建议先点「备份到手机下载」把当前数据存一份，再导入。',
      buttons: [
        { text: '取消', color: COL_SUB },
        { text: '继续导入', color: COL_ACCENT }
      ]
    }).then((res: promptAction.ShowDialogSuccessResponse) => {
      if (res.index === 1) {
        this.pickImportFromPhone();
      }
    }).catch((err: BusinessError) => {
      // 弹窗被系统拦截时不做任何操作
    });
  }

  /**
   * 清空全部数据：换手机、送修前把本机上的账目和账号密码删干净。
   * 三步弹窗里直接给一个「先备份」，避免用户点完才发现备份入口在上一层。
   */
  /**
   * 归档旧流水：把若干个月之前的流水搬到独立账目，实时账目只留近期。
   * 账号全部留在当前账目；归档前提示先备份。
   */
  private confirmArchive(): void {
    promptAction.showDialog({
      title: '归档旧流水',
      message: '选定月份之前的流水会搬到一本独立的归档账目，当前账目只留最近的流水，账号不会搬走。\n建议先点「备份到手机下载」，把当前数据整份存一份再归档。',
      buttons: [
        { text: '取消', color: COL_SUB },
        { text: '保留近 6 个月', color: COL_ACCENT },
        { text: '保留近 3 个月', color: COL_ACCENT }
      ]
    }).then((res: promptAction.ShowDialogSuccessResponse) => {
      if (res.index === 1) {
        this.doArchive(6);
      } else if (res.index === 2) {
        this.doArchive(3);
      }
    }).catch((err: BusinessError) => {
      // 弹窗被拦截时不做任何操作
    });
  }

  private doArchive(months: number): void {
    const r: ArchiveResult = Store.archiveBefore(months);
    this.refreshBooks();
    this.refresh();
    if (!r.ok) {
      this.err = '这之前还没有可归档的流水';
      this.toast = '';
      return;
    }
    this.err = '';
    this.toast = '已归档 ' + r.moved.toString() + ' 笔到「' + r.bookName + '」，切到这本账目可以查看';
  }

  private confirmClearAll(): void {
    promptAction.showDialog({
      title: '清空全部数据？',
      message: '会删掉本机所有账目、合伙人、分类、账号密码，以及旧的历史导出文件，只保留一本空账目，清空后无法恢复。\n换手机的话，建议先点「先备份」把数据存到下载目录，换好后在新手机上导入。',
      buttons: [
        { text: '取消', color: COL_SUB },
        { text: '先备份', color: COL_ACCENT },
        { text: '确认清空', color: COL_EXPENSE }
      ]
    }).then((res: promptAction.ShowDialogSuccessResponse) => {
      if (res.index === 1) {
        this.backupToDownload();
        return;
      }
      if (res.index !== 2) {
        return;
      }
      Store.clearAll();
      this.refreshBooks();
      this.refresh();
      this.toast = '已清空全部数据，本机现在是一本空账目';
    }).catch((err: BusinessError) => {
      // 弹窗被系统拦截时不做任何操作
    });
  }

  /**
   * 整库换文件：换机、误删、重装后拿备份的 ledger.db 还原。
   * 库文件被连接占着，所以先关连接、覆盖主库、清掉伴生 wal，再退出应用重新开库。
   */
  private confirmRestoreDb(): void {
    promptAction.showDialog({
      title: '用 .db 文件整体换库？',
      message: '会用它完全替换本机数据库，包含流水、账号、单据、预收和店铺信息。\n替换后应用自动退出，重新打开即生效。',
      buttons: [
        { text: '取消', color: COL_SUB },
        { text: '选文件', color: COL_ACCENT }
      ]
    }).then((res: promptAction.ShowDialogSuccessResponse) => {
      if (res.index === 1) {
        this.pickDbFromPhone();
      }
    }).catch((err: BusinessError) => {
      // 弹窗被系统拦截时不做任何操作
    });
  }

  private pickDbFromPhone(): void {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const documentPicker = new picker.DocumentViewPicker(ctx);
    const opts = new picker.DocumentSelectOptions();
    opts.selectMode = picker.DocumentSelectMode.FILE;
    opts.fileSuffixFilters = ['数据库文件|.db'];
    documentPicker.select(opts).then((uris: string[]) => {
      if (uris.length === 0) {
        return;
      }
      let dir: string = ctx.databaseDir + '/rdb';
      try {
        if (!fileIo.accessSync(dir)) {
          dir = ctx.databaseDir + '/entry/rdb';
        }
      } catch (e) {
        dir = ctx.databaseDir + '/entry/rdb';
      }
      const dst: string = dir + '/ledger.db';
      Db.closeForRestore();
      // 残留的 wal/shm 会在下次开库时把旧页盖回新库，必须先删
      const extras: string[] = ['-wal', '-shm', '-dwr', '-compare'];
      for (let i = 0; i < extras.length; i++) {
        try {
          fileIo.unlinkSync(dst + extras[i]);
        } catch (e) {
          // 本来就不存在
        }
      }
      try {
        const src = fileIo.openSync(uris[0], fileIo.OpenMode.READ_ONLY);
        const size: number = fileIo.statSync(src.fd).size;
        const buf: ArrayBuffer = new ArrayBuffer(size);
        const read: number = fileIo.readSync(src.fd, buf);
        fileIo.closeSync(src);
        const out = fileIo.openSync(dst,
          fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
        fileIo.writeSync(out.fd, buf.slice(0, read));
        fileIo.fsyncSync(out.fd);
        fileIo.closeSync(out);
      } catch (e) {
        this.toast = '换库失败：' + (e as BusinessError).message;
        return;
      }
      promptAction.showDialog({
        title: '换库完成',
        message: '请重新打开应用，数据将从新库读取。',
        buttons: [{ text: '知道了', color: COL_ACCENT }]
      }).then((res: promptAction.ShowDialogSuccessResponse) => {
        ctx.terminateSelf();
      }).catch((err: BusinessError) => {
        ctx.terminateSelf();
      });
    }).catch((err: BusinessError) => {
      this.toast = '已取消';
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
        this.refreshBooks();
        this.refresh();
        this.toast = '已从备份恢复，现有 ' + this.books.length.toString() + ' 本账目';
      } else {
        this.toast = '导入失败，不是有效的备份文件';
      }
    }).catch((err: BusinessError) => {
      this.toast = '导入已取消';
    });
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

  /** 最近删除入口行：直接读 @State，恢复后标题即时更新 */
  @Builder
  TrashRow() {
    Row() {
      Column() {
        Text(this.trashOpen
          ? '收起最近删除'
          : ('最近删除' + (this.trashCount > 0 ? '（' + this.trashCount.toString() + ' 条可恢复）' : '（空）')))
          .fontSize(FONT_BODY)
          .fontColor(COL_TEXT)
        Text('删掉的账单在这里留 7 天，可随时恢复；超过 7 天自动清掉')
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
    .onClick(() => {
      this.trashOpen = !this.trashOpen;
      this.trashTick++;
      this.trashCount = Store.trashCount();
    })
  }

  /** 最近删除的账单列表：留 7 天，可逐条恢复 */
  @Builder
  TrashList() {
    Column() {
      if (this.trashCount === 0) {
        Text('没有可恢复的账单')
          .fontSize(FONT_SUB)
          .fontColor(COL_SUB)
          .width('100%')
          .padding({ top: 4, bottom: 4 })
      } else {
        ForEach(Store.trashList(), (t: TrashItem, i: number) => {
          Row() {
            Column() {
              Text(this.trashDesc(t))
                .fontSize(FONT_BODY)
                .fontColor(COL_TEXT)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(t.bookName + ' · 删除于 ' + fmtDateTime(t.deletedAt))
                .fontSize(FONT_SUB)
                .fontColor(COL_SUB)
                .margin({ top: 3 })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            Text('恢复')
              .fontSize(FONT_SUB)
              .fontColor(COL_ACCENT)
              .backgroundColor(COL_ACCENT_BG)
              .height(38)
              .padding({ left: 16, right: 16 })
              .borderRadius(12)
              .textAlign(TextAlign.Center)
              .onClick(() => {
                this.restoreTrashAt(i);
              })
            Text('彻底删')
              .fontSize(FONT_SUB)
              .fontColor(COL_EXPENSE)
              .height(38)
              .padding({ left: 12, right: 12 })
              .textAlign(TextAlign.Center)
              .margin({ left: 4 })
              .onClick(() => {
                this.dropTrashAt(i);
              })
          }
          .width('100%')
          .padding({ top: 10, bottom: 10 })
          .border({ width: { bottom: 0.5 }, color: COL_LINE })
        }, (t: TrashItem, i: number) => 'trash-' + this.trashTick.toString() + '-' + i.toString())

        Text('清空回收站')
          .fontSize(FONT_SUB)
          .fontColor(COL_EXPENSE)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 12, bottom: 2 })
          .onClick(() => {
            this.clearTrashAll();
          })
      }
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 6, bottom: 10 })
    .backgroundColor(COL_CARD)
    .borderRadius(RADIUS)
    .margin({ bottom: 10 })
  }

  /** 版式行：直接读 @State，导入后马上能看到新名字 */
  @Builder
  TplRow() {
    Row() {
      Column() {
        Text('导入模板文件')
          .fontSize(FONT_BODY)
          .fontColor(COL_TEXT)
        Text('当前：' + this.tplName)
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
    .onClick(() => this.importTpl())
  }

  @Builder
  BookLine(b: BookInfo) {
    Column() {
      if (this.renamingBook === b.id) {
        Row() {
          TextInput({ text: this.bookRenameText, placeholder: b.name })
            .fontSize(FONT_BODY)
            .backgroundColor(COL_BG)
            .borderRadius(8)
            .layoutWeight(1)
            .id('rk_book')
            .onAppear(() => {
              setTimeout(() => {
                this.getUIContext().getFocusController().requestFocus('rk_book');
              }, 120);
            })
            .onChange((v: string) => {
              this.bookRenameText = v;
            })
          Text('确定')
            .fontSize(FONT_SUB)
            .fontColor(COL_ACCENT)
            .margin({ left: 6 })
            .responseRegion({ x: '-25%', y: '-60%', width: '150%', height: '220%' })
            .onClick(() => {
              this.confirmRenameBook();
            })
          Text('取消')
            .fontSize(FONT_SUB)
            .fontColor(COL_SUB)
            .margin({ left: 6 })
            .responseRegion({ x: '-25%', y: '-60%', width: '150%', height: '220%' })
            .onClick(() => {
              this.renamingBook = '';
              this.err = '';
            })
        }
        .width('100%')
        .padding({ top: 8, bottom: 8 })
      } else {
        Row() {
          Column() {
            Row() {
              Text(b.name)
                .fontSize(FONT_BODY)
                .fontColor(b.current ? COL_ACCENT : COL_TEXT)
                .fontWeight(b.current ? FontWeight.Bold : FontWeight.Normal)
              if (b.current) {
                Text('当前')
                  .fontSize(11)
                  .fontColor(COL_ACCENT)
                  .backgroundColor(COL_ACCENT_BG)
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .borderRadius(6)
                  .margin({ left: 8 })
              }
            }
            Text(b.entryCount.toString() + ' 笔 · ' + b.accountCount.toString() + ' 个账号')
              .fontSize(FONT_SUB)
              .fontColor(COL_SUB)
              .margin({ top: 3 })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          .onClick(() => {
            this.switchTo(b);
          })
          Text('改名')
            .fontSize(FONT_SUB)
            .fontColor(COL_ACCENT)
            .margin({ right: 6 })
            .responseRegion({ x: '-30%', y: '-60%', width: '160%', height: '220%' })
            .onClick(() => {
              this.startRenameBook(b);
            })
          Text('删除')
            .fontSize(FONT_SUB)
            .fontColor(COL_EXPENSE)
            .responseRegion({ x: '-20%', y: '-60%', width: '150%', height: '220%' })
            .onClick(() => {
              this.removeBook(b);
            })
        }
        .width('100%')
        .padding({ top: 12, bottom: 12 })
      }
      Divider().color(COL_LINE)
    }
    .width('100%')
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
            .id('rk_member')
            .onAppear(() => {
              setTimeout(() => {
                this.getUIContext().getFocusController().requestFocus('rk_member');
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
          Column() {
            Text(mi.name)
              .fontSize(FONT_BODY)
              .fontColor(COL_TEXT)
            Text((this.hasArchiveBook() ? '本期出资 ' : '出资 ') +
              fmtPlain(this.memberCapital(mi.id)) + ' · 余额 ' + fmtPlain(this.memberNow(mi.id)))
              .fontSize(FONT_SUB)
              .fontColor(COL_SUB)
              .margin({ top: 3 })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Text('改名')
            .fontSize(FONT_SUB)
            .fontColor(COL_ACCENT)
            .margin({ right: 6 })
            .responseRegion({ x: '-30%', y: '-60%', width: '160%', height: '220%' })
            .onClick(() => {
              this.startRename(mi);
            })
          Text('删除')
            .fontSize(FONT_SUB)
            .fontColor(COL_EXPENSE)
            .responseRegion({ x: '-20%', y: '-60%', width: '150%', height: '220%' })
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
          // ---- 账目 ----
          this.SectionTitle('账目')
          Column() {
            ForEach(this.books, (b: BookInfo) => {
              this.BookLine(b);
            }, (b: BookInfo) => b.id + '-' + b.name + '-' + b.current + '-' + b.entryCount.toString())
          }
          .width('100%')
          .padding({ left: 14, right: 14 })
          .backgroundColor(COL_CARD)
          .borderRadius(RADIUS)

          Row() {
            TextInput({ text: this.newBookName, placeholder: '新账目名称，如 A账目' })
              .fontSize(FONT_BODY)
              .backgroundColor(COL_BG)
              .borderRadius(10)
              .layoutWeight(1)
              .onChange((v: string) => {
                this.newBookName = v;
                this.err = '';
              })
              .onSubmit(() => {
                this.addBook();
              })
            Text('添加')
              .fontSize(FONT_BODY)
              .fontColor(COL_ACCENT)
              .margin({ left: 12 })
              .onClick(() => {
                this.addBook();
              })
          }
          .width('100%')
          .margin({ top: 10, bottom: 4 })

          Text('每本账目的流水、合伙人、分类、账号各自独立')
            .fontSize(FONT_SUB)
            .fontColor(COL_SUB)
            .width('100%')
            .margin({ left: 4, bottom: 16 })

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
            Text('切换视角后，余额、流水、统计都只看这个人的账，新记的账也默认记在他名下；总余额是全部合伙人的合计。')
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

          // ---- 归档：实时账目只留近期流水，旧流水搬进独立账目 ----
          this.SectionTitle('归档旧流水')
          this.ActionRow('归档 6 个月前的流水', '旧流水搬进独立账目，当前账目只留近 6 个月；账号全部保留', () => {
            this.confirmArchive();
          }, false)

          // ---- 单据版式：换模板不用重新上架 ----
          this.SectionTitle('单据版式')
          this.TplRow()
          this.ActionRow('恢复出厂版式', '回到 241×140 二联纸，模板文件会被清掉', () => {
            this.resetTpl();
          }, false)

          // ---- 备份与恢复：只保留这一套 ----
          this.SectionTitle('备份与恢复')
          this.ActionRow('备份到手机下载', '存一份 JSON 到系统下载目录，含全部账目和账号', () => {
            this.backupToDownload();
          }, false)
          this.ActionRow('从手机导入', '选备份 JSON 导入全部账目，会覆盖本机现有数据', () => {
            this.confirmImport();
          }, false)
          this.ActionRow('从 .db 文件恢复数据库', '选整库备份文件还原，含单据、预收和店铺信息；换机或重装后用', () => {
            this.confirmRestoreDb();
          }, false)
          this.TrashRow()
          if (this.trashOpen) {
            this.TrashList()
          }
          this.ActionRow('清空全部数据', '删除全部账目、合伙人和账号密码，换手机前用', () => {
            this.confirmClearAll();
          }, true)

          if (this.toast.length > 0) {
            Text(this.toast)
              .fontSize(FONT_SUB)
              .fontColor(COL_INCOME)
              .width('100%')
              .margin({ top: 6, left: 4 })
          }
        }
        .width('100%')
        .padding({ left: PAD, right: PAD, top: 12, bottom: 96 })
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
