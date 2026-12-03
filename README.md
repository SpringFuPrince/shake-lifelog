<h1 align="center">拾刻 · Shake</h1>

![拾刻 v2.0 封面，展示 iPhone 和 Mac 首页的咖啡馆回忆](docs/assets/hero.jpg)

<p align="center">
  <a href="#界面预览">界面预览</a> ·
  <a href="#使用方法">使用方法</a> ·
  <a href="#从源码运行">从源码运行</a> ·
  <a href="#cloudkit-配置">CloudKit 配置</a> ·
  <a href="#测试">测试</a> ·
  <a href="#许可证">许可证</a>
</p>

拾刻是面向 iPhone 和 Mac 的本地优先生活记录工具。拍下一餐、手动记一次体重，或存下一条学到的知识，之后可以按关键词、日期和类别回看。如果你平时用 Codex 等个人 Agent，也可以在 Mac 上按需开放只读访问，让它根据你选定的记录做回顾。

## v2.0 更新

- iPhone 首页从本机历史照片中每天选出一张回忆。记录足迹、体重趋势和最近记录可以在同一页查看。
- Mac 首页增加每周运动统计和记录足迹。「档案」可在列表与照片网格间切换，也可通过日历跳到指定日期。详情可用方向键连续查看。
- iPhone 和 Mac 支持局域网双向同步。Mac 手动新增的图文记录也可以回到 iPhone，记录编辑、删除和恢复在 iPhone 上操作。

## 界面预览

以下截图来自运行中的 iPhone 模拟器和 Mac 应用。示例记录配有咖啡馆的鲜花、冰拿铁、露台早餐和越南菜的实拍照片。

<p align="center">
  <img src="docs/assets/iphone.jpg" alt="iPhone 首页展示咖啡馆回忆、记录足迹和近期记录" width="235">
  <img src="docs/assets/mac.jpg" alt="Mac 首页展示运动统计、记录足迹和近期生活照片" width="640">
</p>

照片按 [Unsplash License](https://unsplash.com/license) 使用。摄影者为 [Margo Evardson（咖啡馆）](https://unsplash.com/photos/flowers-coffee-and-pastry-on-a-rustic-wooden-table-xCkONKfffuU)、[Mayur（冰拿铁）](https://unsplash.com/photos/clear-drinking-glass-with-ice-and-white-liquid-QxfXv6v22lA)、[Pete Walls（早餐）](https://unsplash.com/photos/croissant-and-coffee-served-outdoors-by-water-IG-9Pvs353c)和 [Toan Le（午餐）](https://unsplash.com/photos/a-table-filled-with-various-vietnamese-dishes-and-ingredients-BsxAy9ukdNA)。

## 使用方法

### iPhone 管理记录，Mac 新建与回看

- **记录**：在 iPhone 的「拍摄」页拍照后可直接保存，也可以调整建议类别。从首页手动新增可只记一句话。从日历可按日补记，从相册选图时可采用照片中可读取的拍摄时间。常用类别包括饮食、体重、心情、知识和运动。
- **回看**：iPhone 时间线可从日期按钮里的「浏览选项」切换列表、照片和月历。Mac 档案可用触控板捏合或按住 `⌘` 滚动切换到照片网格。两端都支持按关键词、日期和类别查找记录。iPhone 可以编辑、删除和从「最近删除」恢复记录。点首页有记录的圆点可查看当天记录，点空白圆点可回到最近记录。
- **存储**：两端先写入各自的本机 SQLite，照片单独存放。照片文件会清理位置元数据，记录中单独保存的拍摄地点会随备份和同步转移。

### 局域网同步

1. 将 iPhone 和 Mac 连到同一 Wi-Fi。
2. 在 Mac 打开侧栏「同步」，选择「配对 iPhone」显示二维码。
3. 在 iPhone 打开「我的」，在局域网同步卡片选择「配对 Mac」，扫描二维码。

配对后，两台设备连同一 Wi-Fi、Mac 打开拾刻且 iPhone 拾刻在前台时，会自动同步记录和照片。也可以在 iPhone 的「我的」或 Mac 的「同步」中点击「立即同步」。iPhone 的新增、编辑、删除和恢复会同步到 Mac，Mac 手动新增的记录和照片会同步到 iPhone。相同 ID 的记录以 iPhone 为准，包括已删除记录。请将两台设备都更新到 v2.0 后使用双向同步。

### CloudKit 同步

使用按下文签名的 CloudKit 构建，并在 iPhone 和 Mac 登录同一 Apple 账户。在 iPhone 的「我的」或 Mac 的「同步」中启用 iCloud 同步并确认账户。Mac 只上传手动新增的记录和照片，已有记录以 iPhone 同步的状态为准。启用后也可在同一页面点击「立即同步」。

### 导出备份

在 iPhone 的「我的」或 Mac 的「设置」选择「导出备份」。保存的 ZIP 包含当前未删除记录的清单和本机已有的关联照片文件。在 iPhone 选择「从备份恢复」可先预览，再合并到当前资料库。合并会跳过已有 ID，包括在最近删除中的记录。

### 本机 MCP

在 Mac 的「Agent」页点击「启动服务」，或通过拾刻菜单栏开启 MCP。服务监听 `127.0.0.1:17876`，同一台 Mac 上的客户端可以只读查询记录和照片。关闭服务即可撤销访问。

例如，将拾刻接入同一台 Mac 的 Codex：

```sh
codex mcp add shake --url http://127.0.0.1:17876/mcp
```

重新打开 Codex 会话后，可先调用 `list_categories` 检查连接。需要按场景回顾生活记录时，可在拾刻的 Agent 页安装 `shake-life-log` Skill。见 [Agent 接入说明](Skills/shake-life-log/setup.md)。

## 从源码运行

- **系统要求**：应用目标为 iOS 17+、macOS 14+。开发需要一台 Mac，以及提供 Swift 5.9 或更新版本、支持所选 iOS 模拟器或真机的 Xcode。
- **Xcode 工程**：克隆本仓库后打开 [Shake.xcodeproj](Shake.xcodeproj)。iPhone 选用 `Shake-iOS` Scheme 和 iPhone 模拟器，Mac 选用 `Shake-macOS` Scheme 和「My Mac」。直接 Run 即可构建并启动。
- **默认 Debug**：以本机模式运行，可在模拟器与 Mac 上使用本机记录和相应功能，无需配置 CloudKit。要部署到自己的 iPhone，请在 iOS Target 的「Signing & Capabilities」设置可用签名团队和 Bundle ID，连接已启用开发者模式的设备，选择该设备后 Run。
- **更新工程**：增删 App 源文件后，可安装 XcodeGen 并在根目录运行 `xcodegen generate`。已有工程可直接打开，Swift Package 会自动识别共享源码。

可用以下命令检查 Debug 构建：

```sh
xcodebuild -project Shake.xcodeproj -scheme Shake-iOS -configuration Debug \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Shake.xcodeproj -scheme Shake-macOS -configuration Debug \
  -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build
```

## CloudKit 配置

当前维护者没有 Apple Developer Program 会员资格。CloudKit 的签名真机双端同步、推送和生产容器尚未完成端到端验证。

1. 使用有效的 Apple Developer Program 会员资格及有配置权限的签名团队。在 Xcode 为 `Shake-iOS` 和 `Shake-macOS` 两个应用目标选择该团队并配置签名。
2. 在团队下为两个 App 注册各自的 Bundle ID，替换 [project.yml](project.yml) 中默认的 `cn.shake.lifelog.ios` 和 `cn.shake.lifelog.mac`。使用 XcodeGen 重新生成工程，并核对签名设置。
3. 为两个 App 启用 iCloud（CloudKit）和 Push Notifications，并关联到同一个团队所有的 iCloud 容器。将默认容器 `iCloud.cn.shake.lifelog` 替换为你自己的容器，更新 [iOS entitlements](Apps/iOS/Shake.entitlements)、[macOS entitlements](Apps/macOS/Shake.entitlements) 和 [CloudSync.swift](Sources/ShakeCore/CloudSync.swift)。
4. 保留 iOS 的后台远程通知配置，确认签名后的 Push entitlement 与构建环境匹配。将 Scheme 的 Run 配置改为 `CloudDevelopment`，用同一 Apple 账户在 iPhone 和 Mac 上测试。需要生产部署时，在 CloudKit Dashboard 部署已验证的 schema，再以 `CloudProduction` 检查生产容器、推送与同步。

[Apple 的 CloudKit 配置文档](https://developer.apple.com/documentation/cloudkit/enabling-cloudkit-in-your-app)

## 测试

在项目根目录运行：

```sh
swift test
```

Swift Package 测试覆盖记录模型、SQLite、备份、局域网同步和 Mac 本机 MCP 等逻辑。部分局域网用例需要 Mac 具备私有 IPv4 地址。要运行界面测试，在 Xcode 用 `Shake-iOS` 选择已启动的 iPhone 模拟器，或用 `Shake-macOS` 选择「My Mac」，然后选择 Product → Test。

## 项目结构

| 路径 | 内容 |
| --- | --- |
| `Apps/iOS`、`Apps/macOS` | 两端入口和平台功能 |
| `Sources/ShakeCore`、`Sources/ShakeUI` | 数据层、同步和共享界面 |
| `Sources/ZIPFoundation` | 随项目构建的 ZIP 支持 |
| `Tests` | Swift 测试、界面测试及合成素材 |
| `Skills/shake-life-log` | 接入本机 MCP 的可选 Agent Skill |

## 许可证

拾刻自有代码使用 [MIT 许可证](LICENSE)。

内置的 ZIPFoundation 0.9.20 使用 MIT 许可证，见 [ZIPFoundation 版权声明和许可全文](docs/ZIPFoundation-LICENSE)。
