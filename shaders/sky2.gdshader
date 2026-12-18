shader_type spatial;
render_mode unshaded,fog_disabled,cull_disabled,depth_draw_never;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
vec3 lin(vec3 c){return max(c-0.02,vec3(0.0))/0.98;}
#else
vec3 lin(vec3 c){c=max(c-0.02,vec3(0.0))/0.98;return mix(pow((c+0.055)/1.055,vec3(2.4)),c/12.92,lessThan(c,vec3(0.04045)));}
#endif

uniform samplerCube cube:hint_default_black,filter_linear;uniform vec4 top=vec4(0.0);uniform float ex=20.0;uniform float inten=2.9;uniform float ref=0.01;varying vec3 d;void vertex(){d=vec3(VERTEX.x,VERTEX.y,-VERTEX.z);}
void fragment(){vec3 c=texture(cube,vec3(d.x,abs(d.y),d.z)).rgb;vec3 n=normalize(d);vec3 g=vec3(0.0);if(d.y<0.0){c*=ref;}else{g=top.rgb*pow(min(1.0,1.0-n.y),ex)*inten;}ALBEDO=lin(min(c+g,1.0));}
