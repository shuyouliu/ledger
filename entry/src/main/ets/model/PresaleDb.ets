import { relationalStore } from '@kit.ArkData';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Db } from './Db';
import { Presale, PresaleItem, PresaleState, PresaleSummary } from './PresaleTypes';

/**
 * 预收款的持久化。
 *
 * 和开单一样直接用底层库，表在 Db.createSchema 里建，
 * 老用户升级时 CREATE TABLE IF NOT EXISTS 自动补表，不动账目表。
 *
 * 只负责表和读写；「标记已收要生成一条收入流水」这种联动放在界面层，
 * 因为流水必须走 Store，才能让首页余额和统计立刻跟着变。
 */
export class PresaleDb {

  static hasStore(): boolean {
    return Db.isReady();
  }

  /** 清掉挂不到任何单上的期，正常不会出现，读列表时顺手做一次 */
  static cleanOrphan(): void {
    const st: relationalStore.RdbStore | null = Db.raw();
    if (st === null) {
      return;
    }
    try {
      st.executeSync('DELETE FROM presale_items WHERE presale_id NOT IN (SELECT id FROM presales)', []);
    } catch (err) {
      // 清不掉不影响使用
    }
  }

  /** 列表：一次查出各期，在内存里汇总，避免 N+1 查询 */
  static list(): PresaleSummary[] {
    const out: PresaleSummary[] = [];
    const st: relationalStore.RdbStore | null = Db.raw();
    if (st === null) {
      return out;
    }
    PresaleDb.cleanOrphan();
    try {
      const head: Map<number, PresaleSummary> = new Map<number, PresaleSummary>();
      const rs1: relationalStore.ResultSet = st.querySqlSync(
        'SELECT id, customer, note, member FROM presales ORDER BY created DESC, id DESC', []);
      const iId: number = rs1.getColumnIndex('id');
      const iCus: number = rs1.getColumnIndex('customer');
      const iNote: number = rs1.getColumnIndex('note');
      const iMem: number = rs1.getColumnIndex('member');
      while (rs1.goToNextRow()) {
        const s: PresaleSummary = {
          id: rs1.getLong(iId),
          customer: rs1.getString(iCus),
          note: rs1.getString(iNote),
          member: rs1.getString(iMem),
          total: 0,
          received: 0,
          pending: 0,
          nextDue: 0,
          pendingCount: 0,
          itemCount: 0
        };
        head.set(s.id, s);
        out.push(s);
      }
      rs1.close();
      if (out.length === 0) {
        return out;
      }
      const rs2: relationalStore.ResultSet = st.querySqlSync(
        'SELECT presale_id, due, cents, state FROM presale_items ORDER BY presale_id DESC, seq ASC', []);
      const iPre: number = rs2.getColumnIndex('presale_id');
      const iDue: number = rs2.getColumnIndex('due');
      const iCents: number = rs2.getColumnIndex('cents');
      const iState: number = rs2.getColumnIndex('state');
      while (rs2.goToNextRow()) {
        const pid: number = rs2.getLong(iPre);
        const s: PresaleSummary | undefined = head.get(pid);
        if (s === undefined) {
          continue;
        }
        const cents: number = rs2.getLong(iCents);
        const state: string = rs2.getString(iState);
        s.itemCount++;
        if (state === 'void') {
          continue;
        }
        s.total += cents;
        if (state === 'received') {
          s.received += cents;
        } else {
          s.pending += cents;
          s.pendingCount++;
          const due: number = rs2.getLong(iDue);
          if (s.nextDue === 0 || due < s.nextDue) {
            s.nextDue = due;
          }
        }
      }
      rs2.close();
    } catch (err) {
      hilog.error(0x0000, 'PresaleDb', 'list failed');
    }
    return out;
  }

  static get(id: number): Presale | null {
    const st: relationalStore.RdbStore | null = Db.raw();
    if (st === null) {
      return null;
    }
    try {
      const rs: relationalStore.ResultSet = st.querySqlSync(
        'SELECT id, customer, note, member, created FROM presales WHERE id = ?', [id]);
      if (!rs.goToNextRow()) {
        rs.close();
        return null;
      }
      const p: Presale = {
        id: rs.getLong(rs.getColumnIndex('id')),
        customer: rs.getString(rs.getColumnIndex('customer')),
        note: rs.getString(rs.getColumnIndex('note')),
        member: rs.getString(rs.getColumnIndex('member')),
        created: rs.getLong(rs.getColumnIndex('created')),
        items: []
      };
      rs.close();
      p.items = PresaleDb.itemsOf(p.id);
      return p;
    } catch (err) {
      hilog.error(0x0000, 'PresaleDb', 'get failed');
      return null;
    }
  }

  static itemsOf(id: number): PresaleItem[] {
    const out: PresaleItem[] = [];
    const st: relationalStore.RdbStore | null = Db.raw();
    if (st === null) {
      return out;
    }
    try {
      const rs: relationalStore.ResultSet = st.querySqlSync(
        'SELECT seq, due, cents, state, entry_id FROM presale_items WHERE presale_id = ? ORDER BY seq ASC', [id]);
      const iSeq: number = rs.getColumnIndex('seq');
      const iDue: number = rs.getColumnIndex('due');
      const iCents: number = rs.getColumnIndex('cents');
      const iState: number = rs.getColumnIndex('state');
      const iEntry: number = rs.getColumnIndex('entry_id');
      while (rs.goToNextRow()) {
        out.push({
          seq: rs.getLong(iSeq),
          due: rs.getLong(iDue),
          cents: rs.getLong(iCents),
          state: rs.getString(iState) as PresaleState,
          entryId: rs.getLong(iEntry)
        });
      }
      rs.close();
    } catch (err) {
      hilog.error(0x0000, 'PresaleDb', 'itemsOf failed');
    }
    return out;
  }

  /**
   * 新建一张预收单，返回 id。
   *
   * 这里不用 last_insert_rowid()：鸿蒙的 relationalStore 在事务里查它拿回来是 0，
   * 会把各期挂到一个不存在的单上。改成先取 max(id)+1 自己指定，稳妥。
   */
  static create(customer: string, note: string, member: string, items: PresaleItem[]): number {
    const st: relationalStore.RdbStore | null = Db.raw();
    if (st === null) {
      return 0;
    }
    const now: number = Date.now();
    let id: number = 1;
    try {
      st.beginTransaction();
      const rs: relationalStore.ResultSet = st.querySqlSync('SELECT COALESCE(MAX(id), 0) + 1 AS nid FROM presales', []);
      if (rs.goToNextRow()) {
        id = rs.getLong(rs.getColumnIndex('nid'));
      }
      rs.close();
      st.executeSync(
        'INSERT INTO presales (id, customer, note, member, created, updated) VALUES (?, ?, ?, ?, ?, ?)',
        [id, customer, note, member, now, now]);
      PresaleDb.writeItems(st, id, items);
      st.commit();
      return id;
    } catch (err) {
      try {
        st.rollBack();
      } catch (e) {
      }
      hilog.error(0x0000, 'PresaleDb', 'create failed');
      return 0;
    }
  }

  /**
   * 保存整张单。已有的期若已标记过状态，状态与 entry_id 会保留 ——
   * 只改客户名、日期、金额，不该把「已收」洗回「待收」。
   */
  static save(id: number, customer: string, note: string, member: string, items: PresaleItem[]): boolean {
    const st: relationalStore.RdbStore | null = Db.raw();
    if (st === null) {
      return false;
    }
    try {
      const old: PresaleItem[] = PresaleDb.itemsOf(id);
      const keep: Map<number, PresaleItem> = new Map<number, PresaleItem>();
      for (let i = 0; i < old.length; i++) {
        keep.set(old[i].seq, old[i]);
      }
      const merged: PresaleItem[] = [];
      for (let i = 0; i < items.length; i++) {
        const it: PresaleItem = items[i];
        const prev: PresaleItem | undefined = keep.get(it.seq);
        if (prev === undefined || prev.state === 'pending') {
          merged.push({ seq: i + 1, due: it.due, cents: it.cents, state: 'pending', entryId: 0 });
        } else {
          merged.push({ seq: i + 1, due: it.due, cents: it.cents, state: prev.state, entryId: prev.entryId });
        }
      }
      st.beginTransaction();
      st.executeSync('UPDATE presales SET customer = ?, note = ?, member = ?, updated = ? WHERE id = ?',
        [customer, note, member, Date.now(), id]);
      st.executeSync('DELETE FROM presale_items WHERE presale_id = ?', [id]);
      PresaleDb.writeItems(st, id, merged);
      st.commit();
      return true;
    } catch (err) {
      try {
        st.rollBack();
      } catch (e) {
      }
      hilog.error(0x0000, 'PresaleDb', 'save failed');
      return false;
    }
  }

  /** 只改一期的状态与关联流水 */
  static setItemState(presaleId: number, seq: number, state: PresaleState, entryId: number): boolean {
    const st: relationalStore.RdbStore | null = Db.raw();
    if (st === null) {
      return false;
    }
    try {
      st.executeSync(
        'UPDATE presale_items SET state = ?, entry_id = ? WHERE presale_id = ? AND seq = ?',
        [state, entryId, presaleId, seq]);
      st.executeSync('UPDATE presales SET updated = ? WHERE id = ?', [Date.now(), presaleId]);
      return true;
    } catch (err) {
      hilog.error(0x0000, 'PresaleDb', 'setItemState failed');
      return false;
    }
  }

  static remove(id: number): boolean {
    const st: relationalStore.RdbStore | null = Db.raw();
    if (st === null) {
      return false;
    }
    try {
      st.beginTransaction();
      // 已收的那些流水由界面层先删掉，这里只清表
      st.executeSync('DELETE FROM presale_items WHERE presale_id = ?', [id]);
      st.executeSync('DELETE FROM presales WHERE id = ?', [id]);
      st.commit();
      return true;
    } catch (err) {
      try {
        st.rollBack();
      } catch (e) {
      }
      return false;
    }
  }

  private static writeItems(st: relationalStore.RdbStore, id: number, items: PresaleItem[]): void {
    for (let i = 0; i < items.length; i++) {
      const it: PresaleItem = items[i];
      st.executeSync(
        'INSERT OR REPLACE INTO presale_items (presale_id, seq, due, cents, state, entry_id) ' +
        'VALUES (?, ?, ?, ?, ?, ?)',
        [id, i + 1, it.due, it.cents, it.state, it.entryId]);
    }
  }
}
