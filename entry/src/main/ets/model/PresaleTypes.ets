/** 一期的状态：待收 / 已收 / 作废 */
export type PresaleState = 'pending' | 'received' | 'void';

/** 预收款里的一期 */
export interface PresaleItem {
  /** 期号，从 1 开始 */
  seq: number;
  /** 应收日期（毫秒时间戳） */
  due: number;
  /** 这期金额，分，正数 */
  cents: number;
  state: PresaleState;
  /** 已收时对应的收入流水 id，其它状态为 0 */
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
  /** 已收合计 */
  received: number;
  /** 待收合计 */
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
  if (s === 'void') {
    return '作废';
  }
  return '待收';
}

export function emptyItem(seq: number, due: number): PresaleItem {
  return { seq: seq, due: due, cents: 0, state: 'pending', entryId: 0 };
}
