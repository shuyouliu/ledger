import { CatSum, Entry, PeriodSum } from './Types';
import { monthKey } from './Fmt';

/** 一段账目的收入/支出/笔数。传空 month 表示不限月份。 */
export function sumPeriod(entries: Entry[], month: string): PeriodSum {
  const out: PeriodSum = { income: 0, expense: 0, count: 0 };
  for (let i = 0; i < entries.length; i++) {
    const e: Entry = entries[i];
    if (month.length > 0 && monthKey(e.ts) !== month) {
      continue;
    }
    out.count++;
    if (e.cents >= 0) {
      out.income += e.cents;
    } else {
      out.expense += -e.cents;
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
    const key: string = (e.cat.length > 0) ? e.cat : '未分类';
    let s: CatSum | undefined = map.get(key);
    if (s === undefined) {
      s = { cat: key, income: 0, expense: 0, count: 0 };
      map.set(key, s);
    }
    s.count++;
    if (e.cents >= 0) {
      s.income += e.cents;
    } else {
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
