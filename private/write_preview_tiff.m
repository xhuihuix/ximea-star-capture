function write_preview_tiff(file,raw)
validateattributes(raw,{'uint16'},{'nonempty','2d'});
[~,~,ext]=fileparts(file);
assert(ismember(lower(string(ext)),[".tif",".tiff"]),'保存文件需使用 .tif 或 .tiff 后缀');
imwrite(raw,file,'tif','Compression','none');
end
