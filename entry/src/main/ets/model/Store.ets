import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  Account, AccountLog, accountCat, accountTags, Book, BookInfo, BooksFile, Entry, entryTags, EntryKind,
  ImportAccountsResult, LedgerData, Member, MemberInfo, SCOPE_ALL
} from './Types';
import { memberBalance, poolBalance } from './Stats';
import { Db, DbSnapshot } from './Db';
import { BillDb } from './BillDb';
import { BillArchive } from './BillTypes';

/** 归档结果 */
export interface ArchiveResult {
  ok: boolean;
  moved: number;     // 移出实时账目的流水笔数（不含期初结转）
  bookName: string;  // 归档账目名称，失败时为空
}

/**
 * 回收站里的一条：被删的流水属于哪本账目、原样是什么、什么时候删的。
 * 恢复时按新 id 落回原账目，避免和后来的流水撞号。
 */
export interface TrashItem {
  bookId: string;
  bookName: string;
  entry: Entry;
  deletedAt: number;
}

/** 回收站文件格式 */
interface TrashFile {
  version: number;
  items: TrashItem[];
}

/** 首次启动时预置的分类，之后在「分类」面板里自己增删改 */
const DEFAULT_CATS: string[] = ['餐饮', '交通', '购物', '居住', '医疗', '娱乐', '工资', '奖金', '其他'];

/** 多账本主文件：所有账目、账号、成员、分类都在这里 */
const BOOKS_FILE: string = 'books.json';
const BOOKS_BAK: string = 'books.bak.json';
/** 回收站：删掉的流水先放这里，7 天内可恢复 */
const TRASH_FILE: string = 'trash.json';
const TRASH_KEEP_DAYS: number = 7;
const TRASH_MAX: number = 200;
/** 按天快照目录：每天一份，只留最近 7 份，库坏掉时按天往回捞 */
const SNAP_DIR: string = 'snap';
const SNAP_KEEP: number = 7;
/** 旧版单账本文件，启动时自动迁移成一本账目 */
const LEGACY_FILE: string = 'ledger.json';
const LEGACY_BAK: string = 'ledger.bak.json';
const DATA_VERSION: number = 1;
/** 内置示例账目的名字；重名时自动加序号 */
const SAMPLE_BOOK_NAME: string = '示例账目';
/** 首次启动默认账目名 */
const DEFAULT_BOOK_NAME: string = '我的账目';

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
 * 全部数据是一个 JSON 文件，放在应用沙箱 filesDir 下。
 * 文件里装的是「多本账目」，每本自带成员、分类、流水、账号；
 * Store.data 始终指向当前账目的数据，界面层沿用原来的读写方式。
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
  /** 全部账目；Store.data 与其中一本的 data 是同一个引用 */
  private static books: Book[] = [];
  private static curId: string = '';
  private static dir: string = '';
  private static booksPath: string = '';
  private static booksBakPath: string = '';
  /** 回收站文件路径与内存副本 */
  private static trashPath: string = '';
  private static trashItems: TrashItem[] = [];
  private static ready: boolean = false;
  /** 上次把主文件轮转成备份的日期，用来把「每次写入都读一遍主文件」降到每天一次 */
  private static lastRotateDay: string = '';
  /** 数据库是否已就绪；就绪后写入走库，未就绪（启动瞬间或开库失败）走原来的 JSON */
  private static dbReady: boolean = false;
  /** 上次写 JSON 快照的日期，库模式下每天留一份完整快照兜底 */
  private static lastSnapshotDay: string = '';
  /** 数据被数据库接管后，通知界面重新读一遍 */
  private static readyCb: (() => void) | null = null;

  /** 界面注册回调：数据库接管或从库加载完成后触发刷新 */
  static onDataReady(cb: () => void): void {
    Store.readyCb = cb;
  }

  static init(ctx: common.Context): void {
    if (Store.ready) {
      return;
    }
    Store.dir = ctx.filesDir;
    Store.booksPath = ctx.filesDir + '/' + BOOKS_FILE;
    Store.booksBakPath = ctx.filesDir + '/' + BOOKS_BAK;
    Store.trashPath = ctx.filesDir + '/' + TRASH_FILE;
    Store.load();
    Store.loadTrash();
    Store.ready = true;
    Store.openDb(ctx);
  }

  /**
   * 异步开库。开到就把存储切到数据库，开不到（老设备、空间不足）就一直用 JSON，
   * 界面不需要感知这个切换。
   */
  private static openDb(ctx: common.Context): void {
    Db.open(ctx).then((ok: boolean) => {
      if (!ok) {
        return;
      }
      Store.adoptDb();
    });
  }

  /**
   * 数据库可用之后：第一次升级把 books.json 里的数据整份灌进库；
   * 以后启动则从库读回来覆盖内存（库才是准的），再通知界面刷新。
   */
  private static adoptDb(): void {
    try {
      const migrated: boolean = Db.getMeta('migrated') === '1';
      hilog.info(0x0000, 'LedgerDb', 'db ready, migrated=%{public}s, books=%{public}d',
        migrated ? '1' : '0', Store.books.length);
      if (!migrated) {
        // 迁移放在一个事务里，失败整体回滚，不会留下半截数据
        const ok: boolean = Db.replaceAll(Store.books, Store.curId);
        if (!ok) {
          hilog.error(0x0000, 'LedgerDb', 'migrate failed, stay on json');
          return;
        }
        Db.setMeta('migrated', '1');
        Db.setMeta('migratedAt', Date.now().toString());
        Store.dbReady = true;
        Store.snapshotJson();
        hilog.info(0x0000, 'LedgerDb', 'migrate ok, books=%{public}d', Store.books.length);
      } else {
        const snap: DbSnapshot | null = Db.loadAll();
        if (snap === null) {
          // 库读不出来：退回 JSON 老路径；books.json 是每日快照，仍在原地
          Store.dbReady = false;
          hilog.error(0x0000, 'LedgerDb', 'loadAll failed, fallback to json');
          return;
        }
        Store.books = snap.books;
        // 从库里读回来的数据也过一遍校验，和读 JSON 时口径一致
        for (let i = 0; i < Store.books.length; i++) {
          Store.books[i].data = Store.sanitize(Store.books[i].data);
        }
        Store.curId = snap.currentId;
        Store.syncCurrent();
        Store.dbReady = true;
        // 启动即刷新一次快照，保证下次启动首帧看到的就是最新数据
        Store.snapshotJson();
        hilog.info(0x0000, 'LedgerDb', 'loaded from db, books=%{public}d', Store.books.length);
      }
      if (Store.readyCb !== null) {
        Store.readyCb();
      }
    } catch (err) {
      Store.dbReady = false;
      hilog.error(0x0000, 'LedgerDb', 'adoptDb exception');
    }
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
    // 1) 多账本主文件
    if (Store.loadBooksFile(Store.booksPath)) {
      Store.syncCurrent();
      return;
    }
    // 2) 主文件损坏时退回轮转备份
    if (Store.loadBooksFile(Store.booksBakPath)) {
      Store.syncCurrent();
      Store.save();
      return;
    }
    // 3) 主文件和轮转备份都不可用：退到按天快照里最近的一份
    const snapPath: string = Store.latestSnapshotPath();
    if (snapPath.length > 0 && Store.loadBooksFile(snapPath)) {
      Store.syncCurrent();
      Store.save();
      return;
    }
    // 4) 旧版单账本迁移成一本账目，另外补一本示例账目
    const legacy: LedgerData | null = Store.readLegacy();
    if (legacy !== null) {
      const first: Book = { id: Store.newBookId(), name: DEFAULT_BOOK_NAME, data: legacy };
      const sample: Book = {
        id: Store.newBookId(),
        name: SAMPLE_BOOK_NAME,
        data: Store.buildSampleData(legacy.privacyAgreed === true)
      };
      Store.books = [first, sample];
      Store.curId = first.id;
      Store.syncCurrent();
      Store.save();
      Store.archiveLegacy();
      return;
    }
    // 5) 全新安装
    Store.books = Store.initialBooks();
    Store.curId = Store.books[0].id;
    Store.syncCurrent();
    Store.save();
  }

  /** 读多账本文件；不存在或内容不可用返回 false */
  private static loadBooksFile(path: string): boolean {
    try {
      if (!fileIo.accessSync(path)) {
        return false;
      }
      const parsed: BooksFile = JSON.parse(Store.readText(path)) as BooksFile;
      const out: Book[] | null = Store.cleanBooks(parsed);
      if (out === null) {
        return false;
      }
      Store.books = out;
      let cur: string = out[0].id;
      if (typeof parsed.currentId === 'string') {
        for (let i = 0; i < out.length; i++) {
          if (out[i].id === parsed.currentId) {
            cur = parsed.currentId;
          }
        }
      }
      Store.curId = cur;
      return true;
    } catch (e) {
      return false;
    }
  }

  /** 把外部 JSON 里的账目数组清洗成可用结构；全部非法返回 null */
  private static cleanBooks(parsed: BooksFile): Book[] | null {
    if (parsed === null || parsed === undefined || !Array.isArray(parsed.books)) {
      return null;
    }
    const out: Book[] = [];
    const ids: Set<string> = new Set<string>();
    for (let i = 0; i < parsed.books.length; i++) {
      const b: Book = parsed.books[i];
      if (b === null || b === undefined) {
        continue;
      }
      if (typeof b.name !== 'string' || b.name.trim().length === 0) {
        continue;
      }
      let id: string = (typeof b.id === 'string' && b.id.length > 0) ? b.id : Store.newBookId();
      while (ids.has(id)) {
        id = Store.newBookId();
      }
      ids.add(id);
      out.push({ id: id, name: b.name.trim(), data: Store.sanitize(b.data) });
    }
    if (out.length === 0) {
      return null;
    }
    // 隐私同意标记是设备级的：任一本同意过就算整体同意
    let agreed: boolean = false;
    for (let i = 0; i < out.length; i++) {
      if (out[i].data.privacyAgreed === true) {
        agreed = true;
      }
    }
    if (agreed) {
      for (let i = 0; i < out.length; i++) {
        out[i].data.privacyAgreed = true;
      }
    }
    return out;
  }

  /** 读旧版单账本（主文件或轮转备份），都没有返回 null */
  private static readLegacy(): LedgerData | null {
    const paths: string[] = [Store.dir + '/' + LEGACY_FILE, Store.dir + '/' + LEGACY_BAK];
    for (let i = 0; i < paths.length; i++) {
      try {
        if (fileIo.accessSync(paths[i])) {
          const txt: string = Store.readText(paths[i]);
          const d: LedgerData = Store.sanitize(JSON.parse(txt) as LedgerData);
          // 旧文件里没有任何记录就不当成有效数据，避免用空文件盖掉新账本
          if (d.entries.length > 0 || d.accounts.length > 0) {
            return d;
          }
        }
      } catch (e) {
        // 继续尝试下一个
      }
    }
    return null;
  }

  /** 迁移完成后把旧文件改名留存，下次启动不再重复迁移 */
  private static archiveLegacy(): void {
    try {
      const from: string = Store.dir + '/' + LEGACY_FILE;
      if (fileIo.accessSync(from)) {
        fileIo.renameSync(from, from + '.migrated');
      }
    } catch (e) {
      // 改名失败不影响使用，books.json 已经优先
    }
  }

  /** 首次安装：一本空白账目 + 一本示例账目 */
  private static initialBooks(): Book[] {
    return [
      { id: Store.newBookId(), name: DEFAULT_BOOK_NAME, data: Store.fresh() },
      { id: Store.newBookId(), name: SAMPLE_BOOK_NAME, data: Store.buildSampleData(false) }
    ];
  }

  private static newBookId(): string {
    return 'b' + Date.now().toString(36) + Math.floor(Math.random() * 100000).toString();
  }

  private static bookById(id: string): Book | null {
    for (let i = 0; i < Store.books.length; i++) {
      if (Store.books[i].id === id) {
        return Store.books[i];
      }
    }
    return null;
  }

  /** 让 Store.data 指向当前账目的数据 */
  private static syncCurrent(): void {
    const b: Book | null = Store.bookById(Store.curId);
    if (b !== null) {
      Store.data = b.data;
      return;
    }
    if (Store.books.length > 0) {
      Store.curId = Store.books[0].id;
      Store.data = Store.books[0].data;
    } else {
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
        if (e.kind === 'expense' || e.kind === 'income' || e.kind === 'capital' ||
          e.kind === 'transfer' || e.kind === 'opening') {
          kind = e.kind;
        } else {
          kind = e.cents >= 0 ? 'income' : 'expense';
        }
        // 旧版转账是「一负一正」两条对冲，新版只保留转出的一条：
        // 正数的转账是冗余记录，读入时直接丢掉，避免余额被多算回来
        if (kind === 'transfer' && e.cents > 0) {
          // 丢掉之前先记下 id，别让 nextId 回退导致新记录撞号
          if (id > maxId) {
            maxId = id;
          }
          continue;
        }
        const toMember: Member = (typeof e.toMember === 'string' && e.toMember.length > 0) ? e.toMember : '';
        // 出资/转账不属于任何分类：旧数据里被顺手写进去的分类名一律清掉，
        // 否则这些笔会占住分类，删分类时提示「还有 N 笔在用」但收支列表里根本看不到
        const catFixed: string = (kind === 'capital' || kind === 'transfer') ? '' : cat;
        // 标签必须原样带走：库读回来后会过一遍这里，漏了就等于每次启动都把标签洗掉
        let tags: string[] = [];
        const rawTags: string[] | undefined = e.tags;
        if (rawTags !== undefined && Array.isArray(rawTags)) {
          for (let k = 0; k < rawTags.length; k++) {
            const v: string = rawTags[k];
            if (typeof v === 'string' && v.length > 0 && tags.indexOf(v) < 0) {
              tags.push(v);
            }
          }
        }
        out.entries.push({ id: id, cents: Math.round(e.cents), cat: catFixed, note: note, ts: e.ts, member: member, kind: kind, toMember: toMember, tags: tags });
        if (id > maxId) {
          maxId = id;
        }
        // 账目里出现过、但分类列表里没有的，补进去，别让它变成孤儿
        if (catFixed.length > 0 && out.categories.indexOf(catFixed) < 0) {
          out.categories.push(catFixed);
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
        const cleanTags: string[] = [];
        if (Array.isArray(a.tags)) {
          for (let t = 0; t < a.tags.length; t++) {
            const one: string = a.tags[t];
            if (typeof one === 'string' && one.trim().length > 0 && cleanTags.indexOf(one.trim()) < 0) {
              cleanTags.push(one.trim());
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
          logs: logs,
          cat: (typeof a.cat === 'string') ? a.cat.trim() : '',
          tags: cleanTags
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

  /** 数据库就绪后走增量写库；否则仍走原来的整份 JSON 写法 */
  static save(): void {
    if (Store.dbReady) {
      Store.saveToDb();
      return;
    }
    try {
      Store.rotateBackup();
      if (Store.books.length === 0) {
        Store.books = Store.initialBooks();
        Store.curId = Store.books[0].id;
        Store.syncCurrent();
      }
      const b: Book | null = Store.bookById(Store.curId);
      if (b !== null) {
        b.data = Store.data;
      }
      const payload: BooksFile = {
        version: DATA_VERSION,
        currentId: Store.curId,
        books: Store.books
      };
      Store.writeText(BOOKS_FILE, JSON.stringify(payload));
    } catch (e) {
      // 写盘失败不打断记账，界面上仍能看到本条；下次成功时一起落盘
    }
  }

  /**
   * 库模式落盘：只写这一笔变动，不再重写整份文件。
   * 整段在一个事务里完成，中途被杀进程 SQLite 会自己回滚到上一个完整状态。
   */
  private static saveToDb(): void {
    try {
      if (Store.books.length === 0) {
        Store.books = Store.initialBooks();
        Store.curId = Store.books[0].id;
        Store.syncCurrent();
      }
      const b: Book | null = Store.bookById(Store.curId);
      if (b !== null) {
        b.data = Store.data;
      }
      Db.syncAll(Store.books, Store.curId);
      // 每天留一份 JSON 完整快照：库万一损坏，这是最后的兜底
      const d: Date = new Date();
      const day: string = d.getFullYear().toString() + '-' + (d.getMonth() + 1).toString() +
        '-' + d.getDate().toString();
      if (Store.lastSnapshotDay !== day) {
        Store.snapshotJson();
      }
    } catch (e) {
    }
  }

  /** 把全部账目写一份 JSON 快照（原子写），并记录当天已写过 */
  private static snapshotJson(): void {
    try {
      const b: Book | null = Store.bookById(Store.curId);
      if (b !== null) {
        b.data = Store.data;
      }
      if (Store.books.length === 0) {
        return;
      }
      const payload: BooksFile = {
        version: DATA_VERSION,
        currentId: Store.curId,
        books: Store.books
      };
      const text: string = JSON.stringify(payload);
      Store.writeText(BOOKS_FILE, text);
      const d: Date = new Date();
      const day: string = d.getFullYear().toString() + '-' + (d.getMonth() + 1).toString() +
        '-' + d.getDate().toString();
      Store.lastSnapshotDay = day;
      // 另外按天存一份，只留最近 7 天：主文件被改坏时还能回到前几天
      Store.writeSnap(Store.snapDayKey(d), text);
    } catch (e) {
    }
  }

  /** 快照文件名里的日期：2026-12-25 → 20261225 */
  private static snapDayKey(d: Date): string {
    const m: number = d.getMonth() + 1;
    const dd: number = d.getDate();
    const mm: string = m < 10 ? ('0' + m.toString()) : m.toString();
    const s: string = dd < 10 ? ('0' + dd.toString()) : dd.toString();
    return d.getFullYear().toString() + mm + s;
  }

  /** 写一份按天快照并清掉超量的旧快照；任何失败都不影响记账 */
  private static writeSnap(dayKey: string, text: string): void {
    try {
      const dir: string = Store.dir + '/' + SNAP_DIR;
      if (!fileIo.accessSync(dir)) {
        fileIo.mkdirSync(dir);
      }
      Store.writeText(SNAP_DIR + '/books-' + dayKey + '.json', text);
      const names: string[] = Store.snapNames();
      while (names.length > SNAP_KEEP) {
        const old: string = names.shift() as string;
        try {
          fileIo.unlinkSync(dir + '/' + old);
        } catch (e) {
        }
      }
    } catch (e) {
    }
  }

  /** 快照目录里的文件名，按日期升序 */
  private static snapNames(): string[] {
    const out: string[] = [];
    try {
      const dir: string = Store.dir + '/' + SNAP_DIR;
      if (!fileIo.accessSync(dir)) {
        return out;
      }
      const files: string[] = fileIo.listFileSync(dir);
      for (let i = 0; i < files.length; i++) {
        const n: string = files[i];
        if (n.startsWith('books-') && n.endsWith('.json')) {
          out.push(n);
        }
      }
      out.sort();
    } catch (e) {
    }
    return out;
  }

  /** 最近一份按天快照的完整路径；没有返回空串 */
  private static latestSnapshotPath(): string {
    const names: string[] = Store.snapNames();
    if (names.length === 0) {
      return '';
    }
    return Store.dir + '/' + SNAP_DIR + '/' + names[names.length - 1];
  }

  /** 把当前主文件复制成上一份备份，主文件损坏时可从这里恢复；每天最多轮转一次省 IO */
  private static rotateBackup(): void {
    try {
      const d: Date = new Date();
      const day: string = d.getFullYear().toString() + '-' + (d.getMonth() + 1).toString() +
        '-' + d.getDate().toString();
      if (Store.lastRotateDay === day) {
        return;
      }
      if (!fileIo.accessSync(Store.booksPath)) {
        return;
      }
      const prev: string = Store.readText(Store.booksPath);
      if (prev.length > 0) {
        Store.writeText(BOOKS_BAK, prev);
        Store.lastRotateDay = day;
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

  /** 某成员名下账目笔数（转账的收方也算用到他） */
  static memberEntryCount(id: string): number {
    let n: number = 0;
    for (let i = 0; i < Store.data.entries.length; i++) {
      const e: Entry = Store.data.entries[i];
      if (e.member === id || (e.kind === 'transfer' && e.toMember === id)) {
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

  /** 新增账号，自动写一条「新建」历史；备注与历史记录内容分开传 */
  static addAccount(account: string, password: string, note: string, logNote: string = '',
    cat: string = '', tags: string[] = []): Account | null {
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
      logs: [ { ts: now, action: '新建', note: logNote, sold: false } ],
      cat: cat.trim(),
      tags: tags.slice()
    };
    Store.data.accounts.push(a);
    Store.save();
    return a;
  }

  /** 修改账号信息（不改状态、不写历史）；账号空、重复或不存在返回 false */
  static updateAccount(id: number, account: string, password: string, note: string,
    cat?: string, tags?: string[]): boolean {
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
    // 不传就保留原值，避免别的入口改账号时把分类和标签清掉
    if (cat !== undefined) {
      a.cat = cat.trim();
    }
    if (tags !== undefined) {
      a.tags = tags.slice();
    }
    Store.save();
    return true;
  }

  /** 账号用过的分类，去重后按名称排序，用于筛选与录入提示 */
  static allAccountCats(): string[] {
    const out: string[] = [];
    for (let i = 0; i < Store.data.accounts.length; i++) {
      const c: string = accountCat(Store.data.accounts[i]);
      if (c.length > 0 && out.indexOf(c) < 0) {
        out.push(c);
      }
    }
    out.sort();
    return out;
  }

  /** 账号用过的标签，去重后按名称排序 */
  static allAccountTags(): string[] {
    const out: string[] = [];
    for (let i = 0; i < Store.data.accounts.length; i++) {
      const ts: string[] = accountTags(Store.data.accounts[i]);
      for (let j = 0; j < ts.length; j++) {
        if (out.indexOf(ts[j]) < 0) {
          out.push(ts[j]);
        }
      }
    }
    out.sort();
    return out;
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

  /**
   * 批量导入账号：合并进当前账目，不覆盖已有账号。
   * 账号名重复（含文件内部自身重复）直接跳过，只有本机没有的才追加。
   */
  static importAccounts(items: Account[]): ImportAccountsResult {
    let added: number = 0;
    let skipped: number = 0;
    const now: number = Date.now();
    for (let i = 0; i < items.length; i++) {
      const it: Account = items[i];
      const acc: string = it.account.trim();
      if (acc.length === 0 || Store.accountTaken(acc, -1)) {
        skipped++;
        continue;
      }
      const logs: AccountLog[] = [ { ts: now, action: '导入', note: '', sold: it.sold } ];
      Store.data.accounts.push({
        id: Store.data.nextId++,
        account: acc,
        password: it.password,
        note: it.note,
        sold: it.sold,
        createdAt: it.createdAt > 0 ? it.createdAt : now,
        logs: logs,
        cat: accountCat(it),
        tags: accountTags(it)
      });
      added++;
    }
    if (added > 0) {
      Store.save();
    }
    return { added: added, skipped: skipped };
  }

  static add(cents: number, cat: string, note: string, ts: number,
    member: Member, kind: EntryKind, toMember: Member = ''): Entry {
    // 出资/转账不挂分类，避免占住分类导致「还有 N 笔在用」却看不到记录
    const useCat: string = (kind === 'capital' || kind === 'transfer') ? '' : cat;
    const e: Entry = {
      id: Store.data.nextId,
      cents: cents,
      cat: useCat,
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
    // 编辑回写时同样清掉出资/转账的分类，防止旧浮层把分类又挂回来
    if (e.kind === 'capital' || e.kind === 'transfer') {
      e.cat = '';
    }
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

  // ---------- 回收站：删掉的流水先留 7 天，能撤回也能恢复 ----------

  /** 读回收站文件，顺手清掉超期的 */
  private static loadTrash(): void {
    Store.trashItems = [];
    try {
      if (!fileIo.accessSync(Store.trashPath)) {
        return;
      }
      const parsed: TrashFile = JSON.parse(Store.readText(Store.trashPath)) as TrashFile;
      if (parsed === null || parsed === undefined) {
        return;
      }
      const items: TrashItem[] = parsed.items;
      if (!Array.isArray(items)) {
        return;
      }
      const cut: number = Date.now() - TRASH_KEEP_DAYS * 86400000;
      for (let i = 0; i < items.length && Store.trashItems.length < TRASH_MAX; i++) {
        const t: TrashItem = items[i];
        if (t === null || t === undefined || t.entry === null || t.entry === undefined) {
          continue;
        }
        if (t.deletedAt >= cut) {
          Store.trashItems.push(t);
        }
      }
    } catch (e) {
      Store.trashItems = [];
    }
  }

  private static saveTrash(): void {
    try {
      Store.writeText(TRASH_FILE, JSON.stringify({ version: 1, items: Store.trashItems }));
    } catch (e) {
    }
  }

  /** 回收站列表（最近删的在前），界面只读 */
  static trashList(): TrashItem[] {
    return Store.trashItems.slice();
  }

  static trashCount(): number {
    return Store.trashItems.length;
  }

  /**
   * 删除一笔：先原样存进回收站再从账目里拿掉。
   * 结转记录（归档留下的基数）不给删，删了余额链就断了。
   */
  static removeToTrash(id: number): boolean {
    let hit: Entry | null = null;
    const left: Entry[] = [];
    for (let i = 0; i < Store.data.entries.length; i++) {
      const e: Entry = Store.data.entries[i];
      if (e.id === id) {
        hit = e;
      } else {
        left.push(e);
      }
    }
    if (hit === null || hit.kind === 'opening') {
      return false;
    }
    Store.data.entries = left;
    Store.trashItems.unshift({
      bookId: Store.curId,
      bookName: Store.currentBookName(),
      entry: hit,
      deletedAt: Date.now()
    });
    Store.purgeTrash();
    Store.saveTrash();
    Store.save();
    return true;
  }

  /** 清掉超期的，顺带把总量压到上限内 */
  static purgeTrash(): void {
    const cut: number = Date.now() - TRASH_KEEP_DAYS * 86400000;
    const out: TrashItem[] = [];
    for (let i = 0; i < Store.trashItems.length && out.length < TRASH_MAX; i++) {
      const t: TrashItem = Store.trashItems[i];
      if (t.deletedAt >= cut) {
        out.push(t);
      }
    }
    Store.trashItems = out;
  }

  /** 恢复刚删的那条（撤销用）：按流水号找最近删的一条 */
  static restoreTrash(entryId: number): boolean {
    for (let i = 0; i < Store.trashItems.length; i++) {
      if (Store.trashItems[i].entry.id === entryId) {
        return Store.restoreTrashAt(i);
      }
    }
    return false;
  }

  /** 按下标恢复：用新流水号落回原账目，避免和后来的记录撞号 */
  static restoreTrashAt(index: number): boolean {
    if (index < 0 || index >= Store.trashItems.length) {
      return false;
    }
    const t: TrashItem = Store.trashItems[index];
    const b: Book | null = Store.bookById(t.bookId);
    if (b === null) {
      return false;
    }
    const e: Entry = t.entry;
    e.id = b.data.nextId;
    b.data.nextId++;
    b.data.entries.push(e);
    Store.sortNewestFirst(b.data.entries);
    if (b.id === Store.curId) {
      Store.data.entries = b.data.entries;
    }
    Store.trashItems.splice(index, 1);
    Store.saveTrash();
    Store.save();
    return true;
  }

  /** 彻底删掉回收站里的一条 */
  static dropTrashAt(index: number): void {
    if (index < 0 || index >= Store.trashItems.length) {
      return;
    }
    Store.trashItems.splice(index, 1);
    Store.saveTrash();
  }

  static clearTrash(): void {
    Store.trashItems = [];
    Store.saveTrash();
  }

  /** 当前账目里用过的全部标签，按用得多的在前 */
  static allTags(): string[] {
    const count: Map<string, number> = new Map<string, number>();
    for (let i = 0; i < Store.data.entries.length; i++) {
      const e: Entry = Store.data.entries[i];
      const tags: string[] = entryTags(e);
      for (let j = 0; j < tags.length; j++) {
        const t: string = tags[j];
        const old: number = count.get(t) === undefined ? 0 : count.get(t) as number;
        count.set(t, old + 1);
      }
    }
    const out: string[] = [];
    count.forEach((v: number, k: string) => {
      out.push(k);
    });
    out.sort((a: string, b: string): number => {
      const va: number = count.get(a) === undefined ? 0 : count.get(a) as number;
      const vb: number = count.get(b) === undefined ? 0 : count.get(b) as number;
      if (vb !== va) {
        return vb - va;
      }
      return a.localeCompare(b);
    });
    return out;
  }

  /** 给一批流水打上同一个标签；已经有这个标签的跳过。返回实际改动的条数 */
  static tagEntries(ids: number[], tag: string): number {
    const name: string = tag.trim();
    if (name.length === 0 || ids.length === 0) {
      return 0;
    }
    const want: Set<number> = new Set<number>();
    for (let i = 0; i < ids.length; i++) {
      want.add(ids[i]);
    }
    let n: number = 0;
    for (let i = 0; i < Store.data.entries.length; i++) {
      const e: Entry = Store.data.entries[i];
      if (!want.has(e.id)) {
        continue;
      }
      const tags: string[] = entryTags(e);
      if (tags.indexOf(name) >= 0) {
        e.tags = tags;
        continue;
      }
      tags.push(name);
      e.tags = tags;
      n++;
    }
    if (n > 0) {
      Store.save();
    }
    return n;
  }

  /** 把一批流水上的某个标签去掉。返回实际改动的条数 */
  static untagEntries(ids: number[], tag: string): number {
    const name: string = tag.trim();
    if (name.length === 0 || ids.length === 0) {
      return 0;
    }
    const want: Set<number> = new Set<number>();
    for (let i = 0; i < ids.length; i++) {
      want.add(ids[i]);
    }
    let n: number = 0;
    for (let i = 0; i < Store.data.entries.length; i++) {
      const e: Entry = Store.data.entries[i];
      if (!want.has(e.id)) {
        continue;
      }
      const tags: string[] = entryTags(e);
      const at: number = tags.indexOf(name);
      if (at < 0) {
        continue;
      }
      tags.splice(at, 1);
      e.tags = tags;
      n++;
    }
    if (n > 0) {
      Store.save();
    }
    return n;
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
      const e: Entry = Store.data.entries[i];
      if (e.kind !== 'expense' && e.kind !== 'income') {
        continue;
      }
      if (e.cat === from) {
        e.cat = n;
      }
    }
    Store.save();
    return true;
  }

  /** 还有账目在用的分类不能删（出资/转账不挂分类，不参与计数） */
  static countOfCategory(name: string): number {
    let n: number = 0;
    for (let i = 0; i < Store.data.entries.length; i++) {
      const e: Entry = Store.data.entries[i];
      if (e.kind !== 'expense' && e.kind !== 'income') {
        continue;
      }
      if (e.cat === name) {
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

  /**
   * 强制删除分类：还引用它的账目统一改到 fallback（为空则取剩下的第一个分类）。
   * 返回被改写的账目条数；分类只剩一个或找不到可用的兜底分类时返回 -1。
   */
  static removeCategoryForce(name: string, fallback: string): number {
    if (Store.data.categories.length <= 1) {
      return -1;
    }
    let target: string = fallback.trim();
    if (target.length === 0 || target === name || Store.data.categories.indexOf(target) < 0) {
      target = '';
      for (let i = 0; i < Store.data.categories.length; i++) {
        if (Store.data.categories[i] !== name) {
          target = Store.data.categories[i];
          break;
        }
      }
    }
    if (target.length === 0) {
      return -1;
    }
    let moved: number = 0;
    for (let i = 0; i < Store.data.entries.length; i++) {
      const e: Entry = Store.data.entries[i];
      if (e.kind !== 'expense' && e.kind !== 'income') {
        continue;
      }
      if (e.cat === name) {
        e.cat = target;
        moved++;
      }
    }
    const left: string[] = [];
    for (let i = 0; i < Store.data.categories.length; i++) {
      if (Store.data.categories[i] !== name) {
        left.push(Store.data.categories[i]);
      }
    }
    Store.data.categories = left;
    Store.save();
    return moved;
  }

  /** 删除分类时优先挪到的分类名：「其他」优先，没有就取当前第一个不是它的 */
  static fallbackCategory(name: string): string {
    const cats: string[] = Store.data.categories;
    if (cats.indexOf('其他') >= 0 && name !== '其他') {
      return '其他';
    }
    for (let i = 0; i < cats.length; i++) {
      if (cats[i] !== name) {
        return cats[i];
      }
    }
    return '';
  }

  // ---- 多账目 ----

  /** 账目列表，附带笔数与是否当前 */
  static listBooks(): BookInfo[] {
    const out: BookInfo[] = [];
    for (let i = 0; i < Store.books.length; i++) {
      const b: Book = Store.books[i];
      out.push({
        id: b.id,
        name: b.name,
        entryCount: b.data.entries.length,
        accountCount: b.data.accounts.length,
        current: b.id === Store.curId
      });
    }
    return out;
  }

  static currentBookId(): string {
    return Store.curId;
  }

  /** 当前账目名；异常时返回空串 */
  static currentBookName(): string {
    const b: Book | null = Store.bookById(Store.curId);
    return b !== null ? b.name : '';
  }

  /** 切换账目；成功后 Store.data 指向新账目数据 */
  static switchBook(id: string): boolean {
    const b: Book | null = Store.bookById(id);
    if (b === null) {
      return false;
    }
    if (b.id === Store.curId) {
      return true;
    }
    Store.curId = b.id;
    Store.data = b.data;
    Store.save();
    return true;
  }

  /** 新建账目，返回新 id；空名或重名返回空串 */
  static addBook(name: string): string {
    const n: string = name.trim();
    if (n.length === 0 || Store.bookNameTaken(n, '')) {
      return '';
    }
    const b: Book = { id: Store.newBookId(), name: n, data: Store.fresh() };
    b.data.privacyAgreed = true;
    Store.books.push(b);
    Store.save();
    return b.id;
  }

  /** 账目改名；空名/重名/找不到返回 false */
  static renameBook(id: string, name: string): boolean {
    const n: string = name.trim();
    if (n.length === 0) {
      return false;
    }
    const b: Book | null = Store.bookById(id);
    if (b === null || Store.bookNameTaken(n, id)) {
      return false;
    }
    b.name = n;
    Store.save();
    return true;
  }

  /** 删除账目；只剩一本时不允许 */
  static removeBook(id: string): boolean {
    if (Store.books.length <= 1) {
      return false;
    }
    let idx: number = -1;
    for (let i = 0; i < Store.books.length; i++) {
      if (Store.books[i].id === id) {
        idx = i;
      }
    }
    if (idx < 0) {
      return false;
    }
    Store.books.splice(idx, 1);
    if (Store.curId === id) {
      Store.curId = Store.books[0].id;
      Store.syncCurrent();
    }
    Store.save();
    return true;
  }

  /**
   * 把若干个月之前的流水搬到一本新账目，当前账目只留最近的流水。
   * 账号全部留在当前账目（不随归档搬走）。
   * 为了让每个合伙人的余额和资金池余额在归档后仍然对得上，
   * 当前账目会补几条「期初结转」（kind = 'opening'）：每个合伙人一条，金额等于
   * 他在被搬走那部分里的余额；成员之外的历史差额用一条空成员的结转兜住。
   * @param months 保留最近几个月（3 / 6）
   */
  static archiveBefore(months: number): ArchiveResult {
    const fail: ArchiveResult = { ok: false, moved: 0, bookName: '' };
    if (months <= 0) {
      return fail;
    }
    const now: Date = new Date();
    let y: number = now.getFullYear();
    let mo: number = now.getMonth() - months;
    while (mo < 0) {
      mo += 12;
      y--;
    }
    const cut: number = new Date(y, mo, 1, 0, 0, 0, 0).getTime();
    const src: LedgerData = Store.data;
    const keep: Entry[] = [];
    const move: Entry[] = [];
    let realMoved: number = 0;
    let maxMovedId: number = 0;
    for (let i = 0; i < src.entries.length; i++) {
      const e: Entry = src.entries[i];
      if (e.kind === 'opening' || e.ts < cut) {
        move.push(e);
        if (e.kind !== 'opening') {
          realMoved++;
        }
        if (e.id > maxMovedId) {
          maxMovedId = e.id;
        }
      } else {
        keep.push(e);
      }
    }
    if (realMoved === 0) {
      return fail;
    }
    const mm: string = (mo + 1) < 10 ? '0' + (mo + 1).toString() : (mo + 1).toString();
    const tail: string = y.toString() + '-' + mm;
    const baseName: string = Store.currentBookName() + ' · ' + tail + '前归档';
    let name: string = baseName;
    let n: number = 2;
    while (Store.bookNameTaken(name, '')) {
      name = baseName + '(' + n.toString() + ')';
      n++;
    }

    // 归档账目：只放流水，不带账号
    const arch: LedgerData = Store.fresh();
    arch.categories = src.categories.slice();
    arch.members = src.members.slice();
    arch.accounts = [];
    arch.entries = move;
    arch.nextId = maxMovedId + 1;
    Store.sortNewestFirst(arch.entries);
    Store.books.push({ id: Store.newBookId(), name: name, data: arch });

    // 当前账目：清掉搬走的流水，补上结转，保证余额链不断
    let total: number = poolBalance(move);
    let allocated: number = 0;
    for (let i = 0; i < src.members.length; i++) {
      const bal: number = memberBalance(move, src.members[i].id);
      allocated += bal;
      if (bal !== 0) {
        keep.push(Store.openingEntry(src, bal, src.members[i].id, cut));
      }
    }
    const diff: number = total - allocated;
    if (diff !== 0) {
      keep.push(Store.openingEntry(src, diff, '', cut));
    }
    src.entries = keep;
    Store.sortNewestFirst(src.entries);
    Store.save();
    return { ok: true, moved: realMoved, bookName: name };
  }

  private static openingEntry(src: LedgerData, cents: number, member: string, cut: number): Entry {
    const e: Entry = {
      id: src.nextId,
      cents: cents,
      cat: '',
      note: '归档前结转',
      ts: cut - 1,
      member: member,
      kind: 'opening',
      toMember: ''
    };
    src.nextId++;
    return e;
  }

  private static bookNameTaken(name: string, exceptId: string): boolean {
    for (let i = 0; i < Store.books.length; i++) {
      if (Store.books[i].id !== exceptId && Store.books[i].name === name) {
        return true;
      }
    }
    return false;
  }

  /** 相对当前月份的时间戳：offset 0=本月，-1=上月 */
  private static at(monthOffset: number, day: number, h: number, mi: number): number {
    const now: Date = new Date();
    return new Date(now.getFullYear(), now.getMonth() + monthOffset, day, h, mi, 0, 0).getTime();
  }

  /**
   * 生成一套中性的日常演示账目。时间按当前月份动态生成，
   * 保证期初、本月收支口径始终成立。
   */
  private static buildSampleData(privacyAgreed: boolean): LedgerData {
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
    data.privacyAgreed = privacyAgreed;
    Store.sortNewestFirst(data.entries);
    return data;
  }

  /** 把当前账目重置为示例内容（仅截图脚本用，界面不提供入口） */
  static fillSampleData(): void {
    Store.data = Store.buildSampleData(Store.data.privacyAgreed === true);
    Store.save();
  }

  /**
   * 清空全部内容：所有账目、合伙人、分类、流水和账号文件夹一并抹掉，
   * 只保留一本空账目。用于换机、送修前把本机上的敏感数据删干净。
   * 单据（客户名、电话）也一起清掉。
   * 注意：save() 会先把旧主文件轮转成 .bak，所以写完必须再删掉备份，
   * 否则被删的数据还留在 books.bak.json 里。
   */
  static clearAll(): void {
    const blank: Book = {
      id: Store.newBookId(),
      name: DEFAULT_BOOK_NAME,
      data: Store.fresh()
    };
    blank.data.privacyAgreed = true;
    Store.books = [blank];
    Store.curId = blank.id;
    Store.syncCurrent();
    Store.save();
    if (Db.isReady()) {
      BillDb.clearAll();
    }
    Store.wipeResidue();
  }

  /** 备份文件里的单据段整段恢复；格式不对就原样保留本机数据 */
  private static restoreBills(raw: Object | undefined): void {
    if (raw === undefined || raw === null || !Db.isReady()) {
      return;
    }
    try {
      const arc: BillArchive = raw as BillArchive;
      if (Array.isArray(arc.bills)) {
        BillDb.restore(arc);
      }
    } catch (err) {
      // 单据段损坏不影响账目恢复
    }
  }

  /**
   * 删掉沙箱里其它还带旧数据的文件：轮转备份、旧版迁移文件、历史导出。
   * 只保留刚写好的空账目主文件。
   */
  private static wipeResidue(): void {
    try {
      const names: string[] = fileIo.listFileSync(Store.dir);
      for (let i = 0; i < names.length; i++) {
        const n: string = names[i];
        if (n === BOOKS_FILE) {
          continue;
        }
        const isOld: boolean = n === BOOKS_BAK || n.indexOf('ledger') === 0 || n.indexOf('阿三记账本') === 0;
        if (!isOld) {
          continue;
        }
        try {
          fileIo.unlinkSync(Store.dir + '/' + n);
        } catch (e) {
          // 单个文件删不掉不影响其余
        }
      }
    } catch (e) {
      // 枚举失败时至少主文件已经是空账目
    }
  }

  /** 全部账目（含账号、成员、分类）的 JSON 文本，用于备份到手机 */
  static backupJsonText(): string {
    const payload: BooksFile = {
      version: DATA_VERSION,
      currentId: Store.curId,
      books: Store.books
    };
    // 单据不在账目里，单独挂在备份文件的 bills 段；老备份没有这一段也能读
    const text: string = JSON.stringify(payload);
    if (!Db.isReady()) {
      return text;
    }
    try {
      const billsJson: string = JSON.stringify(BillDb.snapshot());
      return text.substring(0, text.length - 1) + ',"bills":' + billsJson + '}';
    } catch (err) {
      return text;
    }
  }

  /**
   * 从备份文本整体恢复。兼容两种形态：
   * 1) 多账本备份 { version, currentId, books: [...] }
   * 2) 旧版单账本 { entries, accounts, ... }  —— 当成一本「我的账目」
   * 成功返回 true；文本损坏或格式不对返回 false。
   */
  static restoreFromText(text: string): boolean {
    try {
      const raw: string = text.trim();
      if (raw.length === 0) {
        return false;
      }
      const obj: Object = JSON.parse(raw) as Object;
      if (obj === null || obj === undefined) {
        return false;
      }
      const maybe: BooksFile = obj as BooksFile;
      if (Array.isArray(maybe.books)) {
        const out: Book[] | null = Store.cleanBooks(maybe);
        if (out === null) {
          return false;
        }
        Store.books = out;
        let cur: string = out[0].id;
        if (typeof maybe.currentId === 'string') {
          for (let i = 0; i < out.length; i++) {
            if (out[i].id === maybe.currentId) {
              cur = maybe.currentId;
            }
          }
        }
        Store.curId = cur;
        Store.syncCurrent();
        Store.save();
        // 单据段：备份里有就整段换成备份的，没有就保留本机现有单据
        Store.restoreBills(maybe.bills);
        return true;
      }
      // 旧版单账本备份
      const legacy: LedgerData = Store.sanitize(obj as LedgerData);
      const b: Book = { id: Store.newBookId(), name: DEFAULT_BOOK_NAME, data: legacy };
      b.data.privacyAgreed = true;
      Store.books = [b];
      Store.curId = b.id;
      Store.syncCurrent();
      Store.save();
      return true;
    } catch (e) {
      return false;
    }
  }

  /**
   * 原子写：先写 xxx.tmp，fsync 之后再改名覆盖目标文件。
   * 这样进程被杀或断电时，要么是旧的完整文件，要么是新的完整文件，
   * 不会出现「已被截断成空文件」或「写了一半的 JSON」。
   */
  private static writeText(name: string, text: string): void {
    const dst: string = Store.dir + '/' + name;
    const tmp: string = dst + '.tmp';
    const f = fileIo.openSync(tmp,
      fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
    try {
      const bytes: Uint8Array = util.TextEncoder.create('utf-8').encodeInto(text);
      fileIo.writeSync(f.fd, bytes.buffer);
      fileIo.fsyncSync(f.fd);
    } finally {
      fileIo.closeSync(f);
    }
    try {
      fileIo.renameSync(tmp, dst);
    } catch (e) {
      // 个别文件系统上 rename 不覆盖已存在文件，退回先删再改名
      try {
        fileIo.unlinkSync(dst);
      } catch (e2) {
      }
      fileIo.renameSync(tmp, dst);
    }
  }
}
