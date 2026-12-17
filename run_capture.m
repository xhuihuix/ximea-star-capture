function result = run_capture(cfg, logMessage, cancelled)
% RUN_CAPTURE 直接运行，或 cfg=run_capture('defaults'); result=run_capture(cfg);
% 修改下列默认值即可。动态采集前请检查转台行程、线缆和硬件停机方式。
defaults.rate_deg_s = 0;       % 0:0.5:3，0 为静态基线
defaults.direction = 'n';      % n / s / e / w
defaults.num_frames = 30;
defaults.fps = 5;
defaults.exposure_ms = 1;
defaults.gain_db = 0;
defaults.settle_s = 2;
defaults.discard = 2;
defaults.description = '';
defaults.camera_id = 0;
defaults.roi = [1 1 4512 4512]; % 1-based [列 行 宽 高]
defaults.am5_port = 'COM5';
defaults.nav500_port = 'COM3';
defaults.allow_motion = false;
defaults.output_root = fullfile(fileparts(mfilename('fullpath')), 'data');
sdk = getenv('XIMEA_SDK_DLL');
if isempty(sdk)
    sdk = 'D:/application/XIMEA/API/xiAPI.NET.Framework.4.7.2/xiApi.NETX64.dll';
end
defaults.sdk = sdk;
defaults.mode = 'capture';    % capture / check / preview

if nargin==0
    cfg = defaults;
elseif (ischar(cfg) || isstring(cfg)) && isequal(string(cfg),"defaults")
    result = defaults;
    return
else
    assert(isstruct(cfg) && isscalar(cfg),'请传入配置结构体');
    for key = string(fieldnames(cfg))'
        assert(isfield(defaults,key),'未知参数 %s',key);
        defaults.(key) = cfg.(key);
    end
    cfg = defaults;
end
if nargin<2, logMessage = @(s) fprintf('%s\n',s); end
if nargin<3, cancelled = @() false; end
devices = struct('camera',@ximea_camera,'mount',@am5_mount,'imu',@nav500_imu);
result = capture_session(cfg,devices,logMessage,cancelled);
end

