import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { fmtDateTime } from './Fmt';
import { Account, AccountLog, Entry, EntryKind, ExportResult, LedgerData, Member, MemberInfo, SCOPE_ALL } from './Types';

/** 首次启动时预置的分类，之后在「分类」面板里自己增删改 */
const DEFAULT_CATS: string[] = ['餐饮', '交通', '购物', '居住', '医疗', '娱乐', '工资', '奖金', '其他'];

const FILE_NAME: string = 'ledger.json';
const BAK_NAME: string = 'ledger.bak.json';
/** 填入示例数据前，正式账本存到这个文件，方便一键切回 */
const SAMPLE_BAK_NAME: string = 'ledger.before-sample.json';
const DATA_VERSION: number = 1;

/**
 * 截图阶段：空账本是否自动预置一套示例数据。
 * 出发布包前必须为 false，避免真实用户首次打开看到演示账目。
 */
const PRESET_SAMPLE_WHEN_EMPTY: boolean = false;

/** 示例账目录入项：金额（分）、分类、备注、发生时间 */
interface SampleRow {
  cents: number;
  cat: string;
  note: string;
  ts: number;
}

/**
 * 全部数据就是一个 JSON 文件，放在应用沙箱 filesDir 下。
 * 数据量是个人记账级别（几千条封顶），整份读写足够快，
 * 也方便把文件拷出来备份 / 换机带走。
 */
export class Store {
  private static data: LedgerData = {
    version: DATA_VERSION,
    categories: [],
    members: [],
    entries: [],
    accounts: [],
    nextId: 1
  };
  private static filePath: string = '';
  private static bakPath: string = '';
  private static dir: string = '';
  private static ready: boolean = false;

  static init(ctx: common.Context): void {
    if (Store.ready) {
      return;
    }
    Store.dir = ctx.filesDir;
    Store.filePath = ctx.filesDir + '/' + FILE_NAME;
    Store.bakPath = ctx.filesDir + '/' + BAK_NAME;
    Store.load();
    Store.ready = true;
  }

  private static fresh(): LedgerData {
    return {
      version: DATA_VERSION,
      categories: DEFAULT_CATS.slice(),
      members: [ { id: 'A', name: 'A' }, { id: 'B', name: 'B' } ],
      entries: [],
      accounts: [],
      nextId: 1
    };
  }

  private static load(): void {
    try {
      if (!fileIo.accessSync(Store.filePath)) {
        Store.data = Store.fresh();
        Store.save();
        return;
      }
      const raw: string = Store.readText(Store.filePath);
      Store.data = Store.sanitize(JSON.parse(raw) as LedgerData);
    } catch (e) {
      // 主文件损坏：尝试上一份轮转备份，都不行再按空账本处理
      try {
        if (fileIo.accessSync(Store.bakPath)) {
          const bak: string = Store.readText(Store.bakPath);
          Store.data = Store.sanitize(JSON.parse(bak) as LedgerData);
          return;
        }
      } catch (e2) {
        // 备份也坏了，落到空账本
      }
      Store.data = Store.fresh();
    }
  }

  /** 读整个文本文件，失败抛异常由调用方兜底 */
  private static readText(path: string): string {
    const f = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
    const size: number = fileIo.statSync(f.fd).size;
    const buf: ArrayBuffer = new ArrayBuffer(size);
    const read: number = fileIo.readSync(f.fd, buf);
    fileIo.closeSync(f);
    const bytes: Uint8Array = new Uint8Array(buf.slice(0, read));
    return util.TextDecoder.create('utf-8', { fatal: false })
      .decodeWithStream(bytes, { stream: false });
  }

  /** 手改过 JSON 也不至于让程序崩，缺的补上、类型不对的丢掉 */
  private static sanitize(src: LedgerData): LedgerData {
    const out: LedgerData = Store.fresh();
    if (src === null || src === undefined) {
      return out;
    }
    if (Array.isArray(src.members)) {
      const ms: MemberInfo[] = [];
      const ids: Set<string> = new Set<string>();
      for (let i = 0; i < src.members.length; i++) {
        const mi: MemberInfo = src.members[i];
        if (mi !== null && mi !== undefined && typeof mi.id === 'string' && mi.id.length > 0
          && !ids.has(mi.id)) {
          ms.push({ id: mi.id, name: (typeof mi.name === 'string' && mi.name.length > 0) ? mi.name : mi.id });
          ids.add(mi.id);
        }
      }
      if (ms.length > 0) {
        out.members = ms;
      }
    }
    const memberIds: Set<string> = new Set<string>();
    for (let i = 0; i < out.members.length; i++) {
      memberIds.add(out.members[i].id);
    }
    if (Array.isArray(src.categories)) {
      const cats: string[] = [];
      for (let i = 0; i < src.categories.length; i++) {
        const c: string = src.categories[i];
        if (typeof c === 'string' && c.trim().length > 0 && cats.indexOf(c) < 0) {
          cats.push(c);
        }
      }
      if (cats.length > 0) {
        out.categories = cats;
      }
    }
    let maxId: number = 0;
    if (Array.isArray(src.entries)) {
      for (let i = 0; i < src.entries.length; i++) {
        const e: Entry = src.entries[i];
        if (e === null || e === undefined) {
          continue;
        }
        if (typeof e.cents !== 'number' || typeof e.ts !== 'number') {
          continue;
        }
        const cat: string = (typeof e.cat === 'string') ? e.cat : '';
        const note: string = (typeof e.note === 'string') ? e.note : '';
        const id: number = (typeof e.id === 'number') ? e.id : (maxId + 1);
        const rawMember: Member = (typeof e.member === 'string' && e.member.length > 0) ? e.member : out.members[0].id;
        let member: Member = rawMember;
        if (!memberIds.has(member)) {
          // 旧成员或被删成员的账目：补进成员列表保留归属；列表为空则归第一个
          out.members.push({ id: rawMember, name: rawMember });
          memberIds.add(rawMember);
          member = rawMember;
        }
        let kind: EntryKind;
        if (e.kind === 'expense' || e.kind === 'income' || e.kind === 'capital' || e.kind === 'transfer') {
          kind = e.kind;
        } else {
          kind = e.cents >= 0 ? 'income' : 'expense';
        }
        const toMember: Member = (typeof e.toMember === 'string' && e.toMember.length > 0) ? e.toMember : '';
        out.entries.push({ id: id, cents: Math.round(e.cents), cat: cat, note: note, ts: e.ts, member: member, kind: kind, toMember: toMember });
        if (id > maxId) {
          maxId = id;
        }
        // 账目里出现过、但分类列表里没有的，补进去，别让它变成孤儿
        if (cat.length > 0 && out.categories.indexOf(cat) < 0) {
          out.categories.push(cat);
        }
      }
    }
    if (Array.isArray(src.accounts)) {
      for (let i = 0; i < src.accounts.length; i++) {
        const a: Account = src.accounts[i];
        if (a === null || a === undefined || typeof a.account !== 'string' || a.account.trim().length === 0) {
          continue;
        }
        const aId: number = (typeof a.id === 'number') ? a.id : (maxId + 1);
        const logs: AccountLog[] = [];
        if (Array.isArray(a.logs)) {
          for (let j = 0; j < a.logs.length; j++) {
            const lg: AccountLog = a.logs[j];
            if (lg !== null && lg !== undefined && typeof lg.ts === 'number') {
              logs.push({
                ts: lg.ts,
                action: (typeof lg.action === 'string') ? lg.action : '',
                note: (typeof lg.note === 'string') ? lg.note : '',
                sold: lg.sold === true
              });
            }
          }
        }
        out.accounts.push({
          id: aId,
          account: a.account.trim(),
          password: (typeof a.password === 'string') ? a.password : '',
          note: (typeof a.note === 'string') ? a.note : '',
          sold: a.sold === true,
          createdAt: (typeof a.createdAt === 'number') ? a.createdAt : Date.now(),
          logs: logs
        });
        if (aId > maxId) {
          maxId = aId;
        }
      }
    }
    out.nextId = maxId + 1;
    out.privacyAgreed = src.privacyAgreed === true;
    Store.sortNewestFirst(out.entries);
    return out;
  }

  private static sortNewestFirst(list: Entry[]): void {
    list.sort((a: Entry, b: Entry): number => {
      if (b.ts !== a.ts) {
        return b.ts - a.ts;
      }
      return b.id - a.id;
    });
  }

  /** 只在有变化时调用，整份重写；写新内容前把上一份主文件轮转成备份 */
  static save(): void {
    try {
      Store.rotateBackup();
      Store.writeText(FILE_NAME, JSON.stringify(Store.data));
    } catch (e) {
      // 写盘失败不打断记账，界面上仍能看到本条；下次成功时一起落盘
    }
  }

  /** 把当前主文件复制成上一份备份，主文件损坏时可从这里恢复 */
  private static rotateBackup(): void {
    try {
      if (!fileIo.accessSync(Store.filePath)) {
        return;
      }
      const prev: string = Store.readText(Store.filePath);
      if (prev.length > 0) {
        Store.writeText(BAK_NAME, prev);
      }
    } catch (e) {
      // 轮转失败不影响本次主文件写入
    }
  }

  /** 是否已同意隐私政策 */
  static isPrivacyAgreed(): boolean {
    return Store.data.privacyAgreed === true;
  }

  /** 截图阶段：空账本是否自动预置示例数据（发布包关闭） */
  static presetSampleOnEmpty(): boolean {
    return PRESET_SAMPLE_WHEN_EMPTY;
  }

  /** 记录用户已同意隐私政策并落盘 */
  static agreePrivacy(): void {
    Store.data.privacyAgreed = true;
    Store.save();
  }

  static all(): Entry[] {
    return Store.data.entries;
  }

  static categories(): string[] {
    return Store.data.categories;
  }

  /** 全部合伙人（顺序即展示顺序） */
  static members(): MemberInfo[] {
    return Store.data.members;
  }

  /** 第一个成员 id；空列表返回 ALL */
  static defaultMemberId(): string {
    return Store.data.members.length > 0 ? Store.data.members[0].id : SCOPE_ALL;
  }

  /** 按 id 取显示名，找不到返回 id 本身 */
  static memberName(id: string): string {
    for (let i = 0; i < Store.data.members.length; i++) {
      if (Store.data.members[i].id === id) {
        return Store.data.members[i].name;
      }
    }
    return id;
  }

  /** 新增合伙人，返回新成员；重名/空名返回 null */
  static addMember(name: string): MemberInfo | null {
    const n: string = name.trim();
    if (n.length === 0) {
      return null;
    }
    for (let i = 0; i < Store.data.members.length; i++) {
      if (Store.data.members[i].name === n) {
        return null;
      }
    }
    const id: string = 'm' + Date.now().toString(36) + Math.floor(Math.random() * 1000).toString();
    const mi: MemberInfo = { id: id, name: n };
    Store.data.members.push(mi);
    Store.save();
    return mi;
  }

  /** 改合伙人显示名；空名/重名/找不到返回 false */
  static renameMember(id: string, name: string): boolean {
    const n: string = name.trim();
    if (n.length === 0) {
      return false;
    }
    let idx: number = -1;
    for (let i = 0; i < Store.data.members.length; i++) {
      if (Store.data.members[i].id === id) {
        idx = i;
      } else if (Store.data.members[i].name === n) {
        return false;
      }
    }
    if (idx < 0) {
      return false;
    }
    Store.data.members[idx].name = n;
    Store.save();
    return true;
  }

  /** 某成员名下账目笔数 */
  static memberEntryCount(id: string): number {
    let n: number = 0;
    for (let i = 0; i < Store.data.entries.length; i++) {
      if (Store.data.entries[i].member === id) {
        n++;
      }
    }
    return n;
  }

  /** 删除合伙人：有账目、仅剩一人时禁止删除 */
  static removeMember(id: string): boolean {
    if (Store.data.members.length <= 1) {
      return false;
    }
    if (Store.memberEntryCount(id) > 0) {
      return false;
    }
    const left: MemberInfo[] = [];
    for (let i = 0; i < Store.data.members.length; i++) {
      if (Store.data.members[i].id !== id) {
        left.push(Store.data.members[i]);
      }
    }
    Store.data.members = left;
    Store.save();
    return true;
  }

  // ---- 账号 ----

  /** 账号列表：未卖在前，已卖在后；组内按创建时间倒序 */
  static listAccounts(): Account[] {
    const out: Account[] = Store.data.accounts.slice();
    out.sort((a: Account, b: Account): number => {
      if (a.sold !== b.sold) {
        return a.sold ? 1 : -1;
      }
      return b.createdAt - a.createdAt;
    });
    return out;
  }

  static accountById(id: number): Account | null {
    for (let i = 0; i < Store.data.accounts.length; i++) {
      if (Store.data.accounts[i].id === id) {
        return Store.data.accounts[i];
      }
    }
    return null;
  }

  /** 账号是否已被占用（去首尾空格后比较；excludeId 排除自身） */
  static accountTaken(account: string, excludeId: number): boolean {
    const key: string = account.trim();
    if (key.length === 0) {
      return false;
    }
    for (let i = 0; i < Store.data.accounts.length; i++) {
      const a: Account = Store.data.accounts[i];
      if (a.id !== excludeId && a.account.trim() === key) {
        return true;
      }
    }
    return false;
  }

  /** 新增账号，自动写一条「新建」历史；空账号或重复返回 null */
  static addAccount(account: string, password: string, note: string): Account | null {
    const acc: string = account.trim();
    if (acc.length === 0 || Store.accountTaken(acc, -1)) {
      return null;
    }
    const now: number = Date.now();
    const a: Account = {
      id: Store.data.nextId++,
      account: acc,
      password: password,
      note: note,
      sold: false,
      createdAt: now,
      logs: [ { ts: now, action: '新建', note: '', sold: false } ]
    };
    Store.data.accounts.push(a);
    Store.save();
    return a;
  }

  /** 修改账号信息（不改状态、不写历史）；账号空、重复或不存在返回 false */
  static updateAccount(id: number, account: string, password: string, note: string): boolean {
    const a: Account | null = Store.accountById(id);
    if (a === null) {
      return false;
    }
    const acc: string = account.trim();
    if (acc.length === 0 || Store.accountTaken(acc, id)) {
      return false;
    }
    a.account = acc;
    a.password = password;
    a.note = note;
    Store.save();
    return true;
  }

  /** 切换卖状态，必须带变更备注，并写一条历史记录 */
  static changeSold(id: number, sold: boolean, logNote: string): boolean {
    const a: Account | null = Store.accountById(id);
    if (a === null) {
      return false;
    }
    a.sold = sold;
    a.logs.push({ ts: Date.now(), action: sold ? '卖出' : '退回', note: logNote, sold: sold });
    Store.save();
    return true;
  }

  static add(cents: number, cat: string, note: string, ts: number,
    member: Member, kind: EntryKind, toMember: Member = ''): Entry {
    const e: Entry = {
      id: Store.data.nextId,
      cents: cents,
      cat: cat,
      note: note,
      ts: ts,
      member: member,
      kind: kind,
      toMember: toMember
    };
    Store.data.nextId++;
    Store.data.entries.push(e);
    Store.sortNewestFirst(Store.data.entries);
    Store.save();
    return e;
  }

  static update(e: Entry): void {
    for (let i = 0; i < Store.data.entries.length; i++) {
      if (Store.data.entries[i].id === e.id) {
        Store.data.entries[i] = e;
        break;
      }
    }
    Store.sortNewestFirst(Store.data.entries);
    Store.save();
  }

  static remove(id: number): void {
    const left: Entry[] = [];
    for (let i = 0; i < Store.data.entries.length; i++) {
      if (Store.data.entries[i].id !== id) {
        left.push(Store.data.entries[i]);
      }
    }
    Store.data.entries = left;
    Store.save();
  }

  /** 新增分类；重名或空名返回 false */
  static addCategory(name: string): boolean {
    const n: string = name.trim();
    if (n.length === 0 || Store.data.categories.indexOf(n) >= 0) {
      return false;
    }
    Store.data.categories.push(n);
    Store.save();
    return true;
  }

  /** 改名，同时把用到的账目一起改过去 */
  static renameCategory(from: string, to: string): boolean {
    const n: string = to.trim();
    if (n.length === 0 || n === from || Store.data.categories.indexOf(n) >= 0) {
      return false;
    }
    for (let i = 0; i < Store.data.categories.length; i++) {
      if (Store.data.categories[i] === from) {
        Store.data.categories[i] = n;
        break;
      }
    }
    for (let i = 0; i < Store.data.entries.length; i++) {
      if (Store.data.entries[i].cat === from) {
        Store.data.entries[i].cat = n;
      }
    }
    Store.save();
    return true;
  }

  /** 还有账目在用的分类不能删 */
  static countOfCategory(name: string): number {
    let n: number = 0;
    for (let i = 0; i < Store.data.entries.length; i++) {
      if (Store.data.entries[i].cat === name) {
        n++;
      }
    }
    return n;
  }

  static removeCategory(name: string): boolean {
    if (Store.countOfCategory(name) > 0) {
      return false;
    }
    if (Store.data.categories.length <= 1) {
      return false;
    }
    const left: string[] = [];
    for (let i = 0; i < Store.data.categories.length; i++) {
      if (Store.data.categories[i] !== name) {
        left.push(Store.data.categories[i]);
      }
    }
    Store.data.categories = left;
    Store.save();
    return true;
  }

  /** 导出全部账目到 filesDir，返回 JSON / CSV 文件名 */
  static exportFiles(): ExportResult {
    const d: Date = new Date();
    const p = (n: number): string => n < 10 ? '0' + n.toString() : n.toString();
    const stamp: string = d.getFullYear().toString() + p(d.getMonth() + 1) + p(d.getDate()) +
      '-' + p(d.getHours()) + p(d.getMinutes()) + p(d.getSeconds());
    const jsonName: string = 'ledger-' + stamp + '.json';
    const csvName: string = 'ledger-' + stamp + '.csv';

    Store.writeText(jsonName, JSON.stringify(Store.data));

    const lines: string[] = ['时间,类型,分类,备注,金额(元)'];
    for (let i = 0; i < Store.data.entries.length; i++) {
      const e: Entry = Store.data.entries[i];
      const type: string = e.cents >= 0 ? '收入' : '支出';
      const yuan: string = (e.cents / 100).toFixed(2);
      lines.push([fmtDateTime(e.ts), type, Store.csvField(e.cat), Store.csvField(e.note), yuan].join(','));
    }
    Store.writeText(csvName, lines.join('\r\n'));
    return { json: jsonName, csv: csvName };
  }

  /** 相对当前月份的时间戳：offset 0=本月，-1=上月 */
  private static at(monthOffset: number, day: number, h: number, mi: number): number {
    const now: Date = new Date();
    return new Date(now.getFullYear(), now.getMonth() + monthOffset, day, h, mi, 0, 0).getTime();
  }

  /**
   * 填入一套中性的日常演示账目（覆盖当前记录）。
   * 时间按当前月份动态生成，保证期初、本月收支口径始终成立。
   */
  static fillSampleData(): void {
    const rows: SampleRow[] = [
      // 上月：工资、房租、日常开销
      { cents: 850000, cat: '工资', note: '月度工资', ts: Store.at(-1, 1, 9, 0) },
      { cents: -220000, cat: '居住', note: '房租', ts: Store.at(-1, 1, 10, 0) },
      { cents: -3200, cat: '餐饮', note: '午餐', ts: Store.at(-1, 3, 12, 30) },
      { cents: -12000, cat: '交通', note: '通勤充值', ts: Store.at(-1, 10, 18, 0) },
      { cents: -36000, cat: '购物', note: '日用品采购', ts: Store.at(-1, 15, 15, 20) },
      { cents: -8800, cat: '娱乐', note: '电影与饮品', ts: Store.at(-1, 20, 20, 10) },
      { cents: -14200, cat: '居住', note: '水电燃气', ts: Store.at(-1, 25, 8, 40) },
      // 本月：工资与日常开销
      { cents: 850000, cat: '工资', note: '月度工资', ts: Store.at(0, 1, 9, 0) },
      { cents: -220000, cat: '居住', note: '房租', ts: Store.at(0, 1, 10, 10) },
      { cents: -1200, cat: '餐饮', note: '早餐', ts: Store.at(0, 2, 7, 40) },
      { cents: -600, cat: '交通', note: '地铁', ts: Store.at(0, 2, 8, 5) },
      { cents: -18650, cat: '购物', note: '超市采购', ts: Store.at(0, 3, 19, 30) },
      { cents: -2800, cat: '餐饮', note: '工作午餐', ts: Store.at(0, 4, 12, 20) },
      { cents: -15830, cat: '居住', note: '水电燃气', ts: Store.at(0, 5, 9, 10) },
      { cents: -4500, cat: '娱乐', note: '电影票', ts: Store.at(0, 6, 19, 40) },
      { cents: -2380, cat: '交通', note: '打车', ts: Store.at(0, 7, 18, 20) },
      { cents: -5600, cat: '餐饮', note: '晚餐', ts: Store.at(0, 8, 18, 50) },
      { cents: -12990, cat: '购物', note: '网购衣物', ts: Store.at(0, 8, 21, 10) },
      { cents: -1000, cat: '餐饮', note: '早餐', ts: Store.at(0, 9, 7, 35) }
    ];

    const data: LedgerData = Store.fresh();
    let id: number = 1;
    for (let i = 0; i < rows.length; i++) {
      const r: SampleRow = rows[i];
      const sKind: EntryKind = r.cents >= 0 ? 'income' : 'expense';
      data.entries.push({ id: id, cents: r.cents, cat: r.cat, note: r.note, ts: r.ts, member: 'A', kind: sKind });
      if (data.categories.indexOf(r.cat) < 0) {
        data.categories.push(r.cat);
      }
      id++;
    }
    data.nextId = id;
    data.privacyAgreed = Store.data.privacyAgreed;
    // 覆盖前把正式账本留一份，出事能切回来
    try {
      Store.writeText(SAMPLE_BAK_NAME, JSON.stringify(Store.data));
    } catch (e) {
      // 快照写失败不影响展示示例，只是少了回滚点
    }
    Store.data = data;
    Store.sortNewestFirst(Store.data.entries);
    Store.save();
  }

  /** 当前是否留有填示例数据之前的正式账本快照 */
  static hasSampleSnapshot(): boolean {
    try {
      return fileIo.accessSync(Store.dir + '/' + SAMPLE_BAK_NAME);
    } catch (e) {
      return false;
    }
  }

  /** 从示例数据切回填入前的正式账本；没有快照或文件损坏返回 false */
  static restoreSampleSnapshot(): boolean {
    try {
      const p: string = Store.dir + '/' + SAMPLE_BAK_NAME;
      if (!fileIo.accessSync(p)) {
        return false;
      }
      const restored: LedgerData = Store.sanitize(JSON.parse(Store.readText(p)) as LedgerData);
      restored.privacyAgreed = Store.data.privacyAgreed;
      Store.data = restored;
      Store.save();
      return true;
    } catch (e) {
      return false;
    }
  }

  /** 列出 filesDir 下可导入的备份 JSON（导出产生的 ledger-*.json），新的在前 */
  static listBackups(): string[] {
    const out: string[] = [];
    try {
      const names: string[] = fileIo.listFileSync(Store.dir);
      for (let i = 0; i < names.length; i++) {
        const n: string = names[i];
        if (/^ledger-.*\.json$/.test(n) && n !== FILE_NAME) {
          out.push(n);
        }
      }
      out.sort((a: string, b: string): number => b.localeCompare(a));
    } catch (e) {
      // 目录读不到就返回空列表
    }
    return out;
  }

  /** 导出当前账本的 JSON 文本，供写到手机公共目录（下载 / 文档） */
  static backupJsonText(): string {
    return JSON.stringify(Store.data);
  }

  /**
   * 从 JSON 文本恢复账目。内容经 sanitize 清洗，保留本机隐私同意标记。
   * 成功返回 true；文件损坏或格式不对返回 false。
   */
  static restoreFromText(text: string): boolean {
    try {
      const parsed: LedgerData = Store.sanitize(JSON.parse(text) as LedgerData);
      parsed.privacyAgreed = Store.data.privacyAgreed;
      Store.data = parsed;
      Store.save();
      return true;
    } catch (e) {
      return false;
    }
  }

  /**
   * 从沙箱内指定备份 JSON 恢复账目。文件名做路径穿越校验，
   * 内容经 sanitize 清洗；保留本机的隐私同意标记。成功返回 true。
   */
  static importBackup(name: string): boolean {
    if (name.length === 0 || name.indexOf('/') >= 0 || name.indexOf('\\') >= 0 ||
      name.indexOf('..') >= 0) {
      return false;
    }
    try {
      const p: string = Store.dir + '/' + name;
      if (!fileIo.accessSync(p)) {
        return false;
      }
      return Store.restoreFromText(Store.readText(p));
    } catch (e) {
      return false;
    }
  }

  private static csvField(s: string): string {
    return '"' + s.replace(/"/g, '""') + '"';
  }

  private static writeText(name: string, text: string): void {
    const f = fileIo.openSync(Store.dir + '/' + name,
      fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
    const bytes: Uint8Array = util.TextEncoder.create('utf-8').encodeInto(text);
    fileIo.writeSync(f.fd, bytes.buffer);
    fileIo.fsyncSync(f.fd);
    fileIo.closeSync(f);
  }
}
