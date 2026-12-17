function image = mono16(raw,roi,padding)
% 相机逐行、小端；MATLAB 按列存储。
w=roi(3); h=roi(4); stride=2*w+padding;
lines=reshape(raw(1:stride*h),stride,h);
pixels=lines(1:2*w,:);
image=reshape(typecast(pixels(:),'uint16'),w,h).';
end
