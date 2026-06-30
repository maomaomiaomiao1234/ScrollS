# ScrollS 构造记录

ScrollS 是一个使用原生 Swift / SwiftUI 实现的长截图工具，面向 macOS、iPhone 和 iPad 三端。当前版本采用三端一致的基础流程：导入多张已有截图，按顺序排列，自动或手动处理重叠区域，生成一张竖向 PNG 长图，并支持预览和导出。

## 目标

- 使用原生 Swift 语言实现。
- 使用 SwiftUI 构建界面。
- 匹配 macOS、iPhone、iPad 三端。
- 支持长截图生成、预览和导出。
- 支持保存到系统照片、应用内收藏和历史展示。
- UI 遵循 `swiftui-design-skill` 的暖中性、工具型、低干扰设计方向。

## 平台方案

iOS 和 iPadOS 不允许第三方 App 直接截取其他 App 的滚动内容，因此 ScrollS 的跨平台基础方案是“导入截图后拼接”。这个方案能同时覆盖 macOS、iPhone 和 iPad。

macOS 后续可以扩展 ScreenCaptureKit 直连屏幕捕获模式，但该能力需要屏幕录制权限，并且不适合作为 iOS / iPadOS 的共享基础能力。

## 工程结构

- `ScrollS.xcodeproj`: Xcode 工程，包含两个 App target。
- `ScrollS`: iOS 通用 target，覆盖 iPhone 和 iPad。
- `ScrollS Mac`: macOS target。
- `ScrollS/Sources/ScrollSApp.swift`: App 入口。
- `ScrollS/Sources/ContentView.swift`: 三端共享 SwiftUI 主界面。
- `ScrollS/Sources/DesignSystem.swift`: 颜色、字体、间距、圆角等设计 token。
- `ScrollS/Sources/PlatformImage.swift`: `UIImage` / `NSImage` 跨平台桥接。
- `ScrollS/Sources/ImageStitcher.swift`: 长图拼接核心。
- `ScrollS/Sources/StitchViewModel.swift`: 导入、排序、生成、导出状态管理。
- `ScrollS/Sources/PNGDocument.swift`: PNG 文件导出文档类型。
- `ScrollS/Sources/SavedLibrary.swift`: 收藏元数据、PNG 文件持久化和照片保存。
- `Tests/ImageStitcherSmokeTest.swift`: 拼接核心 smoke test。
- `Tests/ImageStitcherPerformanceTest.swift`: iPhone 分辨率级别的拼接性能基准。
- `Tests/SavedLibrarySmokeTest.swift`: 收藏持久化 smoke test。
- `docs/brand-spec.md`: UI 设计方向和 token 记录。

## 构造过程

1. 创建空工程结构。
2. 手写 `ScrollS.xcodeproj/project.pbxproj`，建立 `ScrollS` 和 `ScrollS Mac` 两个 App target。
3. 将主要 Swift 源码放入 `ScrollS/Sources`，让 iOS 和 macOS target 共享业务代码。
4. 添加跨平台图片桥接层，将 `UIImage` / `NSImage` 统一转换为 `CGImage`，再用于拼接和 PNG 编码。
5. 实现 `ImageStitcher`：
   - 支持输出宽度缩放。
   - 支持手动重叠裁剪。
   - 支持基于灰度采样的智能重叠检测。
   - 输出 `NativeImage`、PNG 数据、像素尺寸和检测到的重叠值。
6. 实现 `StitchViewModel`：
   - 从 Photos / Files 导入图片。
   - 维护截图队列。
   - 支持删除、重排、清空。
   - 在后台任务调用拼接核心，并支持取消。
   - 只常驻压缩原图数据和小缩略图，避免全尺寸图片长期占用内存。
7. 实现 SwiftUI 界面：
   - iPhone 使用“创建 / 收藏”双标签和底部固定主操作区。
   - `NavigationSplitView` 适配 Mac / iPad 宽屏。
   - 左侧为导入、参数、队列、操作区。
   - 右侧为生成后的长图预览。
   - iPhone 生成后立即进入结果页。
8. 按设计 skill 补充 UI 规范：
   - 暖中性色背景。
   - 单一暖色强调色。
   - SF Symbols 图标。
   - 系统 serif 标题与 SF Pro 正文。
   - 避免紫蓝渐变、emoji 图标和泛化营销型 hero。
9. 添加 `README.md`、`docs/brand-spec.md` 和 `.gitignore`。
10. 添加 `Tests/ImageStitcherSmokeTest.swift` 验证拼接核心。

## 当前功能

- 从 Photos 选择多张图片。
- 从 Files 导入多张图片。
- 按从上到下的顺序组织截图队列。
- 支持拖动重排和删除。
- 设置输出宽度。
- 开启智能重叠检测。
- 关闭智能检测后使用手动重叠裁剪。
- 生成竖向 PNG 长图。
- 预览生成结果，支持双击、捏合和按钮缩放。
- 保存到 iPhone / iPad 系统照片。
- 保存到应用内 Library，并支持收藏、取消收藏和删除。
- 收藏以响应式网格展示，重启 App 后仍然保留。
- 导出 PNG 文件。

## 关键实现

### 跨平台图片类型

`PlatformImage.swift` 使用条件编译统一平台图片类型：

- iOS / iPadOS: `UIImage`
- macOS: `NSImage`

拼接核心只依赖 `CGImage`，因此 UI 平台差异被隔离在桥接层。

### 长图拼接

`ImageStitcher.swift` 的核心流程：

1. 从压缩图片数据读取像素尺寸，并按目标输出宽度解码。
2. 根据输出宽度等比缩放每张图的绘制尺寸。
3. 对相邻图片计算重叠值。
4. 根据总高度创建 `CGContext`。
5. 逐张绘制图片，并扣除重叠高度。
6. 从上下文生成最终 `CGImage`。
7. 编码为 PNG 数据。

导入、重叠检测、长图绘制、PNG 编码和收藏磁盘写入均不阻塞 SwiftUI 主线程。重叠检测只解码 96 px 灰度样本，最终绘制逐张解码并释放输入图，不会同时常驻全部全尺寸截图。最终长图预览会按 400 万像素预算单独生成，完整 PNG 仅用于保存和导出。iOS 输出限制为 3000 万像素，超过时会提示降低宽度或减少截图，避免在 iPhone 上触发高峰内存崩溃。

### 智能重叠检测

智能重叠检测会把相邻图片缩小成灰度采样图，然后比较上一张底部和下一张顶部在不同候选重叠高度下的平均差异。差异最小且低于阈值时，认为找到了重叠区域。

### UI 设计方向

界面采用“Functional Warm Minimal”方向：

- 以工具效率为核心，不做营销页。
- 首屏直接展示导入、参数和队列。
- 预览区域使用纸张感的浅色表面。
- 强调色为暖棕红 `#C95D3F`。
- 视觉层级以标题、分区、队列和主操作按钮组织。

## 构建方式

使用 Xcode 16 或更新版本打开：

```sh
open ScrollS.xcodeproj
```

在 Xcode 中选择目标：

- iPhone / iPad: `ScrollS`
- macOS: `ScrollS Mac`

## 命令行验证记录

macOS target 构建：

```sh
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer /usr/bin/xcodebuild build -project ScrollS.xcodeproj -scheme 'ScrollS Mac' -destination 'platform=macOS' -derivedDataPath /private/tmp/ScrollSDerivedData CODE_SIGNING_ALLOWED=NO
```

结果：`BUILD SUCCEEDED`

iOS 通用 target 构建：

```sh
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer /usr/bin/xcodebuild build -project ScrollS.xcodeproj -scheme ScrollS -destination 'generic/platform=iOS' -derivedDataPath /private/tmp/ScrollSDerivedData-iOS CODE_SIGNING_ALLOWED=NO
```

结果：`BUILD SUCCEEDED`

拼接核心 smoke test：

```sh
swiftc ScrollS/Sources/PlatformImage.swift ScrollS/Sources/ImageStitcher.swift Tests/ImageStitcherSmokeTest.swift -o /private/tmp/ScrollSStitcherSmokeTest
/private/tmp/ScrollSStitcherSmokeTest
```

结果：

```text
ImageStitcher smoke test passed: 200x350
```

收藏持久化 smoke test：

```sh
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer xcrun swiftc \
  -module-cache-path /private/tmp/ScrollSLibraryModuleCache \
  ScrollS/Sources/SavedLibrary.swift Tests/SavedLibrarySmokeTest.swift \
  -o /private/tmp/ScrollSLibrarySmokeTest
/private/tmp/ScrollSLibrarySmokeTest
```

结果：

```text
SavedLibrary smoke test passed
```

高分辨率性能基准：

```sh
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer xcrun swiftc -O \
  -module-cache-path /private/tmp/ScrollSPerfModuleCache \
  ScrollS/Sources/PlatformImage.swift ScrollS/Sources/ImageStitcher.swift \
  Tests/ImageStitcherPerformanceTest.swift \
  -o /private/tmp/ScrollSStitcherPerformanceTest
```

当前参考运行会拼接 8 张 `1170x2532` 截图，输出 `1170x18996` PNG。2026-06-30 的本机 Release 运行耗时约 `0.61s`，峰值内存 footprint 约 `226MB`。

## 已知限制

- 当前版本不直接滚动捕获其他 App 内容，而是导入已有截图后拼接。
- App 图标还是占位 asset，可后续补正式图标。
- 智能重叠检测适合常见滚动截图，复杂动画、透明遮罩或内容变化较大的截图可能需要手动重叠裁剪。
- 当前没有完整 XCTest target，只有命令行 smoke test。

## 后续可扩展

- 增加 macOS ScreenCaptureKit 捕获模式。
- 增加自动排序或截图时间排序。
- 增加裁剪顶部状态栏 / 底部 Home 指示条选项。
- 增加正式 AppIcon。
- 增加 XCTest target 覆盖智能重叠检测边界情况。
