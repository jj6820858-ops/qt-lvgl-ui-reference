# 频率计工作台

Qt 6.8.3 桌面上位机，支持 USB 串口、Wi-Fi、趋势图和离线日志回放。图中为历史记录页，选中样本的频率为 20.000 kHz。

![历史记录页](../../previews/FrequencyDesk-history.png)

[主界面](workstation/Main.qml) · [玻璃面板](workstation/GlassSurface.qml) · [趋势图](workstation/Trend.qml) · [操作说明](workstation/README.md)

## 运行快照

1. 在本目录执行 `python -m pip install cryptography` 和 `python tools/prepare_meter.py`。按提示设置初始化密码，脚本会生成当前副本专用的配对材料。仅做离线回放时也可使用自选的测试密码。
2. 在 Qt Creator 打开 [workstation/CMakeLists.txt](workstation/CMakeLists.txt)，选择 Qt 6.8.3 MinGW 64-bit 套件并构建运行。需要 Qt Quick、Quick Controls 2、Network、Serial Port 和 WebSockets。
3. 在「历史记录 → 导入串口日志」打开[工程回放样本](https://github.com/jj6820858-ops/gd32fqo3c8t6/blob/c234d630966f2e652ba6f1aef83653664973725d/数据/1.log)。连接实物时，ESP32 桥和工作台须使用同一套配对材料。

[完整工程与配套固件](https://github.com/jj6820858-ops/gd32fqo3c8t6/tree/c234d630966f2e652ba6f1aef83653664973725d) · [Gitee 镜像](https://gitee.com/jgh06/gd32f103c8t6/tree/c234d630966f2e652ba6f1aef83653664973725d)
