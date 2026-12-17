function [rows,tail,bad,skipped] = nav_decode(bytes)
% NAV500 D1 小端。列依次为计数、状态、陀螺 XYZ、姿态 RPY。
b=reshape(uint8(bytes),1,[]);
rows=zeros(floor(numel(b)/124),8);
bad=0; skipped=0; k=0; i=1;
while i<=numel(b)
    if b(i)~=235 || (i<numel(b) && b(i+1)~=144)
        skipped=skipped+1; i=i+1; continue
    end
    if i+3>numel(b), break; end
    n=double(b(i+2));
    if ~ismember(n,[124 140]) || b(i+3)~=209
        i=i+1; skipped=skipped+1; continue
    end
    if i+n-1>numel(b), break; end
    f=b(i:i+n-1);
    if mod(sum(f(1:end-2)),65536)~=double(typecast(f(end-1:end),'uint16'))
        bad=bad+1; i=i+1; continue
    end
    attitude=double(typecast(f(10:21),'single'));
    gyro=double(typecast(f(26:37),'single'));
    k=k+1;
    rows(k,:)=[double(typecast(f(5:8),'uint32')) double(f(9)) gyro attitude([2 1 3])];
    i=i+n;
end
rows=rows(1:k,:);
tail=b(i:end);
end
