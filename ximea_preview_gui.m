function fig=ximea_preview_gui(path,visible)
% XIMEA_PREVIEW_GUI 单帧试拍或浏览本地灰度 TIFF。启动时不连接设备。
if nargin<1, path=''; end
if nargin<2, visible='on'; end
cfg=run_capture('defaults');
camera=[];
folder=cfg.output_root;
if ~isfolder(folder), folder=pwd; end
raw=[]; files={}; index=0; info=[]; stamp=[];
snr=[]; busy=false; closing=false;
defaults=[5 2 50 6];
accent=[.02 .39 .42]; navy=[.10 .19 .27];
screen=get(groot,'ScreenSize');
wh=min([1300 850],screen(3:4)-[40 100]);
fig=uifigure('Name','XIMEA  |  星图试拍与星点提取','Visible','off',...
    'Position',[max([10 45],floor((screen(3:4)-wh)/2)) wh],...
    'CloseRequestFcn',@closeWindow,'DeleteFcn',@releaseCamera,'WindowKeyPressFcn',@keyPress);
root=uigridlayout(fig,[2 2],'RowHeight',{'1x',28},'ColumnWidth',{260,'1x'},...
    'Padding',[12 12 12 6],'BackgroundColor',[.93 .95 .96]);
panel=uipanel(root,'BorderType','none','BackgroundColor','white','Scrollable','on');
side=uigridlayout(panel,[24 2],'ColumnWidth',{'1x','1x'},...
    'RowHeight',num2cell([30 30 30 30 36 6 30 25 30 30 30 30 6 30 30 30 30 30 36 26 26 26 22 22]),...
    'RowSpacing',4,'Padding',[14 10 14 8],'BackgroundColor','white','Scrollable','on');
heading(1,'01    相机试拍');
connection=place(uilabel(side,'Text','未连接','Tag','connection'),2,1);
connectBtn=button(side,2,2,'连接相机',@toggleCamera,false);
expField=number(3,'曝光 (ms)',cfg.exposure_ms,'exposure');
gain=number(4,'增益 (dB)',cfg.gain_db,'gain');
shoot=button(side,5,1,'单帧试拍',@takePhoto,true);
saveBtn=button(side,5,2,'保存原图',@savePhoto,false);
heading(7,'02    图像显示');
auto=check(8,'自动灰度拉伸',true);
ui.low=number(9,'黑点百分位 (%)',30,'lowPct');
ui.high=number(10,'白点百分位 (%)',99,'highPct');
set([ui.low ui.high],'Limits',[0 100]);
black=number(11,'黑点 DN',0,'black');
white=number(12,'白点 DN',65535,'white');
heading(14,'03    星点提取');
threshold=number(15,'SNR 阈值',defaults(1),'threshold');
area=number(16,'最小面积 (px)',defaults(2),'area');
window=number(17,'背景窗口 (px)',defaults(3),'window');
edge=number(18,'边缘排除 (px)',defaults(4),'edge');
params=[threshold area window edge];
for h=params, h.ValueChangedFcn=@invalidate; end
extract=button(side,19,1,'提取星点',@detect,true);
reset=button(side,19,2,'恢复默认',@restore,false);
circles=check(20,'显示候选星点',true);
labels=check(21,'显示 SNR   ·   视野内前 50 个',true);
repeat=check(22,'换帧自动提取',false);
place(uilabel(side,'Text','点绿圈放大  ·  滚轮缩放  ·  拖动平移','FontColor',accent),23,[1 2]);
place(uilabel(side,'Text','←  →    切换同目录图像','FontColor',accent),24,[1 2]);

main=uigridlayout(root,[6 8],'RowHeight',{34,24,'1x',32,24,24},...
    'ColumnWidth',{86,64,64,'1x',64,64,82,52},'BackgroundColor','white','RowSpacing',4);
openBtn=button(main,1,1,'打开图片',@choose,false);
prev=button(main,1,2,'上一帧',@() step(-1),false);
next=button(main,1,3,'下一帧',@() step(1),false);
count=place(uilabel(main,'Text','—','HorizontalAlignment','center'),1,4);
ui.plus=place(uibutton(main,'Text','放大'),1,5);
ui.minus=place(uibutton(main,'Text','缩小'),1,6);
ui.fit=place(uibutton(main,'Text','适应窗口'),1,7);
ui.one=place(uibutton(main,'Text','1:1'),1,8);
source=place(uilabel(main,'Text','单帧试拍或打开本地 TIFF','FontColor',navy,'Tag','source'),2,[1 8]);
ax=place(uiaxes(main,'Tag','viewer'),3,[1 8]);
summary=place(uilabel(main,'Text','尚未提取','FontWeight','bold','FontSize',15,...
    'FontColor',accent,'Tag','summary'),4,[1 8]);
details=place(uilabel(main,'Text','—'),5,[1 8]);
pixel=place(uilabel(main,'Text',' ','FontColor',navy),6,[1 8]);
status=place(uilabel(root,'Text','就绪  ·  连续调参时可点击「连接相机」保持连接','Tag','status'),2,[1 2]);
ui.auto=auto; ui.black=black; ui.white=white; ui.navy=navy;
ui.circles=circles; ui.labels=labels; ui.status=status;
ui.details=details; ui.pixel=pixel;
viewer=preview_viewer(fig,ax,ui);
controls=[connectBtn shoot reset openBtn];
edits=[expField gain params];
checks=[auto circles labels repeat];
enableControls();
fig.Visible=visible;
if strlength(string(path))>0, perform(@() loadFile(path)); end

    function heading(row,label)
        place(uilabel(side,'Text',label,'FontColor',navy,'FontSize',16,'FontWeight','bold'),row,[1 2]);
    end
    function h=number(row,label,val,tag)
        place(uilabel(side,'Text',label),row,1);
        h=place(uieditfield(side,'numeric','Value',val,'Tag',tag),row,2);
    end
    function h=check(row,label,val)
        h=place(uicheckbox(side,'Text',label,'Value',val),row,[1 2]);
    end
    function h=button(parent,row,col,label,fn,primary)
        h=place(uibutton(parent,'Text',label,'ButtonPushedFcn',@(~,~)perform(fn)),row,col);
        if primary, h.BackgroundColor=accent; h.FontColor='white'; h.FontWeight='bold'; end
    end
    function enableControls()
        idle=~busy;
        set(controls,'Enable',idle);
        set(edits,'Enable',idle);
        set(checks,'Enable',idle);
        viewer.setEnabled(idle);
        extract.Enable=idle && ~isempty(raw);
        saveBtn.Enable=idle && ~isempty(info);
        prev.Enable=idle && index>1;
        next.Enable=idle && index<numel(files);
        if isempty(camera)
            connectBtn.Text='连接相机';
            connection.Text='未连接'; connection.FontColor=navy;
        else
            connectBtn.Text='断开相机';
            connection.Text='● 已连接'; connection.FontColor=accent;
        end
    end
    function perform(fn)
        if busy || closing, return; end
        busy=true; enableControls();
        runGuarded(fn,@finished,@reportFailure);
    end
    function reportFailure(err)
        msg=strrep(err.message,'请取消保持连接后试拍','请直接点击「单帧试拍」');
        status.Text=msg;
        if ~closing && strcmp(fig.Visible,'on'), uialert(fig,msg,'操作未完成'); end
    end
    function finished()
        busy=false;
        if closing, delete(fig); else, enableControls(); end
    end
    function closeWindow(~,~)
        closing=true;
        if ~busy, delete(fig); else, status.Text='正在结束当前操作…'; end
    end
    function progress(msg)
        status.Text=msg; drawnow
    end
    function c=photoConfig()
        c=cfg; c.mode='preview'; c.allow_motion=false;
        c.exposure_ms=expField.Value; c.gain_db=gain.Value;
        validateattributes(c.exposure_ms,{'double'},{'positive','finite'});
        validateattributes(c.gain_db,{'double'},{'finite'});
        c.fps=min(cfg.fps,950/c.exposure_ms);
    end
    function toggleCamera()
        if ~isempty(camera)
            progress('正在释放 XIMEA…');
            releaseCamera();
            status.Text='相机已断开  ·  可切换到正式采集';
            return
        end
        c=photoConfig();
        started=tic;
        progress('正在连接 XIMEA 并预热…');
        if closing, return; end
        camera=ximea_camera(c,true);
        try
            camera.start();
            for n=1:c.discard
                if closing, return; end
                camera.snap(c.exposure_ms,c.gain_db);
            end
        catch err
            releaseCamera(); rethrow(err)
        end
        status.Text=sprintf('%s 已连接  ·  连接与预热 %.2f s  ·  修改参数后直接试拍',camera.info.model,toc(started));
    end
    function releaseCamera(~,~)
        if isempty(camera), return; end
        device=camera;
        camera=[];
        device.close();
    end
    function takePhoto()
        c=photoConfig();
        started=tic;
        if ~isempty(camera)
            progress('正在触发单帧…');
            if closing, return; end
            try
                result=camera.snap(c.exposure_ms,c.gain_db);
            catch err
                releaseCamera(); rethrow(err)
            end
            mode=sprintf('软件触发  ·  帧号 %d',result.camera_info.frame_id);
            state='保持连接';
        else
            progress('正在连接 XIMEA 并试拍…');
            if closing, return; end
            result=run_capture(c,@progress,@() closing);
            mode=sprintf('%.3f fps',result.camera_info.fps);
            state='已释放相机';
        end
        elapsed=toc(started);
        if closing, return; end
        info=result.camera_info; stamp=datetime('now'); files={}; index=0;
        source.Tooltip='';
        source.Text=sprintf('%s    ·    曝光 %.3f ms    ·    增益 %.2f dB    ·    %s',...
            info.model,info.exposure_ms,info.gain_db,mode);
        count.Text='相机试拍';
        showFrame(result.image);
        drawnow
        status.Text=sprintf('试拍完成  ·  取图 %.3f s  ·  含显示 %.3f s  ·  %s',elapsed,toc(started),state);
    end
    function savePhoto()
        dest=fullfile(cfg.output_root,'preview',char(string(stamp,'yyyyMMdd')));
        if ~isfolder(dest), mkdir(dest); end
        name=sprintf('%s_%.3fms_%.2fdB.tif',char(string(stamp,'HHmmss_SSS')),info.exposure_ms,info.gain_db);
        [name,dest]=uiputfile({'*.tif;*.tiff','TIFF'},'保存原始图像',fullfile(dest,name));
        if isequal(name,0), return; end
        file=fullfile(dest,name);
        write_preview_tiff(file,raw);
        status.Text=['已保存  ·  ' file];
    end
    function choose()
        [name,dirName]=uigetfile({'*.tif;*.tiff','灰度 TIFF'},'打开星图',folder);
        if ~isequal(name,0), loadFile(fullfile(dirName,name)); end
    end
    function keyPress(~,event)
        if busy || isempty(files) || isa(fig.CurrentObject,'matlab.ui.control.NumericEditField'), return; end
        switch event.Key
            case 'leftarrow', perform(@() step(-1));
            case 'rightarrow', perform(@() step(1));
        end
    end
    function step(delta)
        j=index+delta;
        if j>=1 && j<=numel(files), loadFile(files{j},j); end
    end
    function loadFile(file,j)
        progress('读取 TIFF…');
        if nargin==1
            [frame,list,j]=read_preview_tiff(file);
            files=list;
        else
            frame=read_preview_tiff(file);
        end
        if closing, return; end
        index=j; info=[];
        [folder,name,ext]=fileparts(files{j});
        source.Text=[name ext]; source.Tooltip=files{j};
        count.Text=sprintf('%03d / %03d',index,numel(files));
        showFrame(frame);
        status.Text=['本地 TIFF  ·  ' folder];
        if repeat.Value, detect(); end
    end
    function showFrame(frame)
        raw=frame; snr=[];
        summary.Text='尚未提取';
        viewer.showFrame(frame);
    end
    function invalidate(src,~)
        if isequal(src,window), snr=[]; end
        viewer.setStars([]);
        summary.Text='尚未提取';
        if ~isempty(raw), status.Text='参数已修改，请重新提取'; end
    end
    function restore()
        for j=1:4, params(j).Value=defaults(j); end
        invalidate(window,[]);
    end
    function detect()
        progress('正在提取候选星点…');
        if closing, return; end
        p=struct('threshold_snr',threshold.Value,'min_area_px',area.Value,...
            'background_window_px',window.Value,'edge_margin_px',edge.Value);
        assert(p.threshold_snr>0 && isfinite(p.threshold_snr),'SNR 阈值应为正数');
        assert(p.min_area_px>=1 && mod(p.min_area_px,1)==0,'最小面积应为正整数');
        assert(p.background_window_px>=5 && mod(p.background_window_px,1)==0 && ...
            p.background_window_px<=max(50,max(size(raw))),'背景窗口应为不小于 5 且不超过图像长边（至少允许 50）的整数');
        assert(p.edge_margin_px>=0 && mod(p.edge_margin_px,1)==0 && ...
            2*p.edge_margin_px<min(size(raw)),'边缘排除应为非负整数，且小于图像短边的一半');
        timer=tic;
        [stars,snr]=extract_star_candidates(raw,p,snr);
        elapsed=toc(timer);
        peaks=stars.peak_snr;
        summary.Text=sprintf('候选星点  %d',numel(peaks));
        if ~isempty(peaks)
            summary.Text=[summary.Text sprintf('     ·     中位 SNR  %.2f     ·     最大 SNR  %.2f',median(peaks),peaks(1))];
        end
        viewer.setStars(stars);
        status.Text=sprintf('提取完成  ·  %.3f s    候选点可能包含热像素、灯光或反射',elapsed);
    end
end

function h=place(h,row,col)
h.Layout.Row=row; h.Layout.Column=col;
end

function runGuarded(action,reset,onError)
% 独立作用域，操作被中断时也恢复控件。
guard=onCleanup(reset);
try
    action();
catch err
    onError(err);
end
end
