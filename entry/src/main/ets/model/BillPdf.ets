import { pdfService } from '@kit.PDFKit';
import { systemShare } from '@kit.ShareKit';
import { fileIo, fileUri, picker } from '@kit.CoreFileKit';
import { common, Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Bill, BillItem } from './BillTypes';
import { cnyUpper, fmtIsoDate, fmtQty, fmtMoneyGroup } from './BillFmt';

/**
 * 单据 PDF：A4 横版 842x595 点，版式对齐纸质销售单（标题只打商行名，表格外框里带合计行与结算行）。
 * 表格线来自打包的底板图 bill_a4.png（300dpi 3510x2480），文字全部是 PDF 矢量字。
 * 坐标与 tu/gen_bill_bg_land.py 里的常量一一对应，改一处必须同时改另一处。
 */
const PAGE_W: number = 842;
const PAGE_H: number = 595;
const PAGE_L: number = 40;
const PAGE_R: number = 802;
const TITLE_Y: number = 26;
const INFO_Y: number = 58;
const INFO_DY: number = 16;
const HEAD_TOP: number = 108;
const HEAD_H: number = 23;
const ROW_TOP: number = 131;
const ROW_H: number = 23;
const ROWS_PER_PAGE: number = 4;
const SUM_TOP: number = 223;
const SET_TOP: number = 246;
const TABLE_BOTTOM: number = 269;
const NOTE_TOP: number = 281;
const COLS: number[] = [40, 74, 165, 325, 371, 421, 490, 574, 802];
const SEG: number[] = [40, 150, 330, 470, 655, 802];

export interface PdfOutcome {
  ok: boolean;
  path: string;
  msg: string;
}

export class BillPdf {
  private static bgPath: string = '';
  /** 本次运行选定的中文字体路径，选定后不再重复探测 */
  private static fontCache: string = '';
  static readonly FONT_NAME: string = 'HarmonyOS Sans SC';

  /** 底板图从 rawfile 拷进沙箱，PDF 只能引用真实文件路径 */
  private static ensureBg(ctx: common.UIAbilityContext): string {
    if (BillPdf.bgPath.length > 0 && fileIo.accessSync(BillPdf.bgPath)) {
      return BillPdf.bgPath;
    }
    // 文件名带 l（landscape）：老版本沙箱里留过竖版同名文件，换个名字才不会被旧缓存顶掉
    const dst: string = ctx.filesDir + '/bill_a4_l.png';
    if (!fileIo.accessSync(dst)) {
      const data: Uint8Array = ctx.resourceManager.getRawFileContentSync('bill_a4_l.png');
      const f = fileIo.openSync(dst,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      try {
        fileIo.writeSync(f.fd, data.buffer);
        fileIo.fsyncSync(f.fd);
      } finally {
        fileIo.closeSync(f);
      }
    }
    BillPdf.bgPath = dst;
    return dst;
  }

  /** 粗略文字宽度：中文字符按 1 个字宽，ASCII 按 0.55 */
  private static tw(s: string, size: number): number {
    let w: number = 0;
    for (let i = 0; i < s.length; i++) {
      w += (s.charCodeAt(i) < 128 ? 0.55 : 1.0) * size;
    }
    return w;
  }

  /** 超出宽度就截断加省略，避免压到下一列 */
  private static clip(s: string, size: number, maxW: number): string {
    if (BillPdf.tw(s, size) <= maxW) {
      return s;
    }
    let out: string = '';
    let w: number = 0;
    for (let i = 0; i < s.length; i++) {
      const cw: number = (s.charCodeAt(i) < 128 ? 0.55 : 1.0) * size;
      if (w + cw > maxW - size * 0.8) {
        break;
      }
      out += s.charAt(i);
      w += cw;
    }
    return out + '…';
  }

  /** 按宽度断行 */
  private static wrap(s: string, size: number, maxW: number, maxLines: number): string[] {
    const lines: string[] = [];
    let cur: string = '';
    let w: number = 0;
    for (let i = 0; i < s.length; i++) {
      const ch: string = s.charAt(i);
      if (ch === '\n') {
        lines.push(cur);
        cur = '';
        w = 0;
        if (lines.length >= maxLines) {
          return lines;
        }
        continue;
      }
      const cw: number = (s.charCodeAt(i) < 128 ? 0.55 : 1.0) * size;
      if (w + cw > maxW && cur.length > 0) {
        lines.push(cur);
        cur = '';
        w = 0;
        if (lines.length >= maxLines) {
          return lines;
        }
      }
      cur += ch;
      w += cw;
    }
    if (cur.length > 0) {
      lines.push(cur);
    }
    return lines;
  }

  /** 画一段文字：topY 是这段文字顶部距页面顶部的点数 */
  private static put(page: pdfService.PdfPage, text: string, x: number, topY: number,
    size: number, bold: boolean, align: number): void {
    // align: 0 左对齐 1 居中 2 右对齐（x 为该列的起止边界）
    // 不指定 fontInfo 时 PDF 里不落任何文字，必须以系统字体显式给出字体文件
    const style: pdfService.TextStyle = new pdfService.TextStyle();
    const fi: pdfService.FontInfo = new pdfService.FontInfo();
    fi.fontPath = BillPdf.fontPath();
    fi.fontName = BillPdf.FONT_NAME;
    style.fontInfo = fi;
    style.textSize = size;
    style.textColor = 0x000000;
    style.isBold = bold;
    const y: number = PAGE_H - topY - size;
    page.addTextObject(text, x, y, style);
  }

  /** 中文字体：优先鸿蒙正黑，取不到则退回思源黑体 */
  private static fontPath(): string {
    if (BillPdf.fontCache.length > 0) {
      return BillPdf.fontCache;
    }
    const cands: string[] = [
      '/system/fonts/HarmonyOS_Sans_SC.ttf',
      '/system/fonts/NotoSansCJK-Regular.ttc',
      '/system/fonts/HarmonyOS_Sans.ttf'
    ];
    let picked: string = cands[0];
    try {
      for (let i = 0; i < cands.length; i++) {
        if (fileIo.accessSync(cands[i])) {
          picked = cands[i];
          break;
        }
      }
    } catch (err) {
    }
    BillPdf.fontCache = picked;
    return picked;
  }

  /** 单行：左对齐 */
  private static putL(page: pdfService.PdfPage, text: string, left: number, topY: number,
    size: number, bold: boolean): void {
    BillPdf.put(page, text, left, topY, size, bold, 0);
  }

  /** 单行：以 center 为中心 */
  private static putC(page: pdfService.PdfPage, text: string, center: number, topY: number,
    size: number, bold: boolean): void {
    const w: number = BillPdf.tw(text, size);
    BillPdf.put(page, text, center - w / 2, topY, size, bold, 1);
  }

  /** 单行：右对齐到 right */
  private static putR(page: pdfService.PdfPage, text: string, right: number, topY: number,
    size: number, bold: boolean): void {
    const w: number = BillPdf.tw(text, size);
    BillPdf.put(page, text, right - w, topY, size, bold, 2);
  }

  /** 明细数量合计，打在合计行的数量格 */
  private static sumQty(b: Bill): number {
    let q: number = 0;
    for (let i = 0; i < b.items.length; i++) {
      q += b.items[i].qty;
    }
    return q;
  }

  /** 画一整页：三栏抬头、表头、当前页明细；末页再画合计、结算、备注与页脚 */
  private static drawPage(page: pdfService.PdfPage, bg: string, b: Bill,
    fromRow: number, rowCount: number, pageIndex: number, pageTotal: number): void {
    page.addImageObject(bg, 0, 0, PAGE_W, PAGE_H);
    const mid: number = (PAGE_L + PAGE_R) / 2;

    // ---- 标题：只打商行名，单据类型放在右上「备注」那一格 ----
    if (b.shopName.length > 0) {
      BillPdf.putC(page, BillPdf.clip(b.shopName, 20, PAGE_R - PAGE_L), mid, TITLE_Y, 20, true);
    }

    // ---- 三栏抬头：左 日期/单位/手机，中 电话/地址/经理，右 编号/开单人/备注 ----
    const c1: number = PAGE_L;
    const c2: number = 300;
    const c3: number = 560;
    const y1: number = INFO_Y;
    const y2: number = INFO_Y + INFO_DY;
    const y3: number = INFO_Y + INFO_DY * 2;

    BillPdf.putL(page, '单据日期：', c1, y1, 9, false);
    BillPdf.putL(page, fmtIsoDate(b.date), c1 + 50, y1, 9, false);
    BillPdf.putL(page, '购买单位：', c1, y2, 9, false);
    BillPdf.putL(page, BillPdf.clip(b.buyer, 9, 150), c1 + 50, y2, 9, false);
    BillPdf.putL(page, '购方手机：', c1, y3, 9, false);
    BillPdf.putL(page, b.buyerPhone, c1 + 50, y3, 9, false);

    BillPdf.putL(page, '联系电话：', c2, y1, 9, false);
    BillPdf.putL(page, b.shopPhone, c2 + 50, y1, 9, false);
    BillPdf.putL(page, '购买地址：', c2, y2, 9, false);
    BillPdf.putL(page, BillPdf.clip(b.buyerAddr, 9, 180), c2 + 50, y2, 9, false);
    BillPdf.putL(page, '业务经理：', c2, y3, 9, false);
    let mgr: string = b.manager;
    if (b.managerTel.length > 0) {
      mgr = mgr + ' ' + b.managerTel;
    }
    BillPdf.putL(page, BillPdf.clip(mgr, 9, 180), c2 + 50, y3, 9, false);

    BillPdf.putL(page, '单据编号：', c3, y1, 9, false);
    BillPdf.putL(page, b.no, c3 + 50, y1, 9, false);
    BillPdf.putL(page, '开 单 人：', c3, y2, 9, false);
    BillPdf.putL(page, b.salesman, c3 + 50, y2, 9, false);
    BillPdf.putL(page, '备    注：', c3, y3, 9, false);
    BillPdf.putL(page, BillPdf.clip(b.hdrNote, 9, 170), c3 + 50, y3, 9, false);

    // ---- 表头 ----
    const heads: string[] = ['行号', '商品编号', '商品名称', '单位', '数量', '单价', '金额', '单据备注'];
    for (let c = 0; c < heads.length; c++) {
      BillPdf.putC(page, heads[c], (COLS[c] + COLS[c + 1]) / 2, HEAD_TOP + 4, 9, true);
    }

    // ---- 明细行 ----
    for (let r = 0; r < rowCount; r++) {
      const idx: number = fromRow + r;
      if (idx >= b.items.length) {
        break;
      }
      const it: BillItem = b.items[idx];
      const ty: number = ROW_TOP + ROW_H * r + 4;
      BillPdf.putC(page, (idx + 1).toString(), (COLS[0] + COLS[1]) / 2, ty, 8.5, false);
      BillPdf.putC(page, BillPdf.clip(it.code, 8.5, 82), (COLS[1] + COLS[2]) / 2, ty, 8.5, false);
      let nm: string = it.name;
      if (it.spec.length > 0) {
        nm = nm + ' ' + it.spec;
      }
      BillPdf.putL(page, BillPdf.clip(nm, 8.5, 148), COLS[2] + 7, ty, 8.5, false);
      BillPdf.putC(page, BillPdf.clip(it.unit, 8.5, 38), (COLS[3] + COLS[4]) / 2, ty, 8.5, false);
      BillPdf.putR(page, fmtQty(it.qty), COLS[5] - 6, ty, 8.5, false);
      BillPdf.putR(page, fmtMoneyGroup(it.priceCents), COLS[6] - 6, ty, 8.5, false);
      BillPdf.putR(page, fmtMoneyGroup(it.amountCents), COLS[7] - 6, ty, 8.5, false);
      // 单据备注：宽 218，最多两行小字
      if (it.note.length > 0) {
        const nl: string[] = BillPdf.wrap(it.note, 7.5, COLS[8] - COLS[7] - 12, 2);
        for (let k = 0; k < nl.length; k++) {
          BillPdf.putL(page, nl[k], COLS[7] + 6, ROW_TOP + ROW_H * r + 3 + k * 9, 7.5, false);
        }
      }
    }

    if (pageIndex === pageTotal - 1) {
      // ---- 合计行：总计大写 / 数量合计 / 合计金额 / 已付定金 ----
      BillPdf.putL(page, '总计大写：' + cnyUpper(b.totalCents), COLS[0] + 6, SUM_TOP + 5, 9, false);
      BillPdf.putC(page, fmtQty(BillPdf.sumQty(b)), (COLS[3] + COLS[4]) / 2, SUM_TOP + 5, 9, false);
      BillPdf.putL(page, '合计：', COLS[4] + 6, SUM_TOP + 5, 9, false);
      BillPdf.putR(page, fmtMoneyGroup(b.totalCents), COLS[7] - 6, SUM_TOP + 5, 9, false);
      BillPdf.putL(page, '已付定金：' + fmtMoneyGroup(b.depositCents), COLS[7] + 6, SUM_TOP + 5, 9, false);

      // ---- 结算行：本次应收 / 此前欠款 / 收款合计 / 付款状态 ----
      BillPdf.putL(page, '本次应收：', SEG[0] + 6, SET_TOP + 5, 9, false);
      BillPdf.putL(page, fmtMoneyGroup(b.totalCents), SEG[1] + 18, SET_TOP + 5, 9, false);
      BillPdf.putL(page, '此前欠款：' + fmtMoneyGroup(b.prevDebtCents), SEG[2] + 10, SET_TOP + 5, 9, false);
      BillPdf.putL(page, '收款合计：' + fmtMoneyGroup(b.receivedCents), SEG[3] + 10, SET_TOP + 5, 9, false);
      BillPdf.putC(page, b.payState, (SEG[4] + SEG[5]) / 2, SET_TOP + 5, 9, false);

      // ---- 备注条款 ----
      let ny: number = NOTE_TOP;
      if (b.remark.length > 0) {
        const lines: string[] = BillPdf.wrap('备注：' + b.remark, 8, 630, 3);
        for (let i = 0; i < lines.length; i++) {
          BillPdf.putL(page, lines[i], PAGE_L, ny, 8, false);
          ny += 11;
        }
        ny += 2;
      }
      // ---- 收款卡号 / 户名 ----
      if (b.bankCard.length > 0 || b.accountName.length > 0) {
        let s: string = '';
        if (b.bankCard.length > 0) {
          s += '卡号：' + b.bankCard;
        }
        if (b.accountName.length > 0) {
          s += (s.length > 0 ? '          ' : '') + '户名：' + b.accountName;
        }
        BillPdf.putL(page, s, PAGE_L, ny, 9, false);
        ny += 17;
      }
      // ---- 展厅地址 / 收货人 / 送货日期 ----
      if (b.shopAddr.length > 0) {
        BillPdf.putL(page, '展厅/仓库地址：' + BillPdf.clip(b.shopAddr, 9, 400), PAGE_L, ny, 9, false);
      }
      BillPdf.putL(page, '收货人：' + b.receiver, SEG[3], ny, 9, false);
      BillPdf.putL(page, '送货日期：' + fmtIsoDate(b.date), 640, ny, 9, false);
      BillPdf.putC(page, '（盖章）', 740, ny + 22, 9, false);
    } else {
      BillPdf.putC(page, '（续下页）', mid, SUM_TOP + 5, 9, false);
    }

    if (pageTotal > 1) {
      BillPdf.putR(page, '第 ' + (pageIndex + 1).toString() + ' / ' + pageTotal.toString() + ' 页',
        PAGE_R, PAGE_H - 24, 7.5, false);
    }
  }

  /** 生成 PDF 到沙箱 cache，返回文件路径；失败返回空串 */
  static buildPdf(b: Bill, ctx: common.UIAbilityContext): string {
    let bg: string = '';
    try {
      bg = BillPdf.ensureBg(ctx);
    } catch (err) {
      hilog.error(0x0000, 'BillPdf', 'bg missing');
      return '';
    }
    const name: string = (b.no.length > 0 ? b.no : 'draft') + '.pdf';
    const out: string = ctx.cacheDir + '/' + name;
    try {
      const doc: pdfService.PdfDocument = new pdfService.PdfDocument();
      const created: boolean = doc.createDocument(PAGE_W, PAGE_H);
      if (!created) {
        return '';
      }
      const pageTotal: number = Math.max(1, Math.ceil(b.items.length / ROWS_PER_PAGE));
      if (doc.getPageCount() === 0) {
        doc.insertBlankPage(0, PAGE_W, PAGE_H);
      }
      for (let p = 1; p < pageTotal; p++) {
        doc.insertBlankPage(p, PAGE_W, PAGE_H);
      }
      for (let p = 0; p < pageTotal; p++) {
        const page: pdfService.PdfPage = doc.getPage(p);
        BillPdf.drawPage(page, bg, b, p * ROWS_PER_PAGE,
          Math.min(ROWS_PER_PAGE, b.items.length - p * ROWS_PER_PAGE), p, pageTotal);
      }
      const saved: boolean = doc.saveDocument(out);
      doc.releaseDocument();
      if (!saved) {
        return '';
      }
      return out;
    } catch (err) {
      hilog.error(0x0000, 'BillPdf', 'build failed');
      return '';
    }
  }

  /** 另存到手机「下载」目录，返回可分享的 file uri */
  static async saveToDownload(srcPath: string, fileName: string,
    ctx: common.UIAbilityContext): Promise<string> {
    const documentPicker = new picker.DocumentViewPicker(ctx);
    const opts = new picker.DocumentSaveOptions();
    opts.pickerMode = picker.DocumentPickerMode.DOWNLOAD;
    const uris: string[] = await documentPicker.save(opts);
    if (uris.length === 0) {
      return '';
    }
    const dirUri: string = uris[0];
    const fullPath: string = new fileUri.FileUri(dirUri + '/' + fileName).path;
    const src = fileIo.openSync(srcPath, fileIo.OpenMode.READ_ONLY);
    const dst = fileIo.openSync(fullPath,
      fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
    try {
      const size: number = fileIo.statSync(srcPath).size;
      const buf: ArrayBuffer = new ArrayBuffer(size);
      fileIo.readSync(src.fd, buf);
      fileIo.writeSync(dst.fd, buf);
      fileIo.fsyncSync(dst.fd);
    } finally {
      fileIo.closeSync(src);
      fileIo.closeSync(dst);
    }
    return fileUri.getUriFromPath(fullPath);
  }

  /** 拉起系统分享面板，选微信就能发出去 */
  static shareFile(uri: string, fileName: string, ctx: common.UIAbilityContext): void {
    // 用 Share Kit 的分享面板：微信、文件管理、邮件都在里面，比裸 want 可靠
    try {
      const rec: systemShare.SharedRecord = {
        utd: 'general.pdf',
        uri: uri,
        title: fileName
      };
      const data: systemShare.SharedData = new systemShare.SharedData(rec);
      const controller: systemShare.ShareController = new systemShare.ShareController(data);
      controller.show(ctx, {
        previewMode: systemShare.SharePreviewMode.DEFAULT,
        selectionMode: systemShare.SelectionMode.SINGLE
      }).catch((err: BusinessError) => {
        hilog.error(0x0000, 'BillPdf', 'share panel failed code=%{public}d', err.code);
      });
      return;
    } catch (err) {
      hilog.error(0x0000, 'BillPdf', 'share kit exception, fallback to want');
    }
    const want: Want = {
      action: 'ohos.want.action.sendData',
      type: 'application/pdf',
      parameters: {
        'ability.params.stream': [uri]
      }
    };
    try {
      ctx.startAbility(want).catch((err: BusinessError) => {
        hilog.error(0x0000, 'BillPdf', 'startAbility failed code=%{public}d', err.code);
      });
    } catch (err) {
      hilog.error(0x0000, 'BillPdf', 'share exception');
    }
  }
}
