# Digital SoC

`MPSoCDigital` 是可接入外部 Tile 的 SystemVerilog SoC 框架，提供 256×8 共享 RAM、UART 装载与读回、I²C EEPROM 选核和 GPIO 路由。编译清单位于 `rtl.f`。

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
| `D pace` | 设置执行节拍，低 3 位为 7 时全速。 |
| `T` | 退出装载并复位 Tile 8 个时钟，保留共享 RAM。 |

24C02 使用 7 位地址 `0x50`，EEPROM 地址 0 和 1 保存有效标记 `0xA5` 与槽号，程序镜像通过 UART 装载。I²C 的低有效输出使能需在系统顶层接至开漏驱动，SDA 输入应接到带上拉的实际总线。
