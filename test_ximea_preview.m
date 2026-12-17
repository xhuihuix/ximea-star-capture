function test_ximea_preview()
% 全离线。仅使用临时合成图和 GUI 本地文件回调。
folder=tempname; mkdir(folder);
cleanup=onCleanup(@() rmdir(folder,'s'));
p=struct('threshold_snr',5,'min_area_px',2,'background_window_px',50,'edge_margin_px',6);
[x,y]=meshgrid(1:256,1:192);
noise=RandStream('mt19937ar','Seed',17);
raw=uint16(100+randn(noise,size(x))*3+600*exp(-((x-85).^2+(y-70).^2)/5));
raw(122,180)=4095;
[d,map]=extract_star_candidates(raw,p);
assert(isscalar(d.peak_snr) && hypot(d.pos_x_px-85,d.pos_y_px-70)<.2);
assert(isequal(d,extract_star_candidates(raw,p,map)));
p.min_area_px=1; allPts=extract_star_candidates(raw,p,map);
assert(any(allPts.area_px==1 & allPts.pos_x_px==180));
empty=extract_star_candidates(zeros(size(raw),'uint8'),p);
assert(isempty(empty.peak_snr));
f1=fullfile(folder,'star1.tif'); f2=fullfile(folder,'star2.TIFF'); f10=fullfile(folder,'star10.tif');
write_preview_tiff(f1,raw);
imwrite(uint8(raw),f2,'tif');
imwrite(zeros(size(raw),'uint8'),f10);
[a,list,index]=read_preview_tiff(f1);
assert(isequal(raw,a) && strcmp(imfinfo(f1).Compression,'Uncompressed'));
assert(index==1 && isequal(list(:),{f1;f2;f10}));
rgb=fullfile(folder,'star11.tif');
imwrite(zeros(16,16,3,'uint8'),rgb);
multi=fullfile(folder,'star12.tif');
imwrite(raw,multi); imwrite(raw,multi,'WriteMode','append');
bad=fullfile(folder,'star13.tif'); writelines("not TIFF",bad);
for file={rgb,multi,bad}
    rejected=false;
    try
        read_preview_tiff(file{1});
    catch
        rejected=true;
    end
    assert(rejected);
end
fig=ximea_preview_gui(f1,'off');
guard=onCleanup(@() delete(fig));
obj=@(id) findall(fig,'Tag',id);
ui=@(label) findall(fig,'Text',label);
assert(isempty(ui('保持连接')) && isempty(ui('断开相机')));
assert(isscalar(ui('连接相机')) && strcmp(ui('连接相机').Enable,'on'));
assert(strcmp(obj('connection').Text,'未连接'));
% 无效曝光在访问硬件前失败，应保持未连接并恢复按钮。
exposure=obj('exposure');
exposure.Value=0; press(ui('连接相机'));
assert(strcmp(ui('连接相机').Enable,'on') && strcmp(obj('connection').Text,'未连接'));
exposure.Value=1;
ax=obj('viewer'); img=obj('raw'); marks=obj('marks');
assert(isequal(img.CData,raw) && strcmp(ui('保存原图').Enable,'off'));
press(ui('提取星点'));
assert(isequal(marks.XData,d.pos_x_px) && isscalar(obj('snrLabel')));
label=obj('snrLabel');
connect=ui('连接相机'); connect.Enable='off'; % 视野操作不应重置无关控件
press(ui('放大')); assert(abs(diff(ax.XLim)-128)<1e-6 || abs(diff(ax.YLim)-96)<1e-6);
press(ui('缩小')); assert(abs(diff(ax.XLim)-256)<1e-6);
press(ui('1:1')); assert(abs(diff(ax.XLim)-ax.InnerPosition(3))<1e-6);
press(ui('适应窗口'));
img.ButtonDownFcn(img,struct('IntersectionPoint',[85 70 0]));
fig.WindowButtonUpFcn(fig,[]);
assert(abs(mean(ax.XLim)-d.pos_x_px)<.01 && abs(mean(ax.YLim)-d.pos_y_px)<.01);
assert(diff(ax.XLim)<=ax.InnerPosition(3)/12+.01 && contains(obj('status').Text,'#1'));
assert(isequal(img.CData,raw) && isequal(marks.XData,d.pos_x_px));
press(ui('适应窗口'));
assert(strcmp(connect.Enable,'off')); connect.Enable='on';
ax.XLim=[110 150]; assert(strcmp(obj('snrLabel').Visible,'off'));
ax.XLim=[20 125]; ax.YLim=[35 95];
assert(strcmp(obj('snrLabel').Visible,'on'));
press(ui('适应窗口'));
lo=obj('lowPct'); hi=obj('highPct'); auto=ui('自动灰度拉伸');
assert(lo.Value==30 && hi.Value==99 && strcmp(obj('black').Enable,'off'));
sorted=sort(double(raw(:)));
assert(isequal(ax.CLim,sorted(ceil([.30 .99]*numel(raw)))'));
change(lo,0); change(hi,100);
assert(isequal(ax.CLim,[sorted(1) sorted(end)]));
change(lo,5.5); change(hi,99.9);
expected=sorted(ceil([.055 .999]*numel(raw)))';
assert(isequal(ax.CLim,expected));
change(lo,99.9); change(hi,1);
assert(lo.Value==5.5 && hi.Value==99.9 && isequal(ax.CLim,expected));
change(auto,false);
assert(strcmp(lo.Enable,'off') && strcmp(obj('black').Enable,'on'));
change(auto,true);
assert(strcmp(hi.Enable,'on') && isequal(ax.CLim,expected));
ax.XLim=[20 125]; ax.YLim=[35 95];
change(auto,false);
change(obj('white'),800);
assert(ax.CLim(2)==800 && isequal(img.CData,raw) && isequal(marks.XData,d.pos_x_px));
change(obj('threshold'),6);
assert(isnan(marks.XData));
assert(isvalid(label) && strcmp(label.Visible,'off'));
% 打开后新增文件，下一帧仍沿用首次打开时的排序。
imwrite(uint8(raw),fullfile(folder,'star3.tif'));
uiRepeat=ui('换帧自动提取'); uiRepeat.Value=true;
press(ui('下一帧'));
assert(isequal(img.CData,uint8(raw)) && isequal(ax.XLim,[20 125]) && isequal(ax.YLim,[35 95]));
assert(obj('threshold').Value==6 && ~isempty(marks.XData));
fig.WindowKeyPressFcn(fig,struct('Key','rightarrow'));
assert(isequal(img.CData,zeros(size(raw),'uint8')) && isempty(marks.XData));
assert(contains(obj('summary').Text,'0') && isvalid(label) && strcmp(label.Visible,'off'));
press(ui('下一帧')); % RGB 读取失败应保留上一个有效帧
assert(strcmp(obj('source').Text,'star10.tif') && strcmp(ui('上一帧').Enable,'on'));
press(ui('上一帧')); assert(isequal(img.CData,uint8(raw)));
change(obj('window'),4); press(ui('提取星点'));
assert(isnan(marks.XData) && strcmp(ui('提取星点').Enable,'on'));
press(ui('恢复默认')); assert(obj('window').Value==50 && obj('threshold').Value==5);
press(ui('适应窗口')); assert(isequal(ax.XLim,[.5 256.5]));
% 模拟高密度点场，标签上限不能影响总数或标记数。
many=zeros(192,256,'uint16');
many(12:18:180,15:20:240)=200;
many(13:18:181,15:20:240)=200;
write_preview_tiff(f1,many);
press(ui('上一帧'));
assert(numel(marks.XData)>50 && numel(obj('snrLabel'))==50);
assert(isvalid(label) && strcmp(label.Visible,'on'));
disp('PASS: preview TIFF, synthetic stars, cache, controls, navigation and errors');
end

function press(h)
h.ButtonPushedFcn(h,[]);
end

function change(h,v)
h.Value=v; h.ValueChangedFcn(h,[]);
end
