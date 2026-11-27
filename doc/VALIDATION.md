# 前端验证矩阵与证据边界

执行 `make frontend-signoff`。每次运行保存在 `build/frontend/<UTC时间>/`，latest.json 只记录位置。
report.json 保存源文件/TB/配置 hash、工具版本、实际命令、返回码、seed 和各步骤日志 hash；
通用综合、控制性质和覆盖率原始报告复制入同一目录。失败/缺工具/冻结漂移不会输出通过。
生产冻结为 asic.sha256；Frame 参数、映射、源/TB 冻结为 interface.json。

## 后端完备门禁

后端设计是否完备以 ECC schema-v3 checklist 为最低硬门槛。运行
`make backend-check ECC_WORKSPACE=<workspace-id>`；命令会刷新当前 workspace 的
`home/checklist.json`，并要求 `status=ready`、所有条目为 `pass`，且
`blocked/attention/unavailable` 均为 0。只有该门禁通过，才标记后端完备；
DRC、LVS、STA、功耗、hash、route handoff 和供应商检查作为补充证据归档。

| 需求 | 检查与证据 |
| --- | --- |
| Frame 包裹层生产清单 | check_sources.py、lint；默认 top=SCPUFrameDesign；不含外层 FrameTop |
| Core 架构 | tb_isa_model：每核 256 编码、全部 PC、LI/ADD 寄存器组合、边界操作数、分支双向、独立 IO 语义、停顿/复位；每条指令比较 PC/4 GPR/输出 |
| 可重放随机激励 | ISA、soc_ctrl、Frame seeds=1/7/42；Frame 随机字节间隙；日志输出 seed |
| 精确 UART 控制时序 | tb_soc_ctrl：所有接收参数状态超时、截止字节优先、TX busy、T 8 周期；pace 0..6 实际完整周期及 pace7 |
| 装载互斥 | Digital/Frame 持续断言三个 Tile 复位、Tile0/1 PC=0；运行中 W、间隙、超时、S/D 和 boot 不释放 |
| RAM | tb_soc_system：256 地址初始化、addr XOR A5 图样读写/清零；tb_soc_npu：选中 Tile2 时主机写入及读回共享 RAM、Demo 结果回写 |
| GPIO / 非法选择 | 32 输入位同步延迟；Frame 全部 13 custom 输入/15 输出及 8 btn/dip 位；非零显示后选择非法 Tile 清零真实端口 |
| FrameTop | 83.333 ns、UART104、I2C10、100ms 超时；外部 UART 装载/读回/启动两核，两位引脚直选 Tile0/1/2 并隔离无效 11，EEPROM/UART 仍可覆盖，端口 LED/HEX/custom 判定 |
| FrameTop NPU 运算 | `make frame-npu-test`：复用 NPU 仓库 `XorExpectedPkg.sv` 的 160 组黄金网络向量及 4 组 Demo，经 Frame 外部 UART 写入/读回共享 RAM、BTN 启动、GPIO 状态检查；仅仿真时将机械按钮去抖缩至 2 周期 |
| Frame 控制 | selector 锁定/无效槽位；FrameControlTb 时钟/复位序列；FrameIoContentionTb 对 IO 冲突的负向检测 |
| EEPROM | 空白/有效0/有效1/有效2/非法选择/缺失设备直到255轮询耗尽并释放总线；地址/数据 NACK、5ms 写忙 ACK polling、连续请求最新值、持久化后复位；写事务中断恢复 |
| EEPROM请求竞争 | tb_i2c_requests：新S参数在接收旧请求的前一/同一/后一周期到达；直接连接真实控制器与I2C master和器件模型，无force；同周期应答防止新选择被旧ack清除 |
| UART/I2C 复位 | 装载半命令、UART 字节中间、EEPROM 写中间系统复位后通过外部读回确认控制面恢复 |
| UART容差/复位相位 | Frame上真实104分频，发送位周期98%/100%/102% × 8复位相位 × 8图样，共192组；两位fallback两级同步/同拍锁存后不随引脚变化 |
| 主机装载 | scripts/test_uart_load.py：全256字节、三个 Tile 选择值、错误回读/超时/短写/坏镜像；校验通过后S/可选D/T，失败路径不得提前发T |
| 四态 | Icarus 执行完整 tb_soc_system；综合网表 port-only tb_soc_system_gate 检查默认慢速启动等 |
| 通用综合 | run_formal.py：当前 33 个 RTL → Yosys 通用网表；结构检查及后续零延迟门级仿真，不执行等价比较 |
| 安全性质 | formal_ctrl.sv：写入必须装载、读写互斥、写脉冲、退出装载进入 T 复位、请求不得无应答清除；任意字节/间隙/boot/ack/后续reset，归纳证明 |
| Frame 中替换网表 | run_frame_gate.py：真实 FrameTop/adapter/registry + 固定生产参数通用 Digital 网表，外部端口复用零延迟场景 |
| 无扫描接口 | RTL 无测试控制器或串行尾；X/? 无测试命令含义，custom GPIO 保持功能路径 |
| 约束 | check_constraints.py 执行 SCPUFrameDesign.sdc，核对 67 个输入和132个输出（不含 clock）；不是 STA |
| 检查器有效性 | 隔离临时副本：pad清单/源码漂移/旧网表来源拒绝；Timmo ADD 改 SUB 后编译成功且独立 ISA scoreboard 必须失败 |
| 交付 | package_delivery.py 拒绝过期或失败报告，生成 Digital backend / Frame验证两包、hash、独立解包 lint 和关键回归 |

## 不能由当前通过结果推出的结论

代码覆盖按 Frame DUT、Digital、Core、UART、I2C、RAM 分层报告，见 evidence/coverage/dut-summary.json；
未覆盖源码行全部列出，无自动排除。Frame 统计不包含模块級 ISA 穷举的命中，TB 汇总百分比不能冒充
Digital 覆盖率。代码覆盖、功能场景、断言触发、ATPG 是不同指标；尚未声明全部可达分支或所有断言覆盖闭环。
默认 FSM 恢复分支、只读端口的恒定使能、未引出高位等需逐项审阅，不能直接作为豁免。

强制`coverage-review`逐个核对Frame的所有零命中line/branch：独立ISA/controller/NPU测试原生覆盖、
生产参数FSM归纳证明和完整编码范围或固定连接/参数解释，逐点保留实际依据。
证据保存在evidence/coverage-review，原始百分比不变。新增未解释点直接失败；toggle、SEU故障恢复、
所有断言触发覆盖及制造测试覆盖不包含在这个闭环结论中。

按当前流程要求，不执行 RTL→通用网表、RTL→PDK 网表、映射网表或布线后 LEC；
因此门级仿真通过不能证明所有输入序列上的功能等价。
通用网表Frame仿真仅对经引用检查确认无功能消费者的综合别名和NPU保留位作精确UNDRIVEN waiver；其他UNDRIVEN仍是错误。
形式安全性质使用 CMD_TIMEOUT_CYCLES=8；生产 1200000 周期超时由 Frame 仿真验证。
前端和PDK入口限制子进程地址空间至不超过8 GiB、Make并发为1及计算库线程数；超限时步骤失败并留存日志。
EEPROM 设备可不响应，因此不声称无假设的最终保存成功；设备 NACK 后有界释放由仿真检查。

Icarus 的 always_* constant-select / unique 忽略提示是兼容提示；四态测试不使用 PDK UDP 仿真替换。
EEPROM 模型覆盖本控制器使用的读/页写/STOP提交/忙NACK子集，不是通用器件或模拟电气模型。

实际 PDK 功能映射、Digital/Frame四态门级、同步链检查和初步STA由独立入口验证，
见[PDK_QUALIFICATION.md](PDK_QUALIFICATION.md)及当前版本build/pdk报告；不属于普通frontend-signoff中的通用网表结论。
旧版含扫描链的证据不可用于本版。后端 STA、GLS 和制造测试覆盖仍需供应商确认与执行。
旧 gate-sdf-test 的 Icarus 能力不能用来证明 setup/hold timing checks；有效 SDF 注释、工具支持和 STA
recovery/removal/最小脉宽须在实际实现阶段重新核验。CDC/RDC 目前是结构审阅，不是专用工具签核。

## 当前未命中点的解释（未作排除）

原生Verilator数据的 t=line/branch/toggle 分开列入dut-summary.json。LCOV DA中还可能有toggle端口位置，
不能将所有DA=0都叫作未执行代码。以下解释针对当前源码及Frame测试，不宣称已批准覆盖豁免。

| 未命中点 | 解释与其他证据 |
| --- | --- |
| Timmo LI、未映射设备读；SWX未映射设备写 | Frame程序未枚举完整ISA；独立tb_isa_model已穷举全部256编码并比较寄存器/端口 |
| core_wrappers的8选1读default、Timmo的4opcode default、UART的4状态default | 已穷尽位宽内的已知编码；X/故障注入不属于常规合法执行，作为不可达候选保留 |
| soc_ctrl / I2C engine非法状态恢复default | 生产参数下归纳证明state≤6/eng≤4，首个采样周期复位、后续输入任意；不包含SEU注入 |
| RAM R0_en=0分支 | Digital将读使能常置1；当前集成中无关闭读口行为 |
| SWX MuxKeyInternal的HAS_DEFAULT=0分支 | 当前实例参数固定为1；结构不可达候选 |
| soc_ctrl的TX busy等待分支 | Frame串口场景串行等待返回；tb_soc_ctrl另行保持tx_busy超过接收超时并检查正确应答 |
| 常量/未引出的GPIO、Timmo未写寄存器的toggle | 分层原始点保留；Digital ISA和GPIO模块测试覆盖Frame程序未使用的功能，未自动折算为代码覆盖命中 |

覆盖率发现的EEPROM轮询耗尽和UART错误停止位分支已补入Frame测试，使用生产时钟参数执行，
既检查丢弃无效W，也检查缺失EEPROM有界结束并释放总线。
