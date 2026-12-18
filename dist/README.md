# 阿三记账本 · 安卓版下载

> 同一款记账 App 的 **Android 原生版**（Kotlin + Compose），数据存在手机本地，不联网。
> 鸿蒙版已上架华为应用市场，搜索「阿三记账本」即可安装；本目录是安卓版的测试安装包。

## 直接下载

| 平台 | 地址 |
| --- | --- |
| GitHub | https://raw.githubusercontent.com/shuyouliu/ledger/main/dist/asan-ledger-android-1.0.0.apk |
| Gitee（国内快） | https://gitee.com/shuyouliu/ledger/raw/master/dist/asan-ledger-android-1.0.0.apk |

用**手机浏览器**打开上面的链接就会开始下载。微信内置浏览器不能下 APK，请复制到浏览器里打开。

## 最新版本

| 版本 | 文件 | 大小 | 说明 |
| --- | --- | --- | --- |
| 1.0.0 | `asan-ledger-android-1.0.0.apk` | 5.99 MB | 首个测试版：记账 / 统计 / 账号 / 开单 / 维护 |

## 界面

| 记账 | 统计 | 开单 |
| --- | --- | --- |
| ![](screenshots/01-记账.png) | ![](screenshots/02-统计.png) | ![](screenshots/04-开单.png) |

更多截图见 `screenshots/`，`07-单据样张.png` 是开单导出的单据效果（241×140mm 二联纸）。

## 安装提示

1. 下载完成后点开文件安装。
2. 提示「应用未经安全检测」或「禁止安装未知来源应用」时，选择「仍然安装」或在系统设置里允许当前浏览器安装应用。
3. 小米 / OPPO / vivo 需要先关闭「纯净模式」，或单独允许该来源安装。
4. **纯血鸿蒙（HarmonyOS NEXT）装不了 APK**，请装华为应用市场里的鸿蒙版。

## 这个包的信息

- 包名：`com.shuyouliu.ledger`
- 签名：release 正式签名，SHA-256 `ed31c6fa8f6332cdf8aa2b7cfc50c284053e222ab0b76ad239b53c4cc4a7ae21`
- 权限：**不申请联网权限**，装上就是纯本地读写
- 最低系统：Android 8.0（API 26）

## 数据在哪

存在应用自己的沙箱里（SQLite），卸载应用会一起删掉。
换手机或卸载前，请在「维护 → 导出备份」存一份 JSON，新手机上用「从备份恢复」导回去。

## 版本更新

用同一份签名覆盖安装，数据保留。若提示签名冲突，说明装过别的渠道的包，需要先卸载——卸载前务必先导出备份。
