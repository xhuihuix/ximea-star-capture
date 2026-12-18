# NAV500 与 XIMEA 安装矩阵

本目录保存脚本的本地输出，复算时生成。下方示例读取已归档的结果。初次标定的矩阵、内参和误差汇总见 [2026-12-18 实验档案](../../../experiments/20261218/nav500-ximea/README.md)。

在工程根目录运行 calibrate_dec18()，需要 Image Processing Toolbox。calibrate_dec18(true) 复用本机 stars.mat 缓存。只读采集文件与 experiments/20261218/nav500-ximea/cam_para1.mat。

- installation.mat 中 R_CG 将陀螺 XYZ 列向量变换到相机右、下、前坐标系，R_GC 是逆变换。R_CG.csv 保存相同矩阵。
- 使用 0.5、1、1.5 °/s 三组的相邻帧。按 cali_fast1 的毫米坐标模型扣除畸变，根据陀螺 Z 积分和名义轴向初始化双向最近邻匹配，鲁棒 SVD 估计视觉旋转。静态组测得的星场漂移近似取为各组共用，仅在拟合和验证中用于修正视觉转角。
- 用旋转矢量对陀螺 Z 转角拟合两侧的共同转轴。单轴数据只能约束轴向，剩余自由度选择使陀螺 +Y 与相机光轴最接近的解。没有独立验证其它轴的运动。
- validation.csv 按速度整组留出，使用另外两组拟合，匹配由各自星图筛选。误差为单位视线弦长乘像素焦距的等效像素值。rms_px_equiv 包含静态漂移近似，gyro_only_rms_px_equiv 只用扣偏后的陀螺。验证用帧间积分旋转矢量近似。仅评价相邻帧已匹配星点。
- frame_rotations.csv 每组 45 个帧对。按行优先排列，R_ij 把第 j 帧相机系向量转到第 i 帧。使用软件帧时间，三轴扣除启动前零偏后逐步积分，不包含静态星场漂移。高速三组仅生成矩阵，未用其图像验证。

~~~matlab
S=load('experiments/20261218/nav500-ximea/installation.mat');
T=readtable('experiments/20261218/nav500-ximea/frame_rotations.csv');
row=T.rate_deg_s==1 & T.i==1 & T.j==5;
R15=reshape(T{row,4:12},3,3).';
~~~
