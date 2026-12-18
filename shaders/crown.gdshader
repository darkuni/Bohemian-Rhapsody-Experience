shader_type spatial;
render_mode unshaded,fog_disabled,cull_back,blend_premul_alpha,depth_draw_always;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
vec3 lin(vec3 c){return max(c-0.02,vec3(0.0))/0.98;}
#else
vec3 lin(vec3 c){c=max(c-0.02,vec3(0.0))/0.98;return mix(pow((c+0.055)/1.055,vec3(2.4)),c/12.92,lessThan(c,vec3(0.04045)));}
#endif

uniform sampler2D tex:filter_linear_mipmap_anisotropic,repeat_enable,hint_default_white;uniform sampler2D glow:filter_linear_mipmap_anisotropic,repeat_enable,hint_default_white;uniform vec4 st=vec4(1.0,1.0,0.0,0.0);uniform vec4 col=vec4(1.0);uniform float amp=0.0;uniform float sinu=0.0;uniform float hue=0.0;uniform float sat=1.0;uniform float val=1.0;uniform float satur=0.5;uniform float blending=0.0;uniform float tm=0.0;
varying vec2 u;void vertex(){u=vec2(UV.x,1.0-UV.y)*st.xy+st.zw;u.y=1.0-u.y;vec4 p=PROJECTION_MATRIX*MODELVIEW_MATRIX*vec4(VERTEX,1.0);p.y+=sin(tm*10.0+(VERTEX.x-VERTEX.z*sinu)*0.2)*amp;POSITION=p;}
void fragment(){vec4 c=mix(texture(tex,u),texture(glow,u),blending)*col;vec3 g=vec3(dot(c.rgb,vec3(0.299,0.587,0.114)));c.rgb=mix(g,c.rgb,satur);float h=hue*3.141593/180.0;float a=val*sat*cos(h);float s=val*sat*sin(h);vec3 r;
r.x=(0.299*val+0.701*a+0.168*s)*c.r+(0.587*val-0.587*a+0.330*s)*c.g+(0.114*val-0.114*a-0.497*s)*c.b;
r.y=(0.299*val-0.299*a-0.328*s)*c.r+(0.587*val+0.413*a+0.035*s)*c.g+(0.114*val-0.114*a+0.292*s)*c.b;
r.z=(0.299*val-0.300*a+1.250*s)*c.r+(0.587*val-0.588*a-1.050*s)*c.g+(0.114*val+0.886*a-0.203*s)*c.b;
float al=clamp(c.a,0.0,1.0);ALBEDO=lin(clamp(r,0.0,1.0)*al);ALPHA=al;}
