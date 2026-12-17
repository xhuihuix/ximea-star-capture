function imu = nav500_imu(c,clockStart)
p=serialport(c.nav500_port,460800,'Timeout',1);
flush(p,'input');
imu=struct('read',@readBatch,'close',@() delete(p));
    function [bytes,host] = readBatch()
        n=p.NumBytesAvailable;
        bytes=uint8([]);
        if n>0, bytes=reshape(uint8(read(p,n,'uint8')),1,[]); end
        host=toc(clockStart);
    end
end
