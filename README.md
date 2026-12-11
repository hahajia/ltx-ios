# LTX · iOS 客户端（局域网同步版）

手机端只是个「壳」：作品数据、封面、截图、字幕全部来自电脑上已经同步好的离线库，
通过局域网 HTTP 拉取，**不依赖手机能否打开源站**。

```
LTX-iOS/
├─ LTX.xcodeproj/          Xcode 工程（双击打开即可）
├─ LTX/                    源码
│  ├─ LTXApp.swift         入口
│  ├─ LibraryView.swift    列表 / 搜索 / 筛选 / 排序
│  ├─ DetailView.swift     详情 / 资源链接 / 截图 / 字幕
│  ├─ LANClient.swift      局域网同步（主要方式）
│  ├─ SyncEngine.swift     在线同步（可选：手机能打开源站时）
│  ├─ collector.js         页面内采集器（与电脑端同一套加密协议）
│  ├─ Store.swift          本地库 + 图片缓存
│  ├─ Models.swift         数据模型
│  ├─ SyncView.swift       设置页
│  └─ Info.plist
├─ pc-server/serve.mjs     电脑端局域网服务
├─ 启动局域网服务.bat       双击启动服务
└─ tools/gen_pbxproj.mjs   工程文件生成脚本（新增源码文件后重跑）
```

## 一、在电脑上做什么

1. 先在 `C:\Users\Administrator\Desktop\LTX` 里跑一次 `同步源站.bat`，把采集做完整（这部份沿用原来的采集方式）。
2. 双击 `LTX-iOS\启动局域网服务.bat`。窗口会显示：

   ```
   手机填这个地址：http://192.168.0.112:8790
   ```

   保持这个窗口开着（关掉即停止服务）。

服务对外提供：
- `GET /api/status` — 作品数、封面/截图数量、更新时间
- `GET /api/catalogue` — 全量作品 JSON（封面/截图/字幕已改写成本机直链）
- `GET /images/… /shots/… /subs/… /avatars/…` — 原始文件

## 二、构建 App（需要一台 Mac）

1. Xcode 16 或更新版本，打开 `LTX.xcodeproj`（工程最低支持 **iOS 15.4**）。
2. 选中 `LTX` target → Signing & Capabilities：
   - Team 选你自己的 Apple ID（免费账号即可，App 有效期 7 天）
   - Bundle Identifier 改成唯一的，例如 `com.你的名字.ltx`
3. iPhone 用数据线连 Mac，选中设备后 ⌘R 运行。
4. 首次运行需要在 iPhone「设置 → 通用 → VPN与设备管理」里信任你的开发者证书。

> 免费账号签出来的 App 7 天后需要重签；有 99 美元开发者账号则 1 年。

## 三、手机上怎么用

1. 打开 App → 点右上角 ↻ → **局域网同步（电脑端离线库）**。
2. 填电脑上显示的地址（例如 `http://192.168.0.112:8790`）→ 测试连接 → 会显示电脑端作品数。
3. 点「拉取全部作品到本机」，几秒钟完成（约 7 MB）。
4. 返回列表：搜索、状态筛选、女优/题材/片商、排序、详情、复制 ed2k/磁力、打开字幕/JavDB。

封面和截图在电脑服务开着、手机在同一 Wi-Fi 时直接加载，看过的会缓存到手机；
离开 Wi-Fi 后已缓存的部分仍可显示，没缓存的显示占位图。

电脑端跑一次 `同步源站.bat` 更新数据后，手机上再拉一次即可刷新（作品数、链接都会更新）。

## 四、可选：直接连源站

`同步` 菜单里还有「在线同步（直接连源站）」：在 App 内用 WKWebView 打开源站、
过完人机验证后，在页面里跑同一套加密采集器（ECDH + HKDF + AES-256-GCM）拉全量。

如果手机浏览器打不开源站（DNS/网络限制），这条路会失败 —— 那就用局域网同步，效果一样。

## 五、已知限制

- 只做浏览与取链：不内置播放器、不做 ed2k/磁力下载；链接复制后交给其他 App。
- 评论、片单、账号相关功能依赖源站服务端，此客户端不提供。
- 「热门/推荐」这类服务端排序不提供，只有评分 / 入库时间 / 发行日期 / 番号。
- 局域网是明文 HTTP（`Info.plist` 里为此放开了 ATS），仅建议在自家 Wi-Fi 使用。

## 六、改了代码之后

新增/删除 `.swift` 文件后，重新生成工程文件：

```bash
cd LTX-iOS
node tools/gen_pbxproj.mjs
```

或者改用 XcodeGen：`xcodegen generate`（仓库里带 `project.yml`）。

## 七、仓库编译（GitHub Actions，出未签名 IPA）

推上 GitHub 后不用 Mac 也能出包：

1. 新建空仓库（Private / Public 都行）。
2. 本地推送（首次）：
   ```bash
   cd LTX-iOS
   git remote add origin https://github.com/<你的用户名>/ltx-ios.git
   git branch -M main
   git push -u origin main
   ```
   > 私有仓库推送时会让你登录：用户名填 GitHub 账号，密码填 **Personal Access Token**（Settings → Developer settings → Personal access tokens → 勾 `repo`）。
3. 打开仓库 → **Actions** → 左侧 `Build unsigned IPA` → 等两分钟。
4. 这次运行的页面底部 **Artifacts** 下载 `LTX-unsigned-ipa`，解压得到 `LTX-unsigned.ipa`。
5. 用你平时的方式签名安装（Sideloadly / iOS App Signer / TrollStore 等）；免费账号签出来的 7 天有效。

工作流在 `.github/workflows/build-ipa.yml`（注意别改成 `macos-14`：该镜像已下线，任务会被立刻取消）：`macos-latest` 上 `xcodebuild` 关闭签名编译，再把 `Payload/` 压成 ipa 上传。
不想用 CI 也行，在 Mac 上跑 `scripts/build-ipa.sh` 效果一样。