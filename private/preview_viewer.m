function viewer=preview_viewer(fig,ax,ui)
% 仅管理图像、视野和标记，复用当前帧的原始数据。
active=false; raw=[]; stars=[]; drag=[]; settingView=false; fullCounts=[];
auto=ui.auto; black=ui.black; white=ui.white;
circles=ui.circles; labels=ui.labels; status=ui.status; pixel=ui.pixel;
fig.WindowButtonMotionFcn=@pointerMove;
fig.WindowButtonUpFcn=@pointerUp;
fig.WindowScrollWheelFcn=@wheel;
pct=[ui.low.Value ui.high.Value];
ui.low.ValueChangedFcn=@changePercentiles;
ui.high.ValueChangedFcn=@changePercentiles;
auto.ValueChangedFcn=@changeMode;
black.ValueChangedFcn=@stretch;
white.ValueChangedFcn=@stretch;
circles.ValueChangedFcn=@overlay;
labels.ValueChangedFcn=@overlay;
ui.plus.ButtonPushedFcn=@(~,~)zoomAt(viewCentre(),2);
ui.minus.ButtonPushedFcn=@(~,~)zoomAt(viewCentre(),.5);
ui.fit.ButtonPushedFcn=@(~,~)fitView();
ui.one.ButtonPushedFcn=@(~,~)setView(viewCentre(),1);
img=image(ax,'CData',zeros(2,'uint8'),'CDataMapping','scaled','Tag','raw','Visible','off');
set(ax,'YDir','reverse','DataAspectRatio',[1 1 1],'Color',ui.navy,...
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
viewer=struct('showFrame',@showFrame,'setStars',@setStars,'setEnabled',@setEnabled);

    function setEnabled(idle)
        active=idle && ~isempty(raw);
        set([ui.fit ui.one ui.plus ui.minus],'Enable',active);
        enableRange(idle);
    end
    function enableRange(idle)
        set([ui.low ui.high],'Enable',idle && auto.Value);
        set([black white],'Enable',idle && ~auto.Value);
    end
    function changeMode(~,~)
        enableRange(true);
        stretch();
    end
    function changePercentiles(~,~)
        if ui.low.Value>=ui.high.Value
            ui.low.Value=pct(1); ui.high.Value=pct(2);
            status.Text='黑点百分位须小于白点百分位，已恢复上次设置';
            return
        end
        pct=[ui.low.Value ui.high.Value];
        stretch();
        status.Text=sprintf('自动灰度拉伸  ·  %g%% – %g%%',pct);

    end

    function setStars(value)
        stars=value;
        if isempty(stars)
            set(marks,'XData',NaN,'YData',NaN);
            if ~isempty(texts), set(texts,'Visible','off'); end
        else
            set(marks,'XData',stars.pos_x_px,'YData',stars.pos_y_px);
            overlay();
        end
    end

    function showFrame(frame)
        same=isequal(size(raw),size(frame));
        raw=frame; drag=[]; fullCounts=[]; setStars([]);
        [ny,nx]=size(raw);
        set(img,'XData',[1 nx],'YData',[1 ny],'CData',raw,'Visible','on');
        ui.details.Text=sprintf('%d × %d     ·     %s     ·     原始 DN  %d – %d',nx,ny,class(raw),min(raw(:)),max(raw(:)));
        pixel.Text=' ';
        if same, stretch(); else, fitView(); end
    end
    function stretch(~,~)
        if isempty(raw), return; end
        if auto.Value
            counts=[];
            % 局部图可能完全落在全图黑点以下。仅调整显示，不改变检测数据。
            if viewScale()<=1
                xx=max(1,ceil(ax.XLim(1))):min(size(raw,2),floor(ax.XLim(2)));
                yy=max(1,ceil(ax.YLim(1))):min(size(raw,1),floor(ax.YLim(2)));
                if ~isempty(xx) && ~isempty(yy) && numel(xx)*numel(yy)<numel(raw)
                    counts=dnCounts(raw(yy,xx));
                end
            end
            if isempty(counts)
                if isempty(fullCounts), fullCounts=dnCounts(raw); end
                counts=fullCounts;
            end
            limits=displayRange(counts,pct);
            black.Value=limits(1); white.Value=max(limits(1)+1,limits(2));
        end
        if ~isfinite(black.Value) || ~isfinite(white.Value) || black.Value>=white.Value
            black.Value=ax.CLim(1); white.Value=ax.CLim(2);
            status.Text='黑点须小于白点，已恢复上次显示范围';
        end
        ax.CLim=[black.Value white.Value];
    end
    function fitView()
        updateLimits([.5 size(raw,2)+.5],[.5 size(raw,1)+.5]);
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
        updateLimits(c(1)+[-.5 .5]*span(1),c(2)+[-.5 .5]*span(2));
        if isempty(drag) && auto.Value, stretch(); end
    end
    function updateLimits(xl,yl)
        settingView=true;
        ax.XLim=xl; ax.YLim=yl;
        settingView=false;
        if isempty(drag), overlay(); end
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
        if ~active || ~isempty(drag), return; end
        pt=ax.CurrentPoint(1,1:2);
        if all(pt>=.5) && all(pt<=[size(raw,2) size(raw,1)]+.5) && ...
                pt(1)>=ax.XLim(1) && pt(1)<=ax.XLim(2) && pt(2)>=ax.YLim(1) && pt(2)<=ax.YLim(2)
            zoomAt(pt,1.4^(-evt.VerticalScrollCount));
        end
    end
    function pointerDown(~,evt)
        if ~active, return; end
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
        if isempty(gesture) || ~active, return; end
        if gesture.moved
            overlay();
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
        if ~active, return; end
        if ~isempty(drag)
            delta=fig.CurrentPoint-drag.origin;
            if drag.moved || norm(delta)>=3
                if ~drag.moved && ~isempty(texts), set(texts,'Visible','off'); end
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
    function overlay(~,~)
        if settingView || isempty(stars), return; end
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

function counts=dnCounts(a)
counts=cumsum(imhist(a,double(intmax(class(a)))+1));
end

function limits=displayRange(counts,pct)
% 第 0 百分位对应最低实际 DN；两端重合时回退到实际范围。
rank=max(1,pct/100*counts(end));
limits=[find(counts>=rank(1),1) find(counts>=rank(2),1)]-1;
if limits(1)==limits(2)
    limits=[find(counts>0,1) find(counts==counts(end),1)]-1;
end
end
