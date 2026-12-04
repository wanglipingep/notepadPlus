# Universal DMG 打包

在项目根目录构建同时支持 Apple 芯片与 Intel 的 Release：

```sh
xcodebuild -project NotepadPlus.xcodeproj -scheme NotepadPlus \
  -configuration Release \
  -destination 'generic/platform=macOS,variant=Mac Catalyst' \
  -derivedDataPath /tmp/notepadplus-release \
  CODE_SIGNING_ALLOWED=NO ARCHS='arm64 x86_64' ONLY_ACTIVE_ARCH=NO \
  SWIFT_ENABLE_EXPLICIT_MODULES=NO SWIFT_USE_INTEGRATED_DRIVER=NO build

bash Distribution/package-dmg.sh \
  /tmp/notepadplus-release/Build/Products/Release-maccatalyst/NotepadPlus.app
```

脚本读取应用中的版本号，校验正式 Bundle ID 和两个架构，在副本中保留有效签名或执行本地签名，再生成 `dist/NotepadPlus-版本号-universal.dmg` 及 SHA-256 文件。

DMG 使用标准 DiskImages 流程创建 HFS+ 文件系统和 UDZO 压缩，避免 `makehybrid` 附加的 Finder 元数据破坏应用签名。生成后自动只读挂载，严格核验包内签名、双架构、版本、`/Applications` 入口和日志，成功后卸载并输出安装包。镜像包含应用、指向 `/Applications` 的快捷入口、安装说明和版本日志。双击 DMG 后将应用拖入“应用程序”即可安装。

当前安装包采用本地签名，未进行 Apple Developer ID 公证；首次打开方式见 `首次打开说明.txt`。指定相同版本号时，脚本会替换对应的 DMG 与校验文件。

## 版本更新清单（网站配合）

应用启动后（仅在前台、最多每 24 小时一次）会读取 `https://wanglp.cn:8081/notepadplus/latest.json` 判断是否有新版本；读不到时退回解析下载页 `/notepadplus/download/`。

打包脚本会同时生成 `dist/latest.json`，例如：

```json
{
  "version" : "2.9.9",
  "build" : 30,
  "releaseDate" : "2026-12-05",
  "pageURL" : "https://wanglp.cn:8081/notepadplus/download/",
  "downloadURL" : "https://wanglp.cn:8081/notepadplus/download/NotepadPlus-2.9.9-universal.dmg",
  "sha256" : "…",
  "notes" : "取自 CHANGELOG 对应版本的条目"
}
```

发布新版本时，把 DMG 上传到 `notepadplus/download/`，再把 `latest.json` 上传到 `notepadplus/latest.json`（最后上传清单，避免用户提前看到提醒却下载不到）。只有 `version` 为必填；`build` 用于同版本重新打包时的区分。下载地址可用 `NOTEPADPLUS_DOWNLOAD_BASE` 覆盖。

nginx 需要让这个文件以 JSON 返回、不走 HTML 兜底页，并禁止缓存：

```nginx
location = /notepadplus/latest.json {
    default_type application/json;
    add_header Cache-Control "no-cache";
    try_files $uri =404;
}
```

网络不可用或清单格式不对时，自动检查不会弹任何提示，也不影响打开和使用应用；6 小时后静默重试。自动提醒之间至少间隔 24 小时，用户选择“跳过此版本”后该版本不再提醒。
