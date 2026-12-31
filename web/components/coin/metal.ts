import { dieFor } from "@/lib/engrave";
import { drawDie } from "./die";

// A struck coin in real light: one small WebGL program and no library. Every pixel follows its own ray to the coin, takes the
// slope of the metal there, and looks up what the studio around it (a dark horizon, two tall lights, one overhead) would show in
// it.

const QUAD = `#version 300 es
in vec2 at; out vec2 uv; void main() { uv = at * .5 + .5; gl_Position = vec4(at, 0., 1.); }`;

// The drawing becomes slopes: a small bevel at every edge. xy: slope, z: how much of the pixel is raised metal.
const SLOPES = `#version 300 es
precision highp float; in vec2 uv; out vec4 o; uniform sampler2D die; uniform float px;
void main() {
  vec2 slope = vec2(0.); float up = 0., all = 0.;
  for (int y = -3; y <= 3; y++) for (int x = -3; x <= 3; x++) {
    vec2 d = vec2(x, y); float t = texture(die, uv + d * px).r, w = exp(-dot(d, d) / 4.);
    slope += d * w * t; up += w * t; all += w;
  }
  o = vec4(clamp(slope / all * .55 + .5, 0., 1.), up / all, 1.);
}`;

const COIN = `#version 300 es
precision highp float; in vec2 uv; out vec4 o;
uniform sampler2D slopes; uniform mat3 turn; uniform vec4 view; uniform vec2 cut;
const float HALF = .085, EYE = 6., PI = 3.14159265;

float line(float t, float a, float b, float from, float to) { return mix(from, to, clamp((t - a) / (b - a), 0., 1.)); }
float sky(float t) {
  t = clamp(t, 0., 1.);
  if (t < .47) return t < .38 ? line(t, 0., .38, 1., .7) : line(t, .38, .47, .7, .02);
  if (t < .62) return line(t, .55, .62, .02, .5);
  if (t < .74) return line(t, .62, .74, .5, 1.);
  return t < .86 ? line(t, .74, .86, 1., .15) : line(t, .86, 1., .15, .6);
}
// A tall light seen from the coin: where it stands, half its width and height, and how soft the metal makes its edge.
float lamp(vec3 d, vec3 at, vec2 size, float soft) {
  vec3 across = normalize(cross(vec3(0., 1., 0.), at)), upward = cross(at, across);
  float ahead = dot(d, at); if (ahead <= 0.) return 0.;
  vec2 p = vec2(dot(d, across), dot(d, upward)) / ahead;
  vec2 e = smoothstep(size + soft, size - soft, abs(p)) * min(vec2(1.), size / soft);
  return e.x * e.y;
}
float studio(vec3 d, float rough) {
  float t = d.y * .5 + .5, s = rough * .42;
  float light = .6 * (sky(t) * .36 + (sky(t - s * .5) + sky(t + s * .5)) * .22 + (sky(t - s) + sky(t + s)) * .1);
  float soft = .05 + rough * .8;
  light += 9. * lamp(d, normalize(vec3(-5., 4., 4.)), vec2(.08, .33), soft);
  light += 9. * lamp(d, normalize(vec3(5., 2.5, 2.5)), vec2(.04, .41), soft);
  light += 4. * lamp(d, normalize(vec3(.001, 7., -1.)), vec2(.57, .14), soft);
  return light;
}
float shine(vec3 n, vec3 ray, float tone, float rough) {
  float glance = pow(1. - clamp(-dot(n, ray), 0., 1.), 5.);
  return studio(reflect(ray, n), rough) * mix(tone, 1., glance);
}

void main() {
  vec2 p = (uv * 2. - 1.) * vec2(view.w, 1.); p = (p - view.xy) / view.z;
  float px = fwidth(p.x);
  vec3 eye = vec3(0., 0., EYE), ray = normalize(vec3(p, 0.) - eye);
  vec3 e = eye * turn, r = ray * turn;        // into the coin's own space (the transpose is the inverse)
  float side = e.z > 0. ? 1. : -1.;
  vec3 hit = e + r * (HALF * side - e.z) / r.z; float rad = length(hit.xy);
  float face = smoothstep(1. + px, 1. - px, rad);
  float A = dot(r.xy, r.xy), B = dot(e.xy, r.xy), C = dot(e.xy, e.xy) - 1., D = B * B - A * C;
  vec3 he = e + r * (-B - sqrt(max(D, 0.))) / A;
  float edge = D > 0. ? smoothstep(HALF + px, HALF - px, abs(he.z)) * smoothstep(0., .004, D) : 0.;

  // The face, read the same way round from both sides.
  vec2 q = hit.xy * vec2(side, 1.); rad = max(rad, .001);
  vec2 out1 = q / rad;
  vec4 s = texture(slopes, q * .5 + .5);
  vec2 flip = vec2(side, 1.);
  float ang = atan(q.y, q.x), wave = cut.x * ang + cut.y * rad;
  float amp = .03 * clamp((rad - .27) / .3, 0., 1.), k = .55 + .225 * (1. + cos(wave));
  float phase = (rad + amp * cos(wave)) / .0145;
  float waves = smoothstep(.297, .301, rad) * smoothstep(.697, .693, rad);

  float light = 0.;
  if (waves > 0.) {
    // Each cut has two walls that face apart. Both are lit, and shown by how much of the pixel each one fills.
    vec2 round1 = vec2(-out1.y, out1.x);
    float down = -amp * sin(wave);
    vec2 g = out1 * (1. + down * cut.y + .1 * cos(wave) * step(rad, .57)) + round1 * down * cut.x / rad;
    float f = fract(phase), far = f > .5 ? min(f - .5, 1. - f) : -min(f, .5 - f);
    float wide = px * length(g) / .0145 / max(.35, abs(ray.z * turn[2].z));
    float share = mix(clamp(far / max(wide, .001) + .5, 0., 1.), .5, smoothstep(.6, 1.2, wide));
    vec2 slope = g * .80 * k;
    vec3 na = turn * normalize(vec3(-slope * flip, side)), nb = turn * normalize(vec3(slope * flip, side));
    light += waves * mix(shine(nb, ray, .93, .1), shine(na, ray, .93, .1), share);
  }
  if (waves < 1.) {
    vec2 slope = (s.xy * 2. - 1.) * 1.5;
    // The rim is a low dome, so light rolls across it.
    slope += out1 * clamp((rad - .969) / .028, -1.2, 1.2) * -.75 * step(.944, rad);
    float ink = max(smoothstep(.726, .73, rad) * smoothstep(.942, .938, rad), smoothstep(.283, .279, rad));
    float tone = mix(.9, mix(.03, .9, s.z), ink), rough = mix(.13, mix(.24, .36, s.z), ink);
    light += (1. - waves) * shine(turn * normalize(vec3(-slope * flip, side)), ray, tone, rough);
  }

  // The reeded edge.
  float a = atan(he.y, he.x) * 180., fine = smoothstep(.03, .006, px);
  vec2 out2 = normalize(he.xy), along = vec2(-out2.y, out2.x);
  float rim = shine(turn * normalize(vec3(out2 + along * sin(a) * .7 * fine, he.z / HALF * .3)), ray, .82, .2) * (1. - .35 * fine * (.5 - .5 * cos(a)));

  float body = max(face, edge * (1. - face));
  light = mix(rim, light, face) * 1.21;
  light = light < .76 ? light : 1. - .0576 / (light - .52);
  light = light < .0031 ? light * 12.92 : 1.055 * pow(light, 1. / 2.4) - .055;
  o = vec4(vec3(light) * body, body);
}`;

export type Pose = {
  /** Radians: nod towards the viewer, turn about the upright, roll. */
  nod: number;
  turn: number;
  roll?: number;
  /** Radius against half the canvas. */
  scale?: number;
};

export type Metal = { strike(name: string): void; draw(pose: Pose): void; resize(size: number): void; stop(): void };

// Null where there is no WebGL 2: the drawn coin (components/brand/Coin) stays.
export function metal(canvas: HTMLCanvasElement | OffscreenCanvas, { name, detail, font }: { name: string; detail: number; font: string }): Metal | null {
  const gl = canvas.getContext("webgl2", { alpha: true, premultipliedAlpha: true, antialias: false, preserveDrawingBuffer: true }) as WebGL2RenderingContext | null;
  if (!gl) return null;

  const program = (fragment: string) => {
    const made = gl.createProgram();
    for (const [kind, source] of [[gl.VERTEX_SHADER, QUAD], [gl.FRAGMENT_SHADER, fragment]] as const) {
      const shader = gl.createShader(kind)!;
      gl.shaderSource(shader, source);
      gl.compileShader(shader);
      gl.attachShader(made, shader);
    }
    gl.bindAttribLocation(made, 0, "at");
    gl.linkProgram(made);
    if (!gl.getProgramParameter(made, gl.LINK_STATUS)) {
      const why = gl.getAttachedShaders(made)?.map((shader) => gl.getShaderInfoLog(shader)).join("\n");
      throw new Error(why || "the coin's program did not link");
    }
    return made;
  };
  let bevel: WebGLProgram, coin: WebGLProgram;
  try {
    bevel = program(SLOPES);
    coin = program(COIN);
  } catch (error) {
    console.warn("coin:", error);
    return null;
  }

  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
  gl.enableVertexAttribArray(0);
  gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);

  const texture = (smallest: number) => {
    const made = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, made);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, smallest);
    return made;
  };
  const die = texture(gl.LINEAR);
  const slopes = texture(gl.LINEAR_MIPMAP_LINEAR);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, detail, detail, 0, gl.RGBA, gl.UNSIGNED_BYTE, null);
  const sharp = gl.getExtension("EXT_texture_filter_anisotropic");
  if (sharp) gl.texParameterf(gl.TEXTURE_2D, sharp.TEXTURE_MAX_ANISOTROPY_EXT, 8);
  const frame = gl.createFramebuffer();
  gl.bindFramebuffer(gl.FRAMEBUFFER, frame);
  gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, slopes, 0);

  const place = Object.fromEntries(["turn", "view", "cut"].map((key) => [key, gl.getUniformLocation(coin, key)]));
  const drawing = document.createElement("canvas");
  const strike = (next: string) => {
    drawDie(drawing, next, detail, font);
    gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, true);
    gl.bindTexture(gl.TEXTURE_2D, die);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, drawing);
    gl.bindFramebuffer(gl.FRAMEBUFFER, frame);
    gl.viewport(0, 0, detail, detail);
    gl.useProgram(bevel);
    gl.uniform1f(gl.getUniformLocation(bevel, "px"), 1 / detail);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    gl.bindTexture(gl.TEXTURE_2D, slopes);
    gl.generateMipmap(gl.TEXTURE_2D);
    gl.useProgram(coin);
    const { petals, twist } = dieFor(next.trim() || "Your shop");
    gl.uniform2f(place.cut, petals, twist);
  };
  strike(name);

  return {
    strike,
    resize(size) {
      if (canvas.width !== size) canvas.width = canvas.height = size;
    },
    draw({ nod, turn, roll = 0, scale = 0.9 }) {
      gl.viewport(0, 0, canvas.width, canvas.height);
      gl.uniformMatrix3fv(place.turn, false, turned(nod, turn, roll));
      gl.uniform4f(place.view, 0, 0, scale, canvas.width / canvas.height);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
    },
    stop: () => gl.getExtension("WEBGL_lose_context")?.loseContext(),
  };
}

// Roll first, then nod, then turn about the upright; column by column, as WebGL reads it.
function turned(nod: number, turn: number, roll: number): Float32Array {
  const [cn, sn, ct, st, cr, sr] = [Math.cos(nod), Math.sin(nod), Math.cos(turn), Math.sin(turn), Math.cos(roll), Math.sin(roll)];
  return new Float32Array([
    ct * cr + st * sn * sr, cn * sr, -st * cr + ct * sn * sr,
    -ct * sr + st * sn * cr, cn * cr, st * sr + ct * sn * cr,
    st * cn, -sn, ct * cn,
  ]);
}
