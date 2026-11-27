# 无扫描链交付决定

供应商当前不支持带扫描链的设计。本版生产 RTL 和工艺综合网表不含扫描链、专用测试模式、UART 解锁命令或 16 位串行尾；customIn/customOut 全程为功能 GPIO，不复用 SI/SE/SO。外部端口和 Frame payload 位置不变。

`make frontend-signoff` 验证功能 RTL 和通用综合网表；`make pdk-qualify` 验证无扫描的 ICS55 功能网表。旧版 `run_dft_scan.py`、`run_pdk_dft.py`、`run_dft_sta.py` 和相应测试仅供历史追溯，不在当前入口执行。旧版网表、DEF、链表和 DFT 证据不得用于本版交付。

本决定不提供制造故障覆盖率声明。最终测试策略和是否需要额外可测性措施由供应商确认；如需重新引入扫描，必须另起版本，重新冻结、验证、综合和布局。

旧版技术评估保留在 [DFT_ASSESSMENT_v3.md](archive/DFT_ASSESSMENT_v3.md)，只描述先前版本。
