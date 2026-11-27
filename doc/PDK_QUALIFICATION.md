# ICS55 无扫描功能网表验证

生产顶层为 `SCPUFrameDesign`，即 Frame 设计包裹层，不包含外层 `FrameTop`。无 pad、无扫描链或专用测试 IO。`make pdk-qualify` 执行 wrapper 顶层综合、同步链检查、初步 STA 和 wrapper 门级仿真，不执行 LEC。报告及网表位于 `build/pdk/latest.json` 指向的时间戳目录，报告记录 RTL、SDC、脚本、工艺库和网表 hash。

RTL 或约束改变后，先使用新的工作区名导出配置，再验证：

```sh
make -C ecos-core synthesis-export RTL2GDS_WORKSPACE=rtl2gds-framewrap-export-20261016
make pdk-qualify PDK_EXPORT_WORKSPACE=ecos-core/rtl2gds-framewrap-export-20261016
```

综合脚本须在 clockgate 前执行 `dffunmap -srst-only`，保持局部同步复位优先级。`--with-pdk` 包只收录当前版本的功能网表；不包含扫描链或旧版测试约束。

通过的工艺报告仅表示已列出的结构与功能检查通过，不代表 RTL 与网表等价。初步 STA 采用理想时钟和暂定 IO 预算；最终 CTS/布线、寄生参数、多角时序、DRC/LVS 和 DEF/网表来源须在同版本物理实现中验证。旧版含扫描链的报告和时序数字见 [PDK_QUALIFICATION_v3.md](archive/PDK_QUALIFICATION_v3.md)，不可当成本版证据。

通过当前前端、PDK 和物理检查后，`make route-handoff` 打包 `SCPUFrameDesign` 顶层的 ICS55 综合网表、route DEF 和 route 网表。该入口先刷新并要求 ECC checklist `ready`，再核对网表/SDC 的文件 hash 和 route、STA、LVS、DRC、Harden 的完成状态；不做功能等价检查。route DEF 与 route 网表来自同一物理布线阶段，不能与旧版 RTL 或旧版综合网表混用。

后端设计完备的最低判定以 ECC 的 schema-v3 签核清单为准：

```sh
make backend-check ECC_WORKSPACE=<workspace-id>
```

该命令先刷新 `home/checklist.json`，并要求清单 `status=ready`、所有条目为 `pass`，且没有 `blocked`、`attention` 或 `unavailable` 项。只有该检查通过，才可将后端标为完备；DRC、LVS、STA、功耗、hash、route handoff 和供应商检查结果作为补充证据归档。

`make package` 和 `make route-handoff` 均先运行 `backend-check`。ECC checklist 通过不等于供应商最终流片批准。

当前三 Tile、双引脚直选版本的功能资格报告由 `build/pdk/latest.json` 指向，使用 8 GiB 地址空间上限、单作业，且不执行 LEC。初步 TYP 角 STA 记录 setup slack 约 +43.231 ns、hold slack 约 -0.076 ns 和 76 个 hold 违例；这些数值基于理想时钟、无寄生参数和暂定 IO 预算，不能作为物理签核。当前物理工作区 `ecos-core/framewrap-flow/framewrap-three-tile-checklist-20261016` 对同版 `SCPUFrameDesign` 网表完成 route、RCX、13 个 STA 工艺角、LVS、DRC 和 Harden；DRC/LVS 均为 0，最差 hold slack 为 +0.007 ns，schema-v3 checklist 为 `ready`、30/30 通过。不得通过改 RTL 或放宽暂定 IO 约束掩盖违例。
