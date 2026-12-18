shader_type spatial;
render_mode unshaded,fog_disabled,cull_disabled,blend_premul_alpha,depth_draw_never;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
vec3 lin(vec3 c){return max(c-0.02,vec3(0.0))/0.98;}
#else
vec3 lin(vec3 c){c=max(c-0.02,vec3(0.0))/0.98;return mix(pow((c+0.055)/1.055,vec3(2.4)),c/12.92,lessThan(c,vec3(0.04045)));}
#endif

uniform sampler2D tex:filter_linear_mipmap_anisotropic,hint_default_transparent;uniform sampler2D tex1:filter_linear_mipmap_anisotropic,hint_default_transparent;uniform vec4 col=vec4(1.0);uniform bool pma=false;
varying flat float pg;varying vec4 mr;void vertex(){pg=VERTEX.z;VERTEX.z=0.0;mr=CUSTOM0;}
void fragment(){vec4 a=texture(tex,UV);vec4 b=texture(tex1,UV);vec4 c=(pg>0.5?b:a);if(pma){c*=vec4(COLOR.rgb*COLOR.a,COLOR.a);c*=vec4(col.rgb*col.a,col.a);}else{c*=COLOR*col;c.rgb*=c.a;}
float m=1.0;if(mr.z!=0.0){vec2 q=UV2;m=(q.x<0.0||q.y<0.0||q.x>1.0||q.y>1.0)?0.0:textureLod(tex,mr.xy+q*mr.zw,0.0).a;}else if(UV2.x<-5.0){m=0.0;}
c*=m;ALBEDO=lin(c.rgb);ALPHA=c.a;}
