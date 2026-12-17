function [command,multiplier] = am5_rate(rate)
assert(isscalar(rate) && ismember(rate,0:0.5:3),'角速度必须是 0:0.5:3 中的一档');
multiplier = round(rate*86164.0905/360,2);
command = '';
if rate>0, command=sprintf(':Rv%07.2f#',multiplier); end
end
