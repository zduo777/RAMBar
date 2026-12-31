# RAMBar

一个极简的 macOS 菜单栏内存监视器，使用 Swift 和 AppKit 编写。单文件实现，无第三方依赖，不联网。

<p align="center">
  <img src="docs/icon.png" width="128" alt="RAMBar 应用图标">
</p>

## 功能

- 菜单栏两行显示：上方为内存占用百分比，下方为 `MEM`。
- 常态使用模板图，颜色自动跟随菜单栏明暗模式；占用达到 85% 时百分比变红。
- 点击图标可查看：已用总计、App 内存、联动内存、压缩内存、物理内存和交换区。
- 每 5 秒刷新一次；菜单只构建一次，之后仅更新标题，避免反复重建 `NSMenu`。
- 内存口径与活动监视器一致：已用 = App 内存 + 联动内存 + 压缩内存。
- 不访问网络、不采集数据、不启动子进程。

## 环境要求

- macOS 13 或更新版本。
- Xcode Command Line Tools。安装命令：`xcode-select --install`。
- 当前配置（macOS 27.3、Swift 6.4.4）已验证可构建；构建产物为当前机器架构。

## 构建与运行

```bash
./scripts/build.sh
open build/RAMBar.app
```

产物位于 `build/RAMBar.app`。构建脚本会编译 `main.swift`、拷贝 `Info.plist` 和图标，并执行 ad-hoc 签名。

安装到 `/Applications`（会先替换已有的 `/Applications/RAMBar.app`，请先退出正在运行的 RAMBar）：

```bash
./scripts/build.sh --install
```

> 本项目只做本地 ad-hoc 签名，未做 Developer ID 签名与公证。自行从源码构建即可直接使用；若要分发预编译二进制，建议另行签名并公证。

## 使用说明

- 点击菜单栏中的 `72% / MEM` 查看各项内存数据，菜单底部可退出。
- 原生菜单栏布局在重启后由 `autosaveName = "RAMBar"` 固定，减少被菜单栏管理工具识别为新项目的问题。
- 如果图标不可见，检查 macOS 的菜单栏可见性设置，以及 Thaw、Hidden Bar 等管理工具的允许列表。Thaw 运行期间可能压制新出现的状态项，可尝试先启动 RAMBar 再启动 Thaw，或重启 Thaw。

### 诊断日志

项目保留了排查菜单栏图标被挪走问题的诊断开关。默认关闭；开启后只在本机 `/tmp` 写入自身状态项窗口的几何信息：

```bash
touch /tmp/rambar-geom.enable   # 开启，下次启动 RAMBar 后生效
rm /tmp/rambar-geom.enable      # 关闭
cat /tmp/rambar-geom.log        # 查看日志
```

## 项目结构

```text
.
├── main.swift                  # 全部应用代码
├── Info.plist                  # App bundle 元数据
├── Resources/AppIcon.icns      # 应用图标
├── scripts/build.sh            # 构建脚本
├── docs/icon.png               # README 用图标
├── LICENSE
└── README.md
```

## 许可

[MIT License](LICENSE)，Copyright (c) 2026 Tony Zhang。

GitHub 上存在其他名为 RAMBar 的项目，本项目与它们没有关联。
