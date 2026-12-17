function camera = ximea_camera(c)
% xiAPI.NET Framework x64。设备索引从 0 开始。
assert(isfile(c.sdk),'未找到 XIMEA SDK，请检查 cfg.sdk');
% 标准安装中原生库和 .NET 程序集位于不同目录。
nativeDir=fullfile(fileparts(fileparts(char(c.sdk))),'xiAPI');
oldPath=getenv('PATH');
if isfile(fullfile(nativeDir,'xiapi64.dll'))
    setenv('PATH',[nativeDir pathsep oldPath]);
    pathGuard=onCleanup(@() setenv('PATH',oldPath));
end
NET.addAssembly(char(c.sdk));
cam = xiApi.NET.xiCam();
assert(cam.GetNumberDevices()>c.camera_id,'找不到指定 XIMEA 设备');
cam.OpenDevice(int32(c.camera_id));
streaming = false;
try
    cam.SetParam('aeag',int32(0));
    cam.SetParam('trigger_source',int32(0));
    cam.SetParam('imgdataformat',int32(1)); % XI_MONO16
    cam.SetParam('buffer_policy',int32(1)); % XI_BP_SAFE
    names = {'offsetX','offsetY','width','height'};
    cam.SetParam('offsetX',int32(0));
    cam.SetParam('offsetY',int32(0));
    roi = c.roi-[1 1 0 0];
    for i=[3 4 1 2], cam.SetParam(names{i},int32(roi(i))); end
    cam.SetParam('exposure',int32(round(c.exposure_ms*1000)));
    cam.SetParam('gain',single(c.gain_db));
    timing=1; % 固定帧率
    try
        cam.SetParam('acq_timing_mode',int32(timing));
    catch err
        if ~contains(err.message,'Unknown parameter'), rethrow(err); end
        timing=2; % MC203MG 支持帧率上限，实际帧率由时间戳核对
        cam.SetParam('acq_timing_mode',int32(timing));
    end
    info.acq_timing_mode=double(cam.GetParamInt('acq_timing_mode'));
    cam.SetParam('framerate',single(c.fps));
    info.model=char(cam.GetParamString('device_name'));
    info.serial=char(cam.GetParamString('device_sn'));
    info.roi=cellfun(@(s) double(cam.GetParamInt(s)),names)+[1 1 0 0];
    info.pixel_format='Mono16';
    info.exposure_ms=double(cam.GetParamInt('exposure'))/1000;
    info.gain_db=double(cam.GetParamFloat('gain'));
    info.fps=double(cam.GetParamFloat('framerate'));
    info.payload_bytes=double(cam.GetParamInt('imgpayloadsize'));
    assert(cam.GetParamInt('aeag')==0 && abs(info.exposure_ms-c.exposure_ms)<=max(.001,.01*c.exposure_ms),...
        '相机自动曝光未关闭或实际曝光偏差过大，实际 %.4f ms',info.exposure_ms);
    assert(isequal(info.roi,c.roi) && cam.GetParamInt('imgdataformat')==1 && ...
        cam.GetParamInt('buffer_policy')==1 && info.acq_timing_mode==timing ...
        && abs(info.fps-c.fps)<=0.01*c.fps && info.payload_bytes>=2*prod(c.roi(3:4)),...
        'XIMEA 格式、ROI、缓存策略或帧率设置回读不符');
    buf = NET.createArray('System.Byte',info.payload_bytes);
catch err
    cam.CloseDevice(); rethrow(err)
end
camera=struct('info',info,'start',@startStream,'get',@getFrame,'close',@closeCamera);

    function startStream()
        streaming=true;
        cam.StartAcquisition();
    end
    function [raw,id,stamp,padding] = getFrame()
        % GetImageByteArray 不支持 Mono16。此处使用 SAFE 的 GetImage 重载。
        cam.GetImage(buf,int32(ceil(1000/c.fps+800)));
        meta = cam.GetLastImageParams();
        padding=double(meta.GetPaddingX());
        assert(meta.GetWidth()==c.roi(3) && meta.GetHeight()==c.roi(4) && ...
            meta.GetDataFormat()==1 && (2*c.roi(3)+padding)*c.roi(4)<=info.payload_bytes,...
            'XIMEA 帧尺寸或像素格式异常');
        id=double(meta.GetFrameNum());
        stamp=double(meta.GetTimestamp());
        raw=uint8(buf); % 独立副本，防止下一帧覆盖
    end
    function closeCamera()
        if streaming
            try
                cam.StopAcquisition();
            catch e
                warning('capture:CameraCleanup','%s',e.message);
            end
            streaming=false;
        end
        cam.CloseDevice();
    end
end
