function [raw,files,index]=read_preview_tiff(path)
% 先完整读取并验证新图，失败时调用方仍保留旧图和帧号。
[folder,name,ext]=fileparts(char(path));
assert(ismember(lower(string(ext)),[".tif",".tiff"]),'请选择 TIFF 文件');
if isempty(folder), folder=pwd; end
file=fullfile(folder,[name ext]);
assert(isfile(file),'找不到文件 %s',file);
info=imfinfo(file);
assert(isscalar(info),'仅支持单页 TIFF，当前文件有 %d 页',numel(info));
assert(strcmpi(info.ColorType,'grayscale') && ismember(info.BitDepth,[8 16]),...
    '仅支持 8 或 16 位单通道灰度 TIFF');
raw=imread(file);
validateattributes(raw,{'uint8','uint16'},{'2d','nonempty'});
if nargout<2, return; end
items=dir(folder);
names={items(~[items.isdir]).name};
names=names(endsWith(names,{'.tif','.tiff'},'IgnoreCase',true));
keys=regexprep(lower(string(names)),'[0-9]+','${sprintf(''%020.0f'',str2double($0))}');
[~,order]=sort(keys);
files=fullfile(folder,names(order));
index=find(strcmp(files,file),1);
if isempty(index), index=find(strcmpi(files,file),1); end
assert(~isempty(index),'目录中找不到所选文件');
end
