function mount = am5_mount(c)
% 只开放状态读取、关跟踪、点动和全停。check 模式不改变跟踪状态。
p = serialport(c.am5_port,9600,'Timeout',1);
moving = false;
try
    pause(1);
    flush(p,'input');
    status = query(':GU#');
    assert(contains(status,'Z') && contains(status,'N'),'AM5 需处于地平模式且无点动或 GOTO');
    tracking = query(':GAT#');
    assert(strcmp(tracking,'1') || trackingOff(status,tracking),'无法确认 AM5 跟踪状态：%s',tracking);
    if strcmp(tracking,'e7')
        warning('capture:Unsynced','AM5 时间地点未同步，跟踪关闭；仅使用手动点动功能');
    end
    if ~strcmp(c.mode,'check') && strcmp(tracking,'1')
        send(':Td#');
        assert(isequal(char(read(p,1,'uint8')),'1'),'AM5 关闭跟踪失败');
        pause(0.05);
        flush(p,'input');
    end
    if ~strcmp(c.mode,'check'), assert(stopped(),'无法确认 AM5 已停且跟踪关闭'); end
catch err
    delete(p); rethrow(err)
end
mount = struct('start',@startJog,'stop',@stopJog,'close',@closeMount,...
    'initial_status',status,'initial_tracking',tracking);

    function send(cmd)
        write(p,uint8(cmd),'uint8');
    end
    function answer = query(cmd)
        send(cmd);
        answer = '';
        t=tic;
        while toc(t)<1
            if p.NumBytesAvailable==0, pause(0.005); continue; end
            ch=char(read(p,1,'uint8'));
            if isequal(ch,'#'), return; end
            answer=[answer ch]; %#ok<AGROW>
        end
        error('AM5 未响应 %s',cmd);
    end
    function yes = trackingOff(s,tr)
        % 协议 v2.1：经纬仪未同步时间地点时 GAT=e7，须同时确认 GU 的 n。
        yes = strcmp(tr,'0') || (strcmp(tr,'e7') && contains(s,'n') && contains(s,'Z'));
    end
    function [yes,detail] = stopped()
        s=query(':GU#');
        yes = contains(s,'Z') && contains(s,'N');
        detail=['GU=' s];
        if yes
            tr=query(':GAT#');
            detail=[detail ' GAT=' tr];
            yes=trackingOff(s,tr);
        end
    end
    function startJog()
        assert(c.allow_motion && c.rate_deg_s>0 && stopped(),'AM5 运动条件不满足');
        send(am5_rate(c.rate_deg_s));
        moving=true; % 发命令前置位，写入异常时也尝试全停
        send([':M' char(c.direction) '#']);
    end
    function stopJog()
        if ~moving, return; end
        am5_confirm_stop(@() send(':Q#'),@readStopStatus);
        moving=false;
    end
    function [yes,detail] = readStopStatus()
        flush(p,'input');
        [yes,detail]=stopped();
    end
    function closeMount()
        try
            stopJog();
        catch e
            warning('capture:MountCleanup','%s',e.message);
        end
        delete(p);
    end
end
