function a=analyze_dynamic(folder,reviewIncomplete)
if nargin<2, reviewIncomplete=false; end
% 单轴点动分析。只读采集文件，输出角速度曲线、逐样本数据与统计。
s=jsondecode(fileread(fullfile(folder,'session.json')));
f=readtable(fullfile(folder,'frames.csv'));
n=readtable(fullfile(folder,'nav500.csv'));
target=s.config.rate_deg_s;
assert(target>0 && height(f)>1);
partial=~strcmp(s.status,'complete') || ~s.mount.stop_confirmed;
if partial
    assert(isequal(reviewIncomplete,true) && height(f)==s.config.num_frames && ...
        s.imu.covers_frames && ~s.quality_warning && isfinite(s.mount.stop_request_s), ...
        '未完成会话仅可在核对原始数据后显式复核');
    warning('仅离线复核，原会话未通过停转确认');
end
t=n.time_s-s.mount.start_s;
ft=f.frame_time_s-s.mount.start_s;
stop=s.mount.stop_request_s-s.mount.start_s;
pre=t<-.10; post=t>stop+.45; use=t>=ft(1) & t<=ft(end);
assert(nnz(pre)>=50 && nnz(post)>=40 && nnz(use)>20 && all(diff(t)>0));
g=rad2deg(n{:,{'gyro_x_rad_s','gyro_y_rad_s','gyro_z_rad_s'}});
bias=mean(g(pre,:),1);
v=g-bias;
axisDir=mean(v(use,:),1);
assert(norm(axisDir)>target/5,'未检测到足够的单轴转动');
axisDir=axisDir/norm(axisDir);
w=v*axisDir.';
smooth=movmean(w,21);
y=w(use); ty=t(use);
q=sort(y);
assert(all(abs(diff(ty)-.005)<1e-6),'频谱分析要求连续的 200 Hz 采样');
L=numel(y);
win=.5-.5*cos(2*pi*(0:L-1)'/(L-1));
amp=2*abs(fft((y-mean(y)).*win))/sum(win);
freq=(0:floor(L/2))'*200/L;
amp=amp(1:numel(freq));
[peak,j]=max(amp(2:end));
writetable(table(freq,amp,'VariableNames',{'frequency_hz','amplitude_deg_s'}),fullfile(folder,'spectrum.csv'));
% 分帧区间积分包含插值边界，避免直接累加造成采样点重复。
ti=unique([ty;ft]); integral=cumtrapz(ti,interp1(t,w,ti));
angles=diff(interp1(ti,integral,ft));
rates=angles./diff(ft);
a=struct('target',target,'samples',numel(y),'states',unique(n.state)', ...
    'session_status',s.status,'stop_confirmed',s.mount.stop_confirmed, ...
    'peak_hz',freq(j+1),'peak_amp_deg_s',peak,'resolution_hz',200/L, ...
    'baseline_xyz_deg_s',bias,'axis_xyz',axisDir,'pre_std',std(w(pre)), ...
    'post_mean',mean(w(post)),'post_std',std(w(post)), ...
    'mean',mean(y),'std',std(y),'cv_percent',100*std(y)/mean(y), ...
    'error_percent',100*(mean(y)/target-1),'min',min(y),'max',max(y), ...
    'p05_p95',q(ceil([.05 .95]*numel(q)))','interval_mean',mean(rates), ...
    'interval_std',std(rates),'interval_range',[min(rates) max(rates)], ...
    'sweep_deg',sum(angles),'total_deg',trapz(t,w),'stop_s',stop, ...
    'frame_window_s',[ft(1) ft(end)],'frame_span_s',ft(end)-ft(1), ...
    'first_last_second',[mean(y(ty<ty(1)+1)) mean(y(ty>ty(end)-1))]);
disp(a);
writetable(table(t,w,smooth,use,'VariableNames',{'relative_s','projected_deg_s','mean21_deg_s','frame_window'}),fullfile(folder,'angular_rate.csv'));
writetable(table(ft(1:end-1),ft(2:end),angles,rates,'VariableNames',{'start_s','end_s','angle_deg','mean_deg_s'}),fullfile(folder,'frame_intervals.csv'));
writelines(string(jsonencode(a,'PrettyPrint',true)),fullfile(folder,'rate_stats.json'));
fig=figure('Visible','off','Color','w','Position',[50 50 1160 740]);
guard=onCleanup(@() close(fig));
tl=tiledlayout(fig,2,1,'TileSpacing','loose','Padding','loose');
tag='';
if partial, tag='   ·   停转确认超时，离线复核'; end
title(tl,sprintf('AM5   |   %.2f°/s   ·   %d 帧   ·   NAV500  200 Hz%s',target,height(f),tag),'FontSize',17);
for k=1:2
    ax=nexttile(tl);hold(ax,'on');grid(ax,'on');
    set(ax,'FontName','Microsoft YaHei','FontSize',11,'GridAlpha',.13);
    if k==1
        ix=true(size(t));xlim([t(1) t(end)]);
        title('完整运动过程   /   阴影为首帧至末帧');
        xregion(ft(1),ft(end),'FaceColor',[.78 .93 .9],'FaceAlpha',.45);
    else
        ix=use;xlim([ft(1) ft(end)]);smooth(ix)=movmean(y,21);
        title(sprintf('图像段   /   均值 %.5f °/s     标准差 %.5f °/s     相对偏差 %+.2f%%',a.mean,a.std,a.error_percent));
    end
    h1=plot(t(ix),w(ix),'Color',[.53 .68 .82]);
    h2=plot(t(ix),smooth(ix),'Color',[0 .36 .38],'LineWidth',1.8);
    h3=yline(target,'--','Color',[.8 .29 .1],'LineWidth',1.4);
    if k==1
        ylim([min(-.05,min(w)) max(target*1.32,max(w)*1.1)]);
        xline(0,':','启动请求');xline(stop,':','停止请求');
        legend([h1 h2 h3],{'偏置校正后投影','21 点滑动平均','目标角速度'},'Location','north','Orientation','horizontal','Box','off');
    else
        plot((ft(1:end-1)+ft(2:end))/2,rates,'o','MarkerSize',6,'MarkerFaceColor',[.13 .19 .38],'MarkerEdgeColor','w');
        xlabel('相对启动请求时间 (s)    ·    深色圆点为各相邻帧间的平均角速度');
    end
    ylabel('角速度 (°/s)');
end
set(findall(fig,'-property','FontName'),'FontName','Microsoft YaHei');
exportgraphics(tl,fullfile(folder,'angular_rate.png'),'Resolution',150);
end
