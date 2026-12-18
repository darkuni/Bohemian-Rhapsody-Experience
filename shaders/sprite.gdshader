shader_type spatial;
render_mode unshaded,fog_disabled,cull_disabled,blend_premul_alpha,depth_draw_never;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
vec3 lin(vec3 c){return max(c-0.02,vec3(0.0))/0.98;}
#else
vec3 lin(vec3 c){c=max(c-0.02,vec3(0.0))/0.98;return mix(pow((c+0.055)/1.055,vec3(2.4)),c/12.92,lessThan(c,vec3(0.04045)));}
#endif

uniform vec4 mcol=vec4(1.0);uniform sampler2D tex:filter_linear_mipmap_anisotropic,repeat_enable,hint_default_white;uniform vec4 st=vec4(1.0,1.0,0.0,0.0);uniform vec4 col=vec4(1.0);
varying vec2 u;void vertex(){u=vec2(UV.x,1.0-UV.y)*st.xy+st.zw;u.y=1.0-u.y;} void fragment(){vec4 c=texture(tex,u)*col*mcol;ALBEDO=lin(c.rgb*c.a);ALPHA=c.a;}
