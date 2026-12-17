function [d,snr]=extract_star_candidates(raw,p,snr)
% 同一原图及同一窗口可传回上一次的 SNR 图。坐标从左上角 (1,1) 开始。
validateattributes(raw,{'uint8','uint16'},{'2d','nonempty'});
validateattributes(p.threshold_snr,{'numeric'},{'scalar','positive','finite'});
validateattributes(p.min_area_px,{'numeric'},{'scalar','positive','integer'});
w=p.background_window_px;
m=p.edge_margin_px;
validateattributes(w,{'numeric'},{'scalar','integer','>',4,'<=',max(50,max(size(raw)))});
validateattributes(m,{'numeric'},{'scalar','integer','nonnegative','<',min(size(raw))/2});
if nargin<3 || isempty(snr)
    % 与 daystar.detection.extract_snr 一致，背景取外侧两圈，边界复制。
    kernel=ones(w);
    kernel(3:end-2,3:end-2)=0;
    kernel=kernel/sum(kernel(:));
    dn=double(raw);
    mu=imfilter(dn,kernel,'replicate');
    sigma=sqrt(max(imfilter(dn.^2,kernel,'replicate')-mu.^2,0));
    sigma(sigma==0)=eps;
    snr=(dn-mu)./sigma;
    clear dn mu sigma
end
mask=snr>=p.threshold_snr;
mask(1:m,:)=false; mask(end-m+1:end,:)=false;
mask(:,1:m)=false; mask(:,end-m+1:end)=false;
cc=bwconncomp(mask,8);
% 面积筛选同时排除孤立亮点，无须修改原图。
cc.PixelIdxList=cc.PixelIdxList(cellfun(@numel,cc.PixelIdxList)>=p.min_area_px);
cc.NumObjects=numel(cc.PixelIdxList);
idx=cc.PixelIdxList(:);
centres=zeros(cc.NumObjects,2);
if cc.NumObjects
    props=regionprops(cc,raw,'WeightedCentroid');
    centres=vertcat(props.WeightedCentroid);
end
peaks=cellfun(@(i) max(snr(i)),idx);
[peaks,order]=sort(peaks,'descend');
d=struct('pos_x_px',centres(order,1),'pos_y_px',centres(order,2),...
    'peak_snr',peaks,'area_px',cellfun(@numel,idx(order)),...
    'signal_sum_dn',cellfun(@(i) sum(double(raw(i))),idx(order)));
end
