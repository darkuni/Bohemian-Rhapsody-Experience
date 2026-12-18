shader_type spatial;
render_mode unshaded,fog_disabled,cull_back,depth_draw_never;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
vec3 lin(vec3 c){return max(c-0.02,vec3(0.0))/0.98;}
#else
vec3 lin(vec3 c){c=max(c-0.02,vec3(0.0))/0.98;return mix(pow((c+0.055)/1.055,vec3(2.4)),c/12.92,lessThan(c,vec3(0.04045)));}
#endif

uniform samplerCube cube:hint_default_black,filter_linear;uniform vec4 tint=vec4(0.5);uniform float expo=1.0;uniform bool has=false;varying vec3 d;void vertex(){d=vec3(VERTEX.x,VERTEX.y,-VERTEX.z);}
void fragment(){vec3 c=has?texture(cube,d).rgb:vec3(0.5);ALBEDO=lin(min(c*tint.rgb*2.0*expo,1.0));}
