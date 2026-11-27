# Digital SoC

`MPSoCDigital` 是可接入外部 Tile 的 SystemVerilog SoC 框架，提供 256×8 共享 RAM、UART 装载与读回、I²C EEPROM 选核、可选的 SRAM 自动加载和 GPIO 路由。编译清单位于 `rtl.f`。

```sh
verilator --lint-only --top-module MPSoCDigital -f rtl.f
```

## 接入 Tile

在系统顶层实例化 `MPSoCDigital` 和所需 Tile，将每个 Tile 接到对应的端口数组下标。`TILE_COUNT` 支持 1–128，默认 3。有效槽号为 0 到 `TILE_COUNT-1`，未使用槽位的返回信号应绑零。

| SoC 端口（每槽） | 接线约定 |
| --- | --- |
| `tile_reset[i]`、`tile_core_en[i]` | Tile 共享 SoC 的 `clock`。复位高有效。节拍使能可按 Tile 需求使用，复位期间保持为高。 |
| `tile_ram_addr[i]`、`tile_ram_wdata[i]`、`tile_ram_wen[i]` | Tile 提供 8 位地址、8 位写数据和高有效写使能。选中且退出复位后可在时钟上升沿写入。 |
| `tile_ram_rdata[i]` | SoC 返回 8 位异步读数据。 |
| `tile_btn[i]`、`tile_dip[i]`、`tile_custom_in[i]` | SoC 转发同步后的 8、8、16 位输入。 |
| `tile_led[i]`、`tile_hex0[i]`、`tile_hex1[i]` | Tile 返回 8、4、4 位显示值，分别由 `tile_led_update[i]` 和 `tile_hex_update[i]` 更新显示寄存器。 |
| `tile_custom_out[i]` | Tile 返回 16 位组合 GPIO 输出。 |

## 上电和装载

默认 12 MHz，UART 为 8N1，104 clocks/bit。系统高有效复位应同步释放，释放后花 256 个时钟清零 RAM。UART 选核优先于有效 EEPROM 配置，随后是外部 `tileSel_ext`。非法槽号保持所有 Tile 复位。

| UART 字节序列 | 行为 |
| --- | --- |
| `W addr data` | 进入装载并写 RAM，保持全部 Tile 复位。 |
| `R addr` | 读回一个字节。收到回复后再发下一条命令。 |
| `S tile` | 选择低 7 位指定的槽位，并请求写入 EEPROM。 |
| `E hi lo data` | 写入一个 EEPROM 字节，回复一个状态字节。 |
| `e hi lo` | 读取一个 EEPROM 字节，成功回复状态和数据，失败仅回复状态。 |
| `D pace` | 设置执行节拍，低 3 位为 7 时全速。 |
| `T` | 退出装载并复位 Tile 8 个时钟，保留共享 RAM。 |

## 24C04 启动镜像

使用 512 字节 AT24C04C，A1、A2 接地。低、高两个块的 7 位 I²C 地址分别为 `0x50`、`0x51`，块内字地址为 8 位。SCL/SDA 输出使能接开漏驱动，SDA 输入采样带上拉的总线。控制器按固定节拍驱动 SCL。器件寻址和顺序读时序见 [Microchip 数据手册](https://ww1.microchip.com/downloads/aemDocuments/documents/MPD/ProductDocuments/DataSheets/AT24C04C-AT24C08C-I2C-Compatible-Two-Wire-Serial-EEPROM-4-Kbit-8-Kbit-20006127.pdf)。

| EEPROM 字节地址 | 含义 |
| --- | --- |
| `0x000–0x001` | `0xA5`、7 位 Tile 编号（最高位为 0）。UART `S` 只更新这两个字节。 |
| `0x002` | 位 0 为自动加载使能，1 启用，0 跳过。其余位保留，制作镜像时置 0。 |
| `0x003–0x005` | 两字节标记 `53 52`（ASCII “SR”），一字节版本 `01`。 |
| `0x006–0x007` | CRC-16/CCITT-FALSE，高字节在前。多项式 `0x1021`，初值 `0xFFFF`，输入输出均不反转，最终异或值 0。仅对后半段的 256 字节按地址升序计算。 |
| `0x008–0x0FF` | 保留。 |
| `0x100–0x1FF` | 256 字节镜像，第一个字节写入 SRAM 地址 0，最后一个写入地址 255。 |

系统复位后，所有 Tile 保持复位，SoC 清零 SRAM 并读取低块配置。选核与自动加载独立。读取低块遇到 NACK 时会发 STOP 再重试，允许 EEPROM 完成先前的写周期。最多尝试 256 次。低块持续无应答、启动标志关闭、镜像标记或版本无效时，SoC 直接使用清零后的 SRAM，随后可用 UART 装载。V1 的选核配置和未编程（全 `FF`）的扩展区也走这条路径。

使能位、标记和版本均有效时，SoC 顺序读取高块并逐字节写入 SRAM。最后一字节写入、CRC 匹配且 I²C 读事务结束后，选中的 Tile 开始运行。高块寻址失败或 CRC 错误会触发一次完整清零，随后保持全部 Tile 复位。通过 UART 完成至少一次 `W addr data` 写入，再发送 `T` 即可恢复。

主机应等启动读取和清零结束后再通过 UART 访问 SRAM。默认参数下，系统复位释放后等待 40 ms 即可。启动或清零期间收到的 `W` 会连同两个参数一起丢弃，`R` 可能读到加载中的值。`S` 可以提前选核，其 EEPROM 写请求在启动读取完成后执行。Tile 级复位和 `T` 仅重启 Tile，系统复位才重新读取镜像。

### 从上位机通过 UART 烧录

在运行本版 V2 RTL 的板上，AT24C04C 的 WP 拉低。串口默认 115200、8N1。主机安装 pyserial 后，在仓库根目录执行以下命令，用实际串口名替换 `/dev/ttyUSB0`（Windows 示例为 `COM3`）。

```sh
python3 -m pip install pyserial
python3 tools/eeprom.py /dev/ttyUSB0 flash sram.bin --tile 0
python3 tools/eeprom.py /dev/ttyUSB0 read 0x100
python3 tools/eeprom.py /dev/ttyUSB0 write 0x008 0x42
```

`flash` 接受 256 字节的原始 SRAM 文件。工具先关闭并回读自动加载标志，写入镜像头、CRC 和后半区数据，每字节回读一致后才开启自动加载。省略 `--tile` 会保留原选核配置，添加 `--no-autoload` 会让启动标志保持关闭。`0x008–0x0FF` 的保留区只在显式指定地址写入时修改。烧录成功后执行系统复位即可从 EEPROM 加载。

自定义上位机应按二进制发送命令。`hi` 为 `00` 或 `01`，`lo` 为地址低 8 位。状态 `00` 表示 I²C 操作完成，`01` 表示地址越界，`02` 表示 I²C NACK 或写忙轮询耗尽。写成功应答在 STOP 和写周期 ACK 轮询后发送，主机通过读回来验证实际存储值。举例，将 `0xAB` 写入 `0x123` 时发送 `45 01 23 AB`，等待 `00`。读回时发送 `65 01 23`，期望收到 `00 AB`。等待整条回复后再发下一条命令。命令参数接收超时会丢弃未收全的请求，默认超时为 100 ms。

### 制作 EEPROM 镜像

以下示例将恰好 256 字节的 `sram.bin` 封装成供外部编程器使用的新 EEPROM 镜像，启动时选择 Tile 0。更新已有器件时，应先清除使能位，再写入并校验镜像和校验字段，最后置位使能位。保留区已有的数据应按需保留。

```python
from binascii import crc_hqx
from pathlib import Path

payload = Path("sram.bin").read_bytes()
if len(payload) != 256:
    raise ValueError("sram.bin must be exactly 256 bytes")
eeprom = bytearray([0xff] * 512)
eeprom[:6] = bytes([0xa5, 0, 1, 0x53, 0x52, 1])
eeprom[6:8] = crc_hqx(payload, 0xffff).to_bytes(2, "big")
eeprom[256:] = payload
Path("24c04.bin").write_bytes(eeprom)
```

### 仿真

从仓库根目录运行引脚级 24C04 模型和 SoC 测试。模型覆盖本设计使用的总线事务。

```sh
iverilog -g2012 -s tb_boot -Ptb_boot.CPB=104 -Ptb_boot.I2C_TICK=10 \
  -o /tmp/digital-soc-boot.vvp -f rtl.f tb/at24c04_model.sv tb/tb_boot.sv
vvp /tmp/digital-soc-boot.vvp
```
