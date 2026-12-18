function result=calibrate_dec18(reuse)
% Run from project root. R_CG maps NAV500 XYZ column vectors into camera
% right/down/forward axes. R_ij maps a ray at j into the camera frame at i.
if nargin<1,reuse=false;end
out='reports/20261218/rotation'; if ~isfolder(out),mkdir(out);end
cache=fullfile(out,'stars.mat');
if reuse,load(cache,'D');else,D=rotation_stars();save(cache,'D');end
load('experiments/20261218/nav500-ximea/cam_para1.mat','cam_para'); c=cam_para;
F=c.focal/c.dx; pairs=struct([]); m=0;
for k=1:4
    p=D(k).folder; s=jsondecode(fileread(fullfile(p,'session.json')));
    f=readtable(fullfile(p,'frames.csv')); n=readtable(fullfile(p,'nav500.csv'));
    t=n.time_s; ft=f.frame_time_s;
    g=n{:,6:8}; pre=t<t(1)+.9;
    if k>1,pre=t<s.mount.start_s-.1;end
    g=g-mean(g(pre,:),1);
    q=unique([t;ft]); z=cumtrapz(q,interp1(t,g,q));
    dg=diff(interp1(q,z,ft));
    for i=1:9
        a=rays(D(k).stars{i},c); b=rays(D(k).stars{i+1},c);
        R=rot([0;dg(i,3);0]);
        for tol=[16 7 5]
            dist=F*sqrt(max(0,2-2*a'*R*b));
            [err,j]=min(dist,[],2); [~,h]=min(dist,[],1);
            ok=find(err<tol & reshape(h(j),[],1)==(1:size(a,2))');
            A=a(:,ok); B=b(:,j(ok));
            assert(numel(ok)>=5,'Too few matches: %d %d %d',k,i,numel(ok));
            [U,~,V]=svd(A*B'); R=U*diag([1 1 det(U*V')])*V';
        end
        % Robust angular fit, keeping all final correspondences for validation.
        for pass=1:4
            weights=min(1,.65./max(eps,F*vecnorm(A-R*B)));
            [U,~,V]=svd((A.*weights)*B'); R=U*diag([1 1 det(U*V')])*V';
        end
        m=m+1; pairs(m).a=A;pairs(m).b=B;
        L=(R-R')/2; v=[L(3,2) L(1,3) L(2,1)];
        W(m,:)=v*asin(norm(v))/norm(v); G(m,:)=dg(i,:);
        dt(m,1)=ft(i+1)-ft(i); group(m,1)=D(k).rate;
        fprintf('%.1f %d %2d rms %.3f visual %8.2f %8.2f %8.2f gyro %8.2f %8.2f %8.2f\n',group(m),i,numel(ok),F*sqrt(mean(sum((A-R*B).^2))),rad2deg(W(m,:))*3600,rad2deg(G(m,:))*3600);
    end
end
drift=mean(W(group==0,:)./dt(group==0,:),1)';
active=group>0;
[R_CG,uG,uC]=fitAxis(G,W,dt,drift,active);
assert(norm(R_CG'*R_CG-eye(3),'fro')<1e-10 && abs(det(R_CG)-1)<1e-10);
format long g;disp(R_CG);disp([uG uC drift]);
rows=[]; Rcv=zeros(3,3,3);
for k=1:3
    test=group==k/2;
    Rcv(:,:,k)=fitAxis(G,W,dt,drift,active & ~test);
    for i=find(test)'
        R=Rcv(:,:,k);
        pred=rot(R*G(i,:)'+drift*dt(i));
        a=pairs(i).a; b=pairs(i).b;
        e=F*vecnorm(a-pred*b);
        e0=F*vecnorm(a-rot(R*G(i,:)')*b);
        rows(end+1,:)=[group(i) mod(i-1,9)+1 numel(e) sqrt(mean(e.^2)) sqrt(mean(e0.^2))];
    end
    h=rows(rows(:,1)==k/2,:); fprintf('held %.1f matches %d RMS %.4f raw %.4f\n',k/2,sum(h(:,3)),sqrt(sum(h(:,3).*h(:,4).^2)/sum(h(:,3))),sqrt(sum(h(:,3).*h(:,5).^2)/sum(h(:,3))));
end
result=struct('R_CG',R_CG,'R_GC',R_CG','gyro_axis',uG,'camera_axis',uC,...
    'static_sky_rad_s',drift,'leave_one_rate_out',Rcv,'camera',c);
save(fullfile(out,'installation.mat'),'-struct','result');
writematrix(R_CG,fullfile(out,'R_CG.csv'));
writetable(array2table(rows,'VariableNames',{'held_deg_s','frame_i','matches','rms_px_equiv','gyro_only_rms_px_equiv'}),fullfile(out,'validation.csv'));
% Full midpoint integration at 200 Hz with interpolated frame boundaries.
ds=dir('data/20261218/*rate*'); allRows=[];
for k=1:numel(ds)
    p=fullfile(ds(k).folder,ds(k).name); s=jsondecode(fileread(fullfile(p,'session.json')));
    f=readtable(fullfile(p,'frames.csv')); n=readtable(fullfile(p,'nav500.csv'));
    t=n.time_s; ft=f.frame_time_s; g=n{:,6:8};
    if s.config.rate_deg_s>0,pre=t<s.mount.start_s-.1;else,pre=t<t(1)+.9;end
    g=g-mean(g(pre,:),1);
    C=eye(3); Q(:,:,1)=C;
    for i=1:numel(ft)-1
        q=[ft(i);t(t>ft(i)&t<ft(i+1));ft(i+1)];
        w=interp1(t,g,q)*R_CG';
        for j=1:numel(q)-1
            C=C*rot((w(j,:)+w(j+1,:))'*(q(j+1)-q(j))/2);
        end
        Q(:,:,i+1)=C;
    end
    for i=1:numel(ft)-1
        for j=i+1:numel(ft)
            M=Q(:,:,i)'*Q(:,:,j);
            assert(norm(M'*M-eye(3),'fro')<1e-9 && det(M)>0);
            allRows(end+1,:)=[s.config.rate_deg_s i j reshape(M',1,9)];
        end
    end
end
writetable(array2table(allRows,'VariableNames',{'rate_deg_s','i','j','r11','r12','r13','r21','r22','r23','r31','r32','r33'}),fullfile(out,'frame_rotations.csv'));
end

function [R,g,c]=fitAxis(G,W,dt,sky,mask)
% Estimate signed axes by slopes through zero after removing static drift.
a=G(mask,3); g=G(mask,:)'*a; g=g/norm(g);
c=(W(mask,:)-dt(mask)*sky')'*a; c=c/norm(c);
% Among rotations mapping g to c, maximize alignment of gyro +Y and optical +Z.
y=[0;1;0]; z=[0;0;1];
b=y-g*(g'*y); b=b/norm(b);
d=z-c*(c'*z); d=d/norm(d);
R=[d cross(c,d) c]*[b cross(g,b) g]';
end
function S=rays(P,c)
% cali_fast1 evaluates distortion at measured coordinates in mm.
x=(P(:,1)-c.center_x)*c.dx; y=(P(:,2)-c.center_y)*c.dy;
r=x.^2+y.^2; d=c.eq1*r+c.eq2*r.^2;
X=x-x.*d-c.ep1*(r+2*x.^2)-2*c.ep2*x.*y;
Y=y-y.*d-c.ep2*(r+2*y.^2)-2*c.ep1*x.*y;
S=[X Y c.focal*ones(size(x))]';S=S./vecnorm(S);
end

function R=rot(v)
t=norm(v); if t<eps,R=eye(3);return;end
u=v/t; K=[0 -u(3) u(2);u(3) 0 -u(1);-u(2) u(1) 0];
R=eye(3)+sin(t)*K+(1-cos(t))*K*K;
end
