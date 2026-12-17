/**
 * 开单（报价单 / 销售单 / 送货单）的数据模型。
 * 版式与字段以纸质销售单为准：行号 / 商品编号 / 商品名称 / 单位 / 数量 / 单价 / 金额 / 备注。
 * 金额一律用「分」存整数，数量允许小数（米、公斤这类按量卖的）。
 */

/** 单据明细一行 */
export interface BillItem {
  seq: number;        // 行号，从 1 开始
  code: string;       // 商品编号
  name: string;       // 商品名称
  spec: string;       // 规格/型号，可空，打印时小字跟在名称后面
  unit: string;       // 单位：台 / 个 / 米
  qty: number;        // 数量，允许小数
  priceCents: number; // 单价（分）
  amountCents: number; // 金额（分）= 数量 * 单价，四舍五入
  note: string;       // 行备注：尺寸、电压、质保等
}

/** 一张单据 */
export interface Bill {
  id: number;          // 0 表示还没入库
  no: string;          // 单据编号，如 XS20261214001
  title: string;       // 单据标题：销售单 / 报价单 / 送货单
  date: number;        // 单据日期（毫秒时间戳，只用到年月日）
  shopName: string;    // 商家名称
  shopPhone: string;   // 商家电话
  shopAddr: string;    // 展厅 / 仓库地址
  manager: string;     // 业务经理
  managerTel: string;  // 业务经理电话
  salesman: string;    // 开单人
  buyer: string;       // 购买单位 / 客户名
  buyerPhone: string;  // 购方手机
  buyerAddr: string;   // 购买地址
  receiver: string;    // 收货人
  hdrNote: string;     // 抬头备注，如「送货安装」，打在编号那一栏
  bankCard: string;    // 收款卡号，打在备注区
  accountName: string; // 收款户名
  items: BillItem[];
  totalCents: number;   // 合计（分）
  depositCents: number; // 已付定金（分）
  receivedCents: number; // 收款合计（分）
  prevDebtCents: number; // 此前欠款（分）
  payState: string;     // 货款已付清 / 已付定金 / 有欠款
  remark: string;       // 页脚备注条款
  createdTs: number;
  updatedTs: number;
}

/** 列表用的轻量摘要 */
export interface BillSummary {
  id: number;
  no: string;
  title: string;
  date: number;
  buyer: string;
  totalCents: number;
  updatedTs: number;
}

/** 客户档案 */
export interface Customer {
  name: string;
  phone: string;
  addr: string;
  used: number;   // 开过几张单
  lastTs: number;
}

/** 商品档案：同名不同规格算两条 */
export interface Product {
  name: string;
  spec: string;
  code: string;
  unit: string;
  priceCents: number;
  note: string;
  used: number;
  lastTs: number;
}

/** 商家自己的信息，填一次以后自动带出 */
export interface ShopInfo {
  name: string;
  phone: string;
  addr: string;
  manager: string;
  managerTel: string;
  salesman: string;
  remark: string;
  bankCard: string;    // 收款卡号
  accountName: string; // 收款户名
}

/** 单据标题可选项 */
export const BILL_TITLES: string[] = ['销售单', '报价单', '送货单'];

/** 备份文件里承载单据的那一段，换手机整包搬过去 */
export interface BillArchive {
  bills: Bill[];
  customers: Customer[];
  products: Product[];
  shop: ShopInfo;
}

/** 编号前缀，按标题取 */
export function billNoPrefix(title: string): string {
  if (title === '报价单') {
    return 'BJ';
  }
  if (title === '送货单') {
    return 'SH';
  }
  return 'XS';
}

export function emptyShop(): ShopInfo {
  return {
    name: '', phone: '', addr: '', manager: '', managerTel: '', salesman: '', remark: '',
    bankCard: '', accountName: ''
  };
}

export function emptyItem(seq: number): BillItem {
  return { seq: seq, code: '', name: '', spec: '', unit: '', qty: 1, priceCents: 0, amountCents: 0, note: '' };
}

export function emptyBill(shop: ShopInfo): Bill {
  const now: number = Date.now();
  const b: Bill = {
    id: 0,
    no: '',
    title: '销售单',
    date: now,
    shopName: shop.name,
    shopPhone: shop.phone,
    shopAddr: shop.addr,
    manager: shop.manager,
    managerTel: shop.managerTel,
    salesman: shop.salesman,
    buyer: '',
    buyerPhone: '',
    buyerAddr: '',
    receiver: '',
    hdrNote: '',
    bankCard: shop.bankCard,
    accountName: shop.accountName,
    items: [emptyItem(1)],
    totalCents: 0,
    depositCents: 0,
    receivedCents: 0,
    prevDebtCents: 0,
    payState: '货款已付清',
    remark: shop.remark,
    createdTs: now,
    updatedTs: now
  };
  return b;
}
