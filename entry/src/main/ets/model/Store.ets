import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { Entry, LedgerData } from './Types';

/** 首次启动时预置的分类，之后在「分类」面板里自己增删改 */
const DEFAULT_CATS: string[] = ['餐饮', '交通', '购物', '居住', '医疗', '娱乐', '工资', '奖金', '其他'];

const FILE_NAME: string = 'ledger.json';
const DATA_VERSION: number = 1;

/**
 * 全部数据就是一个 JSON 文件，放在应用沙箱 filesDir 下。
 * 数据量是个人记账级别（几千条封顶），整份读写足够快，
 * 也方便把文件拷出来备份 / 换机带走。
 */
export class Store {
  private static data: LedgerData = {
    version: DATA_VERSION,
    categories: [],
    entries: [],
    nextId: 1
  };
  private static filePath: string = '';
  private static ready: boolean = false;

  static init(ctx: common.Context): void {
    if (Store.ready) {
      return;
    }
    Store.filePath = ctx.filesDir + '/' + FILE_NAME;
    Store.load();
    Store.ready = true;
  }

  private static fresh(): LedgerData {
    return {
      version: DATA_VERSION,
      categories: DEFAULT_CATS.slice(),
      entries: [],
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
      const f = fileIo.openSync(Store.filePath, fileIo.OpenMode.READ_ONLY);
      const size: number = fileIo.statSync(f.fd).size;
      const buf: ArrayBuffer = new ArrayBuffer(size);
      const read: number = fileIo.readSync(f.fd, buf);
      fileIo.closeSync(f);
      const bytes: Uint8Array = new Uint8Array(buf.slice(0, read));
      const raw: string = util.TextDecoder.create('utf-8', { fatal: false })
        .decodeWithStream(bytes, { stream: false });
      Store.data = Store.sanitize(JSON.parse(raw) as LedgerData);
    } catch (e) {
      // 文件坏了当作空账本，但不覆盖原文件之外的东西：下次 save 时才重写
      Store.data = Store.fresh();
    }
  }

  /** 手改过 JSON 也不至于让程序崩，缺的补上、类型不对的丢掉 */
  private static sanitize(src: LedgerData): LedgerData {
    const out: LedgerData = Store.fresh();
    if (src === null || src === undefined) {
      return out;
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
        out.entries.push({ id: id, cents: Math.round(e.cents), cat: cat, note: note, ts: e.ts });
        if (id > maxId) {
          maxId = id;
        }
        // 账目里出现过、但分类列表里没有的，补进去，别让它变成孤儿
        if (cat.length > 0 && out.categories.indexOf(cat) < 0) {
          out.categories.push(cat);
        }
      }
    }
    out.nextId = maxId + 1;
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

  /** 只在有变化时调用，整份重写 */
  static save(): void {
    try {
      const text: string = JSON.stringify(Store.data);
      const f = fileIo.openSync(Store.filePath,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      const bytes: Uint8Array = util.TextEncoder.create('utf-8').encodeInto(text);
      fileIo.writeSync(f.fd, bytes.buffer);
      fileIo.fsyncSync(f.fd);
      fileIo.closeSync(f);
    } catch (e) {
      // 写盘失败不打断记账，界面上仍能看到本条；下次成功时一起落盘
    }
  }

  static all(): Entry[] {
    return Store.data.entries;
  }

  static categories(): string[] {
    return Store.data.categories;
  }

  static add(cents: number, cat: string, note: string, ts: number): Entry {
    const e: Entry = {
      id: Store.data.nextId,
      cents: cents,
      cat: cat,
      note: note,
      ts: ts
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
}
