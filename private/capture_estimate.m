function e = capture_estimate(c)
e.span_s=(c.num_frames-1)/c.fps;
e.sweep_deg=e.span_s*c.rate_deg_s;
e.motion_s=(c.rate_deg_s>0)*(c.settle_s+(c.num_frames+c.discard)/c.fps);
e.limit_s=e.motion_s+max(3,2/c.fps);
e.trail_px=18263.218*deg2rad(c.rate_deg_s)*c.exposure_ms/1000;
e.bytes=2*prod(c.roi(3:4))*c.num_frames;
end
