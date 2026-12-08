# 记账本 · HarmonyOS NEXT

一个尽量小的个人记账 App：一行输入即入账，按分类和按月看合计。
没有账号、没有联网、没有第三方依赖、没有图表库，全部界面都是原生 ArkUI。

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
| 合计 | 记账页顶部 | 全部账目的净额、收入、支出、笔数 |
| 分类统计 | 统计页 | 该时间段每个分类的收支和笔数，点一下展开明细 |
| 月度统计 | 统计页顶部 | `<` `>` 切月份，或点「全部」看不限月份的汇总 |
| 改账目 | 点任意一条 | 金额、分类、备注、时间四项都能改，改完合计立刻重算 |
| 删账目 | 列表左滑 | 左滑露出「删除」 |
| 分类维护 | 记账页分类行右边「分类」 | 新增 / 改名 / 删除；改名会同步改掉用到的账目；**还有账目在用的分类不允许删** |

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
- 备份/换机：DevEco Studio → Device File Browser 把这个文件拷出来即可；恢复就放回去再启动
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

## 已知限制

- 这个工程是在**没有 HarmonyOS SDK 的机器上写的**，还没有经过一次真实编译。DevEco 首次同步后如果 ArkTS 类型检查报错，按提示微调即可（大概率是 `TextInput` 的受控写法或类型标注细节）
- 界面只有中文；`en_US` 资源只是占位
- 没有导入/导出界面，备份靠拷 JSON 文件
- 没有多账本、预算、图表、云同步
- 列表没有分页，账目到几万条时首屏会变慢（个人记账一般到不了）
