# 阿三记账本 · HarmonyOS NEXT

一个尽量小的记账 App：一行输入即入账，按分类和按月看合计；合伙做生意能分账；做小生意的能开单，单据能直接打到针式打印机上。

没有账号、没有联网、没有第三方依赖、没有图表库，全部界面都是原生 ArkUI。

已上架华为应用市场，搜索「阿三记账本」即可安装。

## 开单：手机开完单，直接打出来

1.0.6 起支持按纸质销售单的版式开单，1.0.7 起支持针式打印机套打。

- 三种抬头：销售单、报价单、送货单
- 抬头三栏九项，含单据备注、收款卡号、收款户名，跟纸质单一致
- 客户、商品自动记忆：下次输几个字点「用」，回填单位、单价
- 明细逐行录入，自动算金额、合计、中文大写，支持已付定金、收款合计、此前欠款
- 导出 PDF 后调起系统分享，发给客户、另存为、存中转站都行
- **出厂版式是 241×140mm（80 列二等分二联纸）**，票据打印机可以直接套打，不用裁
- 版式是模板驱动的：维护页「单据版式」里导入模板文件就能换纸张和排版，不用等 App 升级

内置三套模板（在 `上架/模板/`）：241×140 二联纸（7 行明细）、A5 横版 210×148（7 行）、A4 横版 297×210（13 行）。导入路径：维护 → 单据版式 → 导入模板文件。

## 怎么记一笔

1. 顶部输入框写一句，回车或点「记一笔」
2. 金额开头带正负号：`+` 是收入，`-` 是支出；不写符号按支出算
3. 金额后面**整段都是备注**，可以带空格，也可以不写
4. 分类在输入框下面横着选，默认选中第一个
5. **时间自动取当前时刻，不用输**

```
-1000 买菜 周末            → 支出 1000，备注「买菜 周末」
+8000 工资                 → 收入 8000，备注「工资」
-12.5 奶茶                 → 支出 12.5（支持两位小数）
35 打车                    → 没写符号，按支出 35 记
```

## 功能

| 功能 | 在哪里 | 说明 |
|---|---|---|
| 本月汇总 | 记账页顶部 | 期初余额、本月收入、本月支出、本月期末结余，另列全部余额 |
| 明细切换 | 记账页列表上方 | 「当月」只看本月流水，「全部」翻看所有记录 |
| 更多 | 记账页分类行右边「更多」 | 按月选择、年度汇总、导出/导入 JSON、示例数据、本月分类支出图表 |
| 分类统计 | 统计页 | 该时间段每个分类的收支和笔数，点一下展开明细 |
| 月度统计 | 统计页顶部 | `<` `>` 切月份，或点「全部」看不限月份的汇总 |
| 改账目 | 点任意一条 | 金额、分类、备注、时间四项都能改，改完合计立刻重算 |
| 删账目 | 列表左滑 | 左滑露出「删除」 |
| 分类维护 | 记账页分类行右边「分类」 | 新增 / 改名 / 删除；改名会同步改掉用到的账目；**还有账目在用的分类不允许删** |
| 开单 | 底部「开单」Tab | 销售单 / 报价单 / 送货单，导 PDF，241×140 二联纸套打，版式可导入模板 |

首次启动预置 9 个分类：餐饮、交通、购物、居住、医疗、娱乐、工资、奖金、其他。

## 数据放在哪

整个账本就是**一个 JSON 文件**，放在应用沙箱：

```
/data/storage/el2/base/haps/entry/files/ledger.json
```

结构：

```json
{
  "version": 1,
  "categories": ["餐饮", "交通", "..."],
  "entries": [
    { "id": 1, "cents": -100000, "cat": "餐饮", "note": "买菜 周末", "ts": 1765180800000 }
  ],
  "nextId": 2
}
```

- 金额一律存**整数分**（`-100000` = -1000 元），不会有 `0.1 + 0.2` 那种浮点误差
- **覆盖安装 / 应用市场升级**：私有沙箱保留，账本不丢；**卸载后重装**会清空沙箱，所以卸载前先备份
- 每次保存会自动把上一份主文件轮转成 `ledger.bak.json`；主文件损坏时启动自动从备份恢复
- 防丢备份：「更多 → 备份到手机下载」把 JSON 存到系统下载目录（卸载、换机后仍在）；「更多 → 从手机导入」选这份备份恢复
- 文件损坏或手改错：程序会跳过坏条目继续跑，不会崩

## 构建与运行

需要 **DevEco Studio 5.x**（HarmonyOS NEXT SDK，API 12）：

1. DevEco Studio → Open → 选本目录
2. 等首次自动同步（`ohpm install`）
3. File → Project Structure → Signing Configs → 勾选 `Automatically generate signature`（要登录华为账号）
4. 选真机或模拟器，Run `entry`

命令行构建（`hvigorw` 是 DevEco 首次同步时生成到根目录的，仓库里没带）：

```powershell
.\hvigorw assembleHap --mode module -p product=default
```

产物：`entry/build/default/outputs/default/entry-default-signed.hap`

## 目录结构

```
AppScope/
  app.json5                                包名 com.shuyouliu.ledger、版本、图标
  resources/base/media/app_icon.png        桌面图标
entry/src/main/
  module.json5                             Ability 声明、桌面入口
  ets/
    entryability/EntryAbility.ets          入口 Ability，只负责载入 Index
    model/
      Types.ets                            Entry / LedgerData 等类型
      Store.ets                            JSON 文件读写、增删改、分类维护
      Fmt.ets                              输入解析、金额/日期格式化
      Stats.ets                            按分类 / 按月 / 按时间段汇总
    pages/Index.ets                        主页面：顶部合计 + 两个 Tab + 浮层调度
    view/
      HomeView.ets                         记账页：输入行、分类芯片、按天分组列表
      StatsView.ets                        统计页：时间段切换、合计、分类汇总
      EditSheet.ets                        改账目浮层（四项全可改）
      CategorySheet.ets                    分类维护浮层
      Theme.ets                            颜色和字号常量
  resources/                                字符串、颜色、图标、页面清单
```

## 发布包

Release 模式构建（命令行需先设置 `DEVECO_SDK_HOME`、`JAVA_HOME`、`NODE_HOME`）：

```powershell
.\hvigorw assembleApp --mode project -p product=default -p buildMode=release
```

产物：`build/outputs/default/ledger-default-signed.app`（上传 AGC 时由云端用云管理证书重签），符号表 `build/outputs/default/symbol/release/app-symbol.zip`。

> **出发布包前必须确认**：`model/Store.ets` 里的 `PRESET_SAMPLE_WHEN_EMPTY` 改为 `false`，否则真实用户首次打开会看到演示账目。当前为 `true`，仅用于截图。

## 已知限制

- 界面只有中文；`en_US` 资源只是占位
- 沙箱内的 JSON / CSV 导出供本地留档；跨卸载、换机请用「备份到手机下载」，再从「从手机导入」恢复
- 「更多→示例数据」一键填入一套中性演示账目（覆盖当前记录），用于预览界面效果
- 没有预算、没有云同步、没有多设备实时协作
- 开单的客户和商品是本地记忆的，没有独立的客户档案库
- 列表没有分页，账目到几万条时首屏会变慢（个人记账一般到不了）

## 同一作者的其他开源项目

- **[AsanInfo 阿三信息](https://gitee.com/shuyouliu/aiinfo)** — 482 KB 的 Windows 悬浮便签，纯 Win32 + Direct2D 自绘。查原型地址、抄 JVM 参数、找数据库账号，眼睛扫一下就行，带账号台账和截屏
- **[asanShell](https://gitee.com/shuyouliu/asanshell)** — 0.9 MB 的 Windows 开源 SSH 终端，C++17 / Qt6 自己画字符网格。中文双宽对齐、输入法不乱跳、滚轮方向按场景分开处理
