import { common } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { Bill, BillSummary, ShopInfo, emptyBill, emptyShop } from '../model/BillTypes';
import { BillDb } from '../model/BillDb';
import { BillPdf, PdfOutcome } from '../model/BillPdf';
import { fmtIsoDate, fmtMoneyGroup } from '../model/BillFmt';
import { BillEdit } from './BillEdit';
import {
  COL_ACCENT, COL_BG, COL_CARD, COL_LINE, COL_SUB, COL_TEXT, COL_WARN,
  FONT_BIG, FONT_BODY, FONT_SUB, PAD, RADIUS
} from './Theme';

/**
 * 开单页：上面是单据列表，点进去就是编辑页。
 * 这一层负责翻页、导出 PDF、删除确认，编辑细节都在 BillEdit。
 */
@Component
export struct BillView {
  @State mode: number = 0;
  @State list: BillSummary[] = [];
  @State shop: ShopInfo = emptyShop();
  @State editing: Bill = emptyBill(emptyShop());
  @State toast: string = '';
  @State waiting: boolean = false;

  aboutToAppear(): void {
    BillDb.backfillArchive();
    this.reload();
  }

  private ctx(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private reload(): void {
    this.shop = BillDb.getShop();
    this.list = BillDb.listBills();
    if (this.list.length === 0 && !BillDb.hasStore()) {
      // 库可能还在打开，稍后再读一次
      this.waiting = true;
      setTimeout(() => {
        this.waiting = false;
        this.reload();
      }, 400);
    }
  }

  private newBill(): void {
    this.editing = emptyBill(this.shop);
    this.mode = 1;
  }

  private openBill(id: number): void {
    const b: Bill | null = BillDb.getBill(id);
    if (b === null) {
      this.toast = '这张单读不出来，可能已被删除';
      return;
    }
    this.editing = b;
    this.mode = 1;
  }

  private confirmRemove(s: BillSummary): void {
    promptAction.showDialog({
      title: '删除这张单',
      message: '「' + s.no + '」' + (s.buyer.length > 0 ? (' · ' + s.buyer) : '') + ' 删除后不能恢复，已经导出的 PDF 不受影响。',
      buttons: [
        { text: '取消', color: COL_SUB },
        { text: '删除', color: COL_WARN }
      ]
    }).then((res: promptAction.ShowDialogSuccessResponse) => {
      if (res.index === 1) {
        BillDb.removeBill(s.id);
        this.toast = '已删除 ' + s.no;
        this.reload();
      }
    }).catch((err: BusinessError) => {
      // 弹窗被拦截时不动
    });
  }

  private exportPdf(b: Bill): void {
    this.toast = '正在生成 PDF…';
    const path: string = BillPdf.buildPdf(b, this.ctx());
    if (path.length === 0) {
      this.toast = 'PDF 生成失败，本机可能不支持 PDF 能力';
      return;
    }
    const fileName: string = (b.no.length > 0 ? b.no : '单据') + '.pdf';
    BillPdf.saveToDownload(path, fileName, this.ctx()).then((uri: string) => {
      if (uri.length === 0) {
        this.toast = '已取消保存';
        return;
      }
      this.toast = '已保存到下载目录，正在打开分享…';
      BillPdf.shareFile(uri, fileName, this.ctx());
      this.reload();
    }).catch((err: BusinessError) => {
      this.toast = '保存失败，可到文件管理里找下载目录';
    });
  }

  @Builder
  BillRow(s: BillSummary) {
    Row() {
      Column({ space: 4 }) {
        Row({ space: 6 }) {
          Text(s.buyer.length > 0 ? s.buyer : '（未填客户）')
            .fontSize(FONT_BODY)
            .fontColor(COL_TEXT)
            .fontWeight(FontWeight.Medium)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(s.title)
            .fontSize(FONT_SUB - 1)
            .fontColor(COL_ACCENT)
            .backgroundColor('#EAF0FF')
            .borderRadius(6)
            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
        }
        .width('100%')

        Text(s.no + ' · ' + fmtIsoDate(s.date))
          .fontSize(FONT_SUB)
          .fontColor(COL_SUB)
          .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Text('¥' + fmtMoneyGroup(s.totalCents))
        .fontSize(FONT_BIG - 4)
        .fontColor(COL_TEXT)
        .fontWeight(FontWeight.Medium)
        .padding({ left: 10 })

      Text('删')
        .fontSize(FONT_SUB)
        .fontColor(COL_SUB)
        .padding({ left: 10, top: 6, bottom: 6 })
        .onClick(() => {
          this.confirmRemove(s);
        })
    }
    .width('100%')
    .padding({ top: 10, bottom: 10 })
    .onClick(() => {
      this.openBill(s.id);
    })
  }

  build() {
    if (this.mode === 1) {
      BillEdit({
        src: this.editing,
        shopSrc: this.shop,
        onBack: () => {
          this.mode = 0;
          this.reload();
        },
        onSaved: (b: Bill, isNew: boolean) => {
          this.mode = 0;
          this.toast = isNew ? ('已保存 ' + b.no) : ('已更新 ' + b.no);
          this.reload();
        },
        onExport: (b: Bill) => {
          this.mode = 0;
          this.reload();
          this.exportPdf(b);
        }
      })
    } else {
      Column() {
        // 顶部
        Row() {
          Column({ space: 2 }) {
            Text('开单').fontSize(FONT_BIG).fontColor(COL_TEXT).fontWeight(FontWeight.Medium)
            Text(this.list.length > 0 ? ('共 ' + this.list.length.toString() + ' 张单') : '还没有开过单')
              .fontSize(FONT_SUB)
              .fontColor(COL_SUB)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Button('＋ 新开一张')
            .height(36)
            .fontSize(FONT_SUB + 1)
            .backgroundColor(COL_ACCENT)
            .fontColor(Color.White)
            .onClick(() => {
              this.newBill();
            })
        }
        .width('100%')
        .padding({ left: PAD, right: PAD, top: 12, bottom: 12 })

        if (this.list.length === 0) {
          Column({ space: 10 }) {
            Text(this.waiting ? '正在准备数据…' : '点右上角新开一张')
              .fontSize(FONT_BODY)
              .fontColor(COL_SUB)
            Text('单据按纸质销售单的样式排：商品编号、名称、单位、数量、单价、金额、备注，导出 A4 竖版 PDF，可直接分享给客户。')
              .fontSize(FONT_SUB)
              .fontColor(COL_SUB)
              .textAlign(TextAlign.Center)
              .padding({ left: PAD * 2, right: PAD * 2 })
          }
          .width('100%')
          .height('60%')
          .justifyContent(FlexAlign.Center)
        } else {
          List() {
            ForEach(this.list, (s: BillSummary) => {
              ListItem() {
                this.BillRow(s)
              }
              .padding({ left: PAD, right: PAD })
              .backgroundColor(COL_CARD)
              .borderRadius(RADIUS)
              .margin({ bottom: 8 })
            }, (s: BillSummary) => s.id.toString() + '_' + s.updatedTs.toString())
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ left: PAD, right: PAD })
          .scrollBar(BarState.Off)
        }

        if (this.toast.length > 0) {
          Text(this.toast)
            .fontSize(FONT_SUB)
            .fontColor(COL_WARN)
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ top: 6, bottom: 6 })
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(COL_BG)
    }
  }
}
