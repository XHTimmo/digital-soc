# SCPUFrameDesign RTL 与前端综合网表交付

本包以 `SCPUFrameDesign` 为生产顶层，包含其全部 33 个 RTL 源文件和同版 ICS55 无扫描前端综合网表。`MPSoCDigital` 是内部功能模块，包含 Timmo CPU、SWX CPU 和 XingHuo NPU 三个 Tile。

## 文件说明

- `rtl/`：保持原目录结构的全部生产 RTL。
- `asic.f`：RTL 编译清单，路径相对于本包根目录，顺序保持生产配置。
- `asic.sha256`：原工程生产源码及约束冻结清单。
- `constraints/SCPUFrameDesign.sdc`：对应综合约束。
- `netlist/SCPUFrameDesign_synthesis.v`：解压后的 ICS55 前端综合网表。
- `netlist/SCPUFrameDesign_synthesis.v.gz`：原始综合网表，字节级保留原报告对应文件。两份网表内容相同，使用其中一份即可。
- `evidence/`：源绑定前端报告、PDK 报告、综合日志及 CDC、初步 STA、门级验证记录。
- `doc/`：接口、复位、验证边界及无扫描链说明。
- `provenance.json`：来源、参数、报告编号和网表 hash。
- `MANIFEST.sha256`：包内文件校验清单。

## 顶层与参数

顶层接口：`clock`、`reset`、`io_in[65:0]`、`io_out[65:0]`、`io_oe[65:0]`。默认参数为 IO_WIDTH=66、UART_CPB=104、I2C_TICK=10、CMD_TIMEOUT_CYCLES=1200000；系统时钟 12 MHz，SDC 周期 83.333 ns。综合网表使用这些固定生产参数。

本包交付范围为无 pad 的 Frame 设计包裹层；外层 `FrameTop`、route DEF、布线后网表、pad ring 和封装 pin map 不在本包范围内。生产版本无扫描链或专用测试 IO。

## 使用与检查

在解压后的本包根目录执行：

```sh
make check
make lint VERILATOR=/path/to/verilator
```

`make check` 核对包内 hash、生产冻结和源码清单；`make lint` 额外检查 SDC 端口和 RTL 展开，验证工具基线为 Verilator 5.050、Python 3、Tcl、make。

编译 RTL 时使用 `asic.f`，顶层指定 `SCPUFrameDesign`。使用综合网表时另行提供报告所列 ICS55 标准单元库，工具和 PDK 不随包分发。RTL 与综合网表应作为两个独立输入集合使用，避免重复定义同名顶层。

归档前端及 PDK 报告均为 pass，当前 RTL、SDC、验证输入和综合网表已核对来源 hash。流程未执行 LEC；综合网表是前端功能综合产物。初步 STA 使用理想时钟和暂定 IO 预算，不能代替物理签核。完整限制见 `doc/VALIDATION.md` 和 `doc/PDK_QUALIFICATION.md`。
