%2024_05_23 150329 cent.txt：存储星点质心【在这个文件夹下，这个主点错误，需要运行cali_fast1_2】
%locus.txt：存储转台轨迹
%如何评价标定结果好的表现：误差Pdxx1/Pdyy1只有几角秒，

clear all;clc;close all;
ITER_NUM1=5000;%优化迭代次数，不用改
ITER_NUM2=5000;%优化迭代次数，不用改

NUM_X=4512;%x方向分辨率，不用改
NUM_Y=4512;%y方向分辨率，不用改
DX=0.00274;%单像素尺寸
DY=0.00274;%单像素尺寸

cx0=NUM_X/2;
cy0=NUM_Y/2;
m_nfocus=50;%焦距f的初值，可以试试37（卢田师兄给的）或44（我拟合出来的焦距）

allxy=readmatrix("D:\Compound-eye star sensor\MatlabCode\标定实验2026_3\cen1.txt");
% allxy(:,2)=2047-allxy(:,2);
% allxy=[allxy(:,2),2047-allxy(:,1)];5
% allxy=newread_uart_img('d:\Projects\Star\star_sla\标定\UART_PPS\20175_05_04 101244 cent(红光4等).txt');
% alllocus=load('locus.txt');%存储转台轨迹
alllocus=readmatrix("D:\Compound-eye star sensor\MatlabCode\标定实验2026_3\locus1.txt");
alldata=[allxy,alllocus];
% alldata=alldata(1:2:end,:);
% del_idx=[1,2];
% del_idx=find(sum(alllocus.*alllocus,2)>64);
% del_idx=[79];
% alldata(del_idx,:)=[];
del_idx=find(any(isnan(alldata),2));
alldata(del_idx,:)=[];
% load('d:\Projects\Star\star_sla\标定\2bu_Z01-19\alldata(2018_12_25 144508 cent_c).mat');
% alldata(:,1) = NUM_X - alldata(:,1);
% alldata(:,2) = NUM_Y - alldata(:,2);
alldata(:,3) = 33 + alldata(:,3);
% figure
% plot(alldata(:,1),alldata(:,2),'r-.')
% figure
% plot(alldata(:,3),alldata(:,4),'b-.')

j=1;
alldatasize=size(alldata);
tnum1=alldatasize(1,1);
%
tnum=tnum1;
txx0=zeros(tnum,1);
tyy0=zeros(tnum,1);
tnei=zeros(tnum,1);
twai=zeros(tnum,1);
for i=1:tnum
    txx0(i)=alldata(i,1)';
    tyy0(i)=alldata(i,2)';
    twai(i)=alldata(i,3)';
    tnei(i)=alldata(i,4)';
end
imagerotate=deg2rad(0);
%先优化除畸变外的8个参数
ea=deg2rad(90*2);%star light ra光管赤经，如果deg2rad(0)这个优化结果不好，可以试试deg2rad(90)，deg2rad(180)，deg2rad(270)，马岩师兄说他每次都是试出来的
eb=deg2rad(90);%*2 star light dec光管赤纬，如果deg2rad(90)这个优化结果不好，可以试试deg2rad(0)，deg2rad(180)，deg2rad(270)，马岩师兄说他每次都是试出来的
eaa=deg2rad(0);%-0.70714;%50.5;%pi;% around z, yaw angle.
ebb=deg2rad(0);%0.70714;%-0.5;%pi;%around x, roll angle.
ecc=deg2rad(0);%0;%pi;% around y, pitch angle.
eff=m_nfocus;
edff=0;
ex0=cx0;
ey0=cy0;
%% 开始优化，不用改
de=zeros(1,8);
totalde=de;
recorddata=zeros(1000,8);
recorddata(1,:)=totalde;
%
eq1=0;
eq2=0;
eq3=0;
ep1=0;
ep2=0;
ep3=0;
txx=txx0*DX;%像素坐标转到实际物理坐标，未经平移。
tyy=tyy0*DY;
figure,plot(txx,tyy,'rp'); %361个测试点
dcm = datacursormode(gcf);
set(dcm,'UpdateFcn',@my_datatip_cali);
% hold on;
alfa=0.01;
beta=10;
Ax=zeros(tnum,8);
Ay=zeros(tnum,8);
exx=zeros(tnum,1);
eyy=zeros(tnum,1);

cm=cell(tnum,1);
R=cell(tnum,1);
all_R=zeros(tnum,9);

for i=1:tnum
    bm=F_Rx(deg2rad(twai(i)));% external frame
    cm0=F_Ry(deg2rad(tnei(i)))*bm;% internal frame
    cm{i}=F_Rz(imagerotate)*cm0;% internal frame
    t=(F_Rz(imagerotate)*F_Ry(deg2rad(tnei(i)))*F_Rx(deg2rad(twai(i))))';
    all_R(i,:)=t(:)';
end

fprintf(1,'k=     ');
for k=1:ITER_NUM1
    fprintf(1,'\b\b\b\b\b%5d',k);
    alfa=alfa/beta;
    v=F_LMN(ea,eb);
    F_Rxyz=F_Ry(ecc)*F_Rx(ebb)*F_Rz(eaa);
    for i=1:tnum
        cv=cm{i}*v';
        fv=F_Rxyz*cv;
        xx=-eff*fv(1)/fv(3);%+ecx;%应该加负号
        yy=-eff*fv(2)/fv(3);%+ecy;
        rr=xx*xx+yy*yy;
        exx(i)=ex0*DX+xx;
        eyy(i)=ey0*DY+yy;
    end
    [Ax,Ay]=F_GLOBALBIAS8_fast(ea,eb,all_R,eaa,ebb,ecc,eff,DX,DY);

    dxx=txx0*DX-exx;
    dyy=tyy0*DY-eyy;
    bA=[Ax;Ay];
    dxxyy=[dxx;dyy];
    F_prior=sum(dxxyy.*dxxyy);
    while(1)
        En=(bA'*bA+alfa*eye(8))\(bA'*dxxyy);% estimate the parameters of mount
        de=En';
        % update the mount para.
        ea1=ea+de(1);
        eb1=eb+de(2);
        eaa1=eaa+de(3);
        ebb1=ebb+de(4);
        ecc1=ecc+de(5);
        edff1=edff+de(6);
        eff1=m_nfocus+edff1;
        ex01=ex0+de(7);
        ey01=ey0+de(8);
        v=F_LMN(ea1,eb1);
        F_Rxyz=F_Ry(ecc1)*F_Rx(ebb1)*F_Rz(eaa1);
        for i=1:tnum
            cv=cm{i}*v';
            fv=F_Rxyz*cv;

            xx=-eff1*fv(1)/fv(3);%+ecx;%应该加负号
            yy=-eff1*fv(2)/fv(3);%+ecy;
            rr=xx*xx+yy*yy;

            exx(i)=ex01*DX+xx;
            eyy(i)=ey01*DY+yy;
        end
        dxx=txx0*DX-exx;
        dyy=tyy0*DY-eyy;
        dxxyy=[dxx;dyy];
        F_post=sum(dxxyy.*dxxyy);
        if(F_post>F_prior)
            alfa=beta*alfa;
        else
            break;
        end
    end

    de=En';
    % update the mount para.
    ea=ea+de(1);
    eb=eb+de(2);
    eaa=eaa+de(3);
    ebb=ebb+de(4);
    ecc=ecc+de(5);
    edff=edff+de(6);
    eff=m_nfocus+edff;

    ex0=ex0+de(7);
    ey0=ey0+de(8);

    totalde=totalde+En';
    recorddata(k+1,1:5)=rad2deg(totalde(1:5));
    recorddata(k+1,6:8)=totalde(6:8);
    % if(abs(F_post-F_prior)<0.0001 && F_post<0.0012)
    %     break;
    % end
end%k
% figure;
% plot(exx,eyy,'bp');
% hold on;
Pdxxn=dxx/DX;
Pdyyn=dyy/DY;
dxy=sqrt(dxx.*dxx+dyy.*dyy);
Pdxx=norm(Pdxxn)/sqrt(length(Pdxxn));
Pdyy=norm(Pdyyn)/sqrt(length(Pdyyn));
Pdxx1=atan(Pdxx*DX/eff)*180/pi*3600;
Pdyy1=atan(Pdyy*DY/eff)*180/pi*3600;
Pdxxyy=atan(sqrt((Pdyy*DY)^2+(Pdxx*DX)^2)/eff)*180/pi*3600;
figure;
quiver(txx0,tyy0,dxx/DX,dyy/DY);%评价标定结果好的另一个标志，这个图的箭头指向是随机的，而不是都指向一个方向
% for i=1:tnum
% quiver(txx0(i),tyy0(i),dxx(i)/DX,dyy(i)/DY);
% hold on
% end
%12个参数一起迭代
de(1:13)=[0 0 0 0 0 0 0 0 0 0 0 0 0];
totalde=de;
recorddata1=zeros(ITER_NUM2+1,13);
recorddata1(1,:)=totalde;
F_all=zeros(ITER_NUM2+1,1);
%
eq1=0;
eq2=0;
ep1=0;
ep2=0;
alfa=0.01;
beta=10;
Ax=zeros(tnum,13);
Ay=zeros(tnum,13);
exx=zeros(tnum,1);
eyy=zeros(tnum,1);
for k=1:ITER_NUM2
    fprintf(1,'\b\b\b\b\b%5d',k);
    alfa=alfa/beta;
    v=F_LMN(ea,eb);
    F_Rxyz=F_Ry(ecc)*F_Rx(ebb)*F_Rz(eaa);
    all_xx1=zeros(tnum,1);
    all_yy1=zeros(tnum,1);
    all_rr=zeros(tnum,1);
    for i=1:tnum
        cv=cm{i}*v';
        fv=F_Rxyz*cv;
        xx=-eff*fv(1)/fv(3);%+ecx;%应该加负号
        yy=-eff*fv(2)/fv(3);%+ecy;
        xx1=txx0(i)*DX-ex0*DX;
        yy1=tyy0(i)*DY-ey0*DY;
        rr=xx1*xx1+yy1*yy1;
        gx=xx1*(eq1*rr+eq2*rr*rr)+(ep1*(rr+2*xx1*xx1)+2*ep2*xx1*yy1);
        gy=yy1*(eq1*rr+eq2*rr*rr)+(ep2*(rr+2*yy1*yy1)+2*ep1*xx1*yy1);
        exx(i)=ex0*DX+xx+gx;
        eyy(i)=ey0*DY+yy+gy;
        all_xx1(i)=xx1;
        all_yy1(i)=yy1;
        all_rr(i)=rr;
    end
    [Ax,Ay]=F_GLOBALBIAS13_fast(ea,eb,all_R,eaa,ebb,ecc,eff,ex0,ey0,all_xx1,all_yy1,all_rr,eq1,eq2,ep1,ep2,DX,DY);
    dxx=txx0*DX-exx;
    dyy=tyy0*DY-eyy;
    bA=[Ax;Ay];
    dxxyy=[dxx;dyy];
    F_prior=sum(dxxyy.*dxxyy);
    if k==1
        F_all(1)=F_prior;
    end
    while(1)
        En=(bA'*bA+alfa*eye(13))\(bA'*dxxyy);% estimate the parameters of mount
        de=En';
        % update the mount para.
        ea1=ea+de(1);
        eb1=eb+de(2);
        eaa1=eaa+de(3);
        ebb1=ebb+de(4);
        ecc1=ecc+de(5);
        edff1=edff+de(6);
        eff1=m_nfocus+edff1;
        ex01=ex0+de(7);
        ey01=ey0+de(8);
        eq11=eq1+de(9);
        eq21=eq2+de(10);
        ep11=ep1+de(11);
        ep21=ep2+de(12);
        DX1=DX+de(13);
        v=F_LMN(ea1,eb1);
        F_Rxyz=F_Ry(ecc1)*F_Rx(ebb1)*F_Rz(eaa1);
        for i=1:tnum
            cv=cm{i}*v';
            fv=F_Rxyz*cv;

            xx=-eff1*fv(1)/fv(3);%+ecx;%应该加负号
            yy=-eff1*fv(2)/fv(3);%+ecy;
            xx1=txx0(i)*DX1-ex01*DX1;
            yy1=tyy0(i)*DY-ey01*DY;
            rr=xx1*xx1+yy1*yy1;
            gx=xx1*(eq11*rr+eq21*rr*rr)+(ep11*(rr+2*xx1*xx1)+2*ep21*xx1*yy1);
            gy=yy1*(eq11*rr+eq21*rr*rr)+(ep21*(rr+2*yy1*yy1)+2*ep11*xx1*yy1);

            exx(i)=ex01*DX1+xx+gx;
            eyy(i)=ey01*DY+yy+gy;
        end
        dxx=txx0*DX1-exx;
        dyy=tyy0*DY-eyy;
        dxxyy=[dxx;dyy];
        F_post=sum(dxxyy.*dxxyy);
        if(F_post>F_prior)
            alfa=beta*alfa;
        else
            break;
        end
    end
    de=En';
    % update the mount para.
    ea=ea+de(1);
    eb=eb+de(2);
    eaa=eaa+de(3);
    ebb=ebb+de(4);
    ecc=ecc+de(5);
    edff=edff+de(6);
    eff=m_nfocus+edff;

    ex0=ex0+de(7);
    ey0=ey0+de(8);
    eq1=eq1+de(9);
    eq2=eq2+de(10);
    ep1=ep1+de(11);
    ep2=ep2+de(12);
    DX=DX+de(13);
    totalde=totalde+En';
    recorddata1(k+1,1:5)=rad2deg(totalde(1:5));
    recorddata1(k+1,6:13)=totalde(6:13);
    F_all(k+1)=F_post;
    % if(abs(F_post-F_prior)<0.0001 && F_post<0.0012)
    %     break;
    % end
end;%k
fprintf(1,'\n');

% figure;
% plot(exx,eyy,'bp');

% ex0=1093.37484146504;
% ey0=985.787778419833;
% eff=25.3505526585558;
% ep1=5.32953202082110e-05;
% ep2=-5.70676755519201e-05;
% eq1=1.29450478205617e-06;
% eq2=-7.82357417987701e-07;
% eff=eff+0.01;
for i=1:tnum
    v=F_LMN(ea,eb);

    bv=F_Rx(deg2rad(twai(i)))*v';% external frame
    cv=F_Ry(deg2rad(tnei(i)))*bv;% internal frame
    %cv=F_Rx(deg2rad(180))*cv;% internal frame
    cv=F_Rz(imagerotate)*cv;% internal frame
    dv=F_Rz(eaa)*cv;
    ev=F_Rx(ebb)*dv;
    fv=F_Ry(ecc)*ev;
    xx=-eff*fv(1)/fv(3);%+ecx;%应该加负号
    yy=-eff*fv(2)/fv(3);%+ecy;
    xx1=txx0(i)*DX-ex0*DX;
    yy1=tyy0(i)*DY-ey0*DY;
    rr=xx1*xx1+yy1*yy1;
    gx=xx1*(eq1*rr+eq2*rr*rr)+(ep1*(rr+2*xx1*xx1)+2*ep2*xx1*yy1);
    gy=yy1*(eq1*rr+eq2*rr*rr)+(ep2*(rr+2*yy1*yy1)+2*ep1*xx1*yy1);
    exx(i)=ex0*DX+xx+gx;
    eyy(i)=ey0*DY+yy+gy;
end
%% 得到优化结果
dxx=txx0*DX-exx;
dyy=tyy0*DY-eyy;
dxxyy=[dxx;dyy];
Pdxxn=dxx/DX;
Pdyyn=dyy/DY;
dxy=sqrt(dxx.*dxx+dyy.*dyy);
Pdxx=norm(Pdxxn)/sqrt(length(Pdxxn));
Pdyy=norm(Pdyyn)/sqrt(length(Pdyyn));
Pdxx1=atan(Pdxx*DX/eff)*180/pi*3600;%x方向标定误差的标准差，单位角秒
Pdyy1=atan(Pdyy*DY/eff)*180/pi*3600;%y方向标定误差的标准差，单位角秒
Pdxxyy=atan(sqrt((Pdyy*DY)^2+(Pdxx*DX)^2)/eff)*180/pi*3600;
figure,quiver(txx0,tyy0,dxx/DX,dyy/DY);

eff%焦距
[ep1 ep2]%径向和切向畸变系数
[ex0 ey0]%主点

cam_para.width=NUM_X;%x方向分辨率，不用改
cam_para.height=NUM_Y;%y方向分辨率，不用改
cam_para.center_x=ex0;
cam_para.center_y=ey0;
cam_para.focal=eff;
cam_para.dx=DX;
cam_para.dy=DY;
cam_para.ep1=ep1;
cam_para.ep2=ep2;
cam_para.eq1=eq1;
cam_para.eq2=eq2;
cam_para.fov1=2*atand(0.5*DX*cam_para.width/eff);
cam_para.fov2=2*atand(0.5*DY*cam_para.height/eff);
save cam_para1 cam_para
