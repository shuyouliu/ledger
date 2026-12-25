import { Store } from '../model/Store';
import { pasteboard, BusinessError } from '@kit.BasicServicesKit';
import { Entry, entryTags, EntryKind, Member, MemberInfo, PeriodSum, SCOPE_ALL, ViewScope } from '../model/Types';
import { fmtDay, fmtDayLabel, fmtSigned, fmtTime, parseInput, fmtPlain, monthKey } from '../model/Fmt';
import {
  entriesOfMonth, sumPeriod, filterScopeList, capitalTotal,
  memberBalance, poolBalance, openingMember, openingPool
} from '../model/Stats';
import {
  COL_ACCENT, COL_ACCENT_BG, COL_BG, COL_CARD, COL_EXPENSE, COL_INCOME,
  COL_SUB, COL_TEXT, FONT_BODY, FONT_SUB, PAD, RADIUS
} from './Theme';
import { SumCell } from './Cells';

/** 列表里除了账目，还要插日期小标题 */
interface ListRow {
  isDay: boolean;
  day: string;
  entry: Entry;
}

/**
 * 记账页：输入金额 -> 选分类 -> 入账；顶部为本月汇总，
 * 下面按天列出当月流水，可切到全部明细。
 * 视角归属由统计页和维护页管理，这里只跟随当前视角记录。
 */
@Component
export struct HomeView {
  @Link entries: Entry[];
  @Link @Watch('onCatsChanged') cats: string[];
  @Link members: MemberInfo[];
  @Prop @Watch('onScopeChanged') scope: ViewScope = SCOPE_ALL;
  /** 数据版本号：父级数据变化后自增，触发本页重算 */
  @Prop dataTick: number = 0;
  /** 当前账目名，由父级传入，切账目后标题跟着变 */
  @Prop bookName: string = '';
  onScope: (v: ViewScope) => void = () => {
  };
  @State input: string = '';
  @State hint: string = '';
  @State selectedCat: string = '';
  @State range: string = 'month'; // month=当月 / all=全部明细
  /** 这条账记在谁名下：支出/收入=记账人，出资=出资人，转账=转出方 */
  @State payer: Member = '';
  @State toMember: Member = '';
  @State entryKind: EntryKind = 'expense';
  /** 列表一次渲染多少条：账目上千时先只渲染一屏多一点，滚到底再追加，避免首帧卡顿 */
  @State rowLimit: number = 120;
  /** 打标签面板是否展开 */
  @State tagPanel: boolean = false;
  /** 正在给这批账打哪个标签；空串表示不在勾选模式 */
  @State tagName: string = '';
  /** 打标签面板里的输入内容 */
  @State tagInput: string = '';
  /** 勾选模式里已选中的流水 id */
  @State picked: number[] = [];
  /** 小计模式：勾几条算合计并复制出去，不改任何数据 */
  @State sumMode: boolean = false;
  /** 小计操作条下面的提示（复制成功等） */
  @State sumHint: string = '';
  // 顶部统计与行内时间/标签共用一个展开开关，平时收起省空间
  /** 顶部统计默认收起，点箭头才展开 */
  @State expanded: boolean = false;
  /** 删除后的撤销条：显示 5 秒 */
  @State undoShow: boolean = false;
  @State undoDesc: string = '';
  @State undoId: number = 0;
  /** 撤销条自动隐藏的计时器 */
  private undoTimer: number = -1;
  onEdit: (e: Entry) => void = () => {
  };
  /** 本地账目变更后通知父级刷新数据版本号 */
  onDataChanged: () => void = () => {
  };

  aboutToAppear(): void {
    if (this.selectedCat.length === 0 && this.cats.length > 0) {
      this.selectedCat = this.cats[0];
    }
    if (this.payer.length === 0) {
      this.payer = Store.defaultMemberId();
    }
    this.fixToMember();
  }

  /** 可选的转入方：永远排除自己，转账不能转给自己 */
  private toList(): MemberInfo[] {
    const out: MemberInfo[] = [];
    for (let i = 0; i < this.members.length; i++) {
      if (this.members[i].id !== this.payer) {
        out.push(this.members[i]);
      }
    }
    return out;
  }

  /** 转入方校正：为空、等于自己、或已不在候选里时，落到第一个可选的合伙人 */
  private fixToMember(): void {
    const list: MemberInfo[] = this.toList();
    if (list.length === 0) {
      this.toMember = '';
      return;
    }
    if (this.toMember.length === 0) {
      this.toMember = list[0].id;
      return;
    }
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === this.toMember) {
        return;
      }
    }
    this.toMember = list[0].id;
  }

  /** 分类被删掉后，选中项要跟着换，否则会继续用已删除的分类记账 */
  onCatsChanged(): void {
    if (this.selectedCat.length === 0 || this.cats.indexOf(this.selectedCat) < 0) {
      this.selectedCat = this.cats.length > 0 ? this.cats[0] : '';
    }
  }

  /** 切视角时归属跟着切过去，记账默认记在当前视角的人名下 */
  onScopeChanged(): void {
    this.rowLimit = 120;
    this.payer = (this.scope !== SCOPE_ALL) ? this.scope : Store.defaultMemberId();
    this.hint = '';
    // 换人之后，上一次选的「转账 / 出资」和转入方要复位，否则会停在
    // 「转给自己」这种无效状态，点记一笔只会报错
    this.entryKind = 'expense';
    this.toMember = '';
  }

  private memberList(): MemberInfo[] {
    return this.members;
  }

  private currentMonth(): string {
    return monthKey(Date.now());
  }

  /** 按当前视角过滤后的账目（列表用，转账收方也能看到） */
  private scoped(): Entry[] {
    return filterScopeList(this.entries, this.scope);
  }

  /** 期初余额：看总账时是全体期初，看某人时是这个人的期初 */
  private opening(): number {
    if (this.scope === SCOPE_ALL) {
      return openingPool(this.entries, this.currentMonth());
    }
    return openingMember(this.entries, this.scope, this.currentMonth());
  }

  /** 本月收支：看某人时只算这个人的收入与支出 */
  private monthSum(): PeriodSum {
    if (this.scope === SCOPE_ALL) {
      return sumPeriod(this.entries, this.currentMonth());
    }
    const mine: Entry[] = [];
    for (let i = 0; i < this.entries.length; i++) {
      const e: Entry = this.entries[i];
      if (e.kind !== 'transfer' && e.member === this.scope) {
        mine.push(e);
      }
    }
    return sumPeriod(mine, this.currentMonth());
  }

  /** 我看到的余额：看总账时等于总余额，看某人时是这个人的余额 */
  private myBalance(): number {
    if (this.scope === SCOPE_ALL) {
      return poolBalance(this.entries);
    }
    return memberBalance(this.entries, this.scope);
  }

  /** 总余额：全部合伙人的合计，转账不影响 */
  private totalBalance(): number {
    return poolBalance(this.entries);
  }

  /** 当前视角的名字，用于标题 */
  private scopeName(): string {
    if (this.scope === SCOPE_ALL) {
      return '总余额';
    }
    return this.memberLabel(this.scope) + ' 的余额';
  }

  /** 按 id 取名：查本组件的 members（响应式），改名/导入后标题跟着变 */
  private memberLabel(id: string): string {
    if (id.length === 0) {
      return '总余额';
    }
    for (let i = 0; i < this.members.length; i++) {
      if (this.members[i].id === id) {
        return this.members[i].name;
      }
    }
    return id;
  }

  /** 当前可见的明细：当月，或全部 */
  private visible(): Entry[] {
    if (this.range === 'all') {
      return this.scoped();
    }
    return entriesOfMonth(this.scoped(), this.currentMonth());
  }

  private submit(): void {
    const raw: string = this.input.trim();
    if (raw.length === 0) {
      this.hint = '';
      return;
    }
    // 类型决定符号：收入/出资为正，支出/转账（钱被取走）为负
    const positive: boolean = this.entryKind === 'income' || this.entryKind === 'capital';
    const signed: string = (positive ? '+' : '-') + raw;
    const r = parseInput(signed);
    if (!r.ok) {
      this.hint = r.err;
      return;
    }
    // 出资和转账不挂分类，只有支出/收入才需要选
    if ((this.entryKind === 'expense' || this.entryKind === 'income') && this.selectedCat.length === 0) {
      this.hint = '先在上面选个分类';
      return;
    }
    if (this.payer.length === 0) {
      this.payer = Store.defaultMemberId();
    }
    if (this.payer.length === 0) {
      this.hint = '先在维护页加一个合伙人';
      return;
    }
    if (this.entryKind === 'transfer') {
      if (this.toMember.length === 0) {
        this.hint = '先选转给谁';
        return;
      }
      if (this.toMember === this.payer) {
        this.hint = '转出和转入不能是同一个人';
        return;
      }
      // 只记一条：钱从共用资金池里被转出方取走，余额随之减少
      // r.cents 已由 parseInput 带上符号（transfer 走 negative 分支，必为负），不要再取反
      Store.add(r.cents, this.selectedCat, r.note, Date.now(), this.payer, 'transfer', this.toMember);
    } else {
      Store.add(r.cents, this.selectedCat, r.note, Date.now(), this.payer, this.entryKind, '');
    }
    this.entries = Store.all().slice();
    this.onDataChanged();
    this.input = '';
    this.hint = '';
  }

  /** 一条流水的简短描述，用于删前确认和撤销条 */
  private entryDesc(e: Entry): string {
    const what: string = e.note.length > 0 ? e.note : e.cat;
    const kindWord: string = e.kind === 'transfer' ? '转账' : (e.kind === 'capital' ? '出资' : '');
    const head: string = kindWord.length > 0 ? (kindWord + ' ' + fmtSigned(e.cents)) : fmtSigned(e.cents);
    return fmtDay(e.ts) + ' ' + what + ' ' + head;
  }

  /** 左滑删除：先问一次，确认后才真删 */
  private askDelete(e: Entry): void {
    AlertDialog.show({
      title: '删除这条账单？',
      message: this.entryDesc(e) + '\n\n删掉后余额会跟着变。7 天内在「维护 → 最近删除」还能找回。',
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '删除',
        fontColor: COL_EXPENSE,
        action: () => {
          this.doDelete(e);
        }
      }
    });
  }

  private doDelete(e: Entry): void {
    const desc: string = this.entryDesc(e);
    if (Store.removeToTrash(e.id)) {
      this.entries = Store.all().slice();
      this.onDataChanged();
      this.showUndo(e.id, desc);
    }
  }

  /** 删除后底部给 8 秒撤销，过期自动消失（仍可从维护页找回） */
  private showUndo(id: number, desc: string): void {
    this.undoId = id;
    this.undoDesc = desc;
    this.undoShow = true;
    if (this.undoTimer >= 0) {
      clearTimeout(this.undoTimer);
    }
    this.undoTimer = setTimeout(() => {
      this.undoShow = false;
      this.undoTimer = -1;
    }, 8000);
  }

  private undoDelete(): void {
    if (Store.restoreTrash(this.undoId)) {
      this.entries = Store.all().slice();
      this.onDataChanged();
    }
    this.undoShow = false;
    if (this.undoTimer >= 0) {
      clearTimeout(this.undoTimer);
      this.undoTimer = -1;
    }
  }

  // ---------- 标签 ----------

  /** 用过的标签，多的在前 */
  private tagList(): string[] {
    return Store.allTags();
  }

  /** 这条账是不是已经打了当前这个标签 */
  private hasTag(e: Entry, name: string): boolean {
    const tags: string[] = entryTags(e);
    return tags.indexOf(name) >= 0;
  }

  private isPicked(id: number): boolean {
    return this.picked.indexOf(id) >= 0;
  }

  /** 勾选模式下点一整行：切换选中；已经有这个标签的不让再打 */
  private togglePick(e: Entry): void {
    if (this.hasTag(e, this.tagName)) {
      return;
    }
    const out: number[] = [];
    let had: boolean = false;
    for (let i = 0; i < this.picked.length; i++) {
      if (this.picked[i] === e.id) {
        had = true;
        continue;
      }
      out.push(this.picked[i]);
    }
    if (!had) {
      out.push(e.id);
    }
    this.picked = out;
  }

  /** 当前可见范围内全选（跳过已经打了这个标签的） */
  private pickAllVisible(): void {
    const list: Entry[] = this.visible();
    const out: number[] = [];
    for (let i = 0; i < list.length; i++) {
      if (!this.hasTag(list[i], this.tagName)) {
        out.push(list[i].id);
      }
    }
    this.picked = out;
  }

  /** 从面板进入勾选模式：标签名确定下来，清空上次的勾选 */
  private startTagPick(): void {
    const name: string = this.tagInput.trim();
    if (name.length === 0) {
      return;
    }
    this.tagName = name;
    this.picked = [];
    this.tagPanel = false;
  }

  /** 退出勾选模式，不动数据 */
  private cancelTag(): void {
    this.tagName = '';
    this.picked = [];
    this.tagPanel = false;
  }

  /** 确定：把勾中的账批量打上当前标签 */
  private applyTag(): void {
    const name: string = this.tagName;
    const ids: number[] = this.picked;
    if (name.length === 0 || ids.length === 0) {
      return;
    }
    const n: number = Store.tagEntries(ids, name);
    this.entries = Store.all().slice();
    this.onDataChanged();
    this.tagName = '';
    this.picked = [];
    this.tagInput = '';
    this.hint = n > 0 ? ('已给 ' + n.toString() + ' 条打上「' + name + '」') : '勾中的账本来就有这个标签';
  }

  /** 行内展示的标签文本： #载具 #太阳 */
  private tagText(e: Entry): string {
    const tags: string[] = entryTags(e);
    if (tags.length === 0) {
      return '';
    }
    let s: string = '';
    for (let i = 0; i < tags.length; i++) {
      s += (i > 0 ? ' ' : '') + '#' + tags[i];
    }
    return s;
  }

  // ---------- 小计 ----------

  /** 打标签和小计共用同一套勾选：任一个开着都算在勾选模式 */
  private isPicking(): boolean {
    return this.tagName.length > 0 || this.sumMode;
  }

  /** 勾中的账，按时间正序，复制出来就是先后顺序 */
  private pickedEntries(): Entry[] {
    const out: Entry[] = [];
    for (let i = 0; i < this.entries.length; i++) {
      if (this.picked.indexOf(this.entries[i].id) >= 0) {
        out.push(this.entries[i]);
      }
    }
    out.sort((a: Entry, b: Entry) => a.ts - b.ts);
    return out;
  }

  /** 勾中金额的合计，符号与列表里显示的一致（转入视角看成收到） */
  private pickedSum(): number {
    const list: Entry[] = this.pickedEntries();
    let s: number = 0;
    for (let i = 0; i < list.length; i++) {
      s += this.rowCents(list[i]);
    }
    return s;
  }

  private startSum(): void {
    this.tagName = '';
    this.tagPanel = false;
    this.sumMode = true;
    this.picked = [];
    this.sumHint = '';
  }

  private cancelSum(): void {
    this.sumMode = false;
    this.picked = [];
    this.sumHint = '';
  }

  /** 复制出去的文本：一行一笔，末行合计 */
  private sumText(): string {
    const list: Entry[] = this.pickedEntries();
    // 只要日期、备注、金额，贴到聊天里一眼能对上账
    let s: string = '';
    for (let i = 0; i < list.length; i++) {
      const e: Entry = list[i];
      s += fmtDay(e.ts);
      if (e.note.length > 0) {
        s += ' ' + e.note;
      }
      s += ' ' + fmtSigned(this.rowCents(e)) + '\n';
    }
    s += '合计 ' + fmtSigned(this.pickedSum());
    return s;
  }

  private copySum(): void {
    if (this.picked.length === 0) {
      this.sumHint = '先勾几条再复制';
      return;
    }
    const data: pasteboard.PasteData =
      pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.sumText());
    pasteboard.getSystemPasteboard().setData(data).then(() => {
      this.sumHint = '已复制 ' + this.picked.length.toString() + ' 笔，合计 ' + fmtSigned(this.pickedSum());
    }).catch((err: BusinessError) => {
      this.sumHint = '复制失败：' + err.message;
    });
  }

  private kindLabel(k: EntryKind): string {
    if (k === 'income') {
      return '收入';
    }
    if (k === 'expense') {
      return '支出';
    }
    if (k === 'capital') {
      return '出资';
    }
    if (k === 'opening') {
      return '结转';
    }
    return '转账';
  }

  /** 当前视角下这条账是不是「别人转给我的」 */
  private isIncoming(e: Entry): boolean {
    return e.kind === 'transfer' && this.scope !== SCOPE_ALL &&
      e.member !== this.scope && e.toMember === this.scope;
  }

  /** 列表里显示的金额：转入视角看成「收到」，其余按原符号 */
  private rowCents(e: Entry): number {
    return this.isIncoming(e) ? -e.cents : e.cents;
  }

  /** 只取前 rowLimit 条，剩下的滚到底再加载 */
  private capped(): Entry[] {
    const list: Entry[] = this.visible();
    if (list.length > this.rowLimit) {
      return list.slice(0, this.rowLimit);
    }
    return list;
  }

  /** 把账目拍平成「日期头 + 记录」的连续列表 */
  private buildRows(): ListRow[] {
    const rows: ListRow[] = [];
    let lastDay: string = '';
    const list: Entry[] = this.capped();
    for (let i = 0; i < list.length; i++) {
      const e: Entry = list[i];
      const day: string = fmtDayLabel(e.ts);
      if (day !== lastDay) {
        rows.push({ isDay: true, day: day, entry: e });
        lastDay = day;
      }
      rows.push({ isDay: false, day: day, entry: e });
    }
    return rows;
  }

  @Builder
  KindTab(label: string, k: EntryKind) {
    Text(label)
      .fontSize(FONT_SUB)
      .fontColor(this.entryKind === k ? Color.White : COL_SUB)
      .backgroundColor(this.entryKind === k ? COL_ACCENT : COL_CARD)
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .borderRadius(12)
      .margin({ right: 8 })
      .onClick(() => {
        this.entryKind = k;
        this.hint = '';
      })
  }

  /** 收支按钮：只占一个符号的位置，红底减、绿底加 */
  @Builder
  SignBtn(sign: string, k: EntryKind) {
    Text(sign)
      .fontSize(19)
      .fontWeight(FontWeight.Bold)
      .width(34)
      .height(38)
      .textAlign(TextAlign.Center)
      .fontColor(this.entryKind === k ? Color.White : (k === 'income' ? COL_INCOME : COL_EXPENSE))
      .backgroundColor(this.entryKind === k ? (k === 'income' ? COL_INCOME : COL_EXPENSE) : '#E6E8EC')
      .borderRadius(10)
      .margin({ right: 6 })
      .onClick(() => {
        this.entryKind = k;
        this.hint = '';
      })
  }


  /** 出资 / 转账：和 − + 同一排直接点，不再收进抽屉 */
  @Builder
  KindBtn(label: string, k: EntryKind) {
    Text(label)
      .fontSize(FONT_SUB)
      .height(38)
      .textAlign(TextAlign.Center)
      .padding({ left: 12, right: 12 })
      .fontColor(this.entryKind === k ? Color.White : COL_ACCENT)
      .backgroundColor(this.entryKind === k ? COL_ACCENT : COL_ACCENT_BG)
      .borderRadius(10)
      .margin({ right: 6 })
      .onClick(() => {
        this.entryKind = k;
        this.hint = '';
        if (k === 'transfer') {
          this.fixToMember();
        }
      })
  }


  @Builder
  CatChip(name: string) {
    Text(name)
      .fontSize(FONT_BODY)
      .fontColor(this.selectedCat === name ? COL_ACCENT : COL_TEXT)
      .backgroundColor(this.selectedCat === name ? COL_ACCENT_BG : '#EEF0F3')
      .padding({ left: 14, right: 14, top: 7, bottom: 7 })
      .borderRadius(16)
      .margin({ right: 8 })
      .onClick(() => {
        this.selectedCat = name;
      })
  }

  @Builder
  PayerChip(mi: MemberInfo) {
    Text(mi.name)
      .fontSize(FONT_SUB)
      .fontColor(this.payer === mi.id ? Color.White : COL_SUB)
      .backgroundColor(this.payer === mi.id ? COL_ACCENT : COL_CARD)
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .borderRadius(12)
      .margin({ right: 8 })
      .onClick(() => {
        this.payer = mi.id;
        this.hint = '';
        // 换了付款人，转入方要重新校正，否则可能出现「转给自己」
        this.fixToMember();
      })
  }

  @Builder
  ToMemberChip(mi: MemberInfo) {
    Text(mi.name)
      .fontSize(FONT_SUB)
      .fontColor(this.toMember === mi.id ? Color.White : COL_SUB)
      .backgroundColor(this.toMember === mi.id ? COL_ACCENT : '#EEF0F3')
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .borderRadius(12)
      .margin({ right: 8 })
      .onClick(() => {
        this.toMember = mi.id;
        this.hint = '';
      })
  }

  @Builder
  DeleteBtn(e: Entry) {
    // 结转记录是归档留下的基数，删掉余额就对不上了，不给删除入口
    // 勾选（打标签 / 小计）期间也不给左滑删除，避免误删
    if (e.kind !== 'opening' && !this.isPicking()) {
      Button('删除')
        .type(ButtonType.Normal)
        .fontSize(FONT_BODY)
        .fontColor('#FFFFFF')
        .backgroundColor(COL_EXPENSE)
        .height('100%')
        .width(76)
        .onClick(() => {
          this.askDelete(e);
        })
    }
  }

  /** 勾选模式下每行前面的方框：蓝底=已勾中，灰底=本来就有这个标签 */
  @Builder
  PickBox(e: Entry) {
    Text(this.hasTag(e, this.tagName) || this.isPicked(e.id) ? '✓' : '')
      .fontSize(13)
      .fontColor(Color.White)
      .width(22)
      .height(22)
      .textAlign(TextAlign.Center)
      .borderRadius(6)
      .backgroundColor(this.hasTag(e, this.tagName) ? COL_SUB : (this.isPicked(e.id) ? COL_ACCENT : '#FFFFFF'))
      .border({ width: 1.5, color: this.hasTag(e, this.tagName) ? COL_SUB : COL_ACCENT })
      .margin({ right: 10 })
  }

  /** 打标签面板里的已有标签，点了填进输入框 */
  @Builder
  TagChip(t: string) {
    Text('#' + t)
      .fontSize(FONT_SUB)
      .fontColor(this.tagInput === t ? Color.White : COL_ACCENT)
      .backgroundColor(this.tagInput === t ? COL_ACCENT : COL_ACCENT_BG)
      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
      .borderRadius(12)
      .margin({ right: 8, bottom: 8 })
      .onClick(() => {
        this.tagInput = t;
      })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
      // ---- 本月汇总 ----
      Column() {
        // 收起时只留一条：账目名 + 展开箭头，省出整块统计的空间
        Row() {
          Text('账目 · ' + (this.bookName.length > 0 ? this.bookName : Store.currentBookName()))
            .fontSize(11)
            .fontColor(COL_SUB)
            .layoutWeight(1)
          Text(this.expanded ? '收起 ▴' : '余额 ▾')
            .fontSize(FONT_SUB)
            .fontColor(COL_ACCENT)
            .padding({ left: 10, right: 0, top: 4, bottom: 4 })
            .onClick(() => {
              this.expanded = !this.expanded;
            })
        }
        .width('100%')

        if (this.expanded) {
          Row() {
            Column() {
              Text(this.scopeName())
                .fontSize(FONT_SUB)
                .fontColor(COL_SUB)
              Text(fmtPlain(this.myBalance()))
                .fontSize(30)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.myBalance() >= 0 ? COL_TEXT : COL_EXPENSE)
                .margin({ top: 2 })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            Column() {
              Text(this.scope === SCOPE_ALL ? '累计出资' : '总余额')
                .fontSize(FONT_SUB)
                .fontColor(COL_SUB)
              Text(fmtPlain(this.scope === SCOPE_ALL ? capitalTotal(this.entries) : this.totalBalance()))
                .fontSize(FONT_BODY + 4)
                .fontColor(this.scope === SCOPE_ALL
                  ? COL_INCOME
                  : (this.totalBalance() >= 0 ? COL_TEXT : COL_EXPENSE))
                .margin({ top: 2 })
            }
            .alignItems(HorizontalAlign.End)
          }
          .width('100%')
          .margin({ top: 8 })

          Row() {
            SumCell({ label: '期初余额', value: fmtPlain(Math.abs(this.opening())), color: COL_TEXT, valueSize: FONT_BODY + 2 })
            SumCell({ label: '本月收入', value: fmtPlain(Math.abs(this.monthSum().income)), color: COL_INCOME, valueSize: FONT_BODY + 2 })
            SumCell({ label: '本月支出', value: fmtPlain(Math.abs(this.monthSum().expense)), color: COL_EXPENSE, valueSize: FONT_BODY + 2 })
          }
          .width('100%')
          .margin({ top: 12 })
        }
      }
      .width('100%')
      .padding({ left: PAD + 2, right: PAD + 2, top: 12, bottom: this.expanded ? 14 : 10 })
      .backgroundColor(COL_CARD)
      .borderRadius(RADIUS)
      .margin({ left: PAD, right: PAD, top: 12 })

      // ---- 输入区 ----
      Column() {
        // 四种流水类型都在这一排直接点
        Row() {
          this.SignBtn('−', 'expense')
          this.SignBtn('+', 'income')
          this.KindBtn('出资', 'capital')
          this.KindBtn('转账', 'transfer')
        }
        .width('100%')
        .margin({ bottom: 10 })

        if (this.entryKind === 'transfer') {
          Row() {
            Text('转给')
              .fontSize(FONT_SUB)
              .fontColor(COL_SUB)
              .margin({ right: 10 })
            Scroll() {
              Row() {
                ForEach(this.toList(), (mi: MemberInfo) => {
                  this.ToMemberChip(mi);
                }, (mi: MemberInfo) => 't' + mi.id + '-' + mi.name)
              }
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .layoutWeight(1)
          }
          .width('100%')
          .margin({ bottom: 10 })
        }

        Row() {
          TextInput({ text: this.input, placeholder: '如 100 买菜' })
            .fontSize(FONT_BODY)
            .backgroundColor(COL_BG)
            .borderRadius(12)
            .border({ width: 1.5, color: COL_ACCENT })
            .padding({ left: 14, right: 14 })
            .height(46)
            .layoutWeight(1)
            .enterKeyType(EnterKeyType.Done)
            .onChange((v: string) => {
              this.input = v;
              this.hint = '';
            })
            .onSubmit(() => {
              this.submit();
            })
          Button('记')
            .fontSize(FONT_BODY)
            .height(46)
            .width(72)
            .margin({ left: 8 })
            .padding({ left: 0, right: 0 })
            .backgroundColor(COL_ACCENT)
            .onClick(() => {
              this.submit();
            })
        }
        .width('100%')

        if (this.hint.length > 0) {
          Text(this.hint)
            .fontSize(FONT_SUB)
            .fontColor(COL_EXPENSE)
            .width('100%')
            .margin({ top: 6, left: 4 })
        }

        // ---- 分类选择：只有支出/收入需要分类，出资/转账不挂分类 ----
        if (this.entryKind === 'expense' || this.entryKind === 'income') {
          Row() {
            Scroll() {
              Row() {
                ForEach(this.cats, (c: string) => {
                  this.CatChip(c);
                }, (c: string) => c)
              }
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .layoutWeight(1)
          }
          .width('100%')
          .margin({ top: 10 })
        }
      }
      .padding({ left: PAD, right: PAD, top: 12, bottom: 14 })
      .backgroundColor(COL_CARD)
      .borderRadius(RADIUS)
      .margin({ left: PAD, right: PAD, top: 10 })

      // ---- 明细范围切换；勾选模式（打标签 / 小计）下整行换成操作条 ----
      if (this.isPicking()) {
        Column() {
          Row() {
            Text(this.tagName.length > 0
              ? ('打「' + this.tagName + '」· 已选 ' + this.picked.length.toString() + ' 条')
              : ('已选 ' + this.picked.length.toString() + ' 条 · 合计 ' + fmtSigned(this.pickedSum())))
              .fontSize(FONT_SUB)
              .fontColor(COL_TEXT)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text('全选')
              .fontSize(FONT_SUB)
              .fontColor(COL_ACCENT)
              .padding({ left: 8, right: 8, top: 6, bottom: 6 })
              .onClick(() => {
                this.pickAllVisible();
              })
            if (this.tagName.length > 0) {
              Text('确定')
                .fontSize(FONT_SUB)
                .fontColor(this.picked.length > 0 ? Color.White : COL_SUB)
                .backgroundColor(this.picked.length > 0 ? COL_ACCENT : '#EDEFF2')
                .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                .borderRadius(12)
                .margin({ left: 4 })
                .onClick(() => {
                  this.applyTag();
                })
            } else {
              Text('复制')
                .fontSize(FONT_SUB)
                .fontColor(this.picked.length > 0 ? Color.White : COL_SUB)
                .backgroundColor(this.picked.length > 0 ? COL_ACCENT : '#EDEFF2')
                .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                .borderRadius(12)
                .margin({ left: 4 })
                .onClick(() => {
                  this.copySum();
                })
            }
            Text('取消')
              .fontSize(FONT_SUB)
              .fontColor(COL_SUB)
              .padding({ left: 10, right: 2, top: 6, bottom: 6 })
              .onClick(() => {
                if (this.tagName.length > 0) {
                  this.cancelTag();
                } else {
                  this.cancelSum();
                }
              })
          }
          .width('100%')

          if (this.sumHint.length > 0) {
            Text(this.sumHint)
              .fontSize(FONT_SUB - 1)
              .fontColor(COL_INCOME)
              .width('100%')
              .margin({ top: 2 })
          }
        }
        .width('100%')
        .padding({ left: PAD + 2, right: PAD + 2, top: 4, bottom: 6 })
      } else {
        Row() {
          Text(this.range === 'month' ? '当月流水' : '全部明细')
            .fontSize(FONT_SUB)
            .fontColor(COL_SUB)
            .layoutWeight(1)

          Text('标签')
            .fontSize(FONT_SUB)
            .fontColor(COL_ACCENT)
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .margin({ right: 8 })
            .onClick(() => {
              this.tagInput = '';
              // 从别的勾选模式切过来，先清掉上次的勾选
              this.sumMode = false;
              this.picked = [];
              this.sumHint = '';
              this.tagPanel = true;
            })

          Text('小计')
            .fontSize(FONT_SUB)
            .fontColor(COL_ACCENT)
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .margin({ right: 8 })
            .onClick(() => {
              this.startSum();
            })

          Row() {
            Text('当月')
              .fontSize(FONT_SUB)
              .fontColor(this.range === 'month' ? COL_ACCENT : COL_SUB)
              .backgroundColor(this.range === 'month' ? COL_ACCENT_BG : COL_CARD)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(12)
              .onClick(() => {
                this.range = 'month';
                this.rowLimit = 120;
              })
            Text('全部')
              .fontSize(FONT_SUB)
              .fontColor(this.range === 'all' ? COL_ACCENT : COL_SUB)
              .backgroundColor(this.range === 'all' ? COL_ACCENT_BG : COL_CARD)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(12)
              .margin({ left: 8 })
              .onClick(() => {
                this.range = 'all';
                this.rowLimit = 120;
              })
          }
        }
        .width('100%')
        .padding({ left: PAD + 2, right: PAD + 2, top: 4, bottom: 6 })
      }

      // ---- 记录列表 ----
      List() {
        ForEach(this.buildRows(), (row: ListRow) => {
          if (row.isDay) {
            ListItem() {
              Text(row.day)
                .fontSize(FONT_SUB)
                .fontColor(COL_SUB)
                .width('100%')
                .padding({ left: 4, top: 14, bottom: 6 })
            }
          } else {
            ListItem() {
              Row() {
                if (this.isPicking()) {
                  this.PickBox(row.entry)
                }
                Column() {
                  Row() {
                    Text(row.entry.cat)
                      .fontSize(FONT_SUB)
                      .fontColor(COL_ACCENT)
                      .backgroundColor(COL_ACCENT_BG)
                      .borderRadius(6)
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    Text(this.kindLabel(row.entry.kind))
                      .fontSize(FONT_SUB)
                      .fontColor(COL_SUB)
                      .borderRadius(6)
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .margin({ left: 6 })
                    Text(row.entry.note)
                      .fontSize(FONT_BODY)
                      .fontColor(COL_TEXT)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .margin({ left: 8 })
                      .layoutWeight(1)
                  }
                  .width('100%')

                  if (this.expanded) {
                    Row() {
                      Text(fmtTime(row.entry.ts))
                        .fontSize(FONT_SUB)
                        .fontColor(COL_SUB)
                      if (this.tagText(row.entry).length > 0) {
                        Text(this.tagText(row.entry))
                          .fontSize(FONT_SUB)
                          .fontColor(COL_ACCENT)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .margin({ left: 8 })
                          .layoutWeight(1)
                      }
                    }
                    .width('100%')
                    .margin({ top: 4 })
                  }
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Text(fmtSigned(this.rowCents(row.entry)))
                  .fontSize(19)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.rowCents(row.entry) >= 0 ? COL_INCOME : COL_EXPENSE)
                  .margin({ left: 8 })
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 10, bottom: 10 })
              .backgroundColor(COL_CARD)
              .borderRadius(RADIUS)
              .onClick(() => {
                // 勾选模式下行点击只切选中，不打开编辑
                if (this.isPicking()) {
                  this.togglePick(row.entry);
                  return;
                }
                // 结转记录只读，点开也没有可改的东西
                if (row.entry.kind !== 'opening') {
                  this.onEdit(row.entry);
                }
              })
            }
            .swipeAction({ end: this.DeleteBtn(row.entry) })
            .margin({ bottom: 8 })
          }
        }, (row: ListRow) => row.isDay
          ? ('d' + row.day)
          : ('e' + row.entry.id.toString() + '-' + row.entry.cents.toString() + '-' + row.entry.cat +
            '-' + row.entry.note + '-' + row.entry.ts.toString() + '-t' + this.tagText(row.entry)))

        // 上千笔时不让整份列表一次进内存：先渲染 120 条，滚到底再追加
        if (this.visible().length > this.rowLimit) {
          ListItem() {
            Row() {
              Text('已显示 ' + this.rowLimit.toString() + ' / ' + this.visible().length.toString() +
                ' 条，点这里再加载 200 条')
                .fontSize(FONT_SUB)
                .fontColor(COL_ACCENT)
                .textAlign(TextAlign.Center)
                .width('100%')
                .padding({ top: 12, bottom: 18 })
            }
            .width('100%')
            .onClick(() => {
              this.rowLimit += 200;
            })
          }
        }
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: PAD, right: PAD })
      .scrollBar(BarState.Off)

      if (this.visible().length === 0) {
        Text(this.range === 'all' ? '还没有账目。上面输一句，比如 -35 早饭' : '这个月还没有账目')
          .fontSize(FONT_SUB)
          .fontColor(COL_SUB)
          .margin({ bottom: 24 })
      }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(COL_BG)

      // ---- 打标签面板 ----
      if (this.tagPanel) {
        Column() {
          Blank()
            .layoutWeight(1)
            .onClick(() => {
              this.tagPanel = false;
            })

          Column() {
            Text('打标签')
              .fontSize(FONT_BODY + 4)
              .fontWeight(FontWeight.Medium)
              .fontColor(COL_TEXT)
              .width('100%')
              .margin({ bottom: 4 })
            Text('输入标签名，下一步勾选要打的账单')
              .fontSize(FONT_SUB)
              .fontColor(COL_SUB)
              .width('100%')
              .margin({ bottom: 12 })

            TextInput({ text: this.tagInput, placeholder: '标签名，如 载具' })
              .fontSize(FONT_BODY)
              .backgroundColor(COL_BG)
              .borderRadius(12)
              .border({ width: 1.5, color: COL_ACCENT })
              .padding({ left: 14, right: 14 })
              .height(46)
              .width('100%')
              .enterKeyType(EnterKeyType.Done)
              .onChange((v: string) => {
                this.tagInput = v;
              })
              .onSubmit(() => {
                this.startTagPick();
              })

            if (this.tagList().length > 0) {
              Text('用过的标签')
                .fontSize(FONT_SUB)
                .fontColor(COL_SUB)
                .width('100%')
                .margin({ top: 12, bottom: 8 })
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.tagList(), (t: string) => {
                  this.TagChip(t);
                }, (t: string) => 'tag-' + t + '-' + (this.tagInput === t ? '1' : '0'))
              }
              .width('100%')
            }

            Row() {
              Button('取消')
                .type(ButtonType.Normal)
                .fontSize(FONT_BODY)
                .fontColor(COL_SUB)
                .backgroundColor(COL_BG)
                .layoutWeight(1)
                .onClick(() => {
                  this.tagPanel = false;
                })
              Button('下一步：勾选账单')
                .fontSize(FONT_BODY)
                .backgroundColor(this.tagInput.trim().length > 0 ? COL_ACCENT : '#C8CDD4')
                .layoutWeight(2)
                .margin({ left: 10 })
                .onClick(() => {
                  this.startTagPick();
                })
            }
            .width('100%')
            .margin({ top: 18 })
          }
          .width('100%')
          .padding(PAD + 4)
          .backgroundColor(COL_CARD)
          .borderRadius({ topLeft: 20, topRight: 20 })
        }
        .width('100%')
        .height('100%')
        .backgroundColor('#55000000')
      }

      // ---- 删除后的撤销条 ----
      if (this.undoShow) {
        Row() {
          Text('已删除')
            .fontSize(FONT_SUB)
            .fontColor('#FFFFFF')
          Text(this.undoDesc)
            .fontSize(FONT_SUB)
            .fontColor('#D8DCE1')
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ left: 8 })
          Text('撤销')
            .fontSize(FONT_BODY)
            .fontColor('#7FD3A0')
            .fontWeight(FontWeight.Medium)
            .height(40)
            .padding({ left: 18, right: 18 })
            .borderRadius(10)
            .backgroundColor('#4A525B')
            .textAlign(TextAlign.Center)
            .onClick(() => {
              this.undoDelete();
            })
        }
        .width('92%')
        .padding({ left: 16, right: 10, top: 14, bottom: 14 })
        .backgroundColor('#383F47')
        .borderRadius(14)
        .margin({ bottom: 22 })
      }
    }
    .width('100%')
    .height('100%')
  }
}
