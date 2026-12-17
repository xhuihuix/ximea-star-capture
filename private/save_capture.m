function s = save_capture(folder,s,raw,meta,imu)
c=s.config; n=size(meta,1);
ids=meta(:,1); stamps=meta(:,2); host=meta(:,3);
% 用最小接收延迟估计时钟偏移。无法使用设备时间时保留原值并标注回退。
if n>0 && all(isfinite(stamps)) && all(diff(stamps)>0)
    t=stamps+min(host-stamps);
    s.frame_clock='camera_plus_host_offset';
else
    t=host;
    s.frame_clock='host_receive';
end
dt=nan(n,1);
if n>1, dt(2:end)=diff(t); end
frameId=(1:n)';
file=compose("frames/frame_%06d.tif",frameId);
frames=table(frameId,file,ids,stamps,t,host,dt,repmat(s.camera.exposure_ms,n,1),...
    repmat(s.camera.gain_db,n,1),repmat(c.rate_deg_s,n,1),...
    'VariableNames',{'frame_id','file_name','camera_frame_id','camera_time_s',...
    'frame_time_s','host_receive_s','interval_s','exposure_ms','gain_db','rate_deg_s'});
s.imu=imu.stats;
s.imu.model='NAV500'; s.imu.baud=460800;
s.mount.model='AM5'; s.mount.baud=9600;
s.frame_count=n; s.fps_measured=NaN; s.span_s=0;
steps=mod(diff(ids),2^32);
s.missing_frames=sum(max(steps(steps<2^31)-1,0));
s.invalid_frame_steps=sum(steps==0 | steps>=2^31);
if n>1
    s.span_s=t(end)-t(1);
    s.fps_measured=(n-1)/s.span_s;
end
s.sweep_nominal_deg=s.span_s*c.rate_deg_s;
nav=imu.table;
s.imu.spans_frames=n>0 && ~isempty(nav) && nav.time_s(1)<=t(1) && nav.time_s(end)>=t(end);
s.imu.frame_lost=0; s.imu.max_frame_gap_s=NaN;
window=false(height(nav),1); baseline=window;
if n>0
    % 计入跨越首帧或末帧的采样间隔，计数器可能在采集中回绕。
    overlaps=nav.time_s(1:end-1)<t(end) & nav.time_s(2:end)>t(1);
    gaps=diff(nav.time_s);
    missed=mod(diff(nav.sample_counter),2^32)-1;
    s.imu.frame_lost=sum(missed(overlaps));
    if any(overlaps), s.imu.max_frame_gap_s=max(gaps(overlaps)); end
    window=nav.time_s>=t(1) & nav.time_s<=t(end);
    if c.rate_deg_s==0, baseline=nav.time_s<t(1);
    else, baseline=nav.time_s<s.mount.start_s; end
end
s.imu.covers_frames=s.imu.spans_frames && s.imu.frame_lost==0;
gyro=rad2deg(nav{:,{'gyro_x_rad_s','gyro_y_rad_s','gyro_z_rad_s'}});
s.imu.baseline_mean_deg_s=mean(gyro(baseline,:),1);
s.imu.xyz_mean_deg_s=mean(gyro(window,:),1);
s.imu.xyz_std_deg_s=std(gyro(window,:),0,1);
speed=vecnorm(gyro(window,:),2,2);
s.imu.norm_mean_deg_s=mean(speed);
s.imu.norm_std_deg_s=std(speed);
s.imu.integrated_norm_deg=NaN;
if s.imu.covers_frames && numel(speed)>1, s.imu.integrated_norm_deg=trapz(nav.time_s(window),speed); end
s.quality_warning=~s.imu.covers_frames || s.imu.bad_checksum>0 || s.imu.lost>0 || ...
    s.missing_frames>0 || s.invalid_frame_steps>0 || strcmp(s.frame_clock,'host_receive') || ...
    (n>1 && any(abs(diff(t)-1/c.fps)>0.2/c.fps));
if s.quality_warning, warning('数据质量需复核，请查看 session.json 和 summary.txt'); end

writeFile(fullfile(folder,'nav500_raw.bin'),imu.raw);
writetable(nav,fullfile(folder,'nav500.csv'));
writetable(frames,fullfile(folder,'frames.csv'));
mkdir(fullfile(folder,'frames'));
for k=1:n
    img=mono16(raw{k},c.roi,meta(k,4));
    imwrite(img,fullfile(folder,file(k)),'tif','Compression','none');
end
writeFile(fullfile(folder,'session.json'),unicode2native(jsonencode(s,'PrettyPrint',true),'UTF-8'));
summary=sprintf(['采集状态 %s    需复核 %d    %s\n标称角速度 %.2f °/s，方向 %s\n' ...
    '正式图像 %d / %d，曝光 %.3f ms，增益 %.2f dB\n目标 %.3f fps，实测 %.3f fps，首尾 %.3f s\n' ...
    '相机跳帧 %d，异常帧号 %d，时间来源 %s\nNAV500 样本 %d，丢包 %d，校验错误 %d，连续覆盖图像 %d\n' ...
    '图像段内已检测丢包 %d，最大采样间隔 %.3f s，首尾覆盖 %d\n' ...
    '静止段三轴均值 [%.5f %.5f %.5f] °/s\n图像段三轴均值 [%.5f %.5f %.5f] °/s\n' ...
    '图像段三轴标准差 [%.5f %.5f %.5f] °/s\n角速度模长均值 %.5f °/s，标准差 %.5f °/s\n' ...
    '标称扫角 %.3f°，未扣零偏的模长积分 %.3f°\n停转确认 %d\n'],...
    s.status,s.quality_warning,s.error,c.rate_deg_s,c.direction,n,c.num_frames,...
    s.camera.exposure_ms,s.camera.gain_db,c.fps,s.fps_measured,s.span_s,...
    s.missing_frames,s.invalid_frame_steps,s.frame_clock,s.imu.sample_count,s.imu.lost,...
    s.imu.bad_checksum,s.imu.covers_frames,s.imu.frame_lost,s.imu.max_frame_gap_s,s.imu.spans_frames,...
    s.imu.baseline_mean_deg_s,s.imu.xyz_mean_deg_s,...
    s.imu.xyz_std_deg_s,s.imu.norm_mean_deg_s,s.imu.norm_std_deg_s,...
    s.sweep_nominal_deg,s.imu.integrated_norm_deg,s.mount.stop_confirmed);
writeFile(fullfile(folder,'summary.txt'),unicode2native(summary,'UTF-8'));
end

function writeFile(path,bytes)
fid=fopen(path,'wb');
assert(fid>=0,'无法创建 %s',path);
count=fwrite(fid,bytes,'uint8');
rc=fclose(fid);
assert(count==numel(bytes) && rc==0,'写入不完整 %s',path);
end
