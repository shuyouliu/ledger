import { pdfService } from '@kit.PDFKit';
import { systemShare } from '@kit.ShareKit';
import { fileIo, fileUri, picker } from '@kit.CoreFileKit';
import { common, Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Bill, BillItem } from './BillTypes';
import { BillTpl, BillTpls } from './BillTpl';
import { cnyUpper, fmtIsoDate, fmtQty, fmtMoneyGroup } from './BillFmt';

/**
 * 单据 PDF：纸张、坐标、字号全部来自版式模板（BillTpls），默认是 241x140 二联纸。
 * 表格线来自模板底图；模板没带底图时用打包的 bill_241.png（300dpi 2562x950，只覆盖表格区域）。
 * 文字全部是 PDF 矢量字。改版式只要换模板，不用改这里。
 */
export interface PdfOutcome {
  ok: boolean;
  path: string;
  msg: string;
}

export class BillPdf {
  private static bgPath: string = '';
  private static bgRaw: string = '';
  /** 本次运行选定的中文字体路径，选定后不再重复探测 */
  private static fontCache: string = '';
  /** 本次导出的版式模板 */
  private static tpl: BillTpl = BillTpls.def();
  static readonly FONT_NAME: string = 'HarmonyOS Sans SC';

  /** 底板图：模板自带的优先，否则把内置图拷进沙箱（PDF 只能引用真实文件路径） */
  private static ensureBg(ctx: common.UIAbilityContext): string {
    const custom: string = BillTpls.customBg(ctx);
    if (custom.length > 0) {
      BillPdf.bgPath = custom;
      return custom;
    }
    if (BillPdf.bgRaw.length > 0 && BillPdf.bgPath.length > 0 && fileIo.accessSync(BillPdf.bgPath)) {
      return BillPdf.bgPath;
    }
    const dst: string = ctx.filesDir + '/bill_241.png';
    if (!fileIo.accessSync(dst)) {
      const data: Uint8Array = ctx.resourceManager.getRawFileContentSync('bill_241.png');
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
    BillPdf.bgRaw = dst;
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
    size: number, bold: boolean): void {
    // 不指定 fontInfo 时 PDF 里不落任何文字，必须以系统字体显式给出字体文件
    const style: pdfService.TextStyle = new pdfService.TextStyle();
    const fi: pdfService.FontInfo = new pdfService.FontInfo();
    fi.fontPath = BillPdf.fontPath();
    fi.fontName = BillPdf.FONT_NAME;
    style.fontInfo = fi;
    style.textSize = size;
    style.textColor = 0x000000;
    style.isBold = bold;
    const y: number = BillPdf.tpl.pageH - topY - size;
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
    BillPdf.put(page, text, left, topY, size, bold);
  }

  /** 单行：以 center 为中心 */
  private static putC(page: pdfService.PdfPage, text: string, center: number, topY: number,
    size: number, bold: boolean): void {
    const w: number = BillPdf.tw(text, size);
    BillPdf.put(page, text, center - w / 2, topY, size, bold);
  }

  /** 单行：右对齐到 right */
  private static putR(page: pdfService.PdfPage, text: string, right: number, topY: number,
    size: number, bold: boolean): void {
    const w: number = BillPdf.tw(text, size);
    BillPdf.put(page, text, right - w, topY, size, bold);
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
    const t: BillTpl = BillPdf.tpl;
    const cols: number[] = t.cols;
    const seg: number[] = t.seg;
    const L: number = cols[0];
    const R: number = cols[8];
    const rowTop: number = t.rowTop;
    page.addImageObject(bg, t.bgX, t.pageH - t.bgY - t.bgH, t.bgW, t.bgH);
    const mid: number = (L + R) / 2;
    const rowPad: number = (t.rowH - 7.5) / 2;
    const boxPad: number = (t.sumH - 7.5) / 2;
    const infoPad: number = (t.infoDy - t.infoSize) / 2;

    // ---- 标题：只打商行名，单据类型放在右上「备注」那一格 ----
    if (b.shopName.length > 0) {
      BillPdf.putC(page, BillPdf.clip(b.shopName, t.titleSize, R - L), mid, t.titleY, t.titleSize, true);
    }

    // ---- 三栏抬头：左 日期/单位/手机，中 电话/地址/经理，右 编号/开单人/备注 ----
    const c1: number = t.infoX[0];
    const c2: number = t.infoX[1];
    const c3: number = t.infoX[2];
    const LAB: number = t.labelW;
    const FS: number = t.infoSize;
    const w1: number = c2 - c1 - LAB - 4;
    const w2: number = c3 - c2 - LAB - 4;
    const w3: number = R - c3 - LAB;
    const y1: number = t.infoY + infoPad;
    const y2: number = t.infoY + t.infoDy + infoPad;
    const y3: number = t.infoY + t.infoDy * 2 + infoPad;

    BillPdf.putL(page, '单据日期：', c1, y1, FS, false);
    BillPdf.putL(page, fmtIsoDate(b.date), c1 + LAB, y1, FS, false);
    BillPdf.putL(page, '购买单位：', c1, y2, FS, false);
    BillPdf.putL(page, BillPdf.clip(b.buyer, FS, w1), c1 + LAB, y2, FS, false);
    BillPdf.putL(page, '购方手机：', c1, y3, FS, false);
    BillPdf.putL(page, BillPdf.clip(b.buyerPhone, FS, w1), c1 + LAB, y3, FS, false);

    BillPdf.putL(page, '联系电话：', c2, y1, FS, false);
    BillPdf.putL(page, BillPdf.clip(b.shopPhone, FS, w2), c2 + LAB, y1, FS, false);
    BillPdf.putL(page, '购买地址：', c2, y2, FS, false);
    BillPdf.putL(page, BillPdf.clip(b.buyerAddr, FS, w2), c2 + LAB, y2, FS, false);
    BillPdf.putL(page, '业务经理：', c2, y3, FS, false);
    let mgr: string = b.manager;
    if (b.managerTel.length > 0) {
      mgr = mgr + ' ' + b.managerTel;
    }
    BillPdf.putL(page, BillPdf.clip(mgr, FS, w2), c2 + LAB, y3, FS, false);

    BillPdf.putL(page, '单据编号：', c3, y1, FS, false);
    BillPdf.putL(page, BillPdf.clip(b.no, FS, w3), c3 + LAB, y1, FS, false);
    BillPdf.putL(page, '开 单 人：', c3, y2, FS, false);
    BillPdf.putL(page, BillPdf.clip(b.salesman, FS, w3), c3 + LAB, y2, FS, false);
    BillPdf.putL(page, '备    注：', c3, y3, FS, false);
    BillPdf.putL(page, BillPdf.clip(b.hdrNote, FS, w3), c3 + LAB, y3, FS, false);

    // ---- 表头 ----
    const heads: string[] = ['行号', '商品编号', '商品名称', '单位', '数量', '单价', '金额', '单据备注'];
    const hPad: number = (t.headH - t.headSize) / 2;
    for (let c = 0; c < heads.length; c++) {
      BillPdf.putC(page, heads[c], (cols[c] + cols[c + 1]) / 2, t.headTop + hPad, t.headSize, false);
    }

    // ---- 明细行 ----
    for (let r = 0; r < rowCount; r++) {
      const idx: number = fromRow + r;
      if (idx >= b.items.length) {
        break;
      }
      const it: BillItem = b.items[idx];
      const ty: number = rowTop + t.rowH * r + rowPad;
      BillPdf.putC(page, (idx + 1).toString(), (cols[0] + cols[1]) / 2, ty, 7.5, false);
      BillPdf.putC(page, BillPdf.clip(it.code, 7.5, cols[2] - cols[1] - 8), (cols[1] + cols[2]) / 2, ty, 7.5, false);
      let nm: string = it.name;
      if (it.spec.length > 0) {
        nm = nm + ' ' + it.spec;
      }
      BillPdf.putL(page, BillPdf.clip(nm, 7.5, cols[3] - cols[2] - 8), cols[2] + 4, ty, 7.5, false);
      BillPdf.putC(page, BillPdf.clip(it.unit, 7.5, cols[4] - cols[3] - 4), (cols[3] + cols[4]) / 2, ty, 7.5, false);
      BillPdf.putR(page, fmtQty(it.qty), cols[5] - 4, ty, 7.5, false);
      BillPdf.putR(page, fmtMoneyGroup(it.priceCents), cols[6] - 4, ty, 7.5, false);
      BillPdf.putR(page, fmtMoneyGroup(it.amountCents), cols[7] - 4, ty, 7.5, false);
      // 单据备注：最多两行小字
      if (it.note.length > 0) {
        const nl: string[] = BillPdf.wrap(it.note, 7, cols[8] - cols[7] - 10, 2);
        for (let k = 0; k < nl.length; k++) {
          BillPdf.putL(page, nl[k], cols[7] + 5, rowTop + t.rowH * r + rowPad - 1 + k * 9, 7, false);
        }
      }
    }

    if (pageIndex === pageTotal - 1) {
      // ---- 合计行：总计大写 / 数量合计 / 合计金额 / 已付定金 ----
      const sy: number = t.sumTop + boxPad;
      BillPdf.putL(page, '总计大写：' + cnyUpper(b.totalCents), cols[0] + 4, sy, 7.5, false);
      BillPdf.putC(page, fmtQty(BillPdf.sumQty(b)), (cols[3] + cols[4]) / 2, sy, 7.5, false);
      BillPdf.putL(page, '合计：', cols[4] + 4, sy, 7.5, false);
      BillPdf.putC(page, fmtMoneyGroup(b.totalCents), (cols[6] + cols[7]) / 2, sy, 7.5, false);
      BillPdf.putL(page, '已付定金：' + fmtMoneyGroup(b.depositCents), cols[7] + 4, sy, 7.5, false);

      // ---- 结算行：本次应收 / 此前欠款 / 收款合计 / 付款状态 ----
      const ey: number = t.setTop + boxPad;
      BillPdf.putL(page, '本次应收：', seg[0] + 4, ey, 7.5, false);
      BillPdf.putL(page, fmtMoneyGroup(b.totalCents), seg[1] + 4, ey, 7.5, false);
      BillPdf.putL(page, '此前欠款：' + fmtMoneyGroup(b.prevDebtCents), seg[2] + 4, ey, 7.5, false);
      BillPdf.putL(page, '收款合计：' + fmtMoneyGroup(b.receivedCents), seg[3] + 4, ey, 7.5, false);
      BillPdf.putC(page, b.payState, (seg[4] + seg[5]) / 2, ey, 7.5, false);

      // ---- 备注条款：纸窄，最多两行 ----
      let ny: number = t.noteTop;
      if (b.remark.length > 0) {
        const lines: string[] = BillPdf.wrap('备注：' + b.remark, t.noteSize, R - L, t.noteMaxLines);
        for (let i = 0; i < lines.length; i++) {
          BillPdf.putL(page, lines[i], L, ny, t.noteSize, false);
          ny += t.noteLead;
        }
        ny += 1;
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
        BillPdf.putL(page, s, L, ny, t.noteSize, false);
        ny += t.noteLead + 1;
      }
      // ---- 展厅地址 / 收货人 / 送货日期 ----
      const half: number = (L + R) / 2;
      if (b.shopAddr.length > 0) {
        BillPdf.putL(page, '展厅/仓库：' + BillPdf.clip(b.shopAddr, t.noteSize, half - L - 40), L, ny, t.noteSize, false);
      }
      BillPdf.putL(page, '收货人：' + b.receiver, half, ny, t.noteSize, false);
      BillPdf.putL(page, '送货日期：' + fmtIsoDate(b.date), half + 90, ny, t.noteSize, false);
      BillPdf.putC(page, '（盖章）', R - 28, ny + 15, 6, false);
    } else {
      BillPdf.putC(page, '（续下页）', mid, t.sumTop + boxPad, 7.5, false);
    }

    if (pageTotal > 1) {
      BillPdf.putR(page, '第 ' + (pageIndex + 1).toString() + ' / ' + pageTotal.toString() + ' 页',
        R, t.pageH - 22, 7, false);
    }
  }

  /** 生成 PDF 到沙箱 cache，返回文件路径；失败返回空串 */
  static buildPdf(b: Bill, ctx: common.UIAbilityContext): string {
    let bg: string = '';
    try {
      BillPdf.tpl = BillTpls.current(ctx);
      bg = BillPdf.ensureBg(ctx);
    } catch (err) {
      hilog.error(0x0000, 'BillPdf', 'bg missing');
      return '';
    }
    const t: BillTpl = BillPdf.tpl;
    const name: string = (b.no.length > 0 ? b.no : 'draft') + '.pdf';
    const out: string = ctx.cacheDir + '/' + name;
    try {
      const doc: pdfService.PdfDocument = new pdfService.PdfDocument();
      const created: boolean = doc.createDocument(t.pageW, t.pageH);
      if (!created) {
        return '';
      }
      const per: number = Math.max(1, Math.round(t.rows));
      const pageTotal: number = Math.max(1, Math.ceil(b.items.length / per));
      if (doc.getPageCount() === 0) {
        doc.insertBlankPage(0, t.pageW, t.pageH);
      }
      for (let p = 1; p < pageTotal; p++) {
        doc.insertBlankPage(p, t.pageW, t.pageH);
      }
      for (let p = 0; p < pageTotal; p++) {
        const page: pdfService.PdfPage = doc.getPage(p);
        BillPdf.drawPage(page, bg, b, p * per, Math.min(per, b.items.length - p * per), p, pageTotal);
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
