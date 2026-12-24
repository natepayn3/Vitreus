// A checkerboard of squares `values:` pixels wide, in the two colours: what lies behind a see-through picture (view.plm, `Under`).
fn shade(s: Shader) -> vec4<f32> {
    let c = floor(s.pos / s.a.x);
    let odd = abs(c.x + c.y) % 2.0;
    return mix(s.color, s.color2, step(0.5, odd));
}
