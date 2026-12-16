/**
 * 输入行解析与各种格式化。规则固定成一条：
 *   [+|-]金额 [备注……]
 * 金额后面整段都是备注（可以带空格），分类由界面上单独选。
 */

export interface ParseResult {
  ok: boolean;
  cents: number;
  note: string;
  err: string;
}

/** 金额上限：一千万元，防止手滑多按几个 0 */
const MAX_CENTS: number = 10000000 * 100;

export function parseInput(text: string): ParseResult {
  const t: string = text.trim();
  if (t.length === 0) {
    return { ok: false, cents: 0, note: '', err: '先输个金额，比如 -1000 买菜' };
  }
  // 开头是符号+数字，前面允许有空格和 ¥
  const m: RegExpExecArray | null = /^([+\-]?)\s*[¥￥]?\s*(\d+(?:\.\d{1,2})?)/.exec(t);
  if (m === null) {
    return { ok: false, cents: 0, note: '', err: '开头要写金额，比如 +100 或 -1000' };
  }
  const val: number = Number.parseFloat(m[2]);
  if (!(val > 0)) {
    return { ok: false, cents: 0, note: '', err: '金额要大于 0' };
  }
  const cents: number = Math.round(val * 100);
  if (cents > MAX_CENTS) {
    return { ok: false, cents: 0, note: '', err: '金额太大了' };
  }
  // 没写符号按支出算，符合记账习惯
  const sign: number = (m[1] === '+') ? 1 : -1;
  // 金额与备注之间用空格、逗号、顿号、分号、冒号都能分开，分隔符不留进备注
  const note: string = t.substring(m[0].length).replace(/^[\s,，、;；:：]+/, '');
  return { ok: true, cents: sign * cents, note: note, err: '' };
}

function pad2(n: number): string {
  return n < 10 ? '0' + n.toString() : n.toString();
}

/** 带符号的金额，列表里用：+100 / -1000.50 */
export function fmtSigned(cents: number): string {
  const neg: boolean = cents < 0;
  const abs: number = Math.abs(cents);
  const yuan: number = Math.floor(abs / 100);
  const fen: number = abs % 100;
  let s: string = yuan.toString();
  if (fen > 0) {
    s += '.' + pad2(fen);
  }
  return (neg ? '-' : '+') + s;
}

/** 不带符号的金额，合计用：1234.56 */
export function fmtPlain(cents: number): string {
  const neg: boolean = cents < 0;
  const abs: number = Math.abs(cents);
  const yuan: number = Math.floor(abs / 100);
  const fen: number = abs % 100;
  let s: string = neg ? '-' : '';
  s += yuan.toString();
  if (fen > 0) {
    s += '.' + pad2(fen);
  }
  return s;
}

/** 2026-12-08 */
export function fmtDay(ts: number): string {
  const d: Date = new Date(ts);
  return d.getFullYear().toString() + '-' + pad2(d.getMonth() + 1) + '-' + pad2(d.getDate());
}

/** 14:05 */
export function fmtTime(ts: number): string {
  const d: Date = new Date(ts);
  return pad2(d.getHours()) + ':' + pad2(d.getMinutes());
}

/** 2026-12-08 14:05 */
export function fmtDateTime(ts: number): string {
  return fmtDay(ts) + ' ' + fmtTime(ts);
}

/** 2026-12 */
export function monthKey(ts: number): string {
  const d: Date = new Date(ts);
  return d.getFullYear().toString() + '-' + pad2(d.getMonth() + 1);
}

/** 今天 / 昨天 / 2026-12-08 */
export function fmtDayLabel(ts: number): string {
  const now: Date = new Date();
  const today: number = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
  const target: Date = new Date(ts);
  const day: number = new Date(target.getFullYear(), target.getMonth(), target.getDate()).getTime();
  const diff: number = Math.round((today - day) / 86400000);
  if (diff === 0) {
    return '今天';
  }
  if (diff === 1) {
    return '昨天';
  }
  return fmtDay(ts);
}

/** 把 "2026-12-08 14:05" 解析回时间戳，失败返回 -1 */
export function parseDateTimeText(s: string): number {
  const m: RegExpExecArray | null =
    /^(\d{4})-(\d{1,2})-(\d{1,2})[ T](\d{1,2}):(\d{1,2})$/.exec(s.trim());
  if (m === null) {
    return -1;
  }
  const y: number = Number.parseInt(m[1]);
  const mo: number = Number.parseInt(m[2]);
  const d: number = Number.parseInt(m[3]);
  const h: number = Number.parseInt(m[4]);
  const mi: number = Number.parseInt(m[5]);
  if (mo < 1 || mo > 12 || d < 1 || d > 31 || h > 23 || mi > 59) {
    return -1;
  }
  const dt: Date = new Date(y, mo - 1, d, h, mi, 0, 0);
  // 2 月 31 号这种会被 Date 自动进位，回读不一致就当作非法
  if (dt.getFullYear() !== y || dt.getMonth() !== mo - 1 || dt.getDate() !== d) {
    return -1;
  }
  return dt.getTime();
}
