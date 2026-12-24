import { CatSum, Entry, entryTags, KindSum, MonthTrend, PeriodStats, PeriodSum, TagSum, ViewScope, YearSum } from './Types';
import { monthKey } from './Fmt';

/** 按标签过滤：tag 为空表示不筛；一条账有多个标签时，只要命中就算 */
export function filterTag(entries: Entry[], tag: string): Entry[] {
  if (tag.length === 0) {
    return entries;
  }
  const out: Entry[] = [];
  for (let i = 0; i < entries.length; i++) {
    const tags: string[] = entryTags(entries[i]);
    if (tags.indexOf(tag) >= 0) {
      out.push(entries[i]);
    }
  }
  return out;
}

/** 出现过的标签，按用得多的在前 */
export function allTagsOf(entries: Entry[]): string[] {
  const count: Map<string, number> = new Map<string, number>();
  for (let i = 0; i < entries.length; i++) {
    const tags: string[] = entryTags(entries[i]);
    for (let j = 0; j < tags.length; j++) {
      const t: string = tags[j];
      const old: number = count.get(t) === undefined ? 0 : count.get(t) as number;
      count.set(t, old + 1);
    }
  }
  const out: string[] = [];
  count.forEach((v: number, k: string) => {
    out.push(k);
  });
  out.sort((a: string, b: string): number => {
    const va: number = count.get(a) === undefined ? 0 : count.get(a) as number;
    const vb: number = count.get(b) === undefined ? 0 : count.get(b) as number;
    if (vb !== va) {
      return vb - va;
    }
    return a.localeCompare(b);
  });
  return out;
}

/**
 * 按标签汇总。一条账挂多个标签时会在每个标签下各算一次，
 * 所以各行相加会大于总数，界面要说明这一点。
 */
export function sumByTag(entries: Entry[], month: string): TagSum[] {
  const map: Map<string, TagSum> = new Map<string, TagSum>();
  for (let i = 0; i < entries.length; i++) {
    const e: Entry = entries[i];
    if (e.kind === 'opening') {
      continue;
    }
    if (month.length > 0 && monthKey(e.ts) !== month) {
      continue;
    }
    const tags: string[] = entryTags(e);
    for (let j = 0; j < tags.length; j++) {
      const key: string = tags[j];
      let s: TagSum | undefined = map.get(key);
      if (s === undefined) {
        s = { tag: key, income: 0, expense: 0, count: 0 };
        map.set(key, s);
      }
      s.count++;
      if (e.cents >= 0) {
        s.income += e.cents;
      } else {
        s.expense += -e.cents;
      }
    }
  }
  const out: TagSum[] = [];
  map.forEach((v: TagSum) => {
    out.push(v);
  });
  out.sort((a: TagSum, b: TagSum): number => {
    const va: number = a.income + a.expense;
    const vb: number = b.income + b.expense;
    if (vb !== va) {
      return vb - va;
    }
    return a.tag.localeCompare(b.tag);
  });
  return out;
}

/** 统计页的流水类型筛选：'all' 表示不筛（期初结转不进列表） */
export function filterKind(entries: Entry[], kind: string): Entry[] {
  const out: Entry[] = [];
  for (let i = 0; i < entries.length; i++) {
    const e: Entry = entries[i];
    if (e.kind === 'opening') {
      continue;
    }
    if (kind === 'all' || kind.length === 0 || e.kind === kind) {
      out.push(e);
    }
  }
  return out;
}

/**
 * 某段时间、某一种流水类型的合计与笔数。
 * 金额一律取绝对值：支出/转账本身存负数，展示时不该出现负号。
 */
export function sumKind(entries: Entry[], month: string, kind: string): KindSum {
  let total: number = 0;
  let count: number = 0;
  for (let i = 0; i < entries.length; i++) {
    const e: Entry = entries[i];
    if (e.kind === 'opening') {
      continue;
    }
    if (kind !== 'all' && kind.length > 0 && e.kind !== kind) {
      continue;
    }
    if (month.length > 0 && monthKey(e.ts) !== month) {
      continue;
    }
    total += Math.abs(e.cents);
    count++;
  }
  return { total: total, count: count };
}

/** 按视角过滤：ALL 不过滤；单视角时留自己的账，外加别人转给自己的那条转账 */
export function filterScope(entries: Entry[], scope: ViewScope): Entry[] {
  if (scope === 'ALL') {
    return entries;
  }
  const out: Entry[] = [];
  for (let i = 0; i < entries.length; i++) {
    const e: Entry = entries[i];
    if (e.member === scope || (e.kind === 'transfer' && e.toMember === scope)) {
      out.push(e);
    }
  }
  return out;
}

/**
 * 资金池余额：全部条目 cents 求和（单位：分）。
 * 口径：出资 +、收入 +、支出 -、转账按单条 -（钱被合伙人从池子取走）。
 * 这是「共用的钱还剩多少」，与看哪一位合伙人的视角无关。
 */
export function netBalance(entries: Entry[]): number {
  let net: number = 0;
  for (let i = 0; i < entries.length; i++) {
    net += entries[i].cents;
  }
  return net;
}

/**
 * 总余额（资金池）：出资 + 收入 - 支出，转账不计入。
 * 转账是合伙人之间的内部划转，钱没离开这个盘子，总额不变。
 */
export function poolBalance(entries: Entry[]): number {
  let net: number = 0;
  for (let i = 0; i < entries.length; i++) {
    const e: Entry = entries[i];
    if (e.kind !== 'transfer') {
      net += e.cents;
    }
  }
  return net;
}

/**
 * 某位合伙人的余额：自己的出资 + 自己的收入 - 自己的支出
 * + 别人转给他的 - 他转给别人的。
 * 视角余额之和恒等于总余额。
 */
export function memberBalance(entries: Entry[], member: string): number {
  let v: number = 0;
  for (let i = 0; i < entries.length; i++) {
    const e: Entry = entries[i];
    if (e.kind === 'transfer') {
      if (e.cents < 0) {
        if (e.member === member) {
          v += e.cents;
        }
        if (e.toMember === member) {
          v += -e.cents;
        }
      }
      continue;
    }
    if (e.member === member) {
      v += e.cents;
    }
  }
  return v;
}

/** 某成员收到的转账合计（正数，分） */
export function receivedOf(entries: Entry[], member: string): number {
  let sum: number = 0;
  for (let i = 0; i < entries.length; i++) {
    const e: Entry = entries[i];
    if (e.kind === 'transfer' && e.cents < 0 && e.toMember === member) {
      sum += -e.cents;
    }
  }
  return sum;
}

/** 累计出资：所有「出资」金额之和（正数，单位：分） */
export function capitalTotal(entries: Entry[]): number {
  let sum: number = 0;
  for (let i = 0; i < entries.length; i++) {
    const e: Entry = entries[i];
    if (e.kind === 'capital' && e.cents > 0) {
      sum += e.cents;
    }
  }
  return sum;
}

/** 某成员累计出资（正数，分） */
export function capitalOf(entries: Entry[], member: string): number {
  let sum: number = 0;
  for (let i = 0; i < entries.length; i++) {
    const e: Entry = entries[i];
    if (e.kind === 'capital' && e.cents > 0 && e.member === member) {
      sum += e.cents;
    }
  }
  return sum;
}

/** 某成员从池子里转出的累计（正数，分） */
export function takenOf(entries: Entry[], member: string): number {
  let sum: number = 0;
  for (let i = 0; i < entries.length; i++) {
    const e: Entry = entries[i];
    if (e.kind === 'transfer' && e.cents < 0 && e.member === member) {
      sum += -e.cents;
    }
  }
  return sum;
}

/** 列表用：按视角过滤。看某人时只留他自己的出资、自己的收支，
 *  外加「别人转给他的」那条转账（自己要转出去的也留着，否则余额对不上）。 */
export function filterScopeList(entries: Entry[], scope: ViewScope): Entry[] {
  return filterScope(entries, scope);
}

/** 一段账目的收入/支出/笔数。传空 month 表示不限月份。
 *  口径：只统计普通收入(income)与普通支出(expense)；出资(capital)、转账(transfer)不计入收支。 */
export function sumPeriod(entries: Entry[], month: string): PeriodSum {
  const out: PeriodSum = { income: 0, expense: 0, count: 0 };
  for (let i = 0; i < entries.length; i++) {
    const e: Entry = entries[i];
    if (month.length > 0 && monthKey(e.ts) !== month) {
      continue;
    }
    out.count++;
    if (e.kind === 'income' && e.cents >= 0) {
      out.income += e.cents;
    } else if (e.kind === 'expense' && e.cents < 0) {
      out.expense += -e.cents;
    } else {
      // 出资、转账不算收支笔数
      out.count--;
    }
  }
  return out;
}

/**
 * 按分类汇总。顺序按「花的钱 + 收的钱」从大到小，
 * 一眼看出哪个事件占大头。
 */
export function sumByCategory(entries: Entry[], month: string): CatSum[] {
  const map: Map<string, CatSum> = new Map<string, CatSum>();
  for (let i = 0; i < entries.length; i++) {
    const e: Entry = entries[i];
    if (month.length > 0 && monthKey(e.ts) !== month) {
      continue;
    }
    // 出资和转账不挂分类，也不该占据分类汇总的位置
    if (e.kind !== 'expense' && e.kind !== 'income') {
      continue;
    }
    const key: string = (e.cat.length > 0) ? e.cat : '未分类';
    let s: CatSum | undefined = map.get(key);
    if (s === undefined) {
      s = { cat: key, income: 0, expense: 0, count: 0 };
      map.set(key, s);
    }
    s.count++;
    if (e.kind === 'income' && e.cents >= 0) {
      s.income += e.cents;
    } else if (e.kind === 'expense' && e.cents < 0) {
      s.expense += -e.cents;
    }
  }
  const out: CatSum[] = [];
  map.forEach((v: CatSum) => {
    out.push(v);
  });
  out.sort((a: CatSum, b: CatSum): number => {
    const va: number = a.income + a.expense;
    const vb: number = b.income + b.expense;
    if (vb !== va) {
      return vb - va;
    }
    return a.cat.localeCompare(b.cat);
  });
  return out;
}

/** 出现过的月份，新的在前 */
export function allMonths(entries: Entry[]): string[] {
  const map: Map<string, number> = new Map<string, number>();
  for (let i = 0; i < entries.length; i++) {
    if (entries[i].kind === 'opening') {
      continue;
    }
    const k: string = monthKey(entries[i].ts);
    if (!map.has(k)) {
      map.set(k, 1);
    }
  }
  const out: string[] = [];
  map.forEach((v: number, k: string) => {
    out.push(k);
  });
  out.sort((a: string, b: string): number => b.localeCompare(a));
  return out;
}

/** "2026-12" -> "2025-11" / "2027-01" */
export function shiftMonth(month: string, delta: number): string {
  const m: RegExpExecArray | null = /^(\d{4})-(\d{2})$/.exec(month);
  if (m === null) {
    return month;
  }
  let y: number = Number.parseInt(m[1]);
  let mo: number = Number.parseInt(m[2]) + delta;
  while (mo < 1) {
    mo += 12;
    y--;
  }
  while (mo > 12) {
    mo -= 12;
    y++;
  }
  const ms: string = mo < 10 ? '0' + mo.toString() : mo.toString();
  return y.toString() + '-' + ms;
}

/** 这个月里某个分类的明细（新的在前） */
export function entriesOfCategory(entries: Entry[], cat: string, month: string): Entry[] {
  const out: Entry[] = [];
  for (let i = 0; i < entries.length; i++) {
    const e: Entry = entries[i];
    if (e.kind === 'opening') {
      continue;
    }
    if (month.length > 0 && monthKey(e.ts) !== month) {
      continue;
    }
    const key: string = (e.cat.length > 0) ? e.cat : '未分类';
    if (key === cat) {
      out.push(e);
    }
  }
  return out;
}

/** "2026-12" -> 当月 1 日 00:00 时间戳 */
function monthStartByKey(month: string): number {
  const m: RegExpExecArray | null = /^(\d{4})-(\d{2})$/.exec(month);
  if (m === null) {
    return 0;
  }
  return new Date(Number.parseInt(m[1]), Number.parseInt(m[2]) - 1, 1, 0, 0, 0, 0).getTime();
}

/** 指定月份之前所有记录的净额（期初余额，单位：分） */
export function openingBalance(entries: Entry[], month: string): number {
  const start: number = monthStartByKey(month);
  let net: number = 0;
  for (let i = 0; i < entries.length; i++) {
    const e: Entry = entries[i];
    if (start > 0 && e.ts < start) {
      net += e.cents;
    }
  }
  return net;
}

/** 指定月份之前的总余额（期初，单位：分）。转账不计入。 */
export function openingPool(entries: Entry[], month: string): number {
  const start: number = monthStartByKey(month);
  let net: number = 0;
  for (let i = 0; i < entries.length; i++) {
    const e: Entry = entries[i];
    if ((start > 0 && e.ts < start) && e.kind !== 'transfer') {
      net += e.cents;
    }
  }
  return net;
}

/** 指定月份之前某位合伙人的余额（期初，单位：分） */
export function openingMember(entries: Entry[], member: string, month: string): number {
  const start: number = monthStartByKey(month);
  let v: number = 0;
  for (let i = 0; i < entries.length; i++) {
    const e: Entry = entries[i];
    if (!(start > 0 && e.ts < start)) {
      continue;
    }
    if (e.kind === 'transfer') {
      if (e.cents < 0) {
        if (e.member === member) {
          v += e.cents;
        }
        if (e.toMember === member) {
          v += -e.cents;
        }
      }
      continue;
    }
    if (e.member === member) {
      v += e.cents;
    }
  }
  return v;
}

/** 取指定月份的明细；month 为空表示全部 */
export function entriesOfMonth(entries: Entry[], month: string): Entry[] {
  const out: Entry[] = [];
  for (let i = 0; i < entries.length; i++) {
    const e: Entry = entries[i];
    if (e.kind === 'opening') {
      continue;
    }
    if (month.length === 0 || monthKey(e.ts) === month) {
      out.push(e);
    }
  }
  return out;
}

/** 按年度汇总（新的年份在前） */
export function sumByYear(entries: Entry[]): YearSum[] {
  const map: Map<string, YearSum> = new Map<string, YearSum>();
  for (let i = 0; i < entries.length; i++) {
    const e: Entry = entries[i];
    if (e.kind === 'opening') {
      continue;
    }
    const y: string = new Date(e.ts).getFullYear().toString();
    let s: YearSum | undefined = map.get(y);
    if (s === undefined) {
      s = { year: y, income: 0, expense: 0, net: 0, count: 0 };
      map.set(y, s);
    }
    s.count++;
    if (e.kind === 'income' && e.cents >= 0) {
      s.income += e.cents;
    } else if (e.kind === 'expense' && e.cents < 0) {
      s.expense += -e.cents;
    } else {
      // 出资、转账不计入收支，也不算收支笔数，和上面的收入/支出口径一致
      s.count--;
    }
  }
  const out: YearSum[] = [];
  map.forEach((v: YearSum) => {
    // 年度净额口径 = 收入 - 支出；出资、转账、归档结转都不进这个数
    v.net = v.income - v.expense;
    out.push(v);
  });
  out.sort((a: YearSum, b: YearSum): number => b.year.localeCompare(a.year));
  return out;
}

/** 一段账目的支出概览：平均每笔、日均、最大单笔、有支出天数 */
export function periodStats(entries: Entry[], month: string): PeriodStats {
  let expenseCount: number = 0;
  let incomeCount: number = 0;
  let expenseTotal: number = 0;
  let maxExpense: number = 0;
  const days: Map<string, number> = new Map<string, number>();
  for (let i = 0; i < entries.length; i++) {
    const e: Entry = entries[i];
    if (month.length > 0 && monthKey(e.ts) !== month) {
      continue;
    }
    if (e.kind === 'opening') {
      continue;
    }
    if (e.kind === 'income' && e.cents >= 0) {
      incomeCount++;
    } else if (e.kind === 'expense' && e.cents < 0) {
      expenseCount++;
      const abs: number = -e.cents;
      expenseTotal += abs;
      if (abs > maxExpense) {
        maxExpense = abs;
      }
      const dayKey: string = new Date(e.ts).toDateString();
      if (!days.has(dayKey)) {
        days.set(dayKey, 1);
      }
    }
  }
  const expenseDays: number = days.size;
  return {
    expenseCount,
    incomeCount,
    avgExpense: expenseCount > 0 ? Math.round(expenseTotal / expenseCount) : 0,
    dailyAvg: expenseDays > 0 ? Math.round(expenseTotal / expenseDays) : 0,
    maxExpense,
    expenseDays
  };
}

/** 最近 n 个月的收支趋势（新月在前，旧月在后），无账月份补 0 */
export function monthlyTrend(entries: Entry[], n: number): MonthTrend[] {
  const keys: string[] = [];
  let cur: string = monthKey(Date.now());
  for (let i = 0; i < n; i++) {
    keys.unshift(cur);
    cur = shiftMonth(cur, -1);
  }
  const map: Map<string, MonthTrend> = new Map<string, MonthTrend>();
  for (let i = 0; i < keys.length; i++) {
    map.set(keys[i], { month: keys[i], income: 0, expense: 0, capital: 0, transfer: 0 });
  }
  for (let i = 0; i < entries.length; i++) {
    const e: Entry = entries[i];
    const k: string = monthKey(e.ts);
    const s: MonthTrend | undefined = map.get(k);
    if (s === undefined) {
      continue;
    }
    if (e.kind === 'income' && e.cents >= 0) {
      s.income += e.cents;
    } else if (e.kind === 'expense' && e.cents < 0) {
      s.expense += -e.cents;
    } else if (e.kind === 'capital') {
      s.capital += Math.abs(e.cents);
    } else if (e.kind === 'transfer') {
      s.transfer += Math.abs(e.cents);
    }
  }
  const out: MonthTrend[] = [];
  map.forEach((v: MonthTrend) => {
    out.push(v);
  });
  // 上面的插入顺序是旧月在前，列表要新月在上，倒过来
  out.reverse();
  return out;
}
