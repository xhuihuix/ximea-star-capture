function folder = test_capture()
% TEST_CAPTURE 仅使用内存模拟设备，输出位于临时目录。没有真实设备 I/O。
c=run_capture('defaults');
folder=tempname;
c.output_root=folder;
commands={'',':Rv0119.67#',':Rv0239.34#',':Rv0359.02#',':Rv0478.69#',':Rv0598.36#',':Rv0718.03#'};
for i=1:7, assert(strcmp(am5_rate((i-1)/2),commands{i})); end
e=capture_estimate(c);
assert(e.bytes==4512^2*2*30 && e.span_s==5.8);
c.num_frames=150; e=capture_estimate(c); assert(e.bytes==4512^2*2*150);
b=packet(124,2^32-1); d=packet(140,0); corrupt=b; corrupt(6)=9;
[rows,tail,bad]=nav_decode([0 9 corrupt b d(1:23)]);
assert(bad==1 && isequal(tail,d(1:23)) && isequal(rows,[2^32-1 3 1 2 3 5 4 6]));
[rows,tail]=nav_decode([tail d(24:end)]);
assert(isempty(tail) && rows(1)==0);
queue={b,[d packet(124,2)]}; rec=nav_record(struct('read',@nextPacket));
rec.poll(); rec.poll(); out=rec.finish();
assert(out.stats.lost==1 && all(abs(diff(out.table.time_s)-[.005;.010])<1e-8));
pattern=uint16([1 256 65535; 10 100 1000]);
raw=typecast(reshape(pattern.',1,[]),'uint8');
raw=[raw(1:6) 0 0 raw(7:end) 0 0];
assert(isequal(mono16(raw,[1 1 3 2],2),pattern));
c.roi=[1 1 3 2]; c.num_frames=30; c.settle_s=0.02;
c.rate_deg_s=3; c.description='离线测试';
dev=struct('camera',@fakeCamera,'mount',@fakeMount,'imu',@fakeIMU);
events={}; frames=0; counter=0; timer=[]; fault='';
logFn=@(msg) fprintf('%s\n',msg);
try
    capture_session(c,dev,logFn,@() false);
    error('授权测试失败');
catch err
    assert(contains(err.message,'未授权') && isempty(events));
end
c.allow_motion=true;
res=capture_session(c,dev,logFn,@() false);
assert(isequal(events,{'start','stream','stop','releaseMount','releaseCamera','releaseIMU'}));
assert(res.session.frame_count==30 && abs(res.session.fps_measured-5)<1e-6);
assert(res.session.imu.covers_frames && ~res.session.quality_warning);
info=jsondecode(fileread(fullfile(res.folder,'session.json')));
assert(strcmp(info.config.description,c.description));
index=readtable(fullfile(res.folder,'frames.csv'));
assert(height(index)==30 && index.camera_frame_id(1)==3 && all(diff(index.frame_time_s)>0));
assert(isequal(imread(fullfile(res.folder,index.file_name{1})),pattern));
assert(numel(dir(fullfile(res.folder,'frames','*.tif')))==30);
assert(dir(fullfile(res.folder,'nav500_raw.bin')).bytes==info.imu.sample_count*124);
assert(contains(fileread(fullfile(res.folder,'summary.txt')),'30 / 30'));
% 删除图像段中间的一条惯导记录，首尾时间仍覆盖，但不能跨缺口积分。
data.table=readtable(fullfile(res.folder,'nav500.csv'));
firstTime=index.frame_time_s(1);
data.table(find(data.table.time_s>firstTime+0.5,1),:)=[];
data.stats=info.imu; data.stats.lost=1; data.raw=uint8(0);
gapFolder=fullfile(folder,'gap'); mkdir(gapFolder);
gapMeta=[1 1 firstTime 2; 2 2 firstTime+1 2];
gapSession=save_capture(gapFolder,res.session,{raw;raw},gapMeta,data);
assert(gapSession.imu.spans_frames && ~gapSession.imu.covers_frames && gapSession.imu.frame_lost==1);
assert(isnan(gapSession.imu.integrated_norm_deg) && abs(gapSession.imu.max_frame_gap_s-.01)<1e-6);
c.rate_deg_s=0; c.allow_motion=false; c.num_frames=1;
events={}; frames=0;
res=capture_session(c,dev,logFn,@() false);
assert(~any(strcmp(events,'start')) && res.session.frame_count==1);
c.rate_deg_s=0.5; c.allow_motion=true; c.num_frames=5;
for fault=["timeout","cancel","first","imu"]
    events={}; frames=0;
    try
        capture_session(c,dev,logFn,@cancel);
        error('未检测到预期异常');
    catch err
        assert(ismember(string(err.identifier),["mock:Timeout","capture:Cancelled","mock:IMU"]),...
            '意外异常 %s',getReport(err));
    end
    assert(find(strcmp(events,'stop'),1)<find(strcmp(events,'releaseCamera'),1));
end
partials=dir(fullfile(folder,'*','*.incomplete'));
assert(numel(partials)==4);
counts=zeros(1,4);
for j=1:4
    item=jsondecode(fileread(fullfile(partials(j).folder,partials(j).name,'session.json')));
    assert(strcmp(item.status,'incomplete') && item.mount.stop_confirmed);
    counts(j)=item.frame_count;
end
assert(isequal(sort(counts),[0 1 1 1]));
% 高速制动在第八次查询才确认。全停指令必须先于查询。
sent=0; polls=0;
am5_confirm_stop(@sendStop,@readStatus);
assert(sent==3 && polls==8);
fault='double'; events={}; frames=0; c.num_frames=10;
try
    capture_session(c,dev,logFn,@cancel);
    error('未检测到双重异常');
catch err
    assert(strcmp(err.identifier,'capture:StopFailed') && contains(err.message,'NAV500'),'%s',getReport(err));
end
partials=dir(fullfile(folder,'*','*.incomplete'));
item=jsondecode(fileread(fullfile(partials(end).folder,partials(end).name,'session.json')));
assert(strcmp(item.acquisition_error_id,'capture:NavTimeout') && ~item.mount.stop_confirmed);
assert(contains(item.error,item.mount.stop_error) && contains(item.error,item.acquisition_error));
assert(item.frame_count>0 && item.frame_count<c.num_frames);
fault='';
events={}; frames=0; c.mode='preview';
res=capture_session(c,dev,logFn,@() false);
assert(isequal(res.image,pattern) && isequal(events,{'stream','releaseCamera'}));
events={}; frames=0; c.mode='check';
res=capture_session(c,dev,logFn,@() false);
assert(strcmp(res.status,'check') && ~any(strcmp(events,'start')));
fig=capture_gui('off');
guard=onCleanup(@() delete(fig));
speed=findall(fig,'Type','uidropdown');
assert(numel(speed)==2);
for k=1:numel(speed)
    if isnumeric(speed(k).Value)
        speed(k).Value=3; speed(k).ValueChangedFcn([],[]);
    end
end
assert(any(contains(string({findall(fig,'Type','uilabel').Text}),'17.40')));
% 不授权，验证 GUI 在启动设备前拦截动态采集，按钮恢复可用。
startButton=findall(fig,'Text','开始采集');
startButton.ButtonPushedFcn([],[]);
box=findall(fig,'Type','uitextarea');
assert(contains(box.Value{end},'未授权'));
assert(strcmp(startButton.Enable,'on') && strcmp(findall(fig,'Text','停止采集').Enable,'off'));
disp('PASS: offline capture, timestamps, TIFF, NAV500, safety, GUI');
disp(folder);

    function [bytes,host]=nextPacket()
        bytes=queue{1}; queue(1)=[]; host=1;
    end
    function note(s)
        events{end+1}=s;
    end
    function m=fakeMount(~)
        m=struct('start',@() note('start'),'stop',@mockStop,...
            'close',@() note('releaseMount'),'initial_status','ZN','initial_tracking','0');
    end
    function mockStop()
        note('stop');
        if strcmp(fault,'double'), error('capture:StopFailed','模拟停转未确认'); end
    end
    function sendStop()
        sent=sent+1;
    end
    function [yes,detail]=readStatus()
        assert(sent>0);
        polls=polls+1; yes=polls>=8; detail='模拟制动';
    end
    function cam=fakeCamera(cfg)
        a=struct('roi',cfg.roi,'payload_bytes',16,'model','Mock','fps',5,'gain_db',0,'exposure_ms',1);
        cam=struct('start',@() note('stream'),'get',@frame,'info',a,'close',@() note('releaseCamera'));
    end
    function [bytes,id,stamp,pad]=frame()
        frames=frames+1;
        if (strcmp(fault,'timeout') && frames==4) || strcmp(fault,'first')
            error('mock:Timeout','模拟取帧超时');
        end
        pause(0.2);
        bytes=raw; id=frames; stamp=100+id/5; pad=2;
    end
    function imu=fakeIMU(~,t)
        timer=t; counter=floor(toc(timer)*200);
        imu=struct('read',@readIMU,'close',@() note('releaseIMU'));
    end
    function [bytes,host]=readIMU()
        if strcmp(fault,'imu') && frames>=3, error('mock:IMU','模拟断流'); end
        host=toc(timer); total=floor(host*200);
        if strcmp(fault,'double') && frames>=3, bytes=uint8([248 120 128]); return; end
        bytes=zeros(1,124*(total-counter),'uint8');
        for q=1:total-counter
            bytes((q-1)*124+(1:124))=packet(124,counter+q);
        end
        counter=total;
    end
    function yes=cancel()
        yes=strcmp(fault,'cancel') && frames>=3;
    end
end

function b=packet(n,count)
b=zeros(1,n,'uint8'); b(1:4)=[235 144 n 209];
b(5:8)=typecast(uint32(count),'uint8'); b(9)=3;
b(10:21)=typecast(single([4 5 6]),'uint8');
b(26:37)=typecast(single([1 2 3]),'uint8');
b(end-1:end)=typecast(uint16(sum(b)),'uint8');
end
