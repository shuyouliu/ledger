import { relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Account, AccountLog, Book, Entry, entryTags, EntryKind, LedgerData, MemberInfo, accountCat, accountTags } from './Types';

/** 数据库文件名，落在应用沙箱的 databases 目录 */
const DB_NAME: string = 'ledger.db';

/** 从库里读回来的整份数据 */
export interface DbSnapshot {
  books: Book[];
  currentId: string;
}

/** 一条流水的标签，缺省空数组 */
function tagsOf(e: Entry): string[] {
  return entryTags(e);
}

/** 标签落库的文本形式 */
function tagsJson(e: Entry): string {
  return JSON.stringify(tagsOf(e));
}

/** 一条流水的内容签名，用来判断某条是否需要 update */
function sigOf(e: Entry): string {
  const to: string = e.toMember === undefined ? '' : e.toMember;
  return e.cents + '|' + e.cat + '|' + e.note + '|' + e.ts + '|' + e.member + '|' + e.kind + '|' + to +
    '|' + tagsJson(e);
}

/**
 * 本地数据库（系统 relationalStore，底层 SQLite）。
 *
 * 只承担持久化：读用 querySqlSync、写用 executeSync，全部同步，
 * 所以 Store 那边的同步调用语义一点不用改。
 * 唯一异步的是「开库」——getRdbStore 只有 Promise 版（同步版要 API 24）。
 *
 * 流水按「增量」落库：save 时与上次落库的签名比对，只 insert / update / delete 变动的行，
 * 不再整份重写；账号数量少，整本替换。
 */
export class Db {
  private static store: relationalStore.RdbStore | null = null;
  /** 开库失败（老设备、空间不足等）时不再重试，Store 会一直走 JSON 老路径 */
  private static failed: boolean = false;
  /** bookId -> (entryId -> 签名)，上次落库时的样子，做增量用 */
  private static sigs: Map<string, Map<number, string>> = new Map<string, Map<number, string>>();

  static isReady(): boolean {
    return Db.store !== null;
  }

  /** 给开单模块用：直接拿底层库句柄，空表示库还没就绪 */
  static raw(): relationalStore.RdbStore | null {
    return Db.store;
  }

  static hasFailed(): boolean {
    return Db.failed;
  }

  /**
   * 换库前先断开连接：库里存着恢复用的整份数据文件，
   * 不关连接直接覆盖文件会被占用，而且进程内的旧句柄会继续读旧页。
   * 调用方随后应重启应用，让数据层重新开库读新文件。
   */
  static closeForRestore(): void {
    const st: relationalStore.RdbStore | null = Db.store;
    Db.store = null;
    Db.failed = false;
    Db.sigs.clear();
    if (st !== null) {
      try {
        st.close();
      } catch (e) {
        // 已经关掉或未就绪，忽略
      }
    }
  }

  /** 开库并建表；调用方不 await，就绪后通过回调通知 Store */
  static async open(ctx: common.Context): Promise<boolean> {
    if (Db.store !== null) {
      return true;
    }
    if (Db.failed) {
      return false;
    }
    try {
      const cfg: relationalStore.StoreConfig = {
        name: DB_NAME,
        securityLevel: relationalStore.SecurityLevel.S1
      };
      const st: relationalStore.RdbStore = await relationalStore.getRdbStore(ctx, cfg);
      Db.store = st;
      Db.createSchema(st);
      hilog.info(0x0000, 'LedgerDb', 'open ok, version=%{public}d', st.version);
      return true;
    } catch (err) {
      Db.store = null;
      Db.failed = true;
      hilog.error(0x0000, 'LedgerDb', 'open failed, stay on json');
      return false;
    }
  }

  private static createSchema(st: relationalStore.RdbStore): void {
    // 账目元信息；成员、分类数量少，整段 JSON 存一列，读写都简单
    st.executeSync('CREATE TABLE IF NOT EXISTS meta (k TEXT PRIMARY KEY, v TEXT NOT NULL)');
    st.executeSync('CREATE TABLE IF NOT EXISTS books (' +
      'id TEXT PRIMARY KEY, name TEXT NOT NULL, ord INTEGER NOT NULL DEFAULT 0, ' +
      'cats TEXT NOT NULL DEFAULT \'[]\', members TEXT NOT NULL DEFAULT \'[]\', ' +
      'next_id INTEGER NOT NULL DEFAULT 1, privacy INTEGER NOT NULL DEFAULT 0, ' +
      'ver INTEGER NOT NULL DEFAULT 1)');
    // 流水：主键是 (账目, 流水号)，不同账目的流水号可以重复
    st.executeSync('CREATE TABLE IF NOT EXISTS entries (' +
      'book_id TEXT NOT NULL, id INTEGER NOT NULL, cents INTEGER NOT NULL DEFAULT 0, ' +
      'cat TEXT NOT NULL DEFAULT \'\', note TEXT NOT NULL DEFAULT \'\', ts INTEGER NOT NULL DEFAULT 0, ' +
      'member TEXT NOT NULL DEFAULT \'\', kind TEXT NOT NULL DEFAULT \'expense\', ' +
      'to_member TEXT NOT NULL DEFAULT \'\', tags TEXT NOT NULL DEFAULT \'[]\', PRIMARY KEY (book_id, id))');
    st.executeSync('CREATE INDEX IF NOT EXISTS idx_entries_book_ts ON entries (book_id, ts)');
    Db.migrateEntries(st);
    // 账号：数量少，日志整段 JSON 存一列
    st.executeSync('CREATE TABLE IF NOT EXISTS accounts (' +
      'book_id TEXT NOT NULL, id INTEGER NOT NULL, account TEXT NOT NULL DEFAULT \'\', ' +
      'password TEXT NOT NULL DEFAULT \'\', note TEXT NOT NULL DEFAULT \'\', ' +
      'sold INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL DEFAULT 0, ' +
      'logs TEXT NOT NULL DEFAULT \'[]\', cat TEXT NOT NULL DEFAULT \'\', ' +
      'tags TEXT NOT NULL DEFAULT \'[]\', PRIMARY KEY (book_id, id))');
    Db.migrateAccounts(st);
    // 开单：单据与明细不挂在某本账目下，全局一份（同一商户的报价单/销售单）
    st.executeSync('CREATE TABLE IF NOT EXISTS bills (' +
      'id INTEGER PRIMARY KEY AUTOINCREMENT, no TEXT NOT NULL DEFAULT \'\', ' +
      'title TEXT NOT NULL DEFAULT \'销售单\', date INTEGER NOT NULL DEFAULT 0, ' +
      'shop_name TEXT NOT NULL DEFAULT \'\', shop_phone TEXT NOT NULL DEFAULT \'\', ' +
      'shop_addr TEXT NOT NULL DEFAULT \'\', manager TEXT NOT NULL DEFAULT \'\', ' +
      'manager_tel TEXT NOT NULL DEFAULT \'\', salesman TEXT NOT NULL DEFAULT \'\', ' +
      'buyer TEXT NOT NULL DEFAULT \'\', buyer_phone TEXT NOT NULL DEFAULT \'\', ' +
      'buyer_addr TEXT NOT NULL DEFAULT \'\', receiver TEXT NOT NULL DEFAULT \'\', ' +
      'total INTEGER NOT NULL DEFAULT 0, deposit INTEGER NOT NULL DEFAULT 0, ' +
      'received INTEGER NOT NULL DEFAULT 0, prev_debt INTEGER NOT NULL DEFAULT 0, ' +
      'pay_state TEXT NOT NULL DEFAULT \'货款已付清\', remark TEXT NOT NULL DEFAULT \'\', ' +
      'hdr_note TEXT NOT NULL DEFAULT \'\', bank_card TEXT NOT NULL DEFAULT \'\', ' +
      'account_name TEXT NOT NULL DEFAULT \'\', ' +
      'created INTEGER NOT NULL DEFAULT 0, updated INTEGER NOT NULL DEFAULT 0)');
    st.executeSync('CREATE TABLE IF NOT EXISTS bill_items (' +
      'bill_id INTEGER NOT NULL, seq INTEGER NOT NULL DEFAULT 1, ' +
      'code TEXT NOT NULL DEFAULT \'\', name TEXT NOT NULL DEFAULT \'\', ' +
      'spec TEXT NOT NULL DEFAULT \'\', unit TEXT NOT NULL DEFAULT \'\', ' +
      'qty REAL NOT NULL DEFAULT 0, price INTEGER NOT NULL DEFAULT 0, ' +
      'amount INTEGER NOT NULL DEFAULT 0, note TEXT NOT NULL DEFAULT \'\', ' +
      'PRIMARY KEY (bill_id, seq))');
    // 客户档案与商品档案：开单时按名字提示，选中即带出上次的内容
    st.executeSync('CREATE TABLE IF NOT EXISTS customers (' +
      'name TEXT PRIMARY KEY, phone TEXT NOT NULL DEFAULT \'\', addr TEXT NOT NULL DEFAULT \'\', ' +
      'used INTEGER NOT NULL DEFAULT 0, last INTEGER NOT NULL DEFAULT 0)');
    st.executeSync('CREATE TABLE IF NOT EXISTS products (' +
      'name TEXT NOT NULL, spec TEXT NOT NULL DEFAULT \'\', code TEXT NOT NULL DEFAULT \'\', ' +
      'unit TEXT NOT NULL DEFAULT \'\', price INTEGER NOT NULL DEFAULT 0, ' +
      'note TEXT NOT NULL DEFAULT \'\', used INTEGER NOT NULL DEFAULT 0, last INTEGER NOT NULL DEFAULT 0, ' +
      'PRIMARY KEY (name, spec))');
    st.executeSync('CREATE INDEX IF NOT EXISTS idx_bills_date ON bills (date)');
    Db.migrateBills(st);
    // 预收款：一张「预收单」下挂若干期，每期单独到账
    st.executeSync('CREATE TABLE IF NOT EXISTS presales (' +
      'id INTEGER PRIMARY KEY AUTOINCREMENT, customer TEXT NOT NULL DEFAULT \'\', ' +
      'note TEXT NOT NULL DEFAULT \'\', member TEXT NOT NULL DEFAULT \'\', ' +
      'created INTEGER NOT NULL DEFAULT 0, updated INTEGER NOT NULL DEFAULT 0)');
    // 每期：state 为 pending 待收 / partial 部分收 / received 已收 / void 作废；
    // paid 是已收金额（部分收款时小于应收），entry_list 存这期所有收入流水 id，撤销时逐条删回去
    st.executeSync('CREATE TABLE IF NOT EXISTS presale_items (' +
      'presale_id INTEGER NOT NULL, seq INTEGER NOT NULL DEFAULT 1, ' +
      'due INTEGER NOT NULL DEFAULT 0, cents INTEGER NOT NULL DEFAULT 0, ' +
      'state TEXT NOT NULL DEFAULT \'pending\', entry_id INTEGER NOT NULL DEFAULT 0, ' +
      'paid INTEGER NOT NULL DEFAULT 0, entry_list TEXT NOT NULL DEFAULT \'[]\', ' +
      'PRIMARY KEY (presale_id, seq))');
    Db.migratePresaleItems(st);
  }

  /** 老库的 presale_items 补「已收金额」「流水列表」两列；1.0.9 之前建的表没有 */
  private static migratePresaleItems(st: relationalStore.RdbStore): void {
    try {
      st.executeSync('ALTER TABLE presale_items ADD COLUMN paid INTEGER NOT NULL DEFAULT 0');
    } catch (err) {
      // 列已存在，忽略
    }
    try {
      st.executeSync('ALTER TABLE presale_items ADD COLUMN entry_list TEXT NOT NULL DEFAULT \'[]\'');
    } catch (err) {
      // 列已存在，忽略
    }
    // 老数据里已收的期没填 paid，按应收补齐，避免汇总时算成 0
    try {
      st.executeSync('UPDATE presale_items SET paid = cents WHERE state = \'received\' AND paid = 0');
    } catch (err) {
      // 补不动就算了，不影响新数据
    }
  }

  /** 老库补列：CREATE TABLE IF NOT EXISTS 不会给已有表加字段，这里逐列补一次，已存在就跳过 */
  private static migrateBills(st: relationalStore.RdbStore): void {
    const cols: string[] = [
      'hdr_note',
      'bank_card',
      'account_name'
    ];
    for (let i = 0; i < cols.length; i++) {
      try {
        st.executeSync('ALTER TABLE bills ADD COLUMN ' + cols[i] + ' TEXT NOT NULL DEFAULT \'\'');
      } catch (err) {
        // 列已存在，忽略
      }
    }
  }

  /** 老库的 entries 补 tags 列；1.0.8 之前建的表没有这一列 */
  private static migrateEntries(st: relationalStore.RdbStore): void {
    try {
      st.executeSync('ALTER TABLE entries ADD COLUMN tags TEXT NOT NULL DEFAULT \'[]\'');
    } catch (err) {
      // 列已存在，忽略
    }
  }

  /** 老库的 accounts 补分类、标签列；升级用户的账号数据不受影响，只是新列为空 */
  private static migrateAccounts(st: relationalStore.RdbStore): void {
    try {
      st.executeSync('ALTER TABLE accounts ADD COLUMN cat TEXT NOT NULL DEFAULT \'\'');
    } catch (err) {
      // 列已存在，忽略
    }
    try {
      st.executeSync('ALTER TABLE accounts ADD COLUMN tags TEXT NOT NULL DEFAULT \'[]\'');
    } catch (err) {
      // 列已存在，忽略
    }
  }

  // ---------- 元信息 ----------

  static getMeta(k: string): string {
    const st = Db.store;
    if (st === null) {
      return '';
    }
    let v: string = '';
    try {
      const rs: relationalStore.ResultSet = st.querySqlSync('SELECT v FROM meta WHERE k = ?', [k]);
      if (rs.goToNextRow()) {
        v = rs.getString(rs.getColumnIndex('v'));
      }
      rs.close();
    } catch (err) {
      return '';
    }
    return v;
  }

  static setMeta(k: string, v: string): void {
    const st = Db.store;
    if (st === null) {
      return;
    }
    try {
      st.executeSync('INSERT OR REPLACE INTO meta (k, v) VALUES (?, ?)', [k, v]);
    } catch (err) {
    }
  }

  // ---------- 写入 ----------

  private static insertEntry(st: relationalStore.RdbStore, bookId: string, e: Entry): void {
    const to: string = e.toMember === undefined ? '' : e.toMember;
    st.executeSync('INSERT OR REPLACE INTO entries ' +
      '(book_id, id, cents, cat, note, ts, member, kind, to_member, tags) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [bookId, e.id, e.cents, e.cat, e.note, e.ts, e.member, e.kind, to, tagsJson(e)]);
  }

  private static deleteEntry(st: relationalStore.RdbStore, bookId: string, id: number): void {
    st.executeSync('DELETE FROM entries WHERE book_id = ? AND id = ?', [bookId, id]);
  }

  private static writeBookRow(st: relationalStore.RdbStore, b: Book, ord: number): void {
    const privacy: number = b.data.privacyAgreed === true ? 1 : 0;
    st.executeSync('INSERT OR REPLACE INTO books ' +
      '(id, name, ord, cats, members, next_id, privacy, ver) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
      [b.id, b.name, ord, JSON.stringify(b.data.categories), JSON.stringify(b.data.members),
        b.data.nextId, privacy, b.data.version]);
  }

  private static writeAccounts(st: relationalStore.RdbStore, bookId: string, list: Account[]): void {
    st.executeSync('DELETE FROM accounts WHERE book_id = ?', [bookId]);
    for (let i = 0; i < list.length; i++) {
      const a: Account = list[i];
      st.executeSync('INSERT OR REPLACE INTO accounts ' +
        '(book_id, id, account, password, note, sold, created_at, logs, cat, tags) ' +
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [bookId, a.id, a.account, a.password, a.note, a.sold ? 1 : 0, a.createdAt,
          JSON.stringify(a.logs), accountCat(a), JSON.stringify(accountTags(a))]);
    }
  }

  /** 流水增量：只动与上次落库相比新增 / 改动 / 删掉的那几行 */
  private static syncEntries(st: relationalStore.RdbStore, bookId: string, entries: Entry[]): void {
    const prev: Map<number, string> = Db.sigs.get(bookId) ?? new Map<number, string>();
    const cur: Map<number, string> = new Map<number, string>();
    const ins: Entry[] = [];
    const upd: Entry[] = [];
    for (let i = 0; i < entries.length; i++) {
      const e: Entry = entries[i];
      const sg: string = sigOf(e);
      cur.set(e.id, sg);
      const old: string | undefined = prev.get(e.id);
      if (old === undefined) {
        ins.push(e);
      } else if (old !== sg) {
        upd.push(e);
      }
    }
    const del: number[] = [];
    prev.forEach((v: string, k: number) => {
      if (!cur.has(k)) {
        del.push(k);
      }
    });
    for (let i = 0; i < del.length; i++) {
      Db.deleteEntry(st, bookId, del[i]);
    }
    for (let i = 0; i < ins.length; i++) {
      Db.insertEntry(st, bookId, ins[i]);
    }
    for (let i = 0; i < upd.length; i++) {
      Db.insertEntry(st, bookId, upd[i]);
    }
    Db.sigs.set(bookId, cur);
  }

  /**
   * 把内存里的全部账目同步到库。
   * 整段在一个事务里：要么全部生效，要么全回滚，不会留下写了一半的库。
   */
  static syncAll(books: Book[], curId: string): void {
    const st = Db.store;
    if (st === null) {
      return;
    }
    try {
      st.beginTransaction();
      try {
        const alive: Set<string> = new Set<string>();
        for (let i = 0; i < books.length; i++) {
          const b: Book = books[i];
          alive.add(b.id);
          Db.writeBookRow(st, b, i);
          Db.syncEntries(st, b.id, b.data.entries);
          Db.writeAccounts(st, b.id, b.data.accounts);
        }
        // 内存里已经没有的账目，库里的残留一并删掉
        const rs: relationalStore.ResultSet = st.querySqlSync('SELECT id FROM books');
        const gone: string[] = [];
        while (rs.goToNextRow()) {
          const id: string = rs.getString(rs.getColumnIndex('id'));
          if (!alive.has(id)) {
            gone.push(id);
          }
        }
        rs.close();
        for (let i = 0; i < gone.length; i++) {
          st.executeSync('DELETE FROM entries WHERE book_id = ?', [gone[i]]);
          st.executeSync('DELETE FROM accounts WHERE book_id = ?', [gone[i]]);
          st.executeSync('DELETE FROM books WHERE id = ?', [gone[i]]);
          Db.sigs.delete(gone[i]);
        }
        st.executeSync('INSERT OR REPLACE INTO meta (k, v) VALUES (?, ?)', ['currentId', curId]);
        st.commit();
      } catch (err) {
        // 任何一步失败都整体回滚，库里仍是上一个完整状态
        st.rollBack();
      }
    } catch (err) {
    }
  }

  /** 清空重建：把 BooksFile 的内容整体灌进库（迁移、导入恢复用） */
  static replaceAll(books: Book[], curId: string): boolean {
    const st = Db.store;
    if (st === null) {
      return false;
    }
    try {
      st.beginTransaction();
      try {
        st.executeSync('DELETE FROM entries');
        st.executeSync('DELETE FROM accounts');
        st.executeSync('DELETE FROM books');
        Db.sigs.clear();
        for (let i = 0; i < books.length; i++) {
          const b: Book = books[i];
          Db.writeBookRow(st, b, i);
          for (let j = 0; j < b.data.entries.length; j++) {
            Db.insertEntry(st, b.id, b.data.entries[j]);
          }
          Db.writeAccounts(st, b.id, b.data.accounts);
          const m: Map<number, string> = new Map<number, string>();
          for (let j = 0; j < b.data.entries.length; j++) {
            m.set(b.data.entries[j].id, sigOf(b.data.entries[j]));
          }
          Db.sigs.set(b.id, m);
        }
        st.executeSync('INSERT OR REPLACE INTO meta (k, v) VALUES (?, ?)', ['currentId', curId]);
        st.commit();
        return true;
      } catch (err) {
        st.rollBack();
        return false;
      }
    } catch (err) {
      return false;
    }
  }

  // ---------- 读取 ----------

  private static readEntries(st: relationalStore.RdbStore, bookId: string): Entry[] {
    const list: Entry[] = [];
    const rs: relationalStore.ResultSet = st.querySqlSync('SELECT id, cents, cat, note, ts, member, kind, to_member, tags ' +
      'FROM entries WHERE book_id = ? ORDER BY ts DESC, id DESC', [bookId]);
    const iId: number = rs.getColumnIndex('id');
    const iCents: number = rs.getColumnIndex('cents');
    const iCat: number = rs.getColumnIndex('cat');
    const iNote: number = rs.getColumnIndex('note');
    const iTs: number = rs.getColumnIndex('ts');
    const iMember: number = rs.getColumnIndex('member');
    const iKind: number = rs.getColumnIndex('kind');
    const iTo: number = rs.getColumnIndex('to_member');
    const iTags: number = rs.getColumnIndex('tags');
    while (rs.goToNextRow()) {
      let tags: string[] = [];
      try {
        const tagsText: string = iTags >= 0 ? rs.getString(iTags) : '[]';
        tags = JSON.parse(tagsText.length > 0 ? tagsText : '[]') as string[];
      } catch (err) {
        tags = [];
      }
      const e: Entry = {
        id: rs.getLong(iId),
        cents: rs.getLong(iCents),
        cat: rs.getString(iCat),
        note: rs.getString(iNote),
        ts: rs.getLong(iTs),
        member: rs.getString(iMember),
        kind: rs.getString(iKind) as EntryKind,
        toMember: rs.getString(iTo),
        tags: tags
      };
      list.push(e);
    }
    rs.close();
    return list;
  }

  private static readAccounts(st: relationalStore.RdbStore, bookId: string): Account[] {
    const list: Account[] = [];
    const rs: relationalStore.ResultSet =
      st.querySqlSync('SELECT id, account, password, note, sold, created_at, logs, cat, tags ' +
        'FROM accounts WHERE book_id = ? ORDER BY id ASC', [bookId]);
    const iId: number = rs.getColumnIndex('id');
    const iAcc: number = rs.getColumnIndex('account');
    const iPwd: number = rs.getColumnIndex('password');
    const iNote: number = rs.getColumnIndex('note');
    const iSold: number = rs.getColumnIndex('sold');
    const iCreat: number = rs.getColumnIndex('created_at');
    const iLogs: number = rs.getColumnIndex('logs');
    const iCat: number = rs.getColumnIndex('cat');
    const iTags: number = rs.getColumnIndex('tags');
    while (rs.goToNextRow()) {
      const logsText: string = rs.getString(iLogs);
      let logs: AccountLog[] = [];
      try {
        logs = JSON.parse(logsText.length > 0 ? logsText : '[]') as AccountLog[];
      } catch (err) {
        logs = [];
      }
      let tags: string[] = [];
      try {
        const tagsText: string = rs.getString(iTags);
        const arr: string[] = JSON.parse(tagsText.length > 0 ? tagsText : '[]') as string[];
        for (let t = 0; t < arr.length; t++) {
          const one: string = arr[t];
          if (typeof one === 'string' && one.length > 0) {
            tags.push(one);
          }
        }
      } catch (err) {
        tags = [];
      }
      const a: Account = {
        id: rs.getLong(iId),
        account: rs.getString(iAcc),
        password: rs.getString(iPwd),
        note: rs.getString(iNote),
        sold: rs.getLong(iSold) === 1,
        createdAt: rs.getLong(iCreat),
        logs: logs,
        cat: rs.getString(iCat),
        tags: tags
      };
      list.push(a);
    }
    rs.close();
    return list;
  }

  /** 从库里读回全部账目；库为空或读取失败返回 null */
  static loadAll(): DbSnapshot | null {
    const st = Db.store;
    if (st === null) {
      return null;
    }
    try {
      const books: Book[] = [];
      const rs: relationalStore.ResultSet = st.querySqlSync('SELECT id, name, cats, members, next_id, privacy, ver ' +
        'FROM books ORDER BY ord ASC');
      const iId: number = rs.getColumnIndex('id');
      const iName: number = rs.getColumnIndex('name');
      const iCats: number = rs.getColumnIndex('cats');
      const iMembers: number = rs.getColumnIndex('members');
      const iNext: number = rs.getColumnIndex('next_id');
      const iPrivacy: number = rs.getColumnIndex('privacy');
      const iVer: number = rs.getColumnIndex('ver');
      while (rs.goToNextRow()) {
        const id: string = rs.getString(iId);
        const catsText: string = rs.getString(iCats);
        const membersText: string = rs.getString(iMembers);
        let cats: string[] = [];
        let members: MemberInfo[] = [];
        try {
          cats = JSON.parse(catsText.length > 0 ? catsText : '[]') as string[];
        } catch (err) {
          cats = [];
        }
        try {
          members = JSON.parse(membersText.length > 0 ? membersText : '[]') as MemberInfo[];
        } catch (err) {
          members = [];
        }
        const data: LedgerData = {
          version: rs.getLong(iVer),
          categories: cats,
          members: members,
          entries: [],
          accounts: [],
          nextId: rs.getLong(iNext),
          privacyAgreed: rs.getLong(iPrivacy) === 1
        };
        books.push({ id: id, name: rs.getString(iName), data: data });
      }
      rs.close();
      if (books.length === 0) {
        return null;
      }
      for (let i = 0; i < books.length; i++) {
        const b: Book = books[i];
        b.data.entries = Db.readEntries(st, b.id);
        b.data.accounts = Db.readAccounts(st, b.id);
        const m: Map<number, string> = new Map<number, string>();
        for (let j = 0; j < b.data.entries.length; j++) {
          m.set(b.data.entries[j].id, sigOf(b.data.entries[j]));
        }
        Db.sigs.set(b.id, m);
      }
      let cur: string = Db.getMeta('currentId');
      let hit: boolean = false;
      for (let i = 0; i < books.length; i++) {
        if (books[i].id === cur) {
          hit = true;
        }
      }
      if (!hit) {
        cur = books[0].id;
      }
      return { books: books, currentId: cur };
    } catch (err) {
      return null;
    }
  }
}
