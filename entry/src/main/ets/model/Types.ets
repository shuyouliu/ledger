/** 合伙人标识：动态成员 id（旧数据兼容 'A'/'B'） */
export type Member = string;

/** 流水类型：普通支出、普通收入、出资投入、内部转账 */
export type EntryKind = 'expense' | 'income' | 'capital' | 'transfer' | 'opening';

/** 首页视角：'ALL' 或某个成员 id */
export type ViewScope = string;

/** 全部账目的视角标识 */
export const SCOPE_ALL: string = 'ALL';

/** 合伙人：稳定 id + 显示名 */
export interface MemberInfo {
  id: string;
  name: string;
}

/**
 * 一条账目。金额一律用「分」存整数，避免浮点误差。
 */
export interface Entry {
  id: number;    // 递增编号，唯一
  cents: number; // 正数=收入/转入，负数=支出/转出
  cat: string;   // 分类名，来自 categories
  note: string;  // 备注，可空，可含空格
  ts: number;    // 发生时间（毫秒时间戳）
  member: Member;   // 归属/转出合伙人 id
  kind: EntryKind;  // 流水类型
  toMember?: Member; // 转账：转入合伙人 id；非转账为空串
  /** 标签，可多个；没打过标签为空数组或 undefined */
  tags?: string[];
}

/**
 * 落盘的整体结构。整个文件就是一份 JSON。
 */
export interface LedgerData {
  version: number;
  categories: string[];
  members: MemberInfo[];
  entries: Entry[];
  accounts: Account[];
  nextId: number;
  /** 用户是否已同意隐私政策，首次启动前为 false/缺省 */
  privacyAgreed?: boolean;
}

/**
 * 一本账目。多账本共用同一个存储文件，每本自带成员、分类、流水、账号。
 */
export interface Book {
  id: string;
  name: string;
  data: LedgerData;
}

/** 账目列表里展示用的摘要 */
export interface BookInfo {
  id: string;
  name: string;
  entryCount: number;
  accountCount: number;
  current: boolean;
}

/** 多账本落盘结构 */
export interface BooksFile {
  version: number;
  currentId: string;
  books: Book[];
  /** 单据与客户/商品档案；老备份没有这一段 */
  bills?: Object;
}

/** 某个分类的汇总 */
export interface CatSum {
  cat: string;
  income: number;  // 分
  expense: number; // 分，正数
  count: number;
}

/** 某个标签的汇总；一条账挂多个标签时，会在每个标签下各算一次 */
export interface TagSum {
  tag: string;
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

/** 按单一流水类型汇总（统计页筛选用） */
export interface KindSum {
  total: number;   // 分，取绝对值
  count: number;   // 笔数
}

/** 一段账目的支出概览指标（单位：分） */
export interface PeriodStats {
  expenseCount: number;   // 支出笔数
  incomeCount: number;    // 收入笔数
  avgExpense: number;     // 平均每笔支出
  dailyAvg: number;       // 日均支出（按有账天数）
  maxExpense: number;     // 最大单笔支出（正数，0=无支出）
  expenseDays: number;     // 有支出的天数
}

/** 单月收支趋势点 */
export interface MonthTrend {
  month: string;
  income: number;  // 分
  expense: number;  // 分，正数
  capital: number;  // 分，当月出资合计（正数）
  transfer: number; // 分，当月转账金额合计（正数，不分方向）
}

/** 按年度汇总 */
export interface YearSum {
  year: string;
  income: number;  // 分
  expense: number; // 分，正数
  net: number;     // 分，收入-支出
  count: number;
}

/** 账号状态变更历史一条 */
export interface AccountLog {
  ts: number;        // 时间戳
  action: string;    // 新建 / 卖出 / 退回
  note: string;      // 变更备注
  sold: boolean;     // 变更后是否已卖出
}

/** 一条账号信息 */
export interface Account {
  id: number;
  account: string;   // 账号
  password: string;  // 密码
  note: string;      // 备注
  sold: boolean;     // 卖状态：true=已卖(是) false=未卖(否)
  createdAt: number;
  logs: AccountLog[];
  cat?: string;      // 账号分类，可空
  tags?: string[];   // 账号标签
}

/** 账号批量导入结果 */
export interface ImportAccountsResult {
  added: number;     // 新增条数
  skipped: number;   // 因为账号重复被跳过的条数
}

/** 取一条账的标签，没打过标签返回空数组 */
export function entryTags(e: Entry): string[] {
  const t: string[] | undefined = e.tags;
  if (t === undefined) {
    return [];
  }
  return t;
}

/** 取一个账号的分类，老数据没有这个字段时返回空串 */
export function accountCat(a: Account): string {
  const c: string | undefined = a.cat;
  if (c === undefined || c === null) {
    return '';
  }
  return c;
}

/** 取一个账号的标签，老数据返回空数组 */
export function accountTags(a: Account): string[] {
  const t: string[] | undefined = a.tags;
  if (t === undefined || t === null) {
    return [];
  }
  return t;
}
