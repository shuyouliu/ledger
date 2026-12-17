/**
 * 开单里用到的格式化：金额大写、数量、日期文本。
 */

const DIGIT: string[] = ['零', '壹', '贰', '叁', '肆', '伍', '陆', '柒', '捌', '玖'];
const UNIT4: string[] = ['', '拾', '佰', '仟'];
const BIG: string[] = ['', '万', '亿', '万亿'];

function pad2(n: number): string {
  return n < 10 ? '0' + n.toString() : n.toString();
}

/** 9999 以内的一节转大写；返回空串表示这一节全是零 */
function secToCn(sec: number): string {
  let s: string = '';
  let zero: boolean = false;
  let unitPos: number = 0;
  let n: number = sec;
  while (n > 0) {
    const d: number = n % 10;
    if (d === 0) {
      zero = true;
    } else {
      if (zero && s.length > 0) {
        s = DIGIT[0] + s;
      }
      zero = false;
      s = DIGIT[d] + UNIT4[unitPos] + s;
    }
    unitPos++;
    n = Math.floor(n / 10);
  }
  return s;
}

/**
 * 金额大写：2980 → 贰仟玖佰捌拾元整；1234.56 → 壹仟贰佰叁拾肆元伍角陆分。
 * 单据上「总计（大写）」这一栏用。
 */
export function cnyUpper(cents: number): string {
  const neg: boolean = cents < 0;
  let abs: number = Math.abs(Math.round(cents));
  const fen: number = abs % 100;
  const yuan: number = Math.floor(abs / 100);
  abs = yuan;
  let intPart: string = '';
  if (yuan === 0) {
    intPart = '零';
  } else {
    const secs: number[] = [];
    let n: number = yuan;
    while (n > 0) {
      secs.push(n % 10000);
      n = Math.floor(n / 10000);
    }
    for (let i = secs.length - 1; i >= 0; i--) {
      const sec: number = secs[i];
      const cn: string = secToCn(sec);
      if (cn.length === 0) {
        // 整节为零：节与节之间补一个零，末尾不补
        if (intPart.length > 0 && i > 0) {
          intPart += DIGIT[0];
        }
        continue;
      }
      // 本节不足四位且前面已有内容，需要补零（如 壹万零贰佰）
      if (intPart.length > 0 && sec < 1000 && !intPart.endsWith(DIGIT[0])) {
        intPart += DIGIT[0];
      }
      intPart += cn + BIG[i];
    }
  }
  let s: string = intPart + '元';
  const jiao: number = Math.floor(fen / 10);
  const f: number = fen % 10;
  if (fen === 0) {
    s += '整';
  } else {
    if (jiao > 0) {
      s += DIGIT[jiao] + '角';
    } else if (f > 0) {
      s += DIGIT[0];
    }
    if (f > 0) {
      s += DIGIT[f] + '分';
    }
  }
  return (neg ? '负' : '') + s;
}

/** 数量：1 → 1，1.5 → 1.5，2.00 → 2 */
export function fmtQty(q: number): string {
  if (Math.abs(q - Math.round(q)) < 0.0001) {
    return Math.round(q).toString();
  }
  let s: string = q.toFixed(2);
  if (s.endsWith('0')) {
    s = s.substring(0, s.length - 1);
  }
  return s;
}

/** 2026年12月14日 */
export function fmtCnDate(ts: number): string {
  const d: Date = new Date(ts);
  return d.getFullYear().toString() + '年' + (d.getMonth() + 1).toString() + '月' + d.getDate().toString() + '日';
}

/** 2026-12-14 */
export function fmtIsoDate(ts: number): string {
  const d: Date = new Date(ts);
  return d.getFullYear().toString() + '-' + pad2(d.getMonth() + 1) + '-' + pad2(d.getDate());
}

/** 把 "2026-12-14" 解析成当天 0 点时间戳，非法返回 -1 */
export function parseIsoDate(s: string): number {
  const m: RegExpExecArray | null = /^(\d{4})-(\d{1,2})-(\d{1,2})$/.exec(s.trim());
  if (m === null) {
    return -1;
  }
  const y: number = Number.parseInt(m[1]);
  const mo: number = Number.parseInt(m[2]);
  const d: number = Number.parseInt(m[3]);
  if (mo < 1 || mo > 12 || d < 1 || d > 31) {
    return -1;
  }
  const dt: Date = new Date(y, mo - 1, d, 12, 0, 0, 0);
  if (dt.getFullYear() !== y || dt.getMonth() !== mo - 1 || dt.getDate() !== d) {
    return -1;
  }
  return dt.getTime();
}

/** 单据列表上的金额：2,980.00 */
export function fmtMoneyGroup(cents: number): string {
  const neg: boolean = cents < 0;
  const abs: number = Math.abs(cents);
  const yuan: string = Math.floor(abs / 100).toString();
  const fen: number = abs % 100;
  let out: string = '';
  let cnt: number = 0;
  for (let i = yuan.length - 1; i >= 0; i--) {
    out = yuan.charAt(i) + out;
    cnt++;
    if (cnt % 3 === 0 && i > 0) {
      out = ',' + out;
    }
  }
  return (neg ? '-' : '') + out + '.' + pad2(fen);
}
