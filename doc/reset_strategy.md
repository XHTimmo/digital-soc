# 复位、时钟与异步输入

交付边界是无 pad 的 `SCPUFrameDesign`（内部功能顶层为 `MPSoCDigital`），不包含负责片外 resetn 的 pad wrapper。
**集成方**必须向 Digital 提供高有效、同步释放到 clock 的 reset，保证复位期间有时钟且
至少维持两个完整上升沿。Frame 由 FrameDesignControl 先开放时钟，再延迟释放设计复位。
Frame 外部 reset 及选择器也须遵守其采样窗口，仿真不能替代亚稳态与 recovery/removal 分析。

```text
MPSoCDigital.reset
  ├─ UART / soc_ctrl / i2c_eeprom / GPIO 同步器 / 显示寄存器：异步复位
  ├─ init_active：复位后 256 clocks 扫描 RAM 写零
  └─ tile_rst = reset | reset_tile | ctrl_tile_rst | init_active | load_active
       ├─ Tile0：再 OR 未选中；Timmo 同步低有效复位
       ├─ Tile1：再 OR 未选中；SWX 同步高有效复位
       └─ Tile2：再 OR 未选中；NPU 同步高有效复位
```

Tile0/1 的 core_en = pace enable OR 各自 tile reset，保证同步复位在慢速甚至综合插入
时钟门控后仍能进入 Core。Tile2 没有 core_en，保持全速 clock。不过局部寄存器仍可有更细的写使能，不能仅靠此OR保证任意综合变换正确。
实测Yosys0.62的clockgate会使SDFFE同步复位受局部CE阻挡；项目PDK脚本在clockgate前运行
`dffunmap -srst-only`，并以真实单元四态门级仿真检查复位行为；当前流程不执行等价检查。
`scripts/check_clockgate_reset.py`保留最小重现：未修正流程失败，修正后复位优先级通过。
W 开始到 T 显式启动的完整装载会话中 load_active=1；UART/RAM/I2C 继续工作。
T 复位 8 clocks，reset_tile 只复位核；两者不清选择/pace/RAM。系统 reset 清所有会话状态与 RAM。
显示输出寄存器仅系统 reset 或非法选择清零；Tile 重启期间可暂存上次显示，直到新程序更新。

| 输入/状态 | 处理 | 实现核对 |
| --- | --- | --- |
| btn / dip / customIn | 控制时钟上两级 FF，ASYNC_REG 属性 | 32 位逐位检查；无消抖/整字原子保证 |
| uart_rxd | uart_rx.sync_r 两级 FF | UART 错误起始位、复位中断、生产速率回归 |
| i2c_sda_in | i2c_eeprom.sda_sync 两级 FF | 开漏上拉模型、NACK、写忙轮询、事务复位 |
| reset | 边界同步释放契约 | 不是 Digital 内置 resetn 同步器；恢复/移除时间待 STA |
| reset_tile | 已同步控制输入 | Frame 中绑 0；Digital TB 验证慢速重启 |
| tileSel_ext | 已稳定的选择值 | Digital 原生输入须保持稳定；Frame io[49]高位和io[50]低位各经两级同步后于第3个设计clock同拍锁存，之后保持到reset；外部两位须在采样窗口同时稳定 |
| core_en / tile reset | 同一 clock 域的同步控制 | Core 采用 clock enable；未引入第二个功能时钟 |

没有多电源域或UPF/retention电源隔离设计；本版不含扫描测试模式。
CDC/RDC 已做上述结构审核，尚无专用工具签核报告。
后端必须保留同步链、核对第一/第二级连线和物理位置，不可用宽泛 false path 掩盖复位或数据路径。

`scripts/check_mapped_cdc.py`直接检查PDK映射单元：33个异步输入各自经过两级FF，第一阶段仅驱动
第二阶段D，两个FF均使用未门控的clock，允许中间插入buffer。生成逐实例保护Tcl和仅从异步端口到
第一级D的STA例外。第二级数据路径、reset路径仍参与时序。保护脚本须随最新映射网表重新生成，
实际布局距离/亚稳态MTBF与recovery/removal仍需物理验证。

## 系统复位输出

系统reset期间顶层直接将LED/HEX/custom清零并释放I2C，覆盖Core完成同步复位前的间隔。
