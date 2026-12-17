# ximea-star-capture

基于 XIMEA 相机、AM5 转台与 NAV500 惯导的 Windows MATLAB 动态星图采集程序。

这是独立的 Windows MATLAB 工程。只需将 MATLAB 当前目录切换到本目录，无需运行其他项目的 startup，也无需把 private 加入路径。

## 第一次使用

```matlab
cd('路径/ximea-star-capture')  % 改为本机克隆目录
test_capture                 % 离线测试，临时目录内生成模拟数据
capture_gui                  % 打开面板，不连接设备
```

- 开发环境为 Windows、MATLAB R2024b x64，使用 serialport、.NET 和 MATLAB 默认 JVM。安装相机驱动和 XIMEA Windows SDK，确认 xiapi64.dll 可被加载。默认 SDK 路径为 `D:/application/XIMEA/API/xiAPI.NET.Framework.4.7.2/xiApi.NETX64.dll`，其他电脑可设置环境变量 `XIMEA_SDK_DLL`，或在 `run_capture.m` 顶部修改 `sdk`。无需 GenTL 适配器。
- 相机按 MC203MG-SY-UB-HDR、Mono16、4512 × 4512 和设备编号 0 配置。ROI 为从 1 开始的 [列 行 宽 高]。若换机型，先检查可用 ROI、曝光范围和固定帧率。关闭占用相机或串口的其他软件。
- 在 MATLAB 运行 serialportlist("available")，核对实际端口。AM5 默认为 COM5、9600，NAV500 默认为 COM3、460800、200 Hz。先完成转台安装、地平模式设置和相机对焦。程序不初始化、回零或自动返回起点。
- **静态试拍**只操作相机，临时显示拉伸图，不存盘，也不会检查或改变转台状态。请自行保证试拍时相机静止。**设备检查**会配置相机并取一帧，检查 AM5 状态和 NAV500 有效包，保留 AM5 原跟踪状态。
- **正式采集**要求三台设备在线，包括 0°/s 组。会关闭跟踪并在结束后保持关闭。先拍一组静止基线，再从 0.5°/s、少量帧开始验证方向和停转，确认后逐档提高速度。各组之间自行复位或重新选择起点。

## 命令行

```matlab
cfg = run_capture('defaults');
cfg.am5_port = 'COM5';
cfg.nav500_port = 'COM3';
cfg.mode = 'check';
run_capture(cfg);
cfg.mode = 'capture';
cfg.rate_deg_s = 0;
baseline = run_capture(cfg);
disp(baseline.folder)
```

在现场确认运动方向、机械空间、线缆及独立硬件停机方式后，单独执行动态采集。每次只运行一个档位。

```matlab
cfg = run_capture('defaults');
cfg.rate_deg_s = 0.5;       % 0:0.5:3
cfg.direction = 'n';        % n/s/e/w，按实际安装验证方向
cfg.exposure_ms = 1;
cfg.gain_db = 0;
cfg.num_frames = 30;
cfg.fps = 5;
cfg.settle_s = 2;
cfg.discard = 2;
cfg.description = '动态星图 01';
cfg.allow_motion = true;    % 仅在确认本次运动条件后设置
result = run_capture(cfg);
cfg.allow_motion = false;
```

直接运行 run_capture 使用文件顶部参数，默认 0°/s。GUI 每次修改输入或结束采集都会清除运动授权。命令行中请注意重新使用 cfg 时其中的授权值会保留。

## 采集过程和行程

1. 检查空间和相机回读值。默认每组原始数据约 1.22 GB，七组约 8.55 GB。采集期间所有帧缓存在内存中，设备释放后再解码、写盘。
2. 关闭跟踪，记录约 1 秒 NAV500 静止段。非零档发送点动命令并等待 2 秒。AM5 速度通过两位小数恒星速倍率换算，属于标称值。
3. 启动相机连续采集，丢弃前 2 帧，再保留 30 帧。末帧取回后立即请求全停、核对状态。正常完成时再记录约 1 秒 NAV500。
4. 5 fps 下，30 帧首尾相隔 5.8 秒。3°/s 的有效扫角约 17.4°，含等待和预热的预计运动约 8.4 秒、25.2°。软件超时阈值约 11.4 秒，对应 34.2°。**阈值不保证最大行程**，必须给设备调用、加减速和制动留余量。低速想覆盖约 14° 的视场，可根据 ceil(14.08 * fps / rate_deg_s) + 1 增大帧数。
5. GUI 停止和关闭请求会在设备调用间处理，阻塞期间会延迟。异常先尝试停转，未确认停止会重试并报警。若转台仍在运动请立即使用现场硬件停机手段。断电、进程崩溃、通信中断时软件无法保证停转。Ctrl+C 触发清理时可能无法保存缓存，优先用 GUI 停止按钮。写盘阶段停止按钮不会中断保存。

## 文件与时间

默认目录为 data/YYYYMMDD/HHmmss_SSS_rate_3p0_n/。保存完成后移除 .incomplete 后缀。异常时保留未完成目录，可能为空或只含部分文件。读取完整会话时排除该后缀，同时查看 summary.txt。

| 文件 | 内容 |
|---|---|
| frames/frame_000001.tif 等 | 原始单通道 uint16，无压缩，保留 DN 和传感器方向 |
| frames.csv | 帧号、相对路径、设备帧号、相机时间、主机接收时间、会话时间、间隔、曝光和增益回读、标称速度 |
| nav500_raw.bin | 串口读到的全部字节，含无效包和末尾残包 |
| nav500.csv | 样本序号、相对时间、批次接收时间、设备计数器、状态字、三轴陀螺 rad/s、姿态 RPY rad |
| session.json | UTF-8 参数、时间原点、回读值、运动时刻、统计、异常和质量标记 |
| summary.txt | 采集状态、掉帧、丢包、静止和图像段统计、停转确认 |

相对时间以同一个 MATLAB tic 为原点，单位为秒。相机取设备时间差，用最小的主机接收时间与设备时间之差估算整体偏移。设备时间异常时回退到主机接收时间。NAV500 以首批末样本接收时间为锚点，按计数器和 200 Hz 重建时间。读取时可用 frames.csv 的 frame_time_s 对应 nav500.csv 的 time_s。这是软件粗同步，不能把帧时间当作精确曝光中心。

NAV500 支持 EB 90、0xD1、124/140 字节小端包。按原协议 gyro XYZ 分别取第 26、30、34 字节开始的三个 single，依次为 pitch、roll、yaw 速率。姿态 RPY 依次取第 14、10、18 字节开始的 single。未做轴变换、平滑或零偏扣除。模长积分反映累计转动量，不能直接等同于视轴扫角。

首轮应核查 30 张 TIFF、设备帧号连续、间隔约 0.2 秒、陀螺仪覆盖完整且无丢包。quality_warning 表示计时、覆盖或包序列需要复核。另行检查正式段角速度和标准差，按实测调整稳定等待。程序不会自动剔除非匀速帧。GUI 拖尾估算使用 50.041 mm 焦距和 2.74 μm 像元，3°/s、1 ms 时中心约 0.96 px。现场需检查星点信噪比。

## 离线测试边界

test_capture 使用独立的模拟设备、带行填充的小尺寸图像和合成 NAV500 包。它可验证流程、文件、异常清理和 GUI 控件，不能验证实际 SDK 的 Mono16 取图、相机 5 fps 支持、串口接线、AM5 真实速度或制动距离。更换相机时优先修改 private/ximea_camera.m，保留 start、get、close 和 info 接口。
