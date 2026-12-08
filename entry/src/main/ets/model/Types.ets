/**
 * 一条账目。金额一律用「分」存整数，避免浮点误差。
 */
export interface Entry {
  id: number;    // 递增编号，唯一
  cents: number; // 正数=收入，负数=支出
  cat: string;   // 分类名，来自 categories
  note: string;  // 备注，可空，可含空格
  ts: number;    // 发生时间（毫秒时间戳）
}

/**
 * 落盘的整体结构。整个文件就是一份 JSON。
 */
export interface LedgerData {
  version: number;
  categories: string[];
  entries: Entry[];
  nextId: number;
}

/** 某个分类的汇总 */
export interface CatSum {
  cat: string;
  income: number;  // 分
  expense: number; // 分，正数
  count: number;
}

/** 某段时间（全部 / 某月）的汇总 */
export interface PeriodSum {
  income: number;  // 分
  expense: number; // 分，正数
  count: number;
}
