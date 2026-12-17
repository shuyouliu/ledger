import { relationalStore } from '@kit.ArkData';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Db } from './Db';
import {
  Bill, BillArchive, BillItem, BillSummary, Customer, Product, ShopInfo, emptyShop
} from './BillTypes';

/**
 * 开单的持久化：单据、明细、客户档案、商品档案、商家信息。
 *
 * 全部走系统 relationalStore（底层 SQLite），表在 Db.createSchema 里建，
 * 老用户升级时 CREATE TABLE IF NOT EXISTS 会自动补上，不动原有的账目表。
 * 这里只用同步接口，界面层调用方式和账目那边一致。
 */
export class BillDb {

  /** 库是否已经就绪；界面用它区分「还没有单」和「库还没打开」 */
  static hasStore(): boolean {
    return Db.isReady();
  }

  // ---------- 单据列表 ----------

  /** 单据列表，按单据日期倒序 */
  static listBills(limit: number = 500): BillSummary[] {
    const out: BillSummary[] = [];
    const st: relationalStore.RdbStore | null = Db.raw();
    if (st === null) {
      return out;
    }
    try {
      const rs: relationalStore.ResultSet = st.querySqlSync(
        'SELECT id, no, title, date, buyer, total, updated FROM bills ORDER BY date DESC, id DESC LIMIT ?',
        [limit]);
      const iId: number = rs.getColumnIndex('id');
      const iNo: number = rs.getColumnIndex('no');
      const iTitle: number = rs.getColumnIndex('title');
      const iDate: number = rs.getColumnIndex('date');
      const iBuyer: number = rs.getColumnIndex('buyer');
      const iTotal: number = rs.getColumnIndex('total');
      const iUpd: number = rs.getColumnIndex('updated');
      while (rs.goToNextRow()) {
        const s: BillSummary = {
          id: rs.getLong(iId),
          no: rs.getString(iNo),
          title: rs.getString(iTitle),
          date: rs.getLong(iDate),
          buyer: rs.getString(iBuyer),
          totalCents: rs.getLong(iTotal),
          updatedTs: rs.getLong(iUpd)
        };
        out.push(s);
      }
      rs.close();
    } catch (err) {
      hilog.error(0x0000, 'BillDb', 'listBills failed');
    }
    return out;
  }

  static countBills(): number {
    const st: relationalStore.RdbStore | null = Db.raw();
    if (st === null) {
      return 0;
    }
    try {
      const rs: relationalStore.ResultSet = st.querySqlSync('SELECT COUNT(*) AS c FROM bills', []);
      let n: number = 0;
      if (rs.goToNextRow()) {
        n = rs.getLong(rs.getColumnIndex('c'));
      }
      rs.close();
      return n;
    } catch (err) {
      return 0;
    }
  }

  // ---------- 单据详情 ----------

  static getBill(id: number): Bill | null {
    const st: relationalStore.RdbStore | null = Db.raw();
    if (st === null) {
      return null;
    }
    try {
      const rs: relationalStore.ResultSet = st.querySqlSync(
        'SELECT id, no, title, date, shop_name, shop_phone, shop_addr, manager, manager_tel, salesman, ' +
        'buyer, buyer_phone, buyer_addr, receiver, total, deposit, received, prev_debt, pay_state, ' +
        'remark, hdr_note, bank_card, account_name, created, updated FROM bills WHERE id = ?', [id]);
      if (!rs.goToNextRow()) {
        rs.close();
        return null;
      }
      const b: Bill = {
        id: rs.getLong(rs.getColumnIndex('id')),
        no: rs.getString(rs.getColumnIndex('no')),
        title: rs.getString(rs.getColumnIndex('title')),
        date: rs.getLong(rs.getColumnIndex('date')),
        shopName: rs.getString(rs.getColumnIndex('shop_name')),
        shopPhone: rs.getString(rs.getColumnIndex('shop_phone')),
        shopAddr: rs.getString(rs.getColumnIndex('shop_addr')),
        manager: rs.getString(rs.getColumnIndex('manager')),
        managerTel: rs.getString(rs.getColumnIndex('manager_tel')),
        salesman: rs.getString(rs.getColumnIndex('salesman')),
        buyer: rs.getString(rs.getColumnIndex('buyer')),
        buyerPhone: rs.getString(rs.getColumnIndex('buyer_phone')),
        buyerAddr: rs.getString(rs.getColumnIndex('buyer_addr')),
        receiver: rs.getString(rs.getColumnIndex('receiver')),
        hdrNote: rs.getString(rs.getColumnIndex('hdr_note')),
        bankCard: rs.getString(rs.getColumnIndex('bank_card')),
        accountName: rs.getString(rs.getColumnIndex('account_name')),
        items: [],
        totalCents: rs.getLong(rs.getColumnIndex('total')),
        depositCents: rs.getLong(rs.getColumnIndex('deposit')),
        receivedCents: rs.getLong(rs.getColumnIndex('received')),
        prevDebtCents: rs.getLong(rs.getColumnIndex('prev_debt')),
        payState: rs.getString(rs.getColumnIndex('pay_state')),
        remark: rs.getString(rs.getColumnIndex('remark')),
        createdTs: rs.getLong(rs.getColumnIndex('created')),
        updatedTs: rs.getLong(rs.getColumnIndex('updated'))
      };
      rs.close();
      b.items = BillDb.readItems(st, id);
      return b;
    } catch (err) {
      hilog.error(0x0000, 'BillDb', 'getBill failed');
      return null;
    }
  }

  private static readItems(st: relationalStore.RdbStore, billId: number): BillItem[] {
    const list: BillItem[] = [];
    try {
      const rs: relationalStore.ResultSet = st.querySqlSync(
        'SELECT seq, code, name, spec, unit, qty, price, amount, note FROM bill_items ' +
        'WHERE bill_id = ? ORDER BY seq ASC', [billId]);
      const iSeq: number = rs.getColumnIndex('seq');
      const iCode: number = rs.getColumnIndex('code');
      const iName: number = rs.getColumnIndex('name');
      const iSpec: number = rs.getColumnIndex('spec');
      const iUnit: number = rs.getColumnIndex('unit');
      const iQty: number = rs.getColumnIndex('qty');
      const iPrice: number = rs.getColumnIndex('price');
      const iAmount: number = rs.getColumnIndex('amount');
      const iNote: number = rs.getColumnIndex('note');
      while (rs.goToNextRow()) {
        const it: BillItem = {
          seq: rs.getLong(iSeq),
          code: rs.getString(iCode),
          name: rs.getString(iName),
          spec: rs.getString(iSpec),
          unit: rs.getString(iUnit),
          qty: rs.getDouble(iQty),
          priceCents: rs.getLong(iPrice),
          amountCents: rs.getLong(iAmount),
          note: rs.getString(iNote)
        };
        list.push(it);
      }
      rs.close();
    } catch (err) {
      hilog.error(0x0000, 'BillDb', 'readItems failed');
    }
    return list;
  }

  // ---------- 保存 / 删除 ----------

  /** 新建或更新一张单，返回单据 id；失败返回 0 */
  static saveBill(b: Bill): number {
    const st: relationalStore.RdbStore | null = Db.raw();
    if (st === null) {
      return 0;
    }
    const now: number = Date.now();
    try {
      st.beginTransaction();
      try {
        let id: number = b.id;
        const args: (string | number)[] = [
          b.no, b.title, b.date, b.shopName, b.shopPhone, b.shopAddr, b.manager, b.managerTel, b.salesman,
          b.buyer, b.buyerPhone, b.buyerAddr, b.receiver, b.totalCents, b.depositCents, b.receivedCents,
          b.prevDebtCents, b.payState, b.remark, b.hdrNote, b.bankCard, b.accountName, now
        ];
        if (id > 0) {
          st.executeSync('UPDATE bills SET no=?, title=?, date=?, shop_name=?, shop_phone=?, shop_addr=?, ' +
            'manager=?, manager_tel=?, salesman=?, buyer=?, buyer_phone=?, buyer_addr=?, receiver=?, ' +
            'total=?, deposit=?, received=?, prev_debt=?, pay_state=?, remark=?, hdr_note=?, bank_card=?, ' +
            'account_name=?, updated=? WHERE id=?',
            args.concat([id]));
        } else {
          // 不依赖 last_insert_rowid（事务连接与查询连接可能不是同一条），先取下一个 id 再显式插入
          let nid: number = 0;
          const rq: relationalStore.ResultSet = st.querySqlSync(
            'SELECT IFNULL(MAX(id), 0) + 1 AS nid FROM bills', []);
          if (rq.goToNextRow()) {
            nid = rq.getLong(rq.getColumnIndex('nid'));
          }
          rq.close();
          if (nid <= 0) {
            st.rollBack();
            return 0;
          }
          id = nid;
          const ins: (string | number)[] = [id];
          for (let k = 0; k < args.length; k++) {
            ins.push(args[k]);
          }
          ins.push(now);
          st.executeSync('INSERT INTO bills (id, no, title, date, shop_name, shop_phone, shop_addr, manager, ' +
            'manager_tel, salesman, buyer, buyer_phone, buyer_addr, receiver, total, deposit, received, ' +
            'prev_debt, pay_state, remark, hdr_note, bank_card, account_name, updated, created) ' +
            'VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
            ins);
        }
        if (id <= 0) {
          st.rollBack();
          return 0;
        }
        st.executeSync('DELETE FROM bill_items WHERE bill_id = ?', [id]);
        for (let i = 0; i < b.items.length; i++) {
          const it: BillItem = b.items[i];
          st.executeSync('INSERT INTO bill_items (bill_id, seq, code, name, spec, unit, qty, price, amount, note) ' +
            'VALUES (?,?,?,?,?,?,?,?,?,?)',
            [id, i + 1, it.code, it.name, it.spec, it.unit, it.qty, it.priceCents, it.amountCents, it.note]);
        }
        st.commit();
        // 单据落库后再记客户/商品档案：档案写失败不影响单据本身
        if (b.buyer.length > 0) {
          const cu: Customer = { name: b.buyer, phone: b.buyerPhone, addr: b.buyerAddr, used: 0, lastTs: now };
          BillDb.touchCustomer(cu);
        }
        for (let i = 0; i < b.items.length; i++) {
          const it: BillItem = b.items[i];
          if (it.name.length === 0) {
            continue;
          }
          const pd: Product = {
            name: it.name, spec: it.spec, code: it.code, unit: it.unit,
            priceCents: it.priceCents, note: it.note, used: 0, lastTs: now
          };
          BillDb.touchProduct(pd);
        }
        return id;
      } catch (err) {
        st.rollBack();
        hilog.error(0x0000, 'BillDb', 'saveBill tx failed: %{public}s', JSON.stringify(err));
        return 0;
      }
    } catch (err) {
      hilog.error(0x0000, 'BillDb', 'saveBill failed: %{public}s', JSON.stringify(err));
      return 0;
    }
  }

  static removeBill(id: number): void {
    const st: relationalStore.RdbStore | null = Db.raw();
    if (st === null) {
      return;
    }
    try {
      st.beginTransaction();
      try {
        st.executeSync('DELETE FROM bill_items WHERE bill_id = ?', [id]);
        st.executeSync('DELETE FROM bills WHERE id = ?', [id]);
        st.commit();
      } catch (err) {
        st.rollBack();
      }
    } catch (err) {
    }
  }

  // ---------- 单号 ----------

  /**
   * 生成单号：前缀 + 年月日 + 三位流水，如 XS20261217001。
   * 同一天内取已用最大流水 +1；删过单也不会重号（取最大而不是条数）。
   */
  static nextNo(prefix: string, dateMs: number): string {
    const d: Date = new Date(dateMs);
    const y: string = d.getFullYear().toString();
    const m: string = BillDb.pad2(d.getMonth() + 1);
    const day: string = BillDb.pad2(d.getDate());
    const head: string = prefix + y + m + day;
    let maxSeq: number = 0;
    const st: relationalStore.RdbStore | null = Db.raw();
    if (st !== null) {
      try {
        const rs: relationalStore.ResultSet = st.querySqlSync(
          'SELECT no FROM bills WHERE no LIKE ?', [head + '%']);
        const iNo: number = rs.getColumnIndex('no');
        while (rs.goToNextRow()) {
          const no: string = rs.getString(iNo);
          const tail: string = no.substring(head.length);
          const n: number = Number.parseInt(tail);
          if (!Number.isNaN(n) && n > maxSeq) {
            maxSeq = n;
          }
        }
        rs.close();
      } catch (err) {
      }
    }
    const seq: string = (maxSeq + 1) < 10 ? '00' + (maxSeq + 1).toString()
      : ((maxSeq + 1) < 100 ? '0' + (maxSeq + 1).toString() : (maxSeq + 1).toString());
    return head + seq;
  }

  private static pad2(n: number): string {
    return n < 10 ? '0' + n.toString() : n.toString();
  }

  // ---------- 客户档案 ----------

  /** 按关键字模糊查客户，最近用过的优先 */
  static findCustomers(keyword: string, limit: number = 8): Customer[] {
    const out: Customer[] = [];
    const st: relationalStore.RdbStore | null = Db.raw();
    if (st === null) {
      return out;
    }
    try {
      const kw: string = '%' + keyword + '%';
      const rs: relationalStore.ResultSet = st.querySqlSync(
        'SELECT name, phone, addr, used, last FROM customers WHERE name LIKE ? ' +
        'ORDER BY last DESC LIMIT ?', [kw, limit]);
      const iName: number = rs.getColumnIndex('name');
      const iPhone: number = rs.getColumnIndex('phone');
      const iAddr: number = rs.getColumnIndex('addr');
      const iUsed: number = rs.getColumnIndex('used');
      const iLast: number = rs.getColumnIndex('last');
      while (rs.goToNextRow()) {
        const c: Customer = {
          name: rs.getString(iName),
          phone: rs.getString(iPhone),
          addr: rs.getString(iAddr),
          used: rs.getLong(iUsed),
          lastTs: rs.getLong(iLast)
        };
        out.push(c);
      }
      rs.close();
    } catch (err) {
    }
    return out;
  }

  static touchCustomer(c: Customer): void {
    const st: relationalStore.RdbStore | null = Db.raw();
    if (st === null || c.name.length === 0) {
      return;
    }
    try {
      st.executeSync('INSERT INTO customers (name, phone, addr, used, last) VALUES (?,?,?,1,?) ' +
        'ON CONFLICT(name) DO UPDATE SET phone=excluded.phone, addr=excluded.addr, ' +
        'used=used+1, last=excluded.last',
        [c.name, c.phone, c.addr, Date.now()]);
    } catch (err) {
    }
  }

  // ---------- 商品档案 ----------

  /** 按名称或编号模糊查商品，最近用过的优先 */
  static findProducts(keyword: string, limit: number = 8): Product[] {
    const out: Product[] = [];
    const st: relationalStore.RdbStore | null = Db.raw();
    if (st === null) {
      return out;
    }
    try {
      const kw: string = '%' + keyword + '%';
      const rs: relationalStore.ResultSet = st.querySqlSync(
        'SELECT name, spec, code, unit, price, note, used, last FROM products ' +
        'WHERE name LIKE ? OR code LIKE ? ORDER BY last DESC LIMIT ?', [kw, kw, limit]);
      const iName: number = rs.getColumnIndex('name');
      const iSpec: number = rs.getColumnIndex('spec');
      const iCode: number = rs.getColumnIndex('code');
      const iUnit: number = rs.getColumnIndex('unit');
      const iPrice: number = rs.getColumnIndex('price');
      const iNote: number = rs.getColumnIndex('note');
      const iUsed: number = rs.getColumnIndex('used');
      const iLast: number = rs.getColumnIndex('last');
      while (rs.goToNextRow()) {
        const p: Product = {
          name: rs.getString(iName),
          spec: rs.getString(iSpec),
          code: rs.getString(iCode),
          unit: rs.getString(iUnit),
          priceCents: rs.getLong(iPrice),
          note: rs.getString(iNote),
          used: rs.getLong(iUsed),
          lastTs: rs.getLong(iLast)
        };
        out.push(p);
      }
      rs.close();
    } catch (err) {
    }
    return out;
  }

  /** 商品用过就记住：同名同规格覆盖成最近一次的编号/单位/单价 */
  static touchProduct(p: Product): void {
    const st: relationalStore.RdbStore | null = Db.raw();
    if (st === null || p.name.length === 0) {
      return;
    }
    try {
      st.executeSync('INSERT INTO products (name, spec, code, unit, price, note, used, last) ' +
        'VALUES (?,?,?,?,?,?,1,?) ON CONFLICT(name, spec) DO UPDATE SET ' +
        'code=excluded.code, unit=excluded.unit, price=excluded.price, ' +
        'note=CASE WHEN excluded.note = \'\' THEN note ELSE excluded.note END, ' +
        'used=used+1, last=excluded.last',
        [p.name, p.spec, p.code, p.unit, p.priceCents, p.note, Date.now()]);
    } catch (err) {
    }
  }

  // ---------- 商家信息 ----------

  static getShop(): ShopInfo {
    const s: ShopInfo = emptyShop();
    const st: relationalStore.RdbStore | null = Db.raw();
    if (st === null) {
      return s;
    }
    try {
      const rs: relationalStore.ResultSet = st.querySqlSync(
        'SELECT k, v FROM meta WHERE k LIKE \'shop.%\'', []);
      const iK: number = rs.getColumnIndex('k');
      const iV: number = rs.getColumnIndex('v');
      while (rs.goToNextRow()) {
        const k: string = rs.getString(iK);
        const v: string = rs.getString(iV);
        if (k === 'shop.name') {
          s.name = v;
        } else if (k === 'shop.phone') {
          s.phone = v;
        } else if (k === 'shop.addr') {
          s.addr = v;
        } else if (k === 'shop.manager') {
          s.manager = v;
        } else if (k === 'shop.managerTel') {
          s.managerTel = v;
        } else if (k === 'shop.salesman') {
          s.salesman = v;
        } else if (k === 'shop.remark') {
          s.remark = v;
        } else if (k === 'shop.bankCard') {
          s.bankCard = v;
        } else if (k === 'shop.accountName') {
          s.accountName = v;
        }
      }
      rs.close();
    } catch (err) {
    }
    return s;
  }

  static saveShop(s: ShopInfo): void {
    const st: relationalStore.RdbStore | null = Db.raw();
    if (st === null) {
      return;
    }
    try {
      st.executeSync('INSERT OR REPLACE INTO meta (k, v) VALUES (?, ?)', ['shop.name', s.name]);
      st.executeSync('INSERT OR REPLACE INTO meta (k, v) VALUES (?, ?)', ['shop.phone', s.phone]);
      st.executeSync('INSERT OR REPLACE INTO meta (k, v) VALUES (?, ?)', ['shop.addr', s.addr]);
      st.executeSync('INSERT OR REPLACE INTO meta (k, v) VALUES (?, ?)', ['shop.manager', s.manager]);
      st.executeSync('INSERT OR REPLACE INTO meta (k, v) VALUES (?, ?)', ['shop.managerTel', s.managerTel]);
      st.executeSync('INSERT OR REPLACE INTO meta (k, v) VALUES (?, ?)', ['shop.salesman', s.salesman]);
      st.executeSync('INSERT OR REPLACE INTO meta (k, v) VALUES (?, ?)', ['shop.remark', s.remark]);
      st.executeSync('INSERT OR REPLACE INTO meta (k, v) VALUES (?, ?)', ['shop.bankCard', s.bankCard]);
      st.executeSync('INSERT OR REPLACE INTO meta (k, v) VALUES (?, ?)', ['shop.accountName', s.accountName]);
    } catch (err) {
    }
  }

  // ---------- 备份 / 恢复 / 清空 ----------

  private static allCustomers(): Customer[] {
    const out: Customer[] = [];
    const st: relationalStore.RdbStore | null = Db.raw();
    if (st === null) {
      return out;
    }
    try {
      const rs: relationalStore.ResultSet = st.querySqlSync(
        'SELECT name, phone, addr, used, last FROM customers ORDER BY last DESC', []);
      const iName: number = rs.getColumnIndex('name');
      const iPhone: number = rs.getColumnIndex('phone');
      const iAddr: number = rs.getColumnIndex('addr');
      const iUsed: number = rs.getColumnIndex('used');
      const iLast: number = rs.getColumnIndex('last');
      while (rs.goToNextRow()) {
        out.push({
          name: rs.getString(iName), phone: rs.getString(iPhone), addr: rs.getString(iAddr),
          used: rs.getLong(iUsed), lastTs: rs.getLong(iLast)
        });
      }
      rs.close();
    } catch (err) {
    }
    return out;
  }

  private static allProducts(): Product[] {
    const out: Product[] = [];
    const st: relationalStore.RdbStore | null = Db.raw();
    if (st === null) {
      return out;
    }
    try {
      const rs: relationalStore.ResultSet = st.querySqlSync(
        'SELECT name, spec, code, unit, price, note, used, last FROM products ORDER BY last DESC', []);
      const iName: number = rs.getColumnIndex('name');
      const iSpec: number = rs.getColumnIndex('spec');
      const iCode: number = rs.getColumnIndex('code');
      const iUnit: number = rs.getColumnIndex('unit');
      const iPrice: number = rs.getColumnIndex('price');
      const iNote: number = rs.getColumnIndex('note');
      const iUsed: number = rs.getColumnIndex('used');
      const iLast: number = rs.getColumnIndex('last');
      while (rs.goToNextRow()) {
        out.push({
          name: rs.getString(iName), spec: rs.getString(iSpec), code: rs.getString(iCode),
          unit: rs.getString(iUnit), priceCents: rs.getLong(iPrice), note: rs.getString(iNote),
          used: rs.getLong(iUsed), lastTs: rs.getLong(iLast)
        });
      }
      rs.close();
    } catch (err) {
    }
    return out;
  }

  /** 全部单据与档案，备份文件里带上这一段 */
  static snapshot(): BillArchive {
    const bills: Bill[] = [];
    const list: BillSummary[] = BillDb.listBills(9999);
    for (let i = 0; i < list.length; i++) {
      const b: Bill | null = BillDb.getBill(list[i].id);
      if (b !== null) {
        bills.push(b);
      }
    }
    return {
      bills: bills,
      customers: BillDb.allCustomers(),
      products: BillDb.allProducts(),
      shop: BillDb.getShop()
    };
  }

  /** 整段恢复：先清空再写回，单号原样保留 */
  static restore(a: BillArchive): boolean {
    const st: relationalStore.RdbStore | null = Db.raw();
    if (st === null) {
      return false;
    }
    try {
      st.beginTransaction();
      try {
        st.executeSync('DELETE FROM bill_items');
        st.executeSync('DELETE FROM bills');
        st.executeSync('DELETE FROM customers');
        st.executeSync('DELETE FROM products');
        st.commit();
      } catch (err) {
        st.rollBack();
        return false;
      }
    } catch (err) {
      return false;
    }
    const bills: Bill[] = Array.isArray(a.bills) ? a.bills : [];
    for (let i = 0; i < bills.length; i++) {
      const b: Bill = bills[i];
      b.id = 0;
      BillDb.saveBill(b);
    }
    const cs: Customer[] = Array.isArray(a.customers) ? a.customers : [];
    for (let i = 0; i < cs.length; i++) {
      BillDb.touchCustomer(cs[i]);
    }
    const ps: Product[] = Array.isArray(a.products) ? a.products : [];
    for (let i = 0; i < ps.length; i++) {
      BillDb.touchProduct(ps[i]);
    }
    if (a.shop !== undefined && a.shop !== null) {
      BillDb.saveShop(a.shop);
    }
    return true;
  }

  /** 一次性回填：老版本存过的单据没进客户/商品档案，这里补一遍，只跑一次 */
  static backfillArchive(): void {
    const st: relationalStore.RdbStore | null = Db.raw();
    if (st === null) {
      return;
    }
    if (Db.getMeta('bill.archfill') === '1') {
      return;
    }
    const now: number = Date.now();
    try {
      const rb: relationalStore.ResultSet = st.querySqlSync(
        'SELECT buyer, buyer_phone, buyer_addr FROM bills', []);
      const iB: number = rb.getColumnIndex('buyer');
      const iP: number = rb.getColumnIndex('buyer_phone');
      const iA: number = rb.getColumnIndex('buyer_addr');
      while (rb.goToNextRow()) {
        const nm: string = rb.getString(iB);
        if (nm.length === 0) {
          continue;
        }
        const cu: Customer = { name: nm, phone: rb.getString(iP), addr: rb.getString(iA), used: 0, lastTs: now };
        BillDb.touchCustomer(cu);
      }
      rb.close();
      const ri: relationalStore.ResultSet = st.querySqlSync(
        'SELECT name, spec, code, unit, price, note FROM bill_items', []);
      const iN: number = ri.getColumnIndex('name');
      const iSp: number = ri.getColumnIndex('spec');
      const iC: number = ri.getColumnIndex('code');
      const iU: number = ri.getColumnIndex('unit');
      const iPr: number = ri.getColumnIndex('price');
      const iNo: number = ri.getColumnIndex('note');
      while (ri.goToNextRow()) {
        const nm: string = ri.getString(iN);
        if (nm.length === 0) {
          continue;
        }
        const pd: Product = {
          name: nm, spec: ri.getString(iSp), code: ri.getString(iC), unit: ri.getString(iU),
          priceCents: ri.getLong(iPr), note: ri.getString(iNo), used: 0, lastTs: now
        };
        BillDb.touchProduct(pd);
      }
      ri.close();
      Db.setMeta('bill.archfill', '1');
    } catch (err) {
      hilog.error(0x0000, 'BillDb', 'backfillArchive failed: %{public}s', JSON.stringify(err));
    }
  }

  /** 清空全部单据与档案，清空数据时一起调用 */
  static clearAll(): void {
    const st: relationalStore.RdbStore | null = Db.raw();
    if (st === null) {
      return;
    }
    try {
      st.beginTransaction();
      try {
        st.executeSync('DELETE FROM bill_items');
        st.executeSync('DELETE FROM bills');
        st.executeSync('DELETE FROM customers');
        st.executeSync('DELETE FROM products');
        st.executeSync('DELETE FROM meta WHERE k LIKE \'shop.%\'');
        st.commit();
      } catch (err) {
        st.rollBack();
      }
    } catch (err) {
    }
  }
}
