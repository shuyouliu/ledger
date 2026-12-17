import { pdfService } from '@kit.PDFKit';
import { systemShare } from '@kit.ShareKit';
import { fileIo, fileUri, picker } from '@kit.CoreFileKit';
import { common, Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Bill, BillItem } from './BillTypes';
import { cnyUpper, fmtIsoDate, fmtQty, fmtMoneyGroup } from './BillFmt';

/**
 * 单据 PDF：A4 竖版 595x842 点。
 * 表格线来自打包的底板图 bill_a4.png（300dpi），文字全部是 PDF 矢量字，放大不糊、可搜索。
 * 坐标与 tu/gen_bill_bg.py 里的常量一一对应，改一处必须同时改另一处。
 */
const PAGE_W: number = 595;
const PAGE_H: number = 842;
const PAGE_L: number = 40;
const PAGE_R: number = 555;
const HEAD_TOP: number = 226;
const ROW_TOP: number = 248;
const ROW_H: number = 28;
const ROWS_PER_PAGE: number = 12;
const TABLE_BOTTOM: number = 584;
const NOTE_TOP: number = 672;
const COLS: number[] = [40, 70, 135, 265, 300, 340, 400, 460, 555];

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
    const dst: string = ctx.filesDir + '/bill_a4.png';
    if (!fileIo.accessSync(dst)) {
      const data: Uint8Array = ctx.resourceManager.getRawFileContentSync('bill_a4.png');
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

  /** 画一整页（表头、表体当前页的行、合计、结算、备注、页脚） */
  private static drawPage(page: pdfService.PdfPage, bg: string, b: Bill,
    fromRow: number, rowCount: number, pageIndex: number, pageTotal: number): void {
    page.addImageObject(bg, 0, 0, PAGE_W, PAGE_H);

    // ---- 抬头 ----
    if (b.shopName.length > 0) {
      BillPdf.putC(page, BillPdf.clip(b.shopName, 17, PAGE_R - PAGE_L), (PAGE_L + PAGE_R) / 2, 38, 17, true);
    }
    if (b.shopPhone.length > 0) {
      BillPdf.putC(page, '联系电话：' + b.shopPhone, (PAGE_L + PAGE_R) / 2, 66, 9, false);
    }
    BillPdf.putC(page, b.title, (PAGE_L + PAGE_R) / 2, 96, 19, true);

    // ---- 单据信息 ----
    BillPdf.putL(page, '单据编号：' + b.no, PAGE_L, 138, 9, false);
    BillPdf.putR(page, '单据日期：' + fmtIsoDate(b.date), PAGE_R, 138, 9, false);

    let line2: string = '';
    if (b.salesman.length > 0) {
      line2 += '开单人：' + b.salesman;
    }
    if (b.manager.length > 0) {
      line2 += (line2.length > 0 ? '     ' : '') + '业务经理：' + b.manager;
    }
    if (b.managerTel.length > 0) {
      line2 += '（' + b.managerTel + '）';
    }
    if (line2.length > 0) {
      BillPdf.putL(page, line2, PAGE_L, 156, 9, false);
    }

    // ---- 客户 ----
    let cust: string = '购买单位：' + (b.buyer.length > 0 ? b.buyer : '');
    if (b.buyerPhone.length > 0) {
      cust += '      购方手机：' + b.buyerPhone;
    }
    BillPdf.putL(page, BillPdf.clip(cust, 9, 300), PAGE_L, 180, 9, false);
    if (b.receiver.length > 0) {
      BillPdf.putR(page, '收货人：' + b.receiver, PAGE_R, 180, 9, false);
    }
    if (b.buyerAddr.length > 0) {
      BillPdf.putL(page, '购买地址：' + BillPdf.clip(b.buyerAddr, 9, 480), PAGE_L, 198, 9, false);
    }

    // ---- 表头 ----
    const headY: number = HEAD_TOP + 7;
    const heads: string[] = ['行号', '商品编号', '商品名称', '单位', '数量', '单价', '金额', '备注'];
    for (let c = 0; c < heads.length; c++) {
      const cx: number = (COLS[c] + COLS[c + 1]) / 2;
      BillPdf.putC(page, heads[c], cx, headY, 8, true);
    }

    // ---- 明细行 ----
    for (let r = 0; r < rowCount; r++) {
      const idx: number = fromRow + r;
      if (idx >= b.items.length) {
        break;
      }
      const it: BillItem = b.items[idx];
      const topY: number = ROW_TOP + ROW_H * r + 8;
      BillPdf.putC(page, (idx + 1).toString(), (COLS[0] + COLS[1]) / 2, topY, 8, false);
      BillPdf.putC(page, BillPdf.clip(it.code, 8, 58), (COLS[1] + COLS[2]) / 2, topY, 8, false);
      // 商品名称：有规格时用「名称 规格」一行显示，超宽截断
      let nm: string = it.name;
      if (it.spec.length > 0) {
        nm = nm + ' ' + it.spec;
      }
      BillPdf.putL(page, BillPdf.clip(nm, 8, 122), COLS[2] + 8, topY, 8, false);
      BillPdf.putC(page, it.unit, (COLS[3] + COLS[4]) / 2, topY, 8, false);
      BillPdf.putR(page, fmtQty(it.qty), COLS[5] - 4, topY, 8, false);
      BillPdf.putR(page, fmtMoneyGroup(it.priceCents), COLS[6] - 4, topY, 8, false);
      BillPdf.putR(page, fmtMoneyGroup(it.amountCents), COLS[7] - 4, topY, 8, false);
      BillPdf.putL(page, BillPdf.clip(it.note, 7, 88), COLS[7] + 4, topY + 0.5, 7, false);
    }

    // ---- 合计 ----
    if (pageIndex === pageTotal - 1) {
      BillPdf.putL(page, '总计（大写）：' + cnyUpper(b.totalCents), PAGE_L + 6, TABLE_BOTTOM + 10, 9, true);
      BillPdf.putR(page, '小写：¥' + fmtMoneyGroup(b.totalCents), PAGE_R - 6, TABLE_BOTTOM + 10, 9, true);

      // ---- 结算：四段等宽分开写，付款状态并进第四段，避免和金额挤在一行 ----
      const sy: number = TABLE_BOTTOM + 44;
      BillPdf.putL(page, '本次应收：¥' + fmtMoneyGroup(b.totalCents), PAGE_L + 6, sy, 9, false);
      BillPdf.putL(page, '此前欠款：¥' + fmtMoneyGroup(b.prevDebtCents), PAGE_L + 126, sy, 9, false);
      BillPdf.putL(page, '收款合计：¥' + fmtMoneyGroup(b.receivedCents), PAGE_L + 246, sy, 9, false);
      BillPdf.putL(page, '已付定金：¥' + fmtMoneyGroup(b.depositCents) + '（' + b.payState + '）',
        PAGE_L + 366, sy, 9, false);

      // ---- 备注 ----
      if (b.remark.length > 0) {
        const lines: string[] = BillPdf.wrap('备注：' + b.remark, 7.5, PAGE_R - PAGE_L - 16, 6);
        for (let i = 0; i < lines.length; i++) {
          BillPdf.putL(page, lines[i], PAGE_L + 8, NOTE_TOP + 8 + i * 12, 7.5, false);
        }
      }

      // ---- 页脚 ----
      if (b.shopAddr.length > 0) {
        BillPdf.putL(page, '展厅/仓库地址：' + BillPdf.clip(b.shopAddr, 8, 400), PAGE_L + 6, 786, 8, false);
      }
      BillPdf.putR(page, '（盖章）', PAGE_R - 40, 800, 8, false);
    } else {
      BillPdf.putC(page, '第 ' + (pageIndex + 1).toString() + ' 页 / 共 ' + pageTotal.toString() + ' 页',
        (PAGE_L + PAGE_R) / 2, TABLE_BOTTOM + 20, 8, false);
    }

    if (pageTotal > 1 && pageIndex < pageTotal - 1) {
      BillPdf.putC(page, '（续下页）', (PAGE_L + PAGE_R) / 2, TABLE_BOTTOM + 8, 8, false);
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
