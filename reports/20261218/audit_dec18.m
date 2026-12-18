out='reports/20261218'; ds=dir('data/20261218/*rate*'); A=[]; B=[];
fig=figure('Visible','off','Position',[50 50 1100 650],'Color','w'); tiledlayout(2,1); ax=nexttile;hold on; bx=nexttile;hold on;
for k=1:numel(ds)
p=fullfile(ds(k).folder,ds(k).name); s=jsondecode(fileread(fullfile(p,'session.json'))); r=s.config.rate_deg_s;
f=readtable(fullfile(p,'frames.csv')); n=readtable(fullfile(p,'nav500.csv')); t=n.time_s; ft=f.frame_time_s;
h=fopen(fullfile(p,'nav500_raw.bin')); [a,tail,bad,skip]=nav_decode(fread(h,inf,'*uint8'));fclose(h);
assert(bad==0 && isequal(size(a),[height(n),8]) && max(abs(a-n{:,4:11}),[],'all')<1e-10 && all(diff(a(:,1))==1) && max(abs(diff(t)-.005))<1e-8);
assert(height(f)==10 && all(diff(f.camera_frame_id)==1) && t(1)<ft(1)-.03 && t(end)>ft(end) && ~s.quality_warning);
g=rad2deg(a(:,3:5)); start=s.mount.start_s; if ~r,start=t(1)+1;end
v=g-mean(g(t<start-.1,:),1); ix=t>=ft(1)&t<=ft(end); u=mean(v(ix,:),1); if ~r,u=[0 0 1];end
w=v*u'/norm(u); q=unique([t;ft]); z=cumtrapz(q,interp1(t,w,q)); ang=diff(interp1(q,z,ft)); speeds=ang./diff(ft);
delay=nan; extra=nan; margin=nan; duration=nan; last=nan;
if r
d=t-s.mount.stop_request_s; margin=1000*(s.mount.stop_request_s-f.host_receive_s(end)); duration=d(end);
sm=movmean(w,11); j=find(d>0 & abs(sm)>.025,1,'last')+1;delay=d(j);extra=trapz([0;d(d>=0 & d<=delay)],[interp1(d,w,0);w(d>=0 & d<=delay)]);last=mean(w(end-99:end));
plot(ax,t-ft(1),sm,'DisplayName',sprintf('%.1f deg/s',r));plot(bx,d,sm,'LineWidth',1.5);
end
A(end+1,:)=[r height(n) min(diff(ft)) max(diff(ft)) mean(w(ix)) std(w(ix)) min(speeds) max(speeds) sum(ang) margin delay extra duration last norm(mean(v(end-99,:),1))];
disp(A(end,:));
for i=1:10
I=imread(fullfile(p,f.file_name{i}));assert(isa(I,'uint16') && isequal(size(I),[4512 4512]) && max(I(:))>min(I(:)));
cc=bwconncomp(I>=45,8); areas=cellfun(@numel,cc.PixelIdxList); B(end+1,:)=[r i nnz(areas>=6) max(areas) mean(I(:)) std(double(I(1:10:end,1:10:end)),0,'all') double(min(I(:))) double(max(I(:))) nnz(I==65535) sum(double(I(:)))];
end
end
assert(numel(unique(B(:,end)))==70);
writetable(array2table(A,'VariableNames',{'rate','samples','min_dt','max_dt','mean_rate','sd','min_interval_rate','max_interval_rate','sweep','receive_to_stop_ms','settle_s','extra_deg','tail_s','final_axis','final_vector_norm'}),fullfile(out,'audit.csv'));
writetable(array2table(B,'VariableNames',{'rate','frame','regions45','largest_area','mean_dn','sample_sd','min_dn','max_dn','fullscale','sum_dn'}),fullfile(out,'images.csv'));
xline(ax,0,'--','HandleVisibility','off');xline(ax,9.002,'--','HandleVisibility','off');grid(ax,'on');legend(ax,'Location','eastoutside');xlabel(ax,'Time from first frame (s)');ylabel(ax,'Angular rate (deg/s)');title(ax,'NAV500 | dashed lines mark the first and last frames');
xlim(bx,[-.2 1.3]);xline(bx,0,'--');grid(bx,'on');xlabel(bx,'Time from stop request (s)');ylabel(bx,'Angular rate (deg/s)');title(bx,'Braking | 11-sample moving average');exportgraphics(fig,fullfile(out,'motion.png'));
