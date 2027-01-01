"use client";

import { useEffect, useRef } from "react";
import { cn } from "@/lib/utils";

// A lamp over a still picture of one of our own 3D scenes. The picture stays what it is; this lies on top of it and adds what
// a light would: the grain of the leather and the stitches stand up as it passes, edges shine, and near things move a little
// more than far ones. It follows the pointer, or the scroll on a phone.
//
// The picture is the one the page shows already, so nothing is fetched twice. What it needs besides is which way every point
// faces (surface) and how near it is (depth), made by design/paying/surface.py. It loads after the page has settled, one
// thing a frame, draws only while something moves, and gives up where the device cannot keep up. It is not there at all with
// reduced motion, data saving, without WebGL 2 or without a graphics card.

const VERTEX = `#version 300 es
in vec2 corner; out vec2 p;
void main() { p = vec2(corner.x, -corner.y) * .5 + .5; gl_Position = vec4(corner, 0., 1.); }`;

const FRAGMENT = `#version 300 es
precision highp float;
uniform sampler2D picture, surface, depth;
uniform vec2 size, scale, offset, lamp, lean;
uniform float reach, on;
in vec2 p; out vec4 colour;
void main() {
  vec2 at = p * scale + offset;
  float near = texture(depth, at).r;
  at = clamp(at + lean * (near - .4), .001, .999);
  vec4 base = texture(picture, at);
  // Two halves in one picture: how far a point leans to the right, and below it, how far it leans up.
  vec2 half_ = vec2(at.x, at.y * .5);
  vec2 n = vec2(texture(surface, half_).r, texture(surface, half_ + vec2(0., .5)).r) * 2. - 1.;
  vec2 smooth_ = vec2(textureLod(surface, half_, 5.).r, textureLod(surface, half_ + vec2(0., .5), 5.).r) * 2. - 1.;
  float shine = texture(depth, at).b;
  vec3 face = vec3(n, sqrt(max(0., 1. - dot(n, n))));
  vec2 way = (lamp - p * size) * vec2(1., -1.);
  float falloff = exp(-dot(way, way) / (reach * reach));
  vec3 light = normalize(vec3(way, reach * .42));
  float relief = dot(n - smooth_, light.xy);
  float glint = pow(max(dot(face, normalize(light + vec3(0., 0., 1.))), 0.), 34.) * shine;
  vec3 lit = base.rgb * (1. + on * falloff * (.07 + relief * 1.8 * shine)) + on * falloff * glint * vec3(.30, .29, .26);
  colour = vec4(lit, 1.) * base.a;
}`;

type Fit = { /** How the picture fills its box: cover crops it, fill stretches it. */ fit: "cover" | "fill"; /** object-position, in shares. */ x?: number; y?: number };

// Unpacked away from the page. Handing over an <img> instead makes the browser unpack it again right there, 50 ms on a phone.
const read = async (from: string | HTMLImageElement) => {
  if (typeof from !== "string") await from.decode();
  return createImageBitmap(typeof from === "string" ? await (await fetch(from)).blob() : from, { premultiplyAlpha: "none", colorSpaceConversion: "none" });
};
const nextFrame = () => new Promise(requestAnimationFrame);
// Without a graphics card the processor draws every frame, and the page waits for it. Browsers that say so name the program.
const hasCard = (gl: WebGL2RenderingContext) => {
  const names = gl.getExtension("WEBGL_debug_renderer_info");
  return !/swiftshader|llvmpipe|software|basic render/i.test(String(gl.getParameter(names ? names.UNMASKED_RENDERER_WEBGL : gl.RENDERER)));
};

export function Lit({
  picture,
  surface,
  depth,
  fit,
  sweep = true,
  reach = 0.3,
  className,
}: {
  /** The address of the picture, or the element that shows it. */
  picture: string | (() => HTMLImageElement | null);
  surface: string;
  depth: string;
  fit: Fit;
  /** Pass over it once by itself when it arrives. */
  sweep?: boolean;
  /** How far the lamp reaches, as a share of the longer side. */
  reach?: number;
  className?: string;
}) {
  const canvas = useRef<HTMLCanvasElement>(null);

  useEffect(() => {
    const here = canvas.current;
    const saving = (navigator as Navigator & { connection?: { saveData?: boolean } }).connection?.saveData;
    if (!here || saving || matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    const over = new AbortController();
    const begin = async () => {
      const shown = typeof picture === "string" ? picture : picture();
      if (shown) await light(here, await Promise.all([shown, surface, depth].map(read)), fit, { sweep, reach }, over);
    };
    const soon = window.requestIdleCallback ?? ((work: () => void) => window.setTimeout(work, 300));
    soon(() => void begin().catch(() => {}));
    return () => over.abort();
    // eslint-disable-next-line react-hooks/exhaustive-deps -- a picture is lit once; another one is another Lit (key)
  }, [surface, depth]);

  return <canvas ref={canvas} aria-hidden className={cn("pointer-events-none absolute inset-0 size-full opacity-0 transition-opacity duration-700 data-on:opacity-100 print:hidden", className)} />;
}

// over: what ends it, from outside when the picture leaves the page, or from here when it is too much for the device.
async function light(canvas: HTMLCanvasElement, images: ImageBitmap[], { fit, x = 0.5, y = 0.5 }: Fit, { sweep, reach }: { sweep: boolean; reach: number }, over: AbortController) {
  const { signal } = over;
  if (signal.aborted) return;
  const gl = canvas.getContext("webgl2", { alpha: true, antialias: false, powerPreference: "low-power", failIfMajorPerformanceCaveat: true });
  if (!gl) return;
  signal.addEventListener("abort", () => gl.getExtension("WEBGL_lose_context")?.loseContext());
  if (!hasCard(gl)) return over.abort();
  const program = gl.createProgram();
  for (const [kind, source] of [[gl.VERTEX_SHADER, VERTEX], [gl.FRAGMENT_SHADER, FRAGMENT]] as const) {
    const shader = gl.createShader(kind);
    if (!shader) return;
    gl.shaderSource(shader, source);
    gl.compileShader(shader);
    gl.attachShader(program, shader);
  }
  gl.linkProgram(program);
  const ratio = images[0].width / images[0].height;
  for (const [unit, image] of images.entries()) {
    gl.activeTexture(gl.TEXTURE0 + unit);
    gl.bindTexture(gl.TEXTURE_2D, gl.createTexture());
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, image);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);
    gl.generateMipmap(gl.TEXTURE_2D);
    image.close();
    await nextFrame();
    if (signal.aborted) return;
  }
  // Asked only now: until the program is ready, this question would hold the page up.
  if (!gl.getProgramParameter(program, gl.LINK_STATUS)) return;
  gl.useProgram(program);
  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
  const corner = gl.getAttribLocation(program, "corner");
  gl.enableVertexAttribArray(corner);
  gl.vertexAttribPointer(corner, 2, gl.FLOAT, false, 0, 0);
  const spot = (name: string) => gl.getUniformLocation(program, name);
  ["picture", "surface", "depth"].forEach((name, unit) => gl.uniform1i(spot(name), unit));
  const at = { size: spot("size"), scale: spot("scale"), offset: spot("offset"), lamp: spot("lamp"), lean: spot("lean"), reach: spot("reach"), on: spot("on") };

  // Where things are, in shares of the box, and where they are going.
  const now = { x: -0.2, y: 0.3, leanX: 0, leanY: 0, on: 0 };
  const goal = { ...now };
  let wide = 0;
  let high = 0;
  let frame = 0;
  let last = 0;
  let seen = true;
  let sweeping = 0;
  // Whether the last frame asked for this one, and how many in a row came too late.
  let going = false;
  let late = 0;

  const measure = () => {
    wide = canvas.clientWidth;
    high = canvas.clientHeight;
    const dense = Math.min(devicePixelRatio || 1, 2, 2400 / Math.max(wide, high, 1));
    canvas.width = Math.round(wide * dense);
    canvas.height = Math.round(high * dense);
    gl.viewport(0, 0, canvas.width, canvas.height);
    const wider = ratio / (wide / high);
    const share = fit === "fill" ? [1, 1] : wider > 1 ? [1 / wider, 1] : [1, wider];
    gl.uniform2f(at.size, wide, high);
    gl.uniform2f(at.scale, share[0], share[1]);
    gl.uniform2f(at.offset, (1 - share[0]) * x, (1 - share[1]) * y);
    gl.uniform1f(at.reach, Math.max(wide, high) * reach);
  };
  const draw = (time: number) => {
    frame = 0;
    late = going && time - last > 70 ? late + 1 : 0;
    if (late === 5) return over.abort();
    const step = Math.min(time - last || 16, 50) / 1000;
    last = time;
    if (sweeping) {
      const t = Math.min((time - sweeping) / 2200, 1);
      goal.x = -0.2 + 1.35 * (1 - (1 - t) ** 2);
      goal.y = 0.3 + 0.35 * t;
      if (t === 1) {
        sweeping = 0;
        goal.on = 0;
      }
    }
    let far = 0;
    for (const key of Object.keys(now) as (keyof typeof now)[]) {
      now[key] += (goal[key] - now[key]) * (1 - Math.exp(-step * (key === "on" ? 5 : 9)));
      far = Math.max(far, Math.abs(goal[key] - now[key]));
    }
    gl.uniform2f(at.lamp, now.x * wide, now.y * high);
    gl.uniform2f(at.lean, now.leanX, now.leanY);
    gl.uniform1f(at.on, now.on);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
    going = Boolean(sweeping) || far > 0.0005;
    if (going) wake();
  };
  const wake = () => {
    if (!frame && seen && !document.hidden) frame = requestAnimationFrame(draw);
  };
  const towards = (px: number, py: number) => {
    sweeping = 0;
    goal.x = px;
    goal.y = py;
    goal.leanX = (0.5 - px) * 0.022;
    goal.leanY = (0.5 - py) * 0.016;
    goal.on = 1;
    wake();
  };
  const moved = (event: PointerEvent) => {
    if (event.pointerType === "touch" || !seen) return;
    const box = canvas.getBoundingClientRect();
    towards((event.clientX - box.left) / box.width, (event.clientY - box.top) / box.height);
  };
  const left = () => {
    goal.on = 0;
    goal.leanX = goal.leanY = 0;
    wake();
  };
  // No pointer: the lamp crosses as the page moves under it.
  const touch = matchMedia("(hover: none)").matches;
  const scrolled = () => {
    if (!seen) return;
    const box = canvas.getBoundingClientRect();
    const t = (innerHeight - box.top) / (innerHeight + box.height);
    towards(0.05 + 0.95 * t, 0.25 + 0.5 * t);
  };

  const sized = new ResizeObserver(() => {
    measure();
    wake();
  });
  const watched = new IntersectionObserver(([entry]) => {
    seen = entry.isIntersecting;
    wake();
  });
  measure();
  sized.observe(canvas);
  watched.observe(canvas);
  if (touch) addEventListener("scroll", scrolled, { passive: true, signal });
  else {
    addEventListener("pointermove", moved, { passive: true, signal });
    document.documentElement.addEventListener("pointerleave", left, { signal });
  }
  document.addEventListener("visibilitychange", wake, { signal });
  signal.addEventListener("abort", () => {
    cancelAnimationFrame(frame);
    sized.disconnect();
    watched.disconnect();
    delete canvas.dataset.on;
  });
  if (sweep) {
    sweeping = performance.now() + 250;
    goal.on = now.on = 0;
    goal.on = 1;
  }
  draw(performance.now());
  canvas.dataset.on = "";
}
