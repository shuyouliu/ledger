import { promptAction } from '@kit.ArkUI';
import { Bill, BillItem, BILL_TITLES, Customer, Product, ShopInfo, billNoPrefix, emptyBill, emptyItem, emptyShop } from '../model/BillTypes';
import { BillDb } from '../model/BillDb';
import { cnyUpper, fmtIsoDate, fmtMoneyGroup, fmtQty, parseIsoDate } from '../model/BillFmt';
import {
  COL_ACCENT, COL_ACCENT_BG, COL_BG, COL_CARD, COL_LINE, COL_SUB, COL_TEXT, COL_WARN,
  FONT_BIG, FONT_BODY, FONT_SUB, FONT_TITLE, PAD, RADIUS
} from './Theme';

/**
 * 开单编辑页：一张单据从上往下填。
 * 明细行用缓冲数组承接输入，避免每次敲键重建输入框导致光标跳动；
 * 商品名 / 客户名输入两位以上就按档案给候选，选中即带出上次的编号、单位、单价、备注。
 */
@Component
export struct BillEdit {
  src: Bill = emptyBill(emptyShop());
  shopSrc: ShopInfo = emptyShop();
  onBack: () => void = () => {
  };
  onSaved: (b: Bill, isNew: boolean) => void = () => {
  };
  onExport: (b: Bill) => void = () => {
  };

  @State bill: Bill = emptyBill(emptyShop());
  @State shop: ShopInfo = emptyShop();
  @State title: string = '销售单';
  @State dateText: string = '';
  @State noText: string = '';
  // 明细缓冲：与行一一对应，长度必须一致
  @State nameT: string[] = [];
  @State codeT: string[] = [];
  @State specT: string[] = [];
  @State unitT: string[] = [];
  @State qtyT: string[] = [];
  @State priceT: string[] = [];
  @State noteT: string[] = [];
  @State amountC: number[] = [];
  // 候选提示
  @State prodHints: Product[] = [];
  @State custHints: Customer[] = [];
  @State activeRow: number = -1;
  @State shopOpen: boolean = false;
  @State payOpen: boolean = false;
  @State toast: string = '';
  @State nextNoHint: string = '';

  aboutToAppear(): void {
    const b: Bill = BillEdit.clone(this.src);
    this.bill = b;
    this.title = b.title;
    this.dateText = fmtIsoDate(b.date);
    this.shop = BillEdit.cloneShop(this.shopSrc);
    if (b.no.length === 0) {
      const no: string = BillDb.nextNo(billNoPrefix(b.title), b.date);
      this.noText = no;
      this.bill.no = no;
    } else {
      this.noText = b.no;
    }
    this.fillRows(b.items);
    for (let i = 0; i < this.rows(); i++) {
      this.recalc(i);
    }
    // 新建单据：把店铺的默认备注条款带进来，单据里还能再改
    if (b.id === 0 && b.remark.length === 0 && this.shop.remark.length > 0) {
      b.remark = this.shop.remark;
      this.bill = b;
    }
  }

  private static clone(b: Bill): Bill {
    const out: Bill = {
      id: b.id, no: b.no, title: b.title, date: b.date,
      shopName: b.shopName, shopPhone: b.shopPhone, shopAddr: b.shopAddr,
      manager: b.manager, managerTel: b.managerTel, salesman: b.salesman,
      buyer: b.buyer, buyerPhone: b.buyerPhone, buyerAddr: b.buyerAddr, receiver: b.receiver,
      hdrNote: b.hdrNote, bankCard: b.bankCard, accountName: b.accountName,
      items: [], totalCents: b.totalCents, depositCents: b.depositCents,
      receivedCents: b.receivedCents, prevDebtCents: b.prevDebtCents,
      payState: b.payState, remark: b.remark, createdTs: b.createdTs, updatedTs: b.updatedTs
    };
    for (let i = 0; i < b.items.length; i++) {
      const it: BillItem = b.items[i];
      out.items.push({
        seq: it.seq, code: it.code, name: it.name, spec: it.spec, unit: it.unit,
        qty: it.qty, priceCents: it.priceCents, amountCents: it.amountCents, note: it.note
      });
    }
    return out;
  }

  private static cloneShop(s: ShopInfo): ShopInfo {
    return {
      name: s.name, phone: s.phone, addr: s.addr,
      manager: s.manager, managerTel: s.managerTel, salesman: s.salesman, remark: s.remark,
      bankCard: s.bankCard, accountName: s.accountName
    };
  }

  /** 把明细写进缓冲数组 */
  private fillRows(items: BillItem[]): void {
    const nT: string[] = [];
    const cT: string[] = [];
    const sT: string[] = [];
    const uT: string[] = [];
    const qT: string[] = [];
    const pT: string[] = [];
    const oT: string[] = [];
    const aC: number[] = [];
    for (let i = 0; i < items.length; i++) {
      const it: BillItem = items[i];
      nT.push(it.name);
      cT.push(it.code);
      sT.push(it.spec);
      uT.push(it.unit);
      qT.push(it.qty > 0 ? fmtQty(it.qty) : '1');
      pT.push(it.priceCents > 0 ? fmtMoneyNoSymbol(it.priceCents) : '');
      oT.push(it.note);
      aC.push(it.amountCents);
    }
    if (nT.length === 0) {
      nT.push('');
      cT.push('');
      sT.push('');
      uT.push('');
      qT.push('1');
      pT.push('');
      oT.push('');
      aC.push(0);
    }
    this.nameT = nT;
    this.codeT = cT;
    this.specT = sT;
    this.unitT = uT;
    this.qtyT = qT;
    this.priceT = pT;
    this.noteT = oT;
    this.amountC = aC;
  }

  private rows(): number {
    return this.nameT.length;
  }

  /** 单行金额 = 数量 * 单价，四舍五入到分 */
  private recalc(i: number): void {
    if (i < 0 || i >= this.rows()) {
      return;
    }
    const q: number = BillEdit.toNum(this.qtyT[i]);
    const p: number = BillEdit.toCents(this.priceT[i]);
    const amt: number = Math.round(q * p);
    const next: number[] = this.amountC.slice();
    next[i] = amt;
    this.amountC = next;
  }

  private static toNum(s: string): number {
    const v: number = Number.parseFloat(s.trim());
    if (Number.isNaN(v) || v <= 0) {
      return 0;
    }
    return v;
  }

  private static toCents(s: string): number {
    const v: number = Number.parseFloat(s.trim());
    if (Number.isNaN(v) || v < 0) {
      return 0;
    }
    return Math.round(v * 100);
  }

  private totalCents(): number {
    let t: number = 0;
    for (let i = 0; i < this.amountC.length; i++) {
      t += this.amountC[i];
    }
    return t;
  }

  /** 按字段名写回明细列：状态数组取出的是代理对象，不能用引用相等来判断是哪一列 */
  private setRowText(field: string, i: number, v: string): void {
    const put = (arr: string[]): string[] => {
      const n: string[] = arr.slice();
      n[i] = v;
      return n;
    };
    if (field === 'name') {
      this.nameT = put(this.nameT);
    } else if (field === 'code') {
      this.codeT = put(this.codeT);
    } else if (field === 'spec') {
      this.specT = put(this.specT);
    } else if (field === 'unit') {
      this.unitT = put(this.unitT);
    } else if (field === 'qty') {
      this.qtyT = put(this.qtyT);
    } else if (field === 'price') {
      this.priceT = put(this.priceT);
    } else {
      this.noteT = put(this.noteT);
    }
  }

  // ---------- 商品 / 客户提示 ----------

  private queryProducts(kw: string, row: number): void {
    const t: string = kw.trim();
    this.activeRow = row;
    if (t.length < 2) {
      this.prodHints = [];
      return;
    }
    this.prodHints = BillDb.findProducts(t, 6);
  }

  private applyProduct(p: Product, row: number): void {
    const nT: string[] = this.nameT.slice();
    const cT: string[] = this.codeT.slice();
    const sT: string[] = this.specT.slice();
    const uT: string[] = this.unitT.slice();
    const pT: string[] = this.priceT.slice();
    const oT: string[] = this.noteT.slice();
    nT[row] = p.name;
    if (p.code.length > 0) {
      cT[row] = p.code;
    }
    if (p.spec.length > 0) {
      sT[row] = p.spec;
    }
    if (p.unit.length > 0) {
      uT[row] = p.unit;
    }
    pT[row] = fmtMoneyNoSymbol(p.priceCents);
    if (p.note.length > 0) {
      oT[row] = p.note;
    }
    this.nameT = nT;
    this.codeT = cT;
    this.specT = sT;
    this.unitT = uT;
    this.priceT = pT;
    this.noteT = oT;
    this.prodHints = [];
    this.activeRow = -1;
    this.recalc(row);
    this.toast = '已带出「' + p.name + '」上次的单价';
  }

  private queryCustomers(kw: string): void {
    const t: string = kw.trim();
    if (t.length < 1) {
      this.custHints = [];
      return;
    }
    this.custHints = BillDb.findCustomers(t, 6);
  }

  private applyCustomer(c: Customer): void {
    const b: Bill = BillEdit.clone(this.bill);
    b.buyer = c.name;
    b.buyerPhone = c.phone;
    b.buyerAddr = c.addr;
    this.bill = b;
    this.custHints = [];
  }

  /** 店铺信息整体替换一次，@State 才能感知到变化并刷新输入框 */
  private setShop(apply: (s: ShopInfo) => void): void {
    const s: ShopInfo = BillEdit.cloneShop(this.shop);
    apply(s);
    this.shop = s;
  }

  // ---------- 保存 / 导出 ----------

  /** 把缓冲写回 bill，顺手记住客户与商品档案 */
  private buildBill(): Bill {
    const b: Bill = BillEdit.clone(this.bill);
    b.title = this.title;
    b.no = this.noText;
    const d: number = parseIsoDate(this.dateText);
    b.date = d > 0 ? d : Date.now();
    b.shopName = this.shop.name;
    b.shopPhone = this.shop.phone;
    b.shopAddr = this.shop.addr;
    b.manager = this.shop.manager;
    b.managerTel = this.shop.managerTel;
    b.salesman = this.shop.salesman;
    b.bankCard = this.shop.bankCard;
    b.accountName = this.shop.accountName;
    const items: BillItem[] = [];
    for (let i = 0; i < this.rows(); i++) {
      const name: string = this.nameT[i].trim();
      const q: number = BillEdit.toNum(this.qtyT[i]);
      const p: number = BillEdit.toCents(this.priceT[i]);
      if (name.length === 0 && p === 0) {
        continue;
      }
      const it: BillItem = {
        seq: items.length + 1,
        code: this.codeT[i].trim(),
        name: name,
        spec: this.specT[i].trim(),
        unit: this.unitT[i].trim(),
        qty: q > 0 ? q : 1,
        priceCents: p,
        amountCents: this.amountC[i],
        note: this.noteT[i].trim()
      };
      items.push(it);
    }
    b.items = items;
    b.totalCents = this.totalCents();
    if (b.receivedCents === 0 && b.payState === '货款已付清') {
      b.receivedCents = b.totalCents;
    }
    b.updatedTs = Date.now();
    return b;
  }

  private doSave(): void {
    const b: Bill = this.buildBill();
    if (b.items.length === 0) {
      this.toast = '先填一行商品和价格';
      return;
    }
    const id: number = BillDb.saveBill(b);
    if (id <= 0) {
      this.toast = '保存失败，数据库还没准备好';
      return;
    }
    b.id = id;
    BillDb.saveShop(this.shop);
    this.onSaved(b, this.src.id === 0);
  }

  private doExport(): void {
    const b: Bill = this.buildBill();
    if (b.items.length === 0) {
      this.toast = '先填一行商品和价格';
      return;
    }
    // 导出前先落库，单据编号与历史对得上
    const id: number = BillDb.saveBill(b);
    if (id > 0) {
      b.id = id;
      BillDb.saveShop(this.shop);
    }
    this.onExport(b);
  }

  // ---------- 视图 ----------

  @Builder
  FieldInput(label: string, value: string, onText: (v: string) => void, ph: string = '') {
    Column({ space: 4 }) {
      Text(label).fontSize(FONT_SUB).fontColor(COL_SUB).width('100%')
      TextInput({ text: value, placeholder: ph.length > 0 ? ph : ('请输入' + label) })
        .fontSize(FONT_BODY)
        .height(40)
        .backgroundColor('#F7F8FA')
        .borderRadius(8)
        .border({ width: 1, color: COL_LINE })
        .onChange((v: string) => {
          onText(v);
        })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  TitleChip(t: string) {
    Text(t)
      .fontSize(FONT_SUB + 1)
      .fontColor(this.title === t ? Color.White : COL_TEXT)
      .backgroundColor(this.title === t ? COL_ACCENT : '#F2F3F5')
      .borderRadius(16)
      .padding({ left: 14, right: 14, top: 7, bottom: 7 })
      .onClick(() => {
        this.title = t;
        if (this.src.id === 0) {
          const no: string = BillDb.nextNo(billNoPrefix(t), this.bill.date);
          this.noText = no;
        }
      })
  }

  @Builder
  PayChip(t: string) {
    Text(t)
      .fontSize(FONT_SUB + 1)
      .fontColor(this.bill.payState === t ? Color.White : COL_TEXT)
      .backgroundColor(this.bill.payState === t ? COL_ACCENT : '#F2F3F5')
      .borderRadius(16)
      .padding({ left: 12, right: 12, top: 7, bottom: 7 })
      .onClick(() => {
        const b: Bill = BillEdit.clone(this.bill);
        b.payState = t;
        if (t === '货款已付清') {
          b.receivedCents = this.totalCents();
        }
        this.bill = b;
      })
  }

  @Builder
  RowEditor(i: number) {
    Column({ space: 8 }) {
      Row() {
        Text((i + 1).toString()).fontSize(FONT_SUB).fontColor(COL_SUB).width(20)
        TextInput({ text: this.nameT[i], placeholder: '商品名称' })
          .fontSize(FONT_BODY)
          .layoutWeight(1)
          .height(40)
          .backgroundColor('#F7F8FA')
          .borderRadius(8)
          .border({ width: 1, color: COL_LINE })
          .onChange((v: string) => {
            this.setRowText('name', i, v);
            this.queryProducts(v, i);
          })
        Text(this.amountC[i] > 0 ? fmtMoneyGroup(this.amountC[i]) : '0.00')
          .fontSize(FONT_BODY)
          .fontColor(COL_TEXT)
          .fontWeight(FontWeight.Medium)
          .width(88)
          .textAlign(TextAlign.End)
        Text('删')
          .fontSize(FONT_SUB)
          .fontColor(COL_SUB)
          .padding({ left: 6 })
          .onClick(() => {
            this.removeRow(i);
          })
      }
      .width('100%')

      // 商品候选
      if (this.activeRow === i && this.prodHints.length > 0) {
        Column() {
          ForEach(this.prodHints, (p: Product) => {
            Row() {
              Column({ space: 2 }) {
                Text(p.name).fontSize(FONT_BODY).fontColor(COL_TEXT)
                Text(('编号 ' + (p.code.length > 0 ? p.code : '-') + ' · ' + (p.spec.length > 0 ? p.spec : '无规格') +
                  ' · ' + (p.unit.length > 0 ? p.unit : '个') + ' · ' + fmtMoneyGroup(p.priceCents)).toString())
                  .fontSize(FONT_SUB)
                  .fontColor(COL_SUB)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Text('用').fontSize(FONT_SUB).fontColor(COL_ACCENT)
            }
            .width('100%')
            .padding({ top: 8, bottom: 8 })
            .onClick(() => {
              this.applyProduct(p, i);
            })
          })
        }
        .width('100%')
        .padding({ left: 20, right: 8 })
        .backgroundColor(COL_ACCENT_BG)
        .borderRadius(8)
      }

      Row({ space: 8 }) {
        TextInput({ text: this.codeT[i], placeholder: '编号' })
          .fontSize(FONT_SUB + 1).height(36).layoutWeight(1)
          .backgroundColor('#F7F8FA').borderRadius(8).border({ width: 1, color: COL_LINE })
          .onChange((v: string) => {
            this.setRowText('code', i, v);
          })
        TextInput({ text: this.specT[i], placeholder: '规格/型号' })
          .fontSize(FONT_SUB + 1).height(36).layoutWeight(1)
          .backgroundColor('#F7F8FA').borderRadius(8).border({ width: 1, color: COL_LINE })
          .onChange((v: string) => {
            this.setRowText('spec', i, v);
          })
      }
      .width('100%')

      Row({ space: 8 }) {
        TextInput({ text: this.unitT[i], placeholder: '单位' })
          .fontSize(FONT_SUB + 1).height(36).width(64)
          .backgroundColor('#F7F8FA').borderRadius(8).border({ width: 1, color: COL_LINE })
          .onChange((v: string) => {
            this.setRowText('unit', i, v);
          })
        TextInput({ text: this.qtyT[i], placeholder: '数量' })
          .fontSize(FONT_SUB + 1).height(36).layoutWeight(1).type(InputType.NUMBER_DECIMAL)
          .backgroundColor('#F7F8FA').borderRadius(8).border({ width: 1, color: COL_LINE })
          .onChange((v: string) => {
            this.setRowText('qty', i, v);
            this.recalc(i);
          })
        TextInput({ text: this.priceT[i], placeholder: '单价' })
          .fontSize(FONT_SUB + 1).height(36).layoutWeight(1).type(InputType.NUMBER_DECIMAL)
          .backgroundColor('#F7F8FA').borderRadius(8).border({ width: 1, color: COL_LINE })
          .onChange((v: string) => {
            this.setRowText('price', i, v);
            this.recalc(i);
          })
      }
      .width('100%')

      TextInput({ text: this.noteT[i], placeholder: '备注：尺寸 / 电压 / 质保等' })
        .fontSize(FONT_SUB + 1).height(36).width('100%')
        .backgroundColor('#F7F8FA').borderRadius(8).border({ width: 1, color: COL_LINE })
        .onChange((v: string) => {
          this.setRowText('note', i, v);
        })
    }
    .width('100%')
    .padding({ top: 10, bottom: 10 })
    .border({ width: { bottom: 1 }, color: COL_LINE })
  }

  private removeRow(i: number): void {
    if (this.rows() <= 1) {
      this.fillRows([]);
      return;
    }
    const splice = (arr: string[]): string[] => {
      const n: string[] = arr.slice();
      n.splice(i, 1);
      return n;
    };
    this.nameT = splice(this.nameT);
    this.codeT = splice(this.codeT);
    this.specT = splice(this.specT);
    this.unitT = splice(this.unitT);
    this.qtyT = splice(this.qtyT);
    this.priceT = splice(this.priceT);
    this.noteT = splice(this.noteT);
    const a: number[] = this.amountC.slice();
    a.splice(i, 1);
    this.amountC = a;
    this.prodHints = [];
    this.activeRow = -1;
  }

  private addRow(): void {
    const nT: string[] = this.nameT.slice();
    nT.push('');
    this.nameT = nT;
    const cT: string[] = this.codeT.slice();
    cT.push('');
    this.codeT = cT;
    const sT: string[] = this.specT.slice();
    sT.push('');
    this.specT = sT;
    const uT: string[] = this.unitT.slice();
    uT.push('');
    this.unitT = uT;
    const qT: string[] = this.qtyT.slice();
    qT.push('1');
    this.qtyT = qT;
    const pT: string[] = this.priceT.slice();
    pT.push('');
    this.priceT = pT;
    const oT: string[] = this.noteT.slice();
    oT.push('');
    this.noteT = oT;
    const aC: number[] = this.amountC.slice();
    aC.push(0);
    this.amountC = aC;
  }

  build() {
    Column() {
      // 顶部工具条
      Row() {
        Text('返回').fontSize(FONT_BODY).fontColor(COL_SUB).onClick(() => {
          this.onBack();
        })
        Text(this.src.id === 0 ? '新开一张单' : '编辑单据')
          .fontSize(FONT_BODY).fontColor(COL_TEXT).fontWeight(FontWeight.Medium)
          .layoutWeight(1).textAlign(TextAlign.Center)
        Text('保存').fontSize(FONT_BODY).fontColor(COL_ACCENT).fontWeight(FontWeight.Medium)
          .padding({ left: 18, right: 2, top: 8, bottom: 8 })
          .onClick(() => {
            this.doSave();
          })
      }
      .width('100%')
      .padding({ left: PAD, right: PAD, top: 10, bottom: 10 })
      .backgroundColor(COL_CARD)

      Scroll() {
        Column({ space: 12 }) {
          // ---- 单据标题与编号 ----
          Column({ space: 10 }) {
            Row({ space: 8 }) {
              ForEach(BILL_TITLES, (t: string) => {
                this.TitleChip(t)
              })
            }
            .width('100%')

            Row({ space: 10 }) {
              Column({ space: 4 }) {
                Text('单据编号').fontSize(FONT_SUB).fontColor(COL_SUB)
                Text(this.noText.length > 0 ? this.noText : '保存后自动生成')
                  .fontSize(FONT_BODY).fontColor(COL_TEXT)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Column({ space: 4 }) {
                Text('单据日期').fontSize(FONT_SUB).fontColor(COL_SUB)
                TextInput({ text: this.dateText })
                  .fontSize(FONT_BODY).height(36).width(130)
                  .backgroundColor('#F7F8FA').borderRadius(8).border({ width: 1, color: COL_LINE })
                  .onChange((v: string) => {
                    this.dateText = v;
                  })
              }
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')

            this.FieldInput('单据备注', this.bill.hdrNote, (v: string) => {
              const b: Bill = BillEdit.clone(this.bill);
              b.hdrNote = v;
              this.bill = b;
            }, '打在右上角，如：送货安装 / 自提')
          }
          .width('100%')
          .padding(PAD)
          .backgroundColor(COL_CARD)
          .borderRadius(RADIUS)

          // ---- 商家信息（可折叠） ----
          Column({ space: 10 }) {
            Row() {
              Text('我的店铺信息').fontSize(FONT_BODY).fontColor(COL_TEXT).fontWeight(FontWeight.Medium)
              Blank()
              Text(this.shopOpen ? '收起' : '展开修改').fontSize(FONT_SUB).fontColor(COL_ACCENT)
            }
            .width('100%')
            .onClick(() => {
              this.shopOpen = !this.shopOpen;
            })

            Text(this.shop.name.length > 0 ? (this.shop.name + ' · ' + this.shop.phone) : '还没填，填一次以后自动带出')
              .fontSize(FONT_SUB)
              .fontColor(COL_SUB)
              .width('100%')

            if (this.shopOpen) {
              this.FieldInput('公司名称', this.shop.name, (v: string) => {
                this.setShop((s: ShopInfo) => {
                  s.name = v;
                });
              })
              this.FieldInput('公司电话', this.shop.phone, (v: string) => {
                this.setShop((s: ShopInfo) => {
                  s.phone = v;
                });
              })
              this.FieldInput('展厅/仓库地址', this.shop.addr, (v: string) => {
                this.setShop((s: ShopInfo) => {
                  s.addr = v;
                });
              })
              Row({ space: 8 }) {
                Column() {
                  this.FieldInput('业务经理', this.shop.manager, (v: string) => {
                    this.setShop((s: ShopInfo) => {
                      s.manager = v;
                    });
                  })
                }.layoutWeight(1)

                Column() {
                  this.FieldInput('经理电话', this.shop.managerTel, (v: string) => {
                    this.setShop((s: ShopInfo) => {
                      s.managerTel = v;
                    });
                  })
                }.layoutWeight(1)
              }
              .width('100%')

              this.FieldInput('开单人', this.shop.salesman, (v: string) => {
                this.setShop((s: ShopInfo) => {
                  s.salesman = v;
                });
              })
              this.FieldInput('默认备注条款', this.shop.remark, (v: string) => {
                this.setShop((s: ShopInfo) => {
                  s.remark = v;
                });
              }, '如：定制产品一律不退货，质保三年')

              Row({ space: 8 }) {
                Column() {
                  this.FieldInput('收款卡号', this.shop.bankCard, (v: string) => {
                    this.setShop((s: ShopInfo) => {
                      s.bankCard = v;
                    });
                  }, '打在单据下方')
                }.layoutWeight(2)

                Column() {
                  this.FieldInput('收款户名', this.shop.accountName, (v: string) => {
                    this.setShop((s: ShopInfo) => {
                      s.accountName = v;
                    });
                  })
                }.layoutWeight(1)
              }
              .width('100%')
            }
          }
          .width('100%')
          .padding(PAD)
          .backgroundColor(COL_CARD)
          .borderRadius(RADIUS)

          // ---- 客户 ----
          Column({ space: 10 }) {
            Text('客户').fontSize(FONT_BODY).fontColor(COL_TEXT).fontWeight(FontWeight.Medium).width('100%')

            Column({ space: 4 }) {
              Text('购买单位').fontSize(FONT_SUB).fontColor(COL_SUB).width('100%')
              TextInput({ text: this.bill.buyer, placeholder: '客户名称，打过两次会自动提示' })
                .fontSize(FONT_BODY).height(40)
                .backgroundColor('#F7F8FA').borderRadius(8).border({ width: 1, color: COL_LINE })
                .onChange((v: string) => {
                  const b: Bill = BillEdit.clone(this.bill);
                  b.buyer = v;
                  this.bill = b;
                  this.queryCustomers(v);
                })
            }
            .width('100%')

            if (this.custHints.length > 0) {
              Column() {
                ForEach(this.custHints, (c: Customer) => {
                  Row() {
                    Column({ space: 2 }) {
                      Text(c.name).fontSize(FONT_BODY).fontColor(COL_TEXT)
                      Text((c.phone.length > 0 ? c.phone : '无电话') + ' · ' + (c.addr.length > 0 ? c.addr : '无地址'))
                        .fontSize(FONT_SUB).fontColor(COL_SUB)
                    }.alignItems(HorizontalAlign.Start).layoutWeight(1)

                    Text('用').fontSize(FONT_SUB).fontColor(COL_ACCENT)
                  }
                  .width('100%')
                  .padding({ top: 8, bottom: 8 })
                  .onClick(() => {
                    this.applyCustomer(c);
                  })
                })
              }
              .width('100%')
              .padding({ left: 10, right: 10 })
              .backgroundColor(COL_ACCENT_BG)
              .borderRadius(8)
            }

            this.FieldInput('购方手机', this.bill.buyerPhone, (v: string) => {
              const b: Bill = BillEdit.clone(this.bill);
              b.buyerPhone = v;
              this.bill = b;
            })
            this.FieldInput('购买地址', this.bill.buyerAddr, (v: string) => {
              const b: Bill = BillEdit.clone(this.bill);
              b.buyerAddr = v;
              this.bill = b;
            })
            this.FieldInput('收货人', this.bill.receiver, (v: string) => {
              const b: Bill = BillEdit.clone(this.bill);
              b.receiver = v;
              this.bill = b;
            })
          }
          .width('100%')
          .padding(PAD)
          .backgroundColor(COL_CARD)
          .borderRadius(RADIUS)

          // ---- 明细 ----
          Column({ space: 6 }) {
            Row() {
              Text('商品明细').fontSize(FONT_BODY).fontColor(COL_TEXT).fontWeight(FontWeight.Medium)
              Blank()
              Text('＋ 加一行').fontSize(FONT_SUB).fontColor(COL_ACCENT).onClick(() => {
                this.addRow();
              })
            }
            .width('100%')

            ForEach(this.nameT.map((_: string, i: number) => i), (i: number) => {
              this.RowEditor(i)
            }, (i: number) => i.toString() + '_' + this.rows().toString())
          }
          .width('100%')
          .padding(PAD)
          .backgroundColor(COL_CARD)
          .borderRadius(RADIUS)

          // ---- 结算 ----
          Column({ space: 10 }) {
            Row() {
              Text('合计').fontSize(FONT_BODY).fontColor(COL_TEXT)
              Blank()
              Text(fmtMoneyGroup(this.totalCents())).fontSize(FONT_BIG).fontColor(COL_TEXT)
                .fontWeight(FontWeight.Medium)
            }
            .width('100%')

            Text('大写：' + cnyUpper(this.totalCents())).fontSize(FONT_SUB).fontColor(COL_SUB).width('100%')

            Row({ space: 8 }) {
              this.PayChip('货款已付清')
              this.PayChip('已付定金')
              this.PayChip('有欠款')
            }
            .width('100%')

            Row({ space: 10 }) {
              Column({ space: 4 }) {
                Text('已付定金').fontSize(FONT_SUB).fontColor(COL_SUB)
                TextInput({ text: this.bill.depositCents > 0 ? fmtMoneyNoSymbol(this.bill.depositCents) : '' , placeholder: '0' })
                  .fontSize(FONT_BODY).height(36).type(InputType.NUMBER_DECIMAL)
                  .backgroundColor('#F7F8FA').borderRadius(8).border({ width: 1, color: COL_LINE })
                  .onChange((v: string) => {
                    const b: Bill = BillEdit.clone(this.bill);
                    b.depositCents = BillEdit.toCents(v);
                    this.bill = b;
                  })
              }.layoutWeight(1)

              Column({ space: 4 }) {
                Text('收款合计').fontSize(FONT_SUB).fontColor(COL_SUB)
                TextInput({ text: this.bill.receivedCents > 0 ? fmtMoneyNoSymbol(this.bill.receivedCents) : '', placeholder: '0' })
                  .fontSize(FONT_BODY).height(36).type(InputType.NUMBER_DECIMAL)
                  .backgroundColor('#F7F8FA').borderRadius(8).border({ width: 1, color: COL_LINE })
                  .onChange((v: string) => {
                    const b: Bill = BillEdit.clone(this.bill);
                    b.receivedCents = BillEdit.toCents(v);
                    this.bill = b;
                  })
              }.layoutWeight(1)

              Column({ space: 4 }) {
                Text('此前欠款').fontSize(FONT_SUB).fontColor(COL_SUB)
                TextInput({ text: this.bill.prevDebtCents > 0 ? fmtMoneyNoSymbol(this.bill.prevDebtCents) : '', placeholder: '0' })
                  .fontSize(FONT_BODY).height(36).type(InputType.NUMBER_DECIMAL)
                  .backgroundColor('#F7F8FA').borderRadius(8).border({ width: 1, color: COL_LINE })
                  .onChange((v: string) => {
                    const b: Bill = BillEdit.clone(this.bill);
                    b.prevDebtCents = BillEdit.toCents(v);
                    this.bill = b;
                  })
              }.layoutWeight(1)
            }
            .width('100%')
          }
          .width('100%')
          .padding(PAD)
          .backgroundColor(COL_CARD)
          .borderRadius(RADIUS)

          // ---- 备注条款 ----
          Column({ space: 6 }) {
            Text('备注条款（打印在单据下方）').fontSize(FONT_SUB).fontColor(COL_SUB).width('100%')
            TextArea({ text: this.bill.remark, placeholder: '例如：定制产品一律不退货，货款结清后发货' })
              .fontSize(FONT_SUB + 1)
              .height(90)
              .width('100%')
              .backgroundColor('#F7F8FA')
              .borderRadius(8)
              .border({ width: 1, color: COL_LINE })
              .onChange((v: string) => {
                const b: Bill = BillEdit.clone(this.bill);
                b.remark = v;
                this.bill = b;
              })
          }
          .width('100%')
          .padding(PAD)
          .backgroundColor(COL_CARD)
          .borderRadius(RADIUS)

          // ---- 底部动作 ----
          Row({ space: 12 }) {
            Button('保存')
              .layoutWeight(1)
              .height(46)
              .backgroundColor('#F2F3F5')
              .fontColor(COL_TEXT)
              .onClick(() => {
                this.doSave();
              })
            Button('保存并导出 PDF')
              .layoutWeight(2)
              .height(46)
              .backgroundColor(COL_ACCENT)
              .fontColor(Color.White)
              .onClick(() => {
                this.doExport();
              })
          }
          .width('100%')

          if (this.toast.length > 0) {
            Text(this.toast).fontSize(FONT_SUB).fontColor(COL_WARN).width('100%').textAlign(TextAlign.Center)
          }

          Blank().height(24)
        }
        .width('100%')
        .padding({ left: PAD, right: PAD, top: 12 })
      }
      .layoutWeight(1)
      .align(Alignment.Top)
      .width('100%')
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(COL_BG)
  }
}

/** 金额输入框里显示的纯数字（不带符号、不带千分位） */
function fmtMoneyNoSymbol(cents: number): string {
  const yuan: number = Math.floor(cents / 100);
  const fen: number = cents % 100;
  if (fen === 0) {
    return yuan.toString();
  }
  return yuan.toString() + '.' + (fen < 10 ? '0' + fen.toString() : fen.toString());
}
