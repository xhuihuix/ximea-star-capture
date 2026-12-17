function fig=ximea_preview_gui(path,visible)
% XIMEA_PREVIEW_GUI 单帧试拍或浏览本地灰度 TIFF。启动时不连接设备。
if nargin<1, path=''; end
if nargin<2, visible='on'; end
cfg=run_capture('defaults');
camera=[];
folder=cfg.output_root;
if ~isfolder(folder), folder=pwd; end
raw=[]; files={}; index=0; info=[]; stamp=[];
snr=[]; stars=[]; busy=false; closing=false;
drag=[]; settingView=false; fullRange=[];
defaults=[5 2 50 6];
accent=[.02 .39 .42]; navy=[.10 .19 .27];
screen=get(groot,'ScreenSize');
wh=min([1300 850],screen(3:4)-[40 100]);
fig=uifigure('Name','XIMEA  |  星图试拍与星点提取','Visible','off',...
    'Position',[max([10 45],floor((screen(3:4)-wh)/2)) wh],...
    'CloseRequestFcn',@closeWindow,'DeleteFcn',@releaseCamera,'WindowKeyPressFcn',@keyPress,...
    'WindowButtonMotionFcn',@pointerMove,'WindowButtonUpFcn',@pointerUp,...
    'WindowScrollWheelFcn',@wheel);
root=uigridlayout(fig,[2 2],'RowHeight',{'1x',28},'ColumnWidth',{260,'1x'},...
    'Padding',[12 12 12 6],'BackgroundColor',[.93 .95 .96]);
panel=uipanel(root,'BorderType','none','BackgroundColor','white','Scrollable','on');
side=uigridlayout(panel,[23 2],'ColumnWidth',{'1x','1x'},...
    'RowHeight',num2cell([30 24 30 30 30 36 6 30 25 30 30 6 30 30 30 30 30 36 26 26 26 22 22]),...
    'RowSpacing',4,'Padding',[14 10 14 8],'BackgroundColor','white','Scrollable','on');
heading(1,'01    相机试拍');
keep=place(uicheckbox(side,'Text','保持连接','Value',false,...
    'ValueChangedFcn',@(~,~)perform(@changeKeep)),2,1);
connection=place(uilabel(side,'Text','未连接','Tag','connection','HorizontalAlignment','right'),2,2);
connectBtn=button(side,3,1,'连接相机',@connectCamera,false);
disconnectBtn=button(side,3,2,'断开相机',@disconnectCamera,false);
expField=number(4,'曝光 (ms)',cfg.exposure_ms,'exposure');
gain=number(5,'增益 (dB)',cfg.gain_db,'gain');
shoot=button(side,6,1,'单帧试拍',@takePhoto,true);
saveBtn=button(side,6,2,'保存原图',@savePhoto,false);
heading(8,'02    图像显示');
auto=check(9,'自动灰度拉伸   ·   30% – 99%',true,@stretch);
black=number(10,'黑点 DN',0,'black');
white=number(11,'白点 DN',65535,'white');
black.ValueChangedFcn=@stretch; white.ValueChangedFcn=@stretch;
heading(13,'03    星点提取');
threshold=number(14,'SNR 阈值',defaults(1),'threshold');
area=number(15,'最小面积 (px)',defaults(2),'area');
window=number(16,'背景窗口 (px)',defaults(3),'window');
edge=number(17,'边缘排除 (px)',defaults(4),'edge');
params=[threshold area window edge];
for h=params, h.ValueChangedFcn=@invalidate; end
extract=button(side,18,1,'提取星点',@detect,true);
reset=button(side,18,2,'恢复默认',@restore,false);
circles=check(19,'显示候选星点',true,@overlay);
labels=check(20,'显示 SNR   ·   视野内前 50 个',true,@overlay);
repeat=check(21,'换帧自动提取',false,[]);
place(uilabel(side,'Text','点绿圈放大  ·  滚轮缩放  ·  拖动平移','FontColor',accent),22,[1 2]);
place(uilabel(side,'Text','←  →    切换同目录图像','FontColor',accent),23,[1 2]);

main=uigridlayout(root,[6 8],'RowHeight',{34,24,'1x',32,24,24},...
    'ColumnWidth',{86,64,64,'1x',64,64,82,52},'BackgroundColor','white','RowSpacing',4);
openBtn=button(main,1,1,'打开图片',@choose,false);
prev=button(main,1,2,'上一帧',@() step(-1),false);
next=button(main,1,3,'下一帧',@() step(1),false);
count=place(uilabel(main,'Text','—','HorizontalAlignment','center'),1,4);
plusBtn=button(main,1,5,'放大',@() zoomAt(viewCentre(),2),false);
minusBtn=button(main,1,6,'缩小',@() zoomAt(viewCentre(),.5),false);
fitBtn=button(main,1,7,'适应窗口',@fitView,false);
one=button(main,1,8,'1:1',@() setView(viewCentre(),1),false);
source=place(uilabel(main,'Text','单帧试拍或打开本地 TIFF','FontColor',navy,'Tag','source'),2,[1 8]);
ax=place(uiaxes(main,'Tag','viewer'),3,[1 8]);
img=image(ax,'CData',zeros(2,'uint8'),'CDataMapping','scaled','Tag','raw','Visible','off');
set(ax,'YDir','reverse','DataAspectRatio',[1 1 1],'Color',navy,...
    'XTick',[],'YTick',[],'XLim',[0 1],'YLim',[0 1],'CLim',[0 1]);
ax.Toolbar.Visible='off';
disableDefaultInteractivity(ax);
img.ButtonDownFcn=@pointerDown;
img.Interpolation='nearest';
colormap(ax,gray(256));
marks=line(ax,NaN,NaN,'LineStyle','none','Marker','o','Color',[.1 1 .42],...
    'MarkerSize',12,'LineWidth',1.2,'HitTest','off','PickableParts','none','Tag','marks');
texts=gobjects(0);
addlistener(ax,'XLim','PostSet',@overlay);
addlistener(ax,'YLim','PostSet',@overlay);
summary=place(uilabel(main,'Text','尚未提取','FontWeight','bold','FontSize',15,...
    'FontColor',accent,'Tag','summary'),4,[1 8]);
details=place(uilabel(main,'Text','—'),5,[1 8]);
pixel=place(uilabel(main,'Text',' ','FontColor',navy),6,[1 8]);
status=place(uilabel(root,'Text','就绪  ·  连续调参时可点击「连接相机」保持连接','Tag','status'),2,[1 2]);
controls=[connectBtn disconnectBtn shoot saveBtn extract reset openBtn prev next fitBtn one plusBtn minusBtn];
edits=[expField gain black white params];
checks=[keep auto circles labels repeat];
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
    function h=check(row,label,val,callback)
        h=place(uicheckbox(side,'Text',label,'Value',val,'ValueChangedFcn',callback),row,[1 2]);
    end
    function h=button(parent,row,col,label,fn,primary)
        h=place(uibutton(parent,'Text',label,'ButtonPushedFcn',@(~,~)perform(fn)),row,col);
        if primary, h.BackgroundColor=accent; h.FontColor='white'; h.FontWeight='bold'; end
    end
    function enableControls()
        set(controls,'Enable',~busy); set(edits,'Enable',~busy); set(checks,'Enable',~busy);
        if busy, return; end
        connectBtn.Enable=isempty(camera); disconnectBtn.Enable=~isempty(camera);
        if isempty(camera)
            connection.Text='未连接'; connection.FontColor=navy;
        else
            connection.Text='● 已连接'; connection.FontColor=accent;
        end
        set([black white],'Enable',~auto.Value);
        set([fitBtn one plusBtn minusBtn extract],'Enable',~isempty(raw));
        saveBtn.Enable=~isempty(info);
        prev.Enable=index>1; next.Enable=index<numel(files);
    end
    function perform(fn)
        if busy || closing, return; end
        busy=true; enableControls();
        runGuarded(fn,@finished,@reportFailure);
    end
    function reportFailure(err)
        status.Text=err.message;
        if ~closing && strcmp(fig.Visible,'on'), uialert(fig,err.message,'操作未完成'); end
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
    function changeKeep()
        if ~keep.Value
            disconnectCamera();
        else
            status.Text='下次试拍自动连接并保持，切换到正式采集前请断开相机';
        end
    end
    function connectCamera()
        if ~isempty(camera), return; end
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
        keep.Value=true;
        status.Text=sprintf('%s 已连接  ·  连接与预热 %.2f s  ·  修改参数后直接试拍',camera.info.model,toc(started));
    end
    function releaseCamera(~,~)
        if isempty(camera), return; end
        device=camera;
        camera=[];
        device.close();
    end
    function disconnectCamera()
        progress('正在释放 XIMEA…');
        releaseCamera();
        keep.Value=false;
        status.Text='相机已断开  ·  可切换到正式采集';
    end
    function takePhoto()
        c=photoConfig();
        started=tic;
        if keep.Value
            if isempty(camera), connectCamera(); end
            if closing, return; end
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
        if j>=1 && j<=numel(files), loadFile(files{j}); end
    end
    function loadFile(file)
        progress('读取 TIFF…');
        [frame,list,j]=read_preview_tiff(file);
        if closing, return; end
        files=list; index=j; info=[];
        [folder,name,ext]=fileparts(files{j});
        source.Text=[name ext]; source.Tooltip=files{j};
        count.Text=sprintf('%03d / %03d',index,numel(files));
        showFrame(frame);
        status.Text=['本地 TIFF  ·  ' folder];
        if repeat.Value, detect(); end
    end
    function showFrame(frame)
        same=isequal(size(raw),size(frame));
        raw=frame; snr=[]; drag=[]; fullRange=[]; clearResults();
        [ny,nx]=size(raw);
        set(img,'XData',[1 nx],'YData',[1 ny],'CData',raw,'Visible','on');
        details.Text=sprintf('%d × %d     ·     %s     ·     原始 DN  %d – %d',nx,ny,class(raw),min(raw(:)),max(raw(:)));
        pixel.Text=' ';
        if same, stretch(); else, fitView(); end
    end
    function stretch(~,~)
        set([black white],'Enable',~auto.Value && ~busy);
        if isempty(raw), return; end
        if auto.Value
            if isempty(fullRange), fullRange=displayRange(raw); end
            limits=fullRange;
            % 局部图可能完全落在全图黑点以下。仅调整显示，不改变检测数据。
            if viewScale()<=1
                xx=max(1,ceil(ax.XLim(1))):min(size(raw,2),floor(ax.XLim(2)));
                yy=max(1,ceil(ax.YLim(1))):min(size(raw,1),floor(ax.YLim(2)));
                if ~isempty(xx) && ~isempty(yy) && numel(xx)*numel(yy)<numel(raw)
                    limits=displayRange(raw(yy,xx));
                end
            end
            black.Value=limits(1); white.Value=max(limits(1)+1,limits(2));
        end
        if ~isfinite(black.Value) || ~isfinite(white.Value) || black.Value>=white.Value
            black.Value=ax.CLim(1); white.Value=ax.CLim(2);
            status.Text='黑点须小于白点，已恢复上次显示范围';
        end
        ax.CLim=[black.Value white.Value];
    end
    function fitView()
        ax.XLim=[.5 size(raw,2)+.5]; ax.YLim=[.5 size(raw,1)+.5];
        stretch();
    end
    function c=viewCentre()
        c=[mean(ax.XLim) mean(ax.YLim)];
    end
    function scale=viewScale()
        % 每个屏幕逻辑像素对应的原图像素数，包含等比例显示的留白。
        scale=max([diff(ax.XLim) diff(ax.YLim)]./max(1,ax.InnerPosition(3:4)));
    end
    function setView(c,scale)
        dims=[size(raw,2) size(raw,1)];
        span=max(1,ax.InnerPosition(3:4))*scale;
        c=min(max(c,.5+span/2),dims+.5-span/2);
        c(span>=dims)=(dims(span>=dims)+1)/2;
        settingView=true;
        ax.XLim=c(1)+[-.5 .5]*span(1);
        ax.YLim=c(2)+[-.5 .5]*span(2);
        settingView=false;
        overlay();
        if isempty(drag) && auto.Value, stretch(); end
    end
    function zoomAt(anchor,factor)
        old=viewScale();
        scale=max(1/64,old/factor);
        fit=max([size(raw,2) size(raw,1)]./max(1,ax.InnerPosition(3:4)));
        if factor<1 && scale>=fit
            fitView();
        else
            setView(anchor+(viewCentre()-anchor)*(scale/old),scale);
        end
    end
    function wheel(~,evt)
        if busy || isempty(raw) || ~isempty(drag), return; end
        pt=ax.CurrentPoint(1,1:2);
        if all(pt>=.5) && all(pt<=[size(raw,2) size(raw,1)]+.5) && ...
                pt(1)>=ax.XLim(1) && pt(1)<=ax.XLim(2) && pt(2)>=ax.YLim(1) && pt(2)<=ax.YLim(2)
            zoomAt(pt,1.4^(-evt.VerticalScrollCount));
        end
    end
    function pointerDown(~,evt)
        if busy || isempty(raw), return; end
        pt=evt.IntersectionPoint(1:2);
        if strcmp(fig.SelectionType,'open')
            setView(pt,max(1/64,viewScale()/2));
        elseif strcmp(fig.SelectionType,'normal')
            drag=struct('origin',fig.CurrentPoint,'centre',viewCentre(),...
                'scale',viewScale(),'point',pt,'moved',false);
        end
    end
    function pointerUp(~,~)
        gesture=drag; drag=[];
        if isempty(gesture) || busy, return; end
        if gesture.moved
            if auto.Value, stretch(); end
            return
        end
        if isempty(stars) || ~circles.Value, return; end
        [distance,j]=min(hypot(stars.pos_x_px-gesture.point(1),stars.pos_y_px-gesture.point(2)));
        if ~isempty(j) && distance<=max(14,marks.MarkerSize*.8)*gesture.scale
            centre=[stars.pos_x_px(j) stars.pos_y_px(j)];
            setView(centre,min(gesture.scale,1/12));
            status.Text=sprintf('候选 #%d    X %.2f    Y %.2f    SNR %.2f    面积 %d px    ·    适应窗口返回全图',...
                j,centre,stars.peak_snr(j),stars.area_px(j));
        end
    end
    function pointerMove(~,~)
        if busy || isempty(raw), return; end
        if ~isempty(drag)
            delta=fig.CurrentPoint-drag.origin;
            if drag.moved || norm(delta)>=3
                drag.moved=true;
                setView(drag.centre+[-1 1].*delta*drag.scale,drag.scale);
            end
        end
        pt=round(ax.CurrentPoint(1,1:2));
        if all(pt>=1) && pt(1)<=size(raw,2) && pt(2)<=size(raw,1)
            pixel.Text=sprintf('X  %d      Y  %d      DN  %d',pt(1),pt(2),raw(pt(2),pt(1)));
        else
            pixel.Text=' ';
        end
    end
    function clearResults()
        stars=[]; summary.Text='尚未提取';
        set(marks,'XData',NaN,'YData',NaN);
        delete(texts); texts=gobjects(0);
    end
    function invalidate(src,~)
        if isequal(src,window), snr=[]; end
        clearResults();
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
        set(marks,'XData',stars.pos_x_px,'YData',stars.pos_y_px);
        overlay();
        status.Text=sprintf('提取完成  ·  %.3f s    候选点可能包含热像素、灯光或反射',elapsed);
    end
    function overlay(~,~)
        if closing || settingView || isempty(stars), return; end
        marks.Visible=circles.Value;
        x=stars.pos_x_px; y=stars.pos_y_px;
        xl=ax.XLim; yl=ax.YLim;
        ids=find(x>=xl(1) & x<=xl(2) & y>=yl(1) & y<=yl(2),50);
        if ~labels.Value, ids=[]; end
        if ~isempty(texts), set(texts,'Visible','off'); end
        scale=viewScale();
        marks.MarkerSize=max(12,min(120,4/scale));
        offset=(marks.MarkerSize*.7+3)*scale;
        for j=1:numel(ids)
            if j>numel(texts)
                texts(j)=text(ax,0,0,'','Color',[.4 1 .6],'BackgroundColor',[.05 .13 .12],...
                    'Margin',1,'Clipping','on','HitTest','off','PickableParts','none','Tag','snrLabel');
            end
            i=ids(j);
            set(texts(j),'Position',[x(i)+offset y(i)-offset 0],...
                'String',sprintf('SNR %.1f',stars.peak_snr(i)),'Visible','on');
        end
    end
end

function h=place(h,row,col)
h.Layout.Row=row; h.Layout.Column=col;
end

function limits=displayRange(a)
% 直接按 DN 直方图取百分位，避免全图排序。
counts=cumsum(imhist(a,double(intmax(class(a)))+1));
limits=[find(counts>=.30*numel(a),1) find(counts>=.99*numel(a),1)]-1;
if limits(2)<=limits(1), limits=double([min(a(:)) max(a(:))]); end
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
