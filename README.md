# Clöver

99% of Clöver's improvements over vanilla Loenn were vibecoded. If you made a map with this editor, please tick the "AI used" field as ***Major*** when uploading to GameBanana :)

Clöver 是 Celeste 地图编辑器 [Lönn](https://github.com/CelestialCartographers/Loenn) 的一个分支，fork 自 [LuckyBoy-7/Loenn](https://github.com/LuckyBoy-7/Loenn) 的 `better-loenn` 分支（v1.1.10）。保留原版全部功能，在此基础上改善中文支持、macOS Apple Silicon 支持、素材面板的信息展示、大图性能与插件兼容性。

> 原名 **Loenn Ultra**，v1.1.20 起更名为 Clöver。v1.1.20 之前的下载包文件名前缀为 `LoennUltra-`，v1.1.20 起改为 `Clover-`。

---

## 主要特性

### 中文支持

- 出厂默认中文界面。
- 实体与触发器支持中文搜索，含社区俗称：搜「灰砖」「圆刺」「水母」「抓角加速块」都能命中。
- 编辑器内的实体与触发器悬停说明支持中文。
- 系统输入法候选词窗口可用，搜索框与属性输入框能正常输入中文。
- 仅提供 `en_gb.lang` 的插件在中文界面下不再显示 `%unknown%`。

### 平台支持

- **macOS（Apple Silicon）**：改用 LÖVE 11.5 universal 引擎，检测到 Apple Silicon 时以原生 arm64 启动，避免 Rosetta 导致的编辑卡顿与大图保存失败（启动日志输出 `Runtime arch: <arch>`）。
- **macOS**：`nfd.so` 换为 x86_64 + arm64 通用二进制；按 arm64 ABI 修正 `lfs_ffi.lua` 的 `dirent` 字段宽度。
- **Linux**：修正非 Windows 平台被误判为 Windows 的问题，文件对话框可正常加载。

### 编辑器功能

- 文件菜单新增「关闭」：关闭当前地图但不退出编辑器，有未保存改动时弹确认。
- 信息面板（`~`）：显示光标坐标、当前房间名与画布缩放倍率。
- Debug 工具支持按名称查找实体与触发器并直接传送。
- 素材面板支持预览图、分级样式、拷贝资源路径、在文件管理器中打开。
- Stylegrounds 面板支持直接拖拽添加 effect。
- 界面字体与地图文字字体可分别设置字号。
- 列表支持拖拽排序；收藏条目标注来源 mod；过长的 trigger 文本自动换行。

### 批量脚本（14 个，均支持多选）

- **Change Attributes**：把某一类型的所有实体改为另一种类型。
- **String Replace in Entity/Trigger**：批量替换实体/触发器某个属性中的子串。
- **Convert Fillers to Rooms**：把 filler 转换为房间，砖块取自相邻房间。
- **Flip Room**：翻转房间内容或房间位置。
- **Create Template Mod**：新建含空白地图与默认 Celeste XML 的 mod 文件夹。
- **Export to Zip**：更新 mod 版本并导出整个 mod 文件夹为 zip。
- **Transfer Used Decals**：把地图用到的 decal 从其他 mod 复制进当前 mod。
- **Get Decal Credits**：汇总地图所用 decal 所属的 mod，用于撰写致谢。
- **Get Default Tile Credits**：汇总默认 tileset 所属的 mod，用于撰写致谢。
- **Auto Add Background Tiles**：生成并填充背景砖。
- **Auto Add Background Tiles Around**：在前景砖边缘与 spinner 周围补背景砖。
- **Auto Add Filler**：沿房间边缘扩展实心砖，并生成整砖 filler 房间。
- **Add Spikes Around Object**：沿实体周围或前景砖区域轮廓添加刺。
- **Add Spinners In Area**：在圆形区域内批量添加 spinner，右键可复制现有配置。

### 已知问题

- 关闭地图后的空白界面中，中文提示文字不显示（该界面使用不含中文字形的像素字体渲染）。

---

## 安装

### Windows

解压 `Clover-<版本>-windows.zip` 至空目录，运行 `Clöver.exe`。

### macOS

解压 `Clover-<版本>-macos.zip` 得到 `Clover.app`。首次运行若被系统拦截，在终端执行：

```bash
xattr -dr com.apple.quarantine /路径/到/Clover.app
chmod +x /路径/到/Clover.app/Contents/MacOS/*.sh
```

### Linux

解压 `Clover-<版本>-linux.zip` 后执行：

```bash
chmod +x Clöver.sh
./Clöver.sh
```

压缩包内已包含 `nfd.so` 与 `nfd_zenity.so`。

---

## 从原版 Lönn 迁移

- 配置文件独立：本分支使用 `loenn2-settings.conf`，不会覆盖原版的 `settings.conf`；首次启动时会从原版配置迁移一次。
- 语言设置位于 Settings → General → Language。
- 插件优先读取 mod 的 `Loenn2/` 目录，该目录不存在时回退至 `Loenn/`，现有插件通常无需修改。

## 快捷键

操作方式与原版一致，全部可在 Settings → Hotkeys 中修改。

| 快捷键 | 作用 |
|---|---|
| `Ctrl + S` / `Ctrl + Shift + S` | 保存 / 另存为 |
| `Ctrl + Z` / `Ctrl + Shift + Z` | 撤销 / 重做 |
| `Ctrl + T` / `Ctrl + Shift + T` | 新建房间 / 配置当前房间 |
| `Alt + 方向键` | 移动房间 |
| `Ctrl + A` / `Ctrl + Shift + A` | 全选 / 取消选择 |
| `Ctrl + C` / `Ctrl + X` / `Ctrl + V` | 复制 / 剪切 / 粘贴 |
| `Q` / `E`、`A` / `D` | 调整宽度、高度（按住 `Ctrl` 为 1 像素步进） |
| `L` / `R`、`V` / `H` | 旋转、翻转 |
| `~` | 信息面板 |
| `Tab` | 隐藏侧边栏 |
| `x` | 切换当前/上一个工具 |
| 滚轮 | 缩放画布 |
| 按住右键拖动 | 平移视图 |

## 界面截图

![主窗口](docs/examples/example1.png)

![房间编辑](docs/examples/example2.png)

![设置窗口](docs/examples/example3.png)

![素材面板](docs/examples/example4.png)

![滤镜预览](docs/examples/example5.png)

![Stylegrounds 面板](docs/examples/example6.png)

![依赖窗口](docs/examples/example7.png)

## 反馈

问题与建议请提交至本仓库的 Issues，并说明操作步骤、预期结果与实际结果，尽量附上日志文件。

日志位置：Windows `%LOCALAPPDATA%\Loenn\`，macOS `~/Library/Application Support/Loenn/`。

## 关于本分支

上游项目为 [Lönn](https://github.com/CelestialCartographers/Loenn)；本分支直接 fork 自 [LuckyBoy-7/Loenn](https://github.com/LuckyBoy-7/Loenn) 的 `better-loenn` 分支 `v1.1.10`（`b084a59`），该分支本身基于上游的 `ui-olympUI` 分支。`v1.1.10` 之后的改动均由本仓库维护。

本分支由社区维护，属于非官方分支，与 Celeste 开发团队、原版 Lönn 作者、`better-loenn` 分支作者均无隶属关系。原版 Lönn 的问题请提交至原仓库。

原版 Lönn 是 [Ahorn](https://github.com/CelestialCartographers/Ahorn) 的后继项目，后者基于 [Maple](https://github.com/CelestialCartographers/Maple)。

## 许可

本项目源代码与资源（除下方列出的例外）沿用 Lönn 的 [MIT 许可](LICENSE)。

Lönn 的 logo 版权归原作者所有，仅可随原版软件分发。若基于本项目二次开发，请使用自己的名称与标识，避免与原版 Lönn 混淆。

本项目包含并使用以下开源项目：

- [dkjson](https://github.com/LuaDist/dkjson)
- [lua-yaml](https://github.com/exosite/lua-yaml)
- [luafilesystem 的 FFI 实现](https://github.com/sonoro1234/luafilesystem)
- [luajit-request 的一个 fork](https://github.com/Vexatos/luajit-request)
- [Selene](https://github.com/Vexatos/Selene)
- [xml2lua](https://github.com/manoelcampos/Xml2Lua)

依赖：

- [LÖVE](https://love2d.org/)
- [nativefiledialog 的 lua 绑定 fork](https://github.com/Vexatos/nativefiledialog/tree/master/lua)
- [libcurl](https://curl.se/libcurl/)
