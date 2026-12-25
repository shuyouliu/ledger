/** 一期的状态：待收 / 部分收 / 已收 / 作废 */
export type PresaleState = 'pending' | 'partial' | 'received' | 'void';

/** 预收款里的一期 */
export interface PresaleItem {
  /** 期号，从 1 开始 */
  seq: number;
  /** 应收日期（毫秒时间戳） */
  due: number;
  /** 这期应收金额，分，正数 */
  cents: number;
  state: PresaleState;
  /** 已收金额（分）：部分收款时小于 cents，收满等于 cents，未收为 0 */
  paid: number;
  /** 这期产生的收入流水 id 列表，撤销时按它逐条删掉 */
  entryList: number[];
  /** 最后一条流水 id，兼容老逻辑（其它状态为 0） */
  entryId: number;
}

/** 一张预收单 */
export interface Presale {
  id: number;
  /** 客户名，可空 */
  customer: string;
  note: string;
  /** 归属合伙人 */
  member: string;
  created: number;
  items: PresaleItem[];
}

/** 列表用的汇总：总额、已收、待收都由各期算出来，不单独存，避免对不上 */
export interface PresaleSummary {
  id: number;
  customer: string;
  note: string;
  member: string;
  /** 各期之和（不含作废） */
  total: number;
  /** 已收合计（含部分收款收到的部分） */
  received: number;
  /** 待收合计（含部分收款还差的余额） */
  pending: number;
  /** 最近一笔待收的日期，0 表示没有待收 */
  nextDue: number;
  pendingCount: number;
  itemCount: number;
}

export function stateLabel(s: PresaleState): string {
  if (s === 'received') {
    return '已收';
  }
  if (s === 'partial') {
    return '部分收';
  }
  if (s === 'void') {
    return '作废';
  }
  return '待收';
}

export function emptyItem(seq: number, due: number): PresaleItem {
  return { seq: seq, due: due, cents: 0, state: 'pending', paid: 0, entryList: [], entryId: 0 };
}

/** 这一期还差多少没收到（分） */
export function restOf(it: PresaleItem): number {
  const rest: number = it.cents - it.paid;
  return rest > 0 ? rest : 0;
}
