function compare_dynamic(folders,out,reviewIncomplete)
if nargin<3, reviewIncomplete=false; end
% 仅离线读取三组动态采集，按 0.5、1、3 °/s 的顺序传入目录。
if ~isfolder(out), mkdir(out); end
rates=[.5 1 3];
colors=[.01 .43 .45; .16 .34 .72; .8 .30 .08];
for k=1:3
    p=folders{k};
    s=jsondecode(fileread(fullfile(p,'session.json')));
    assert(s.config.rate_deg_s==rates(k) && ~s.quality_warning && s.frame_count==30);
    a=analyze_dynamic(p,reviewIncomplete);
    d=readtable(fullfile(p,'angular_rate.csv'));
    r=readtable(fullfile(p,'frame_intervals.csv'));
    w=d.projected_deg_s; t=d.relative_s; ix=logical(d.frame_window);
    y=w(ix); n=numel(y); win=.5-.5*cos(2*pi*(0:n-1)'/(n-1));
    f=(0:floor(n/2))'*200/n;
    z=fft((y-mean(y)).*win); z=z(1:numel(f));
    amp=2*abs(z)/sum(win);
    psd=2*abs(z).^2/(200*sum(win.^2));
    amp(1)=amp(1)/2; psd(1)=psd(1)/2;
    if mod(n,2)==0, amp(end)=amp(end)/2; psd(end)=psd(end)/2; end
    band=abs(f-83.2)<=1;
    [bp,j]=max(amp(band)); fb=f(band);
    brms=sqrt(sum(psd(band))*200/n);
    local=find(amp(2:end-1)>amp(1:end-2) & amp(2:end-1)>=amp(3:end))+1;
    [~,order]=sort(amp(local),'descend'); peaks=local(order(1:6));
    fprintf('Rate %.1f top peaks [Hz, deg/s]\n',rates(k));disp([f(peaks) amp(peaks)]);
    frames=(r.start_s+r.end_s)/2;
    D(k)=struct('t',t,'w',w,'ix',ix,'frames',frames,'rates',r.mean_deg_s,...
        'a',a,'f',f,'amp',amp,'bandPeak',fb(j),'bp',bp);
    rows(k,:)=[rates(k) a.mean a.error_percent a.std a.cv_percent a.interval_mean ...
        a.interval_std 100*a.interval_std/a.interval_mean a.peak_hz a.peak_amp_deg_s ...
        fb(j) bp brms a.pre_std a.post_std a.sweep_deg a.total_deg n s.imu.sample_count];
end
T=array2table(rows,'VariableNames',{'target','mean','error_pct','sd','cv_pct','interval_mean',...
    'interval_sd','interval_cv_pct','peak_hz','peak_amp','band_peak_hz','band_peak_amp',...
    'band_rms','pre_sd','post_sd','sweep_deg','total_deg','samples','all_samples'});
writetable(T,fullfile(out,'comparison.csv'));
disp(T);
plotComparison(D,colors,rates,out);
braking(D,colors,rates,out);
end

function braking(D,C,rates,out)
fig=figure('Visible','off','Color','w','Position',[20 20 1180 465]);
guard=onCleanup(@() close(fig));
tl=tiledlayout(fig,1,2,'Padding','loose','TileSpacing','loose');
title(tl,'制动过程与两个频带的波动强度','FontSize',17);
ax=nexttile(tl);hold(ax,'on');grid(ax,'on');
for k=1:3
    d=D(k); t=d.t-d.a.stop_s; w=d.w;
    y=movmean(w,11);
    j=find(t>=0 & abs(y)>.025,1,'last')+1;
    assert(~isempty(j) && j<numel(t) && t(end)-t(j)>.15);
    z=unique([0;t(t>0)]); tail=trapz(z,interp1(t,w,z));
    v=w(d.ix); n=numel(v); h=.5-.5*cos(2*pi*(0:n-1)'/(n-1));
    ps=2*abs(fft((v-mean(v)).*h)).^2/(n*sum(h.^2));
    bands(k,:)=[sqrt(sum(ps(abs(d.f-74.8)<=1))) sqrt(sum(ps(abs(d.f-83.2)<=1)))];
    values(k,:)=[rates(k) t(j) tail std(w(t>t(end)-.25)) bands(k,:)];
    plot(t,y,'LineWidth',2,'Color',C(k,:),'DisplayName',sprintf('%g°/s     %.3f s',rates(k),t(j)));
    plot(t(j),y(j),'o','MarkerFaceColor',C(k,:),'MarkerEdgeColor','w','HandleVisibility','off');
end
xline(0,'--','停止请求','HandleVisibility','off');xlim([-.15 1]);ylim([-.15 3.25]);
legend('Location','northeast','Box','off');xlabel('相对停止请求时间 (s)');ylabel('角速度 (°/s)');
title('11 点滑动平均   ·   圆点为进入 ±0.025°/s 并保持');
nexttile(tl);b=bar(bands);b(1).FaceColor=[.21 .33 .52];b(2).FaceColor=[.07 .63 .54];
xticklabels({'0.5','1','3'});xlabel('目标角速度 (°/s)');ylabel('频带 RMS (°/s)');grid on
title('图像段频带均方根');legend({'74.8 ± 1 Hz','83.2 ± 1 Hz'},'Location','northwest','Box','off');
set(findall(fig,'-property','FontName'),'FontName','Microsoft YaHei');
exportgraphics(tl,fullfile(out,'braking.png'),'Resolution',145);
writetable(array2table(values,'VariableNames',{'target','settled_s','residual_deg','last250ms_sd','rms74_8','rms83_2'}),fullfile(out,'braking.csv'));
end

function plotComparison(D,C,rates,out)
for kind=1:2
    fig=figure('Visible','off','Color','w','Position',[20 20 1320 840]);
    guard=onCleanup(@() close(fig));
    tl=tiledlayout(fig,3,2,'TileSpacing','compact','Padding','loose');
    if kind==1
        name='speed'; head='AM5  |  运动全程与相邻帧间的速度偏差';
        foot='左列阴影为图像段，虚线为目标值。右列每个点对应一个帧间隔，共 29 个。3°/s 组停转确认超时，已独立复核。';
    else
        name='spectrum'; head='NAV500  |  图像段角速度单边幅度谱';
        foot='左列标出全谱主峰。右列虚线为 83.2 Hz，阴影为 ±1 Hz。各行纵轴独立，3°/s 组为离线复核。';
    end
    title(tl,head,'FontSize',18);
    xlabel(tl,foot,'FontSize',11);
    for k=1:3
        d=D(k); a=d.a; c=C(k,:); u=rates(k);
        for col=1:2
            ax=nexttile(tl); hold(ax,'on'); grid(ax,'on');
            set(ax,'FontSize',10,'GridAlpha',.12,'Box','off');
            if kind==1 && col==1
                xregion(a.frame_window_s(1),a.frame_window_s(2),'FaceColor',c,'FaceAlpha',.09);
                plot(d.t,d.w,'Color',.65+.35*c);
                plot(d.t,movmean(d.w,21),'Color',c,'LineWidth',1.5);
                yline(u,'--','Color',[.22 .24 .32]);xlim([-1.2 10.2]);
                ylabel('角速度 (°/s)');xlabel('相对启动请求时间 (s)');
                title(sprintf('%g°/s    |    实测 %.5f°/s    ·    标准差 %.5f°/s',u,a.mean,a.std),'Color',c);
            elseif kind==1
                plot(d.frames-a.frame_window_s(1),100*(d.rates/u-1),'-o','Color',c,'LineWidth',1.3,'MarkerFaceColor',c,'MarkerSize',4);
                yline(0,':');xlim([0 5.81]);ylim([-2.5 2.5]);
                xlabel('距首帧时间 (s)');ylabel('相对目标偏差 (%)');
                title(sprintf('帧间均速 CV %.3f%%    |    %.4f 至 %.4f°/s',100*a.interval_std/a.interval_mean,a.interval_range),'Color',c);
            else
                if col==1
                    xlim([0 100]); top=a.peak_amp_deg_s;
                    title(sprintf('%g°/s    |    主峰 %.2f Hz    ·    幅值 %.5f°/s',u,a.peak_hz,top),'Color',c);
                    plot(a.peak_hz,top,'o','MarkerFaceColor',c,'MarkerEdgeColor',c);
                else
                    xlim([79 87]);top=max(d.amp(d.f>=79 & d.f<=87));
                    xregion(82.2,84.2,'FaceColor',c,'FaceAlpha',.10);xline(83.2,'--');
                    title(sprintf('带内峰 %.2f Hz    ·    幅值 %.5f°/s',d.bandPeak,d.bp),'Color',c);
                end
                plot(d.f,d.amp,'Color',c,'LineWidth',1.2);ylim([0 top*1.13]);
                xlabel('频率 (Hz)');ylabel('幅值 (°/s)');
            end
        end
    end
    set(findall(fig,'-property','FontName'),'FontName','Microsoft YaHei');
    exportgraphics(tl,fullfile(out,[name '.png']),'Resolution',145);
    clear guard
end
end
