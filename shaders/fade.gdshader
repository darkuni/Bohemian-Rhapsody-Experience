shader_type spatial;
render_mode unshaded,fog_disabled,cull_disabled,blend_premul_alpha,depth_draw_never,depth_test_disabled;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
vec3 lin(vec3 c){return max(c,vec3(0.0));}
#else
vec3 lin(vec3 c){c=max(c,vec3(0.0));return mix(pow((c+0.055)/1.055,vec3(2.4)),c/12.92,lessThan(c,vec3(0.04045)));}
#endif

uniform vec4 col=vec4(0.0);void fragment(){ALBEDO=lin(col.rgb*col.a);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
ALPHA=col.a;
#else
ALPHA=1.0-pow(1.0-col.a,2.2);   // same fade curve when blending in linear light
#endif
}
