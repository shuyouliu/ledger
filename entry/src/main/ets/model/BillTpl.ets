import { fileIo } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';

/**
 * 单据版式模板：只放一组几何参数，App 按它排版。
 * 上架后要改版式，换一个模板文件导入即可，不用重新发版。
 * 模板文件是 JSON；表格底图可以内嵌成 base64（bgImg），导入时单独落成 tpl_bg.png。
 * 字段含义与 tu/gen_bill_bg_241.py 对齐：bg 的 xywh 必须和表格线图严格一致。
 */
export interface BillTpl {
  v: number;
  name: string;
  pageW: number;
  pageH: number;
  titleY: number;
  titleSize: number;
  infoX: number[];
  infoY: number;
  infoDy: number;
  labelW: number;
  infoSize: number;
  headTop: number;
  headH: number;
  rowTop: number;
  rowH: number;
  rows: number;
  headSize: number;
  sumTop: number;
  sumH: number;
  setTop: number;
  setH: number;
  cols: number[];
  seg: number[];
  noteTop: number;
  noteSize: number;
  noteLead: number;
  noteMaxLines: number;
  bgX: number;
  bgY: number;
  bgW: number;
  bgH: number;
  bgImg: string;
}

export class BillTpls {
  private static cached: BillTpl | null = null;

  static jsonPath(ctx: common.UIAbilityContext): string {
    return ctx.filesDir + '/bill_tpl.json';
  }

  static bgPath(ctx: common.UIAbilityContext): string {
    return ctx.filesDir + '/tpl_bg.png';
  }

  /** 出厂版式：241x140 二联纸，7 行明细 */
  static def(): BillTpl {
    const t: BillTpl = {
      v: 1,
      name: '241×140 二联纸',
      pageW: 683.15,
      pageH: 396.85,
      titleY: 9,
      titleSize: 14,
      infoX: [34, 258, 470],
      infoY: 35,
      infoDy: 15,
      labelW: 44,
      infoSize: 7.5,
      headTop: 79,
      headH: 18,
      rowTop: 97,
      rowH: 24,
      rows: 7,
      headSize: 8,
      sumTop: 265,
      sumH: 21,
      setTop: 286,
      setH: 21,
      cols: [34, 62, 130, 250, 280, 312, 360, 425, 649],
      seg: [34, 150, 320, 440, 570, 649],
      noteTop: 314,
      noteSize: 7,
      noteLead: 9.5,
      noteMaxLines: 2,
      bgX: 34,
      bgY: 79,
      bgW: 615,
      bgH: 228,
      bgImg: ''
    };
    return t;
  }

  /** 当前生效的模板：沙箱里有合法模板用它，否则出厂版式 */
  static current(ctx: common.UIAbilityContext): BillTpl {
    const hit: BillTpl | null = BillTpls.cached;
    if (hit !== null) {
      return hit;
    }
    const p: string = BillTpls.jsonPath(ctx);
    try {
      if (fileIo.accessSync(p)) {
        const t: BillTpl = BillTpls.merge(JSON.parse(BillTpls.readText(p)) as BillTpl);
        BillTpls.cached = t;
        return t;
      }
    } catch (err) {
      hilog.error(0x0000, 'BillTpl', 'load failed, fallback to default');
    }
    const d: BillTpl = BillTpls.def();
    BillTpls.cached = d;
    return d;
  }

  /** 校验：只挑必须项，错就整份不用，避免半对不对把单据打歪 */
  static validate(src: BillTpl): string {
    if (src === null || src === undefined) {
      return '文件不是模板';
    }
    if (src.v !== 1) {
      return '模板版本不对（读到 v=' + String(src.v) + '），需要 v=1';
    }
    if (!(src.pageW > 200 && src.pageW < 3000) || !(src.pageH > 100 && src.pageH < 3000)) {
      return '页面尺寸不合法';
    }
    if (!(src.rows >= 1 && src.rows <= 20)) {
      return '每页行数不合法（1-20）';
    }
    const cols: number[] = src.cols;
    if (cols === null || cols === undefined || cols.length !== 9) {
      return '表格列数必须是 9 段';
    }
    const seg: number[] = src.seg;
    if (seg === null || seg === undefined || seg.length !== 6) {
      return '结算行必须是 6 段';
    }
    const ix: number[] = src.infoX;
    if (ix === null || ix === undefined || ix.length !== 3) {
      return '抬头必须是 3 栏';
    }
    return '';
  }

  /** 缺失项用出厂值补齐，数值不合法的整项忽略 */
  private static merge(src: BillTpl): BillTpl {
    const t: BillTpl = BillTpls.def();
    if (typeof src.name === 'string' && src.name.length > 0) {
      t.name = src.name;
    }
    t.pageW = BillTpls.pick(src.pageW, t.pageW);
    t.pageH = BillTpls.pick(src.pageH, t.pageH);
    t.titleY = BillTpls.pick(src.titleY, t.titleY);
    t.titleSize = BillTpls.pick(src.titleSize, t.titleSize);
    t.infoY = BillTpls.pick(src.infoY, t.infoY);
    t.infoDy = BillTpls.pick(src.infoDy, t.infoDy);
    t.labelW = BillTpls.pick(src.labelW, t.labelW);
    t.infoSize = BillTpls.pick(src.infoSize, t.infoSize);
    t.headTop = BillTpls.pick(src.headTop, t.headTop);
    t.headH = BillTpls.pick(src.headH, t.headH);
    t.rowTop = BillTpls.pick(src.rowTop, t.rowTop);
    t.rowH = BillTpls.pick(src.rowH, t.rowH);
    t.rows = Math.round(BillTpls.pick(src.rows, t.rows));
    t.headSize = BillTpls.pick(src.headSize, t.headSize);
    t.sumTop = BillTpls.pick(src.sumTop, t.sumTop);
    t.sumH = BillTpls.pick(src.sumH, t.sumH);
    t.setTop = BillTpls.pick(src.setTop, t.setTop);
    t.setH = BillTpls.pick(src.setH, t.setH);
    t.noteTop = BillTpls.pick(src.noteTop, t.noteTop);
    t.noteSize = BillTpls.pick(src.noteSize, t.noteSize);
    t.noteLead = BillTpls.pick(src.noteLead, t.noteLead);
    t.noteMaxLines = Math.round(BillTpls.pick(src.noteMaxLines, t.noteMaxLines));
    t.bgX = BillTpls.pick(src.bgX, t.bgX);
    t.bgY = BillTpls.pick(src.bgY, t.bgY);
    t.bgW = BillTpls.pick(src.bgW, t.bgW);
    t.bgH = BillTpls.pick(src.bgH, t.bgH);
    const cols: number[] = src.cols;
    if (cols !== null && cols !== undefined && cols.length === 9) {
      t.cols = cols;
    }
    const seg: number[] = src.seg;
    if (seg !== null && seg !== undefined && seg.length === 6) {
      t.seg = seg;
    }
    const ix: number[] = src.infoX;
    if (ix !== null && ix !== undefined && ix.length === 3) {
      t.infoX = ix;
    }
    return t;
  }

  private static pick(v: number, def: number): number {
    if (typeof v === 'number' && !Number.isNaN(v)) {
      return v;
    }
    return def;
  }

  /** 导入模板：成功返回 "OK:名字"，失败返回 "ERR:原因" */
  static importFrom(ctx: common.UIAbilityContext, uri: string): string {
    let txt: string = '';
    try {
      // picker 给的是 uri，openSync 直接认，不要转 path，转了在部分机型上打不开
      txt = BillTpls.readText(uri);
    } catch (err) {
      return 'ERR:读不到文件';
    }
    let raw: BillTpl | null = null;
    try {
      raw = JSON.parse(txt) as BillTpl;
    } catch (err) {
      return 'ERR:不是合法 JSON';
    }
    if (raw === null || raw === undefined) {
      return 'ERR:文件是空的';
    }
    const bad: string = BillTpls.validate(raw);
    if (bad.length > 0) {
      return 'ERR:' + bad;
    }
    const t: BillTpl = BillTpls.merge(raw);
    // 底图：模板自带就换掉，没带就把旧的删掉，免得用错图
    const bgDst: string = BillTpls.bgPath(ctx);
    try {
      if (typeof raw.bgImg === 'string' && raw.bgImg.length > 0) {
        const data: Uint8Array = new util.Base64Helper().decodeSync(raw.bgImg);
        BillTpls.writeBytes(bgDst, data);
      } else if (fileIo.accessSync(bgDst)) {
        fileIo.unlinkSync(bgDst);
      }
    } catch (err) {
      return 'ERR:底图解析失败';
    }
    t.bgImg = '';
    try {
      BillTpls.writeText(BillTpls.jsonPath(ctx), JSON.stringify(t));
    } catch (err) {
      return 'ERR:保存失败';
    }
    BillTpls.cached = t;
    return 'OK:' + t.name;
  }

  /** 恢复出厂版式 */
  static reset(ctx: common.UIAbilityContext): void {
    try {
      const p: string = BillTpls.jsonPath(ctx);
      if (fileIo.accessSync(p)) {
        fileIo.unlinkSync(p);
      }
      const b: string = BillTpls.bgPath(ctx);
      if (fileIo.accessSync(b)) {
        fileIo.unlinkSync(b);
      }
    } catch (err) {
      hilog.error(0x0000, 'BillTpl', 'reset failed');
    }
    BillTpls.cached = BillTpls.def();
  }

  /** 模板自带底图的落盘路径；没有就返回空串，调用方退回内置底图 */
  static customBg(ctx: common.UIAbilityContext): string {
    const p: string = BillTpls.bgPath(ctx);
    try {
      if (fileIo.accessSync(p)) {
        return p;
      }
    } catch (err) {
    }
    return '';
  }

  private static readText(path: string): string {
    const f = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
    const size: number = fileIo.statSync(f.fd).size;
    const buf: ArrayBuffer = new ArrayBuffer(size);
    const read: number = fileIo.readSync(f.fd, buf);
    fileIo.closeSync(f);
    const bytes: Uint8Array = new Uint8Array(buf.slice(0, read));
    return util.TextDecoder.create('utf-8', { fatal: false }).decodeWithStream(bytes, { stream: false });
  }

  private static writeText(path: string, text: string): void {
    const f = fileIo.openSync(path,
      fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
    try {
      const bytes: Uint8Array = util.TextEncoder.create('utf-8').encodeInto(text);
      fileIo.writeSync(f.fd, bytes.buffer);
      fileIo.fsyncSync(f.fd);
    } finally {
      fileIo.closeSync(f);
    }
  }

  private static writeBytes(path: string, data: Uint8Array): void {
    const f = fileIo.openSync(path,
      fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
    try {
      fileIo.writeSync(f.fd, data.buffer);
      fileIo.fsyncSync(f.fd);
    } finally {
      fileIo.closeSync(f);
    }
  }
}
