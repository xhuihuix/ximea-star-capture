function am5_confirm_stop(sendStop,readStatus)
% 立即全停。保留前三次快速重试，给高速制动留出后续状态轮询时间。
t=tic;
detail='';
for attempt=1:12
    try
        if attempt<=3, sendStop(); end
        pause(0.1);
        [confirmed,detail]=readStatus();
        if confirmed, return; end
    catch err
        detail=err.message;
        if attempt>=3, break; end
    end
    if attempt>=3 && toc(t)>=1.5, break; end
end
error('capture:StopFailed','AM5 未确认停转！请立即人工检查并停机。%s',detail);
end
