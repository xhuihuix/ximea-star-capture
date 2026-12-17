function fig = capture_gui(visible)
% CAPTURE_GUI 动态星图采集。与 run_capture 共用配置和硬件逻辑。
if nargin<1, visible='on'; end
c=run_capture('defaults');
busy=false; stop=false; closing=false;
fig=uifigure('Name','动态星图采集  |  XIMEA · AM5 · NAV500',...
    'Position',[100 100 740 615],'Visible',visible,'CloseRequestFcn',@closeFig);
g=uigridlayout(fig,[12 4],'ColumnWidth',{104,'1x',104,'1x'},...
    'RowHeight',{32,32,32,32,32,32,32,52,28,40,24,'1x'},'Padding',[18 15 18 15]);
keys={'exposure_ms','rate_deg_s','gain_db','direction','fps','settle_s',...
    'num_frames','am5_port','discard','nav500_port','description','output_root'};
labels={'曝光 (ms)','角速度 (°/s)','增益 (dB)','方向','固定帧率 (fps)','稳定等待 (s)',...
    '正式帧数','AM5 串口','预热丢帧','NAV500 串口','采集说明','保存目录'};
fields=struct();
for i=1:numel(keys)
    name=keys{i}; v=c.(name);
    uilabel(g,'Text',labels{i});
    if strcmp(name,'rate_deg_s')
        f=uidropdown(g,'Items',cellstr(string(0:0.5:3)),'ItemsData',0:0.5:3,'Value',v);
    elseif strcmp(name,'direction')
        f=uidropdown(g,'Items',{'n','s','e','w'},'Value',v);
    elseif isnumeric(v)
        f=uieditfield(g,'numeric','Value',v);
    else
        f=uieditfield(g,'text','Value',v);
    end
    if i>10, f.Layout.Row=i-5; f.Layout.Column=[2 4]; end
    f.ValueChangedFcn=@refresh;
    fields.(name)=f;
end
estimate=uilabel(g,'FontWeight','bold','WordWrap','on');
estimate.Layout.Column=[1 4]; estimate.Layout.Row=8;
allow=uicheckbox(g,'Text','已确认本次运动方向、可用行程、线缆及现场硬件停机条件');
allow.Layout.Column=[1 4]; allow.Layout.Row=9;
buttons=[uibutton(g,'Text','设备检查','ButtonPushedFcn',@(~,~)execute('check')) ...
    uibutton(g,'Text','静态试拍','ButtonPushedFcn',@(~,~)execute('preview')) ...
    uibutton(g,'Text','开始采集','ButtonPushedFcn',@(~,~)execute('capture'))];
buttons(3).BackgroundColor=[0.08 0.36 0.49]; buttons(3).FontColor='white';
halt=uibutton(g,'Text','停止采集','FontColor',[0.75 0.12 0.08],...
    'ButtonPushedFcn',@requestStop,'Enable','off');
progress=uilabel(g,'Text','就绪  ·  试拍仅使用相机，不保存图像');
progress.Layout.Row=11; progress.Layout.Column=[1 4];
logBox=uitextarea(g,'Editable','off','Value',{'设备检查会试读一帧，不改变 AM5 跟踪状态。'});
logBox.Layout.Row=12; logBox.Layout.Column=[1 4];
refresh();

    function cfg=values()
        cfg=c;
        for k=1:numel(keys), cfg.(keys{k})=fields.(keys{k}).Value; end
        cfg.allow_motion=allow.Value;
    end
    function refresh(~,~)
        allow.Value=false;
        cfg=values(); e=capture_estimate(cfg);
        estimate.Text=sprintf(['首尾 %.2f s    扫角 %.2f°    中心拖尾约 %.2f px（50 mm）    %.2f GB\n' ...
            '含等待及预热预计运动 %.2f s / %.2f°    软件超时阈值对应约 %.2f°，需预留制动余量'],...
            e.span_s,e.sweep_deg,e.trail_px,e.bytes/1e9,e.motion_s,...
            e.motion_s*cfg.rate_deg_s,e.limit_s*cfg.rate_deg_s);
    end
    function append(msg)
        progress.Text=msg;
        if startsWith(msg,'AM5 未确认停转')
            progress.FontColor=[0.8 0 0];
            drawnow
        end
        if ~startsWith(msg,'采集 ')
            logBox.Value=[logBox.Value;{[char(datetime('now','Format','HH:mm:ss')) '  ' msg]}];
            scroll(logBox,'bottom');
        end
        drawnow limitrate
    end
    function requestStop(~,~)
        stop=true; progress.Text='已请求停止，等待当前设备调用结束';
    end
    function closeFig(~,~)
        if busy, closing=true; requestStop(); else, delete(fig); end
    end
    function execute(mode)
        if busy, return; end
        cfg=values(); cfg.mode=mode;
        busy=true; stop=false;
        progress.FontColor=[0 0 0];
        set(buttons,'Enable','off'); allow.Enable='off'; halt.Enable='on';
        for k=1:numel(keys), fields.(keys{k}).Enable='off'; end
        withReset(@() acquire(cfg),@reset);
    end
    function acquire(cfg)
        mode=cfg.mode;
        try
            result=run_capture(cfg,@append,@isStopped);
            if strcmp(mode,'preview') && ~closing
                figure('Name','静态试拍 · 仅显示拉伸');
                imagesc(result.image); axis image; colormap gray; colorbar
                title(sprintf('原始 DN 范围 %d ~ %d',min(result.image(:)),max(result.image(:))));
                append('试拍完成');
            elseif strcmp(mode,'capture') && result.session.quality_warning
                imu=result.session.imu;
                append(sprintf('数据已保存，质量警告请查看 summary.txt。NAV500 丢包 %d，校验错误 %d，连续覆盖图像 %d',...
                    imu.lost,imu.bad_checksum,imu.covers_frames));
            end
        catch err
            append(err.message);
            if ~closing && strcmp(fig.Visible,'on') && ~strcmp(err.identifier,'capture:Cancelled')
                uialert(fig,err.message,'采集未完成');
            end
        end
    end
    function yes=isStopped()
        yes=stop;
    end
    function reset()
        busy=false; allow.Value=false;
        if closing, delete(fig); return; end
        set(buttons,'Enable','on'); allow.Enable='on'; halt.Enable='off';
        for k=1:numel(keys), fields.(keys{k}).Enable='on'; end
    end
end

function withReset(action,resetUI)
% 让清理对象在独立作用域内执行，确保关闭和异常路径都恢复按钮。
guard=onCleanup(resetUI);
action();
end
