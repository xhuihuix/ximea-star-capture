function D=rotation_stars()
% Extract isolated bright components and refine their background-subtracted centres.
ds=dir('data/20261218/*rate*'); D=struct([]);
for k=1:4
    p=fullfile(ds(end+1-k).folder,ds(end+1-k).name);
    s=jsondecode(fileread(fullfile(p,'session.json')));
    f=readtable(fullfile(p,'frames.csv'));
    assert(s.config.rate_deg_s==(k-1)/2 && height(f)==10 && s.imu.covers_frames);
    D(k).folder=p; D(k).rate=s.config.rate_deg_s;
    for i=1:10
        I=imread(fullfile(p,f.file_name{i}));
        assert(isequal(size(I),[4512 4512]));
        cc=bwconncomp(I>=44,8);
        area=cellfun(@numel,cc.PixelIdxList);
        P=[];
        for j=find(area>=8 & area<1000)
            [y,x]=ind2sub(size(I),cc.PixelIdxList{j});
            xx=min(x)-4:max(x)+4; yy=min(y)-4:max(y)+4;
            if min(xx)<1 || min(yy)<1 || max(xx)>4512 || max(yy)>4512 || max(range(x),range(y))>40,continue;end
            J=double(I(yy,xx));
            bg=median([J(1,:) J(end,:) J(:,1)' J(:,end)']);
            W=max(J-bg-3,0);
            [X,Y]=meshgrid(xx,yy); flux=sum(W,'all');
            cx=sum(X.*W,'all')/flux; cy=sum(Y.*W,'all')/flux;
            % Include both ends even when thresholding has split a trail.
            hw=ceil(5*D(k).rate)+5;
            if min(cx,4513-cx)<=hw+5 || min(cy,4513-cy)<=10,continue;end
            for pass=1:3
                xx=round(cx)+(-hw:hw); yy=round(cy)+(-5:5);
                if min(xx)<1 || max(xx)>4512 || min(yy)<1 || max(yy)>4512,break;end
                J=double(I(yy,xx)); W=max(J-bg-2,0); flux=sum(W,'all');
                cx=xx*sum(W,1)'/flux; cy=yy*sum(W,2)/flux;
            end
            if flux>0,P(end+1,:)=[cx cy flux area(j)];end
        end
        D(k).stars{i}=sortrows(P,-3);
        fprintf('%g %d %d\n',D(k).rate,i,size(P,1));
    end
end
end
