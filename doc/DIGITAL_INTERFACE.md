# Digital 交付接口 v5（无扫描链）

生产顶层 `SCPUFrameDesign`，是接入 Frame 设计包裹层后的无 pad top；不包含外层 `FrameTop` 注册表/IO pad 壳。
`MPSoCDigital` 是其内部 Digital 子模块。无扫描链、无新增测试 IO；`asic.f` 的 33 个文件参加后端综合，其中 23 个来自原样接入的 XingHuo NPU。
默认参数 UART_CPB=104、DEFAULT_SEL=0、I2C_TICK=10、CMD_TIMEOUT_CYCLES=1200000；时钟 12 MHz。
仿真允许减小周期参数；UART_CPB 至少 4、I2C_TICK 至少 2、超时周期至少 1。
后端使用默认参数，变更参数须重新冻结、验证和综合。

| 信号 | 方向/宽度 | 契约 |
| --- | --- | --- |
| clock | 输入 1 | 正常运行使用12 MHz；复位期间必须有时钟 |
| reset | 输入 1 | 系统复位，高有效，集成方负责同步释放；RAM 随后逐地址写零 |
| reset_tile | 输入 1 | 同步到 clock 的 Tile 重启，不清 UART 选择/pace/RAM，也不退出装载 |
| tileSel_ext | 输入 7 | fallback，0/1/2 有效；未被 boot/UART 覆盖期间必须稳定，不是直接拨码接口 |
| uart_rxd / uart_txd | 输入/输出各 1 | 8N1，104 clocks/bit；约 115385 baud |
| i2c_sda_in | 输入 1 | 采样有上拉的 SDA，总线输入经过两级同步 |
| i2c_scl_oe_n / i2c_sda_oe_n | 输出各 1 | 0 拉低、1 释放；集成方实现开漏和上拉 |
| btn / dip | 输入各 8 | 板上按钮/拨码电平，逐位两级同步，不消抖 |
| customIn / customOut | 输入/输出各 16 | 全部为功能 GPIO，不复用扫描测试信号 |
| led / hex7seg_0 / hex7seg_1 | 输出 8 / 4 / 4 | 显示寄存器，非法 Tile 时下一个 clock 清零 |

customOut 非法选择时组合清零。多位 GPIO 同步不保证整字原子性；软件读取期间须保持电平稳定，
或使用现有 GPIO 自定义握手。Timmo 只读 btn[4:0]；SWX 读全部 8 位。Digital 的完整 custom 位宽
在模块级验证，Frame 的 payload 只接入 13 位输入和 15 位输出。NPU 为 Tile2，直接接入完整
Digital 接口时可使用 customIn[15] 的主机模式；现有 Frame 引脚映射将该位绑 0，因此 FrameTop
当前仅能经 BTN/DIP 使用 NPU 手动模式。NPU 使用全速 `clock`，不消费 `core_en` 节拍。

## UART 命令与装载

| 字节序列 | 行为 |
| --- | --- |
| S, tile | 取低 7 位为选择；当前会话优先于 EEPROM boot，同时请求保存；busy 时待处理选择采用最新值 |
| W, addr, data | 收到 W 即进入装载，三个 Tile 全会话保持复位；收全参数才写 RAM |
| R, addr | 返回一个 RAM 字节；主机等待读回后再发送下一条命令 |
| D, pace | 取低 3 位；0..6 每 2^(17+pace) clocks 一次 Tile0/1 Core 使能，7 为全速；复位默认 5；不影响 NPU 时钟 |
| T | 退出装载并保持 8 clocks Tile 复位，随后从 PC=0 执行；选择、pace 和 RAM 保留 |

上电至少等待 RAM 的 256-cycle 初始化完成后访问存储器。推荐顺序：等待上电流程、S 选核、
连续 W 装载、R 校验、D 设 pace、T 启动。运行中接收新的 W 会在首次写入前复位三个 Tile。
W 后中断主机、S/D、EEPROM 状态变化以及 reset_tile 均不能启动半装载程序。
系统 reset 结束装载状态，同时清空 RAM；T 是保留程序并启动的方式。

等待 S/W/R/D 的参数时，100 ms 无有效接收字节则丢弃整条未完成命令，清临时地址/数据，
不更改已完成写入。截止周期到达的有效字节优先；等待 TX 空闲不使用接收超时。
超时没有额外回复字节，主机等待超过间隔后重新发送完整命令。命令字若作为参数到达，按参数解释。
没有接收 FIFO/流控：R 读回未结束时不要继续流水发命令。装载工具为 `scripts/uart_load.py`，
工作区实际使用的 `/home/timmo/scpu/tools/uart_load.py` 已同步更新。顺序为 W→逐地址 R 校验→S→可选 D→T；
校验失败、读超时、启动前短写/串口异常均不发送 T。打开串口后先等待150ms并丢弃旧接收数据。
支持已实现的 Tile 0/1/2，加载前校验地址/字节范围；稀疏镜像不自动清空未写地址。
对 NPU，`T` 仅释放复位；实际计算仍由手动按钮或 Digital custom 主机命令触发。
T没有协议应答，工具成功表示校验通过且启动字节已发送，不声称已确认板上程序执行。

```sh
python3 scripts/uart_load.py /dev/ttyUSB0 program.hex 0 --pace 7
```

## 测试策略边界

当前生产版本没有扫描链、测试模式或专用测试命令。`X` 和 `?` 在命令空闲态为未知命令，
不会触发测试应答。customIn/customOut 保持正常 GPIO 映射。制造测试策略由供应商确认，
参见 [无扫描链交付决定](DFT_ASSESSMENT.md)。

## EEPROM 与 Frame

24C02 地址 0x50，地址 0 为 magic=0xA5、地址 1 为 Tile。magic 正确且 Tile 字节 bit7=0 时覆盖 fallback；0/1/2 选择对应 Tile，3..127 保持三个 Tile 复位且输出清零。错误 magic 或 bit7=1 时保留 fallback。
UART S 一旦完成，本次系统复位前的迟到 boot 不再覆盖它。请求由显式 store_ack 接受；写入期间
锁存数据，新选择待本次事务结束再发起。缺失设备/NACK 有界退出，不保证掉电时写入原子性。
I2C 无 SCL 输入，不支持 clock stretching、多主机仲裁。接入器件应符合这个约定。

Frame 永久槽位 1，selector 为 user_io[6:0]，payload io[n] 对应 user_io[n+7]。
selector 在 Frame reset 期间稳定至少两个 clock，释放后锁定。

| payload | 用途 |
| --- | --- |
| 0 / 1 | UART RX / TX |
| 2 / 3 | 开漏 SCL / SDA |
| 11:4 / 19:12 | btn / dip |
| 27:20 / 31:28 / 35:32 | LED / HEX0 / HEX1 |
| 48:36 | customIn[12:0]，高三位绑 0 |
| 49 / 50 | fallback 高位 / 原有低位；`{io[49],io[50]}` 为 00/01/10 时直接选择 Tile0/1/2，11 无效；两位经两级同步后在设计reset释放的第3个clock一同锁存，此前保持稳定 |
| 65:51 | customOut[14:0]，bit15 不引出 |

Frame 不引出 reset_tile（绑 0）；UART T 负责程序重启。所有这些映射已冻结于 interface.json。

## 后端约束

SDC 支持向量位名 btn[0] 和 ECC 标量位名 btn_0；缺失总线端口直接失败。
当前 IO max delay=0.2 周期、min delay=0；clock uncertainty setup=0.5 ns、hold=0.1 ns，
transition=0.1 ns。它们是明确记录的暂定集成预算，尚非硅片 IO/时钟签核数字。
不对 reset 全路径设置 false path；后端需检查同步释放、recovery/removal、最小脉宽和门控。
不按 Core 慢速使能设置 multicycle，控制平面和 Core 仍属于 clock 域。
