function record = nav_record(imu)
% 每批串口字节均保留。样本时间按首批末样本接收时刻和设备计数器估算。
chunks={}; tail=uint8([]); batches={}; bad=0; skipped=0;
last=-Inf; first=NaN; lastCounter=[]; offset=0; lost=0; pending=0;
record=struct('poll',@poll,'finish',@finish);
    function [latest,unparsed] = poll()
        [bytes,host]=imu.read();
        if ~isempty(bytes)
            chunks{end+1}=bytes;
            pending=pending+numel(bytes);
            [rows,tail,b,s]=nav_decode([tail bytes]);
            bad=bad+b; skipped=skipped+s;
            if ~isempty(rows)
                delta=mod(diff([lastCounter;rows(:,1)]),2^32);
                assert(all(delta>0 & delta<2^31),'NAV500 计数器重复、逆序或重置');
                if isempty(lastCounter), delta=[0; delta]; end
                positions=offset+cumsum(delta);
                if isnan(first), first=host-positions(end)/200; end
                lost=lost+sum(max(delta-1,0));
                offset=positions(end);
                lastCounter=rows(end,1);
                last=host;
                pending=numel(tail);
                batches{end+1}=[first+positions/200 repmat(host,size(rows,1),1) rows];
            end
        end
        latest=last;
        unparsed=pending;
    end
    function data = finish()
        samples=zeros(0,10);
        if ~isempty(batches), samples=vertcat(batches{:}); end
        data.table=array2table([(1:size(samples,1))' samples],'VariableNames',...
            {'sample_id','time_s','host_receive_s','sample_counter','state',...
            'gyro_x_rad_s','gyro_y_rad_s','gyro_z_rad_s','roll_rad','pitch_rad','yaw_rad'});
        data.raw=uint8([chunks{:}]);
        data.stats=struct('sample_count',size(samples,1),'lost',lost,'bad_checksum',bad,...
            'skipped_bytes',skipped,'tail_bytes',numel(tail),'nominal_hz',200);
    end
end
