function result = capture_session(c,devices,logMessage,cancelled)
% 设备工厂仅由入口或离线测试传入。所有可运动路径共用同一个清理流程。
validateConfig(c);
isRun=strcmp(c.mode,'capture');
if ~isRun
    c.rate_deg_s=0; c.num_frames=1; c.allow_motion=false;
end
e=capture_estimate(c);
result=struct('folder','','image',[],'status','');
if isRun
    assert(c.rate_deg_s==0 || c.allow_motion,'未授权转台运动，请先检查行程及线缆');
    logMessage(sprintf('预计首尾 %.2f s，扫角 %.2f°，含预热预计运动 %.2f s / %.2f°，软件超时阈值约 %.2f°',...
        e.span_s,e.sweep_deg,e.motion_s,e.motion_s*c.rate_deg_s,e.limit_s*c.rate_deg_s));
    if ~isfolder(c.output_root), mkdir(c.output_root); end
    checkSpace(c.output_root,e.bytes);
end
clockStart=tic;
localStart=datetime('now','Format','yyyy-MM-dd HH:mm:ss.SSS');
utc=char(datetime('now','TimeZone','UTC','Format',"yyyy-MM-dd'T'HH:mm:ss.SSS'Z'"));
cam=devices.camera(c);
camGuard=onCleanup(cam.close);
info=cam.info;
logMessage(sprintf('%s，曝光 %.3f ms，增益 %.2f dB，%.3f fps',...
    info.model,info.exposure_ms,info.gain_db,info.fps));
if strcmp(c.mode,'preview')
    cam.start();
    for i=1:c.discard+1
        checkCancel(cancelled);
        [raw,~,~,pad]=cam.get();
    end
    result.image=mono16(raw,c.roi,pad);
    result.camera_info=info;
    result.status='preview';
    return
end
if isRun
    checkSpace(c.output_root,info.payload_bytes*c.num_frames);
    name=char(string(localStart,'yyyyMMdd_HHmmss_SSS'));
    folder=fullfile(c.output_root,name(1:8),sprintf('%s_rate_%s_%s',name(10:end),...
        strrep(sprintf('%.1f',c.rate_deg_s),'.','p'),c.direction));
    tmp=[folder '.incomplete'];
    assert(~isfolder(folder) && ~isfolder(tmp),'会话目录已存在');
    [ok,msg,id]=mkdir(tmp);
    assert(ok && isempty(id),'创建会话失败 %s',msg);
    result.folder=tmp;
    logMessage(['会话 ' tmp]);
end
checkCancel(cancelled);
mount=devices.mount(c);
mountGuard=onCleanup(mount.close);
imu=devices.imu(c,clockStart);
imuGuard=onCleanup(imu.close);
nav=nav_record(imu);
[~,mult]=am5_rate(c.rate_deg_s);
session=struct('format_version',1,'start_utc',utc,'start_local',char(localStart),...
    'config',c,'camera',info,'estimate',e,'timing','software_relative_time',...
    'mount',struct('initial_status',mount.initial_status,'initial_tracking',mount.initial_tracking,...
    'sidereal_multiplier',mult,'start_s',NaN,'stop_request_s',NaN,'stop_confirmed',false));
rawFrames=cell(c.num_frames,1);
meta=zeros(c.num_frames,4);
n=0; failure=[];
try
    deadline=toc(clockStart)+2;
    while ~isfinite(nav.poll())
        checkCancel(cancelled);
        assert(toc(clockStart)<deadline,'NAV500 在 2 秒内没有有效数据');
        pause(0.01);
    end
    logMessage('NAV500 正常，记录静止段');
    waitPoll(1,nav,clockStart,cancelled,Inf);
    if ~isRun
        logMessage(['AM5 状态 ' mount.initial_status '，初始跟踪 ' mount.initial_tracking]);
        cam.start();
        cam.get();
        nav.poll();
        result.status='check';
        logMessage('设备检查通过，未发送转台运动指令');
        return
    end
    deadline=Inf;
    checkCancel(cancelled);
    if c.rate_deg_s>0
        % 再检查一次串口，避免设备就绪后已断流却启动转台。
        service(nav,clockStart,cancelled,deadline);
        session.mount.start_s=toc(clockStart);
        deadline=session.mount.start_s+e.limit_s;
        mount.start();
        logMessage('AM5 已启动，等待稳定');
        waitPoll(c.settle_s,nav,clockStart,cancelled,deadline);
    end
    service(nav,clockStart,cancelled,deadline);
    cam.start();
    for i=1:c.discard+c.num_frames
        service(nav,clockStart,cancelled,deadline);
        [raw,id,stamp,pad]=cam.get();
        host=toc(clockStart);
        if i>c.discard
            n=n+1;
            rawFrames{n}=raw;
            meta(n,:)=[id stamp host pad];
        end
        if i<c.discard+c.num_frames
            service(nav,clockStart,cancelled,deadline);
            if n>0, logMessage(sprintf('采集 %d / %d',n,c.num_frames)); end
        end
    end
catch err
    failure=err;
    session.acquisition_error=err.message;
    session.acquisition_error_id=err.identifier;
end
% 此处先停转，再处理其他设备和持久化，避免异常日志或写盘延误停转。
if c.rate_deg_s>0, session.mount.stop_request_s=toc(clockStart); end
try
    mount.stop();
    session.mount.stop_confirmed=true;
catch err
    session.mount.stop_error=err.message;
    warning('capture:StopFailed','%s',err.message);
    if isempty(failure)
        failure=err;
    else
        combined=MException('capture:StopFailed','%s 原采集异常：%s',err.message,failure.message);
        failure=addCause(addCause(combined,err),failure);
    end
    % 在二次清理和写盘前提示现场人员。
    try
        logMessage(err.message);
    catch logErr
        warning('capture:LogFailed','%s',logErr.message);
    end
end
clear mountGuard
try
    nav.poll();
    clear camGuard
    if isempty(failure)
        if c.rate_deg_s>0
            assert(session.mount.stop_request_s<=deadline,'超过预计运动时间上限');
        end
        logMessage(sprintf('采集 %d / %d，转台已停',n,c.num_frames));
        waitPoll(1,nav,clockStart,cancelled,Inf);
    end
    nav.poll();
catch err
    if isempty(failure), failure=err; end
end
clear camGuard imuGuard
if ~isRun, rethrow(failure); end
data=nav.finish();
session.status='complete';
session.error='';
if ~isempty(failure)
    session.status='incomplete'; session.error=failure.message;
end
logMessage(sprintf('设备已释放，保存 %d 帧',n));
session=save_capture(tmp,session,rawFrames(1:n),meta(1:n,:),data);
if ~isempty(failure)
    if isempty(failure.stack), throw(failure); end
    rethrow(failure);
end
[ok,msg]=movefile(tmp,folder);
assert(ok,'会话目录重命名失败 %s',msg);
result.folder=folder; result.status=session.status; result.session=session;
logMessage(['保存完成 ' folder]);
end

function waitPoll(seconds,nav,t,cancelled,deadline)
until=toc(t)+seconds;
while toc(t)<until
    service(nav,t,cancelled,deadline);
    pause(0.01);
end
end

function service(nav,t,cancelled,deadline)
checkCancel(cancelled);
assert(toc(t)<deadline,'超过预计运动时间上限');
[last,pending]=nav.poll();
gap=toc(t)-last;
assert(gap<1,'capture:NavTimeout','NAV500 已 %.3f 秒无有效包，上次有效批次在 %.3f 秒，此后收到 %d 字节',gap,last,pending);
end

function checkCancel(cancelled)
drawnow limitrate
if cancelled(), error('capture:Cancelled','用户停止采集'); end
end

function checkSpace(root,bytes)
m=memory;
assert(m.MemAvailableAllArrays>1.3*bytes+512*2^20,'可用内存不足，请减少帧数或 ROI');
disk=java.io.File(char(root));
assert(disk.getUsableSpace()>1.05*bytes+64*2^20,'磁盘空间不足');
end

function validateConfig(c)
assert(ismember(string(c.mode),["preview","check","capture"]),'未知模式');
am5_rate(c.rate_deg_s);
assert(ismember(string(c.direction),["n","s","e","w"]),'方向应为 n/s/e/w');
assert(islogical(c.allow_motion) && isscalar(c.allow_motion),'allow_motion 必须是逻辑值');
assert(~strcmpi(c.nav500_port,c.am5_port),'两个串口不能相同');
for name=["discard","camera_id","num_frames"]
    validateattributes(c.(name),{'numeric'},{'scalar','integer','nonnegative','finite'});
end
assert(c.num_frames>0,'帧数必须大于零');
validateattributes(c.roi,{'double'},{'size',[1 4],'integer','positive','finite'});
validateattributes(c.fps,{'numeric'},{'scalar','real','positive','finite'});
validateattributes(c.exposure_ms,{'numeric'},{'scalar','real','positive','finite'});
assert(c.exposure_ms*c.fps<=1000,'曝光不能超过帧间隔');
validateattributes(c.gain_db,{'numeric'},{'scalar','real','finite'});
validateattributes(c.settle_s,{'numeric'},{'scalar','real','nonnegative','finite'});
end
