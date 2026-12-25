import { Store } from '../model/Store';
import { Account, accountCat, accountTags, ImportAccountsResult } from '../model/Types';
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

/** 账号列表的一行：分组标题或一个账号 */
interface AcctRow {
  isGroup: boolean;
  name: string;
  acct: Account;
}

/** 分组占位用的空账号，isGroup 为 true 的行不会渲染它 */
function blankAccount(): Account {
  return { id: -1, account: '', password: '', note: '', sold: false, createdAt: 0, logs: [] };
}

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
  @State fLogNote: string = '';
  @State fCatIn: string = '';
  @State fTagsIn: string = '';
  @State fErr: string = '';
  /** 搜索关键词、分类与标签筛选；空串表示不过滤 */
  @State kw: string = '';
  @State fCat: string = '';
  @State fTag: string = '';
  @State openId: number = -1;
  @State showAdd: boolean = false;
  /** 多选导出模式 */
  @State selecting: boolean = false;
  @State picked: number[] = [];
  /** 上次导入结果，常驻显示直到用户关闭或切换账目 */
  @State importTip: string = '';

  aboutToAppear(): void {
    this.refresh();
  }

  /** 切换账目后重读账号，顺手退出多选与详情，避免残留旧账本的选中项 */
  private onDataTick(): void {
    this.selecting = false;
    this.picked = [];
    this.openId = -1;
    this.showAdd = false;
    this.importTip = '';
    this.refresh();
  }

  private refresh(): void {
    this.accounts = Store.listAccounts();
  }

  // ---- 搜索与分类 / 标签筛选 ----

  private cats(): string[] {
    return Store.allAccountCats();
  }

  private tags(): string[] {
    return Store.allAccountTags();
  }

  private matchKw(a: Account): boolean {
    const k: string = this.kw.trim().toLowerCase();
    if (k.length === 0) {
      return true;
    }
    const hay: string = (a.account + ' ' + a.password + ' ' + a.note + ' ' +
      accountCat(a) + ' ' + accountTags(a).join(' ')).toLowerCase();
    return hay.indexOf(k) >= 0;
  }

  /** 当前筛选后能看到的账号，导出全选也按这个来 */
  private visible(): Account[] {
    const out: Account[] = [];
    for (let i = 0; i < this.accounts.length; i++) {
      const a: Account = this.accounts[i];
      if (!this.matchKw(a)) {
        continue;
      }
      if (this.fCat.length > 0 && accountCat(a) !== this.fCat) {
        continue;
      }
      if (this.fTag.length > 0 && accountTags(a).indexOf(this.fTag) < 0) {
        continue;
      }
      out.push(a);
    }
    return out;
  }

  /** 列表按分类分组：分类名排序，未分类排最后，组内沿用原顺序 */
  private rows(): AcctRow[] {
    const list: Account[] = this.visible();
    const groups: string[] = [];
    for (let i = 0; i < list.length; i++) {
      const c: string = accountCat(list[i]);
      if (groups.indexOf(c) < 0) {
        groups.push(c);
      }
    }
    groups.sort((x: string, y: string): number => {
      if (x.length === 0) {
        return 1;
      }
      if (y.length === 0) {
        return -1;
      }
      return x < y ? -1 : (x > y ? 1 : 0);
    });
    const out: AcctRow[] = [];
    for (let g = 0; g < groups.length; g++) {
      out.push({
        isGroup: true,
        name: groups[g].length > 0 ? groups[g] : '未分类',
        acct: blankAccount()
      });
      for (let i = 0; i < list.length; i++) {
        if (accountCat(list[i]) === groups[g]) {
          out.push({ isGroup: false, name: '', acct: list[i] });
        }
      }
    }
    return out;
  }

  private openAdd(): void {
    this.fAccount = '';
    this.fPassword = '';
    this.fNote = '';
    this.fLogNote = '';
    this.fCatIn = this.fCat.length > 0 ? this.fCat : '';
    this.fTagsIn = '';
    this.fErr = '';
    this.showAdd = true;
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

  private toggleTagIn(t: string): void {
    const cur: string[] = this.splitTags(this.fTagsIn);
    const i: number = cur.indexOf(t);
    if (i >= 0) {
      cur.splice(i, 1);
    } else {
      cur.push(t);
    }
    this.fTagsIn = cur.join(' ');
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
    const created: Account | null = Store.addAccount(this.fAccount.trim(), this.fPassword,
      this.fNote.trim(), this.fLogNote.trim(), this.fCatIn.trim(), this.splitTags(this.fTagsIn));
    if (created === null) {
      this.fErr = '该账号已存在';
      return;
    }
    this.fAccount = '';
    this.fPassword = '';
    this.fNote = '';
    this.fLogNote = '';
    this.fTagsIn = '';
    this.fErr = '';
    this.showAdd = false;
    this.refresh();
  }

  /** 长按复制账号、密码、备注到剪贴板 */
  private copyRow(a: Account): void {
    let text: string = '账号：' + a.account + '\n密码：' + a.password;
    if (a.note.length > 0) {
      text = text + '\n备注：' + a.note;
    }
    const c: string = accountCat(a);
    if (c.length > 0) {
      text = text + '\n分类：' + c;
    }
    const t: string[] = accountTags(a);
    if (t.length > 0) {
      text = text + '\n标签：' + t.join(' ');
    }
    try {
      const pb = pasteboard.getSystemPasteboard();
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pb.setData(data);
      promptAction.showToast({
        message: a.note.length > 0 ? '已复制账号、密码、备注' : '已复制账号密码',
        duration: 1500
      });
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
    const v: Account[] = this.visible();
    return v.length > 0 && this.picked.length === v.length;
  }

  private togglePickAll(): void {
    if (this.allPicked()) {
      this.picked = [];
      return;
    }
    const out: number[] = [];
    const v: Account[] = this.visible();
    for (let i = 0; i < v.length; i++) {
      out.push(v[i].id);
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
    const lines: string[] = ['账号\t密码\t备注\t状态\t创建时间\t分类\t标签'];
    for (let i = 0; i < list.length; i++) {
      const a: Account = list[i];
      const note: string = a.note.replace(/\t/g, ' ').replace(/\r?\n/g, ' ');
      lines.push([a.account, a.password, note, a.sold ? '已卖' : '未卖',
        this.stamp(a.createdAt), accountCat(a), accountTags(a).join(' ')].join('\t'));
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

  // ---- 多选导入（合并，不覆盖）----

  /** 导入前先说明语义：合并进当前账目，重复账号自动跳过 */
  private confirmImport(): void {
    promptAction.showDialog({
      title: '导入账号会合并到当前账目',
      message: '读取「账号导出-.txt」备份文件：账号名不重复的会追加进来，已存在的账号自动跳过，不会覆盖本机现有的密码和备注。',
      buttons: [
        { text: '取消', color: COL_SUB },
        { text: '选择文件', color: COL_ACCENT }
      ]
    }).then((res: promptAction.ShowDialogSuccessResponse) => {
      if (res.index === 1) {
        this.openAccountFile();
      }
    }).catch((err: BusinessError) => {
    });
  }

  private openAccountFile(): void {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const documentPicker = new picker.DocumentViewPicker(ctx);
      const opts = new picker.DocumentSelectOptions();
      opts.maxSelectNumber = 1;
      documentPicker.select(opts).then((uris: string[]) => {
        if (uris.length === 0) {
          return;
        }
        this.loadAccountFile(uris[0]);
      }).catch((err: BusinessError) => {
        promptAction.showToast({ message: '已取消，未导入', duration: 1500 });
      });
    } catch (e) {
      promptAction.showToast({ message: '打开文件选择器失败', duration: 1500 });
    }
  }

  private loadAccountFile(uri: string): void {
    let text: string = '';
    try {
      const path: string = new fileUri.FileUri(uri).path;
      const f = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
      const size: number = fileIo.statSync(f.fd).size;
      const buf: ArrayBuffer = new ArrayBuffer(size);
      fileIo.readSync(f.fd, buf);
      fileIo.closeSync(f.fd);
      text = util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(buf));
    } catch (e) {
      promptAction.showToast({ message: '读取文件失败，可能不是文本文件', duration: 2000 });
      return;
    }
    const parsed: Account[] = this.parseAccountText(text);
    if (parsed.length === 0) {
      promptAction.showToast({ message: '没读到账号，请选「账号导出-时间.txt」', duration: 2500 });
      return;
    }
    const r: ImportAccountsResult = Store.importAccounts(parsed);
    this.selecting = false;
    this.picked = [];
    this.refresh();
    this.importTip = '导入完成：新增 ' + r.added.toString() + ' 个，跳过重复 ' +
      r.skipped.toString() + ' 个';
    promptAction.showToast({
      message: this.importTip,
      duration: 3000
    });
  }

  /** 解析导出的制表符文本：账号 密码 备注 状态 创建时间 分类 标签，至少要有账号 */
  private parseAccountText(text: string): Account[] {
    const out: Account[] = [];
    const rows: string[] = text.split('\n');
    for (let i = 0; i < rows.length; i++) {
      const line: string = rows[i].replace('\r', '');
      if (line.trim().length === 0) {
        continue;
      }
      const cols: string[] = line.split('\t');
      const acc: string = cols[0].trim();
      if (i === 0 && acc.indexOf('账号') === 0) {
        continue;
      }
      if (acc.length === 0) {
        continue;
      }
      const pwd: string = cols.length > 1 ? cols[1].trim() : '';
      const note: string = cols.length > 2 ? cols[2].trim() : '';
      const sold: boolean = cols.length > 3 && cols[3].indexOf('已卖') >= 0;
      const created: number = cols.length > 4 ? this.parseStamp(cols[4].trim()) : 0;
      const cat: string = cols.length > 5 ? cols[5].trim() : '';
      const tags: string[] = cols.length > 6 ? this.splitTags(cols[6]) : [];
      out.push({
        id: 0,
        account: acc,
        password: pwd,
        note: note,
        sold: sold,
        createdAt: created,
        logs: [],
        cat: cat,
        tags: tags
      });
    }
    return out;
  }

  /** 解析 yyyyMMdd-HHmmss，解析不了返回 0（导入时用当前时间） */
  private parseStamp(s: string): number {
    if (s.length !== 15 || s.charAt(8) !== '-') {
      return 0;
    }
    const y: number = Number(s.substring(0, 4));
    const mo: number = Number(s.substring(4, 6));
    const d: number = Number(s.substring(6, 8));
    const h: number = Number(s.substring(9, 11));
    const mi: number = Number(s.substring(11, 13));
    const se: number = Number(s.substring(13, 15));
    if (isNaN(y) || isNaN(mo) || isNaN(d) || isNaN(h) || isNaN(mi) || isNaN(se)) {
      return 0;
    }
    return new Date(y, mo - 1, d, h, mi, se).getTime();
  }

  @Builder
  StatusTag(sold: boolean) {    Text(sold ? '已卖' : '未卖')
      .fontSize(FONT_SUB)
      .fontColor(sold ? COL_EXPENSE : COL_INCOME)
      .backgroundColor(sold ? COL_ACCENT_BG : '#EAF7F0')
      .padding({ left: 8, right: 8, top: 3, bottom: 3 })
      .borderRadius(8)
  }

  /** 标签行文本：每个标签前面加 # */
  private tagLine(a: Account): string {
    const t: string[] = accountTags(a);
    const out: string[] = [];
    for (let i = 0; i < t.length; i++) {
      out.push('#' + t[i]);
    }
    return out.join(' ');
  }

  /** 一个账号卡片 */
  @Builder
  AcctCard(a: Account) {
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

        if (accountCat(a).length > 0 || accountTags(a).length > 0) {
          Row() {
            if (accountCat(a).length > 0) {
              Text(accountCat(a))
                .fontSize(FONT_SUB - 1)
                .fontColor(COL_ACCENT)
                .backgroundColor(COL_ACCENT_BG)
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .borderRadius(6)
            }
            if (accountTags(a).length > 0) {
              Text(this.tagLine(a))
                .fontSize(FONT_SUB - 1)
                .fontColor(COL_SUB)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .margin({ left: 8 })
                .layoutWeight(1)
            }
          }
          .width('100%')
          .margin({ top: 5 })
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
  }

  /** 筛选小胶囊：kind 0=分类 1=标签；选中态直接读状态，避免 ForEach 复用后不刷新 */
  @Builder
  FilterChip(label: string, value: string, kind: number) {
    Text(label)
      .fontSize(FONT_SUB)
      .fontColor((kind === 0 ? this.fCat === value : this.fTag === value) ? Color.White : COL_SUB)
      .backgroundColor((kind === 0 ? this.fCat === value : this.fTag === value) ? COL_ACCENT : COL_BG)
      .padding({ left: 10, right: 10, top: 4, bottom: 4 })
      .borderRadius(12)
      .margin({ right: 6 })
      .onClick(() => {
        if (kind === 0) {
          this.fCat = this.fCat === value ? '' : value;
        } else {
          this.fTag = this.fTag === value ? '' : value;
        }
      })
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
              Text('导入')
                .fontSize(FONT_SUB)
                .fontColor(COL_ACCENT)
                .padding({ left: 10, right: 2, top: 4, bottom: 4 })
                .onClick(() => {
                  this.confirmImport();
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
            .margin({ bottom: 10 })

            // ---- 搜索 ----
            Row() {
              TextInput({ text: this.kw, placeholder: '搜账号、密码、备注、分类、标签' })
                .fontSize(FONT_SUB)
                .backgroundColor(COL_BG)
                .borderRadius(10)
                .height(38)
                .layoutWeight(1)
                .onChange((v: string) => {
                  this.kw = v;
                })
              if (this.kw.length > 0) {
                Text('清空')
                  .fontSize(FONT_SUB)
                  .fontColor(COL_SUB)
                  .padding({ left: 10, right: 2, top: 4, bottom: 4 })
                  .onClick(() => {
                    this.kw = '';
                  })
              }
            }
            .width('100%')
            .margin({ bottom: 8 })

            // ---- 分类筛选 ----
            if (this.cats().length > 0) {
              Row() {
                Text('分类')
                  .fontSize(FONT_SUB)
                  .fontColor(COL_SUB)
                  .margin({ right: 6 })
                Scroll() {
                  Row() {
                    this.FilterChip('全部', '', 0)
                    ForEach(this.cats(), (c: string) => {
                      this.FilterChip(c, c, 0)
                    }, (c: string) => 'fc-' + c)
                  }
                }
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .layoutWeight(1)
              }
              .width('100%')
              .margin({ bottom: 6 })
            }

            // ---- 标签筛选 ----
            if (this.tags().length > 0) {
              Row() {
                Text('标签')
                  .fontSize(FONT_SUB)
                  .fontColor(COL_SUB)
                  .margin({ right: 6 })
                Scroll() {
                  Row() {
                    this.FilterChip('全部', '', 1)
                    ForEach(this.tags(), (t: string) => {
                      this.FilterChip('#' + t, t, 1)
                    }, (t: string) => 'ft-' + t)
                  }
                }
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .layoutWeight(1)
              }
              .width('100%')
              .margin({ bottom: 6 })
            }

            // ---- 上次导入结果：常驻，避免一闪而过的 toast ----
            if (this.importTip.length > 0) {
              Row() {
                Text(this.importTip)
                  .fontSize(FONT_SUB)
                  .fontColor(COL_INCOME)
                  .layoutWeight(1)
                Text('关闭')
                  .fontSize(FONT_SUB)
                  .fontColor(COL_SUB)
                  .padding({ left: 12 })
                  .onClick(() => {
                    this.importTip = '';
                  })
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 10, bottom: 10 })
              .backgroundColor('#EAF7F0')
              .borderRadius(RADIUS)
              .margin({ bottom: 12 })
            }

            // ---- 列表 ----
            if (this.accounts.length > 0) {
              Text(this.selecting ? '勾选要导出的账号'
                : ('共 ' + this.accounts.length.toString() + ' 个 · 当前 ' +
                  this.visible().length.toString() + ' 个 · 短按详情，长按复制'))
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

            if (this.accounts.length > 0 && this.visible().length === 0) {
              Text('没有匹配的账号，换个关键词或点「全部」')
                .fontSize(FONT_SUB)
                .fontColor(COL_SUB)
                .width('100%')
                .textAlign(TextAlign.Center)
                .padding({ top: 30 })
            }

            ForEach(this.rows(), (row: AcctRow) => {
              if (row.isGroup) {
                Text(row.name)
                  .fontSize(FONT_SUB)
                  .fontColor(COL_SUB)
                  .width('100%')
                  .margin({ top: 4, bottom: 8 })
              } else {
                this.AcctCard(row.acct)
              }
            }, (row: AcctRow) => row.isGroup
              ? ('g-' + row.name)
              : ('a-' + row.acct.id.toString() + '-' + row.acct.sold.toString() + '-' +
                row.acct.note + '-' + row.acct.password + '-' + accountCat(row.acct) + '-' +
                accountTags(row.acct).join(',')))
          }
          .width('100%')
          .padding(PAD)
          .justifyContent(FlexAlign.Start)
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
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

            Row() {
              Text('分类')
                .fontSize(FONT_SUB)
                .fontColor(COL_SUB)
                .width(56)
              TextInput({ text: this.fCatIn, placeholder: '如 实名号 / 小号，可留空' })
                .fontSize(FONT_BODY)
                .backgroundColor(COL_BG)
                .borderRadius(10)
                .layoutWeight(1)
                .onChange((v: string) => {
                  this.fCatIn = v;
                })
            }
            .width('100%')
            .margin({ bottom: 10 })

            // 已有分类一键填
            if (this.cats().length > 0) {
              Row() {
                Text('')
                  .width(56)
                Scroll() {
                  Row() {
                    ForEach(this.cats(), (c: string) => {
                      Text(c)
                        .fontSize(FONT_SUB)
                        .fontColor(this.fCatIn === c ? Color.White : COL_SUB)
                        .backgroundColor(this.fCatIn === c ? COL_ACCENT : COL_BG)
                        .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                        .borderRadius(12)
                        .margin({ right: 6 })
                        .onClick(() => {
                          this.fCatIn = this.fCatIn === c ? '' : c;
                        })
                    }, (c: string) => 'ac-' + c)
                  }
                  .width('100%')
                  .justifyContent(FlexAlign.Start)
                }
                .align(Alignment.Start)
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .layoutWeight(1)
              }
              .width('100%')
              .margin({ bottom: 10 })
            }

            Row() {
              Text('标签')
                .fontSize(FONT_SUB)
                .fontColor(COL_SUB)
                .width(56)
              TextInput({ text: this.fTagsIn, placeholder: '空格分隔，如 老号 稳定' })
                .fontSize(FONT_BODY)
                .backgroundColor(COL_BG)
                .borderRadius(10)
                .layoutWeight(1)
                .onChange((v: string) => {
                  this.fTagsIn = v;
                })
            }
            .width('100%')
            .margin({ bottom: 10 })

            // 已有标签一键勾选
            if (this.tags().length > 0) {
              Row() {
                Text('')
                  .width(56)
                Scroll() {
                  Row() {
                    ForEach(this.tags(), (t: string) => {
                      Text('#' + t)
                        .fontSize(FONT_SUB)
                        .fontColor(this.splitTags(this.fTagsIn).indexOf(t) >= 0 ? Color.White : COL_SUB)
                        .backgroundColor(this.splitTags(this.fTagsIn).indexOf(t) >= 0 ? COL_ACCENT : COL_BG)
                        .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                        .borderRadius(12)
                        .margin({ right: 6 })
                        .onClick(() => {
                          this.toggleTagIn(t);
                        })
                    }, (t: string) => 'at-' + t)
                  }
                  .width('100%')
                  .justifyContent(FlexAlign.Start)
                }
                .align(Alignment.Start)
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .layoutWeight(1)
              }
              .width('100%')
              .margin({ bottom: 10 })
            }

            Row() {
              Text('记录')
                .fontSize(FONT_SUB)
                .fontColor(COL_SUB)
                .width(56)
              TextInput({ text: this.fLogNote, placeholder: '首条历史记录，如：10 月买入，成本 300' })
                .fontSize(FONT_BODY)
                .backgroundColor(COL_BG)
                .borderRadius(10)
                .layoutWeight(1)
                .onChange((v: string) => {
                  this.fLogNote = v;
                })
            }
            .width('100%')
            .margin({ bottom: 10 })

            Text('备注是账号的说明，记录会存进历史，可留空')
              .fontSize(FONT_SUB)
              .fontColor(COL_SUB)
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
