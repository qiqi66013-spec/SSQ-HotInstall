/*
 * SSQ HotInstall WebUI · glass renderer, 2026-12-27. SPDX-License-Identifier: GPL-3.0-only AND Apache-2.0
 *
 * Rounded rectangle normals, lens profile, spectral weights and directional light
 * adapted from AndroidLiquidGlass (Backdrop), Copyright 2025 Kyant.
 * https://github.com/Kyant0/AndroidLiquidGlass/tree/28df770f7a7b4e5aec58b3a27e4e242c72739625
 * Source files: internal/Shaders.kt and effects/Lens.kt under com.kyant.backdrop.
 * Changes: AGSL to WebGL 1, texture coordinates in CSS pixels, two blur levels,
 * animated reflection, pressure response, and a JS displacement map for live DOM layers.
 * The adapted portions retain Apache-2.0. See LICENSE-Kyant-Apache-2.0.txt.
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */
'use strict';
const lensRenderer = (() => {
  const plane = $('glassPlane');
  const root = document.documentElement;
  const dock = $('tabs');
  const vs = `
    attribute vec2 corner;
    uniform vec4 surface;
    uniform vec2 view;
    varying vec2 screenPt;
    void main(){
      screenPt = surface.xy + surface.zw * corner;
      gl_Position = vec4(2.0 * screenPt / view * vec2(1.,-1.) + vec2(-1.,1.), 0., 1.);
    }`;
  const fs = `
    precision highp float;
    varying vec2 screenPt;
    uniform sampler2D diffuse;
    uniform sampler2D details;
    uniform vec4 surface;
    uniform vec4 frame;
    uniform vec3 tone;
    uniform vec3 base;
    uniform vec4 optics;
    uniform vec3 light;
    uniform vec3 finger;
    uniform float radius;
    uniform float photo;
    uniform float opacity;
    uniform float shade;
    uniform float night;
    uniform float dpi;

    float distanceToPanel(vec2 at,vec2 halfBox,float r) {
      vec2 a = abs(at) - halfBox + r;
      return length(max(a,vec2(0.))) + min(0.,max(a.x,a.y)) - r;
    }
    vec2 direction(vec2 at, vec2 halfBox, float r){
      vec2 delta=abs(at)-halfBox+r;
      vec2 v=max(delta,vec2(0.));
      if(dot(v,v)<.0001) v = delta.x>delta.y?vec2(1.,0.):vec2(0.,1.);
      return normalize(v)*sign(at);
    }
    // Seven wavelengths. The branches skip secondary taps on the flat face.
    vec3 prism(vec2 uv,vec2 stepUV) {
      vec3 c0=texture2D(details,uv).rgb;
      if(dot(abs(stepUV),vec2(1.))<.00015) return c0;
      vec3 result = c0*vec3(0.,2./7.,0.);
      result += texture2D(details,uv+stepUV).rgb*vec3(2./7.,0.,0.);
      result += texture2D(details,uv+stepUV*(2./3.)).rgb*vec3(2./7.,1./7.,0.);
      result += texture2D(details,uv+stepUV/3.).rgb*vec3(2./7.,2./7.,0.);
      result += texture2D(details,uv-stepUV/3.).rgb*vec3(0.,2./7.,1./3.);
      result += texture2D(details,uv-stepUV*(2./3.)).rgb*vec3(0.,0.,1./3.);
      result += texture2D(details,uv-stepUV).rgb*vec3(1./7.,0.,1./3.);
      return result;
    }
    void main(){
      vec2 box=surface.zw*.5;
      vec2 p=screenPt-surface.xy-box;
      float border=-distanceToPanel(p,box,radius);
      if(border < -.6/dpi) discard;
      float mask=smoothstep(-.55,.55,border*dpi);
      float d=max(border,0.);
      float shortAxis=min(box.x,box.y);
      float span=min(shortAxis*.64,12.+optics.x*.40);
      float curve=clamp(1.-d/max(1.,span),0.,1.);
      float sagitta=1.-sqrt(max(0.,1.-curve*curve));
      vec2 grad=direction(p,box,min(radius*1.5,shortAxis));
      vec2 axis=p/max(length(p),.01);
      vec2 N=normalize(grad+.22*axis+vec2(.00001));
      float force=1.+.09*finger.z*exp(-length(screenPt-finger.xy)*.009);
      vec2 bend=-N*min(optics.x,shortAxis*.96)*sagitta*force;
      vec2 uv=(screenPt-frame.xy+bend)/frame.zw;
      vec2 loc=p/box;
      float chroma=optics.z*loc.x*loc.y;
      vec3 body=tone;
      if(photo>.5) {
        vec3 mist=texture2D(diffuse,uv).rgb;
        if(curve>.01)mist=mix(mist,prism(uv,bend*chroma/frame.zw),smoothstep(.04,.98,curve));
        mist=mix(vec3(dot(mist,vec3(.21,.72,.07))),mist,1.13);
        mist=mix(mist,base,shade);
        body=mix(mist,tone,opacity*(1.-curve*curve*.60));
      } else {
        body=mix(base,tone,.31+.69*opacity);
      }
      // Fresnel reflection, two softbox lights and a narrow dark return just
      // inside the edge. The text is drawn separately by the DOM.
      vec2 rim=direction(p,box,radius);
      vec2 sun=normalize(light.xy);
      float facing=dot(rim,sun);
      float glare=pow(max(0.,facing),3.);
      float back=pow(max(0.,-facing),4.);
      float side=pow(abs(dot(rim,vec2(-sun.y,sun.x))),6.);
      float edge=exp(-d*1.7);
      float fresnel=pow(curve,5.);
      float foot=exp(-pow(abs(d-2.2)*.48,2.));
      float falloff=1.-smoothstep(0.,.81,length(screenPt-finger.xy)/185.);
      float strength=optics.y;
      float highlight=(.37+.92*glare+.74*back+.24*side)*edge;
      highlight+=fresnel*(.04+.32*glare+.15*back);
      highlight+=.11*finger.z*falloff*(.75+curve);
      highlight+=.023*(1.-loc.y)*(.35+.65*night);
      highlight+=.5*light.z*edge;
      float shadow=foot*(.03+.13*back+.08*side)+.028*curve;
      float caustic=exp(-pow(abs(d-4.0)*.46,2.))*(.025+.05*glare+.03*back);
      body*=1.-strength*shadow;
      body=mix(body,vec3(1.),clamp((highlight+caustic)*strength,0.,.96));
      body+=vec3(-.011,.002,.026)*curve*strength;
      gl_FragColor=vec4(body,mask);
    }`;
  let gl,
    program,
    locations,
    textures,
    active = false,
    disabled = false,
    frame = 0,
    quality = 1;
  let lastKey = '',
    lastSource = '',
    image = null,
    bgReady = false;
  let lastX = 0.24,
    lastY = 0.08,
    pressure = 0,
    side = 0,
    down = false;
  const cssRGB = (value) => value.split(',').map((t) => Number(t.trim()) / 255);
  const filterKeys = new WeakMap();
  const media = window.matchMedia('(prefers-reduced-motion: reduce)');
  const moving = () => prefs.motion && !media.matches;
  function compile(type, source) {
    const shader = gl.createShader(type);
    gl.shaderSource(shader, source);
    gl.compileShader(shader);
    if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(shader));
    gl.attachShader(program, shader);
    gl.deleteShader(shader);
  }
  function prepare() {
    gl = plane.getContext('webgl', {
      alpha: true,
      premultipliedAlpha: false,
      depth: false,
      stencil: false,
      antialias: false,
      preserveDrawingBuffer: false,
    });
    if (!gl) throw new Error('WebGL unavailable');
    program = gl.createProgram();
    compile(gl.VERTEX_SHADER, vs);
    compile(gl.FRAGMENT_SHADER, fs);
    gl.linkProgram(program);
    if (!gl.getProgramParameter(program, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(program));
    gl.useProgram(program);
    gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([0, 0, 1, 0, 0, 1, 1, 1]), gl.STATIC_DRAW);
    const attrib = gl.getAttribLocation(program, 'corner');
    gl.enableVertexAttribArray(attrib);
    gl.vertexAttribPointer(attrib, 2, gl.FLOAT, false, 0, 0);
    locations = {};
    for (const name of 'surface frame view base tone optics light finger opacity shade night dpi radius photo diffuse details'.split(
      ' '
    ))
      locations[name] = gl.getUniformLocation(program, name);
    textures = ['diffuse', 'details'].map((name, i) => {
      const t = gl.createTexture();
      gl.activeTexture(gl.TEXTURE0 + i);
      gl.bindTexture(gl.TEXTURE_2D, t);
      gl.uniform1i(locations[name], i);
      for (const key of [gl.TEXTURE_WRAP_S, gl.TEXTURE_WRAP_T])
        gl.texParameteri(gl.TEXTURE_2D, key, gl.CLAMP_TO_EDGE);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
      gl.texImage2D(
        gl.TEXTURE_2D,
        0,
        gl.RGBA,
        1,
        1,
        0,
        gl.RGBA,
        gl.UNSIGNED_BYTE,
        new Uint8Array([0, 0, 0, 255])
      );
      return t;
    });
    gl.clearColor(0, 0, 0, 0);
    lastKey = '';
  }
  function syncImage() {
    const src = prefs.landscape === 'photo' ? photos.wall || '' : '';
    if (src === lastSource) return;
    lastKey = '';
    lastSource = src;
    bgReady = false;
    if (!src) {
      image = null;
      if (gl && !disabled && textures)
        textures.forEach((texture, i) => {
          gl.activeTexture(gl.TEXTURE0 + i);
          gl.bindTexture(gl.TEXTURE_2D, texture);
          gl.texImage2D(
            gl.TEXTURE_2D,
            0,
            gl.RGBA,
            1,
            1,
            0,
            gl.RGBA,
            gl.UNSIGNED_BYTE,
            new Uint8Array([0, 0, 0, 255])
          );
        });
      return;
    }
    const candidate = new Image();
    candidate.onload = () => {
      if (lastSource === src) {
        image = candidate;
        bgReady = true;
        request();
      }
    };
    candidate.onerror = () => {
      if (lastSource === src) showNotice('背景图加载失败，请重新选择', true);
    };
    candidate.src = src;
  }
  function textureFrame(width, height) {
    if (!bgReady || !image) return [0, 0, width, height];
    const w = image.naturalWidth,
      h = image.naturalHeight,
      scale = (Math.max(width / w, height / h) * prefs.zoom) / 100;
    const dw = w * scale,
      dh = h * scale;
    const k = [w, h, Math.round(width), Math.round(height), prefs.imageBlur, prefs.blur, prefs.zoom].join(
      ','
    );
    if (lastKey !== k) {
      // Upload two textures only when the wallpaper, scale or blur changes.
      // Scroll and pointer frames never allocate a texture.
      const c = document.createElement('canvas'),
        ctx = c.getContext('2d', { alpha: false });
      for (let i = 0; i < 2; i++) {
        const blur = Math.hypot(
          prefs.imageBlur,
          i === 0 ? prefs.blur : Math.min(prefs.blur * 0.15, 1.25)
        );
        const resolution = Math.min(
          1,
          1536 / Math.max(w, h),
          scale * Math.min(2, 4 / Math.max(blur, 0.1))
        );
        c.width = Math.max(1, Math.round(w * resolution));
        c.height = Math.max(1, Math.round(h * resolution));
        ctx.imageSmoothingQuality = 'high';
        ctx.drawImage(image, 0, 0, c.width, c.height);
        if (blur > 0.1 && 'filter' in ctx) {
          ctx.filter = 'blur(' + Math.max(0.1, (blur * resolution) / scale) + 'px)';
          ctx.drawImage(image, 0, 0, c.width, c.height);
          ctx.filter = 'none';
        }
        gl.activeTexture(gl.TEXTURE0 + i);
        gl.bindTexture(gl.TEXTURE_2D, textures[i]);
        gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, c);
      }
      lastKey = k;
    }
    return [((width - dw) * prefs.posX) / 100, ((height - dh) * prefs.posY) / 100, dw, dh];
  }
  function drawPanels() {
    if (disabled) return;
    if (!gl) prepare();
    syncImage();
    const w = plane.clientWidth,
      h = plane.clientHeight;
    if (!w || !h) return;
    quality = Math.min(window.devicePixelRatio || 1, 2, Math.sqrt(1900000 / (w * h)));
    const pw = Math.max(1, Math.round(w * quality)),
      ph = Math.max(1, Math.round(h * quality));
    if (plane.width !== pw || plane.height !== ph) {
      plane.width = pw;
      plane.height = ph;
    }
    gl.viewport(0, 0, pw, ph);
    gl.clear(gl.COLOR_BUFFER_BIT);
    const u = locations;
    const style = getComputedStyle(root),
      base = cssRGB(style.getPropertyValue('--base'));
    const tone = cssRGB(style.getPropertyValue('--fill'));
    gl.uniform2f(u.view, w, h);
    gl.uniform3fv(u.base, base);
    gl.uniform3fv(u.tone, tone);
    gl.uniform4fv(u.frame, textureFrame(w, h));
    gl.uniform1f(u.photo, bgReady ? 1 : 0);
    gl.uniform1f(u.shade, prefs.veil / 100);
    gl.uniform1f(u.opacity, prefs.tint / 100);
    gl.uniform1f(u.dpi, quality);
    gl.uniform1f(u.night, darkNow() ? 1 : 0);
    gl.uniform4f(u.optics, prefs.strength, prefs.sheen / 78, prefs.dispersion / 100, 0);
    gl.uniform3f(
      u.light,
      -0.46 + (lastX - 0.5) * 0.93 * pressure,
      -0.89 + (lastY - 0.5) * 0.66 * pressure,
      side
    );
    gl.uniform3f(u.finger, lastX * w, lastY * h, pressure);
    for (const el of document.querySelectorAll('#screen>.surface,#moduleList>.surface')) {
      if (el.classList.contains('group') && root.classList.contains('groupWall')) continue;
      const r = el.getBoundingClientRect();
      if (r.bottom < 0 || r.top > h || !r.width || !r.height) continue;
      const rad = Math.min(
        r.width * 0.5,
        r.height * 0.5,
        parseFloat(getComputedStyle(el).borderTopLeftRadius) || 14
      );
      gl.uniform4f(u.surface, r.left, r.top, r.width, r.height);
      gl.uniform1f(u.radius, rad);
      gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
    }
    if (!root.classList.contains('refracting')) root.classList.add('refracting');
  }
  // Live content under the dock and the sheet is not a bitmap. Chromium applies
  // these distance-based displacement maps to its actual composited backdrop.
  const ns = 'http://www.w3.org/2000/svg';
  let svg;
  function mapFor(el, key, maxDepth, blur, card = false) {
    if (!el || !el.offsetHeight) return;
    const w = el.offsetWidth,
      h = el.offsetHeight,
      r = Math.min(w / 2, h / 2, parseFloat(getComputedStyle(el).borderTopLeftRadius) || 16);
    const id = 'refract-' + key;
    const shape = [w, h, r, prefs.strength, card ? prefs.dispersion : 0].join('-');
    const token = shape + '-' + blur;
    if (filterKeys.get(el) === token) return;
    filterKeys.set(el, token);
    const strength = Math.min(maxDepth, prefs.strength * (card ? 1 : 0.61), Math.min(w, h) * 0.42);
    const basic = 'blur(' + blur + 'px) saturate(135%)';
    if (!strength || (!card && !CSS.supports('backdrop-filter', 'url("#' + id + '")'))) {
      if (card) el.style.setProperty('--offsetMap', basic);
      else el.style.backdropFilter = basic;
      return;
    }
    if (!svg) {
      svg = document.createElementNS(ns, 'svg');
      svg.id = 'lensMaps';
      svg.setAttribute('width', 0);
      svg.setAttribute('height', 0);
      svg.setAttribute('aria-hidden', 'true');
      document.body.append(svg);
    }
    const old = $(id);
    const use = () => {
      if (card) el.style.setProperty('--offsetMap', basic + ' url("#' + id + '")');
      else el.style.backdropFilter = basic + ' url("#' + id + '")';
    };
    // Retain distance maps when a refresh rebuilds cards with the same shape.
    if (old && old.dataset.shape === shape) {
      use();
      return;
    }
    const c = document.createElement('canvas');
    const scale = Math.min(1, 640 / Math.max(w, h));
    c.width = Math.max(1, Math.round(w * scale));
    c.height = Math.max(1, Math.round(h * scale));
    const ctx = c.getContext('2d'),
      out = ctx.createImageData(c.width, c.height);
    const zone = Math.min(Math.min(w, h) * 0.34, 12 + strength * 0.42);
    for (let y = 0; y < c.height; y++)
      for (let x = 0; x < c.width; x++) {
        const px = (x + 0.5) / scale - w / 2,
          py = (y + 0.5) / scale - h / 2;
        const rx = Math.abs(px) - w / 2 + r,
          ry = Math.abs(py) - h / 2 + r;
        const ax = Math.max(0, rx),
          ay = Math.max(0, ry),
          len = Math.sqrt(ax * ax + ay * ay);
        const d = Math.max(0, r - len - Math.min(0, Math.max(rx, ry)));
        const t = Math.max(0, 1 - d / zone);
        const idx = 4 * (y * c.width + x);
        out.data[idx + 2] = 128;
        out.data[idx + 3] = 255;
        if (!t) {
          out.data[idx] = 128;
          out.data[idx + 1] = 128;
          continue;
        }
        const depth = 0.23 / Math.max(0.01, Math.sqrt(px * px + py * py));
        const nx = Math.sign(px) * (len ? ax / len : Number(rx >= ry)) + px * depth;
        const ny = Math.sign(py) * (len ? ay / len : Number(rx < ry)) + py * depth;
        const bend =
          (127 * (1 - Math.sqrt(Math.max(0, 1 - t * t)))) / Math.max(0.01, Math.sqrt(nx * nx + ny * ny));
        out.data[idx] = 127.5 - nx * bend;
        out.data[idx + 1] = 127.5 - ny * bend;
      }
    ctx.putImageData(out, 0, 0);
    const def = document.createElementNS(ns, 'filter');
    def.id = id;
    def.dataset.shape = shape;
    def.setAttribute('color-interpolation-filters', 'sRGB');
    def.setAttribute('x', '0%');
    def.setAttribute('y', '0%');
    def.setAttribute('width', '100%');
    def.setAttribute('height', '100%');
    def.innerHTML = `<feImage href="${c.toDataURL()}" preserveAspectRatio="none" width="${w}" height="${h}" result="slope"/>
      <feDisplacementMap in="SourceGraphic" in2="slope" scale="${strength * 2}" xChannelSelector="R" yChannelSelector="G"/>`;
    if (card && prefs.dispersion > 0) {
      // SVG fallback for WebViews without WebGL. The three independent
      // displacement passes are blended with additive arithmetic.
      const delta = prefs.dispersion / 350;
      const one = (i, ratio) => {
        const rgb = [0, 1, 2].map((n) => Number(n === i));
        const [r, g, b] = rgb;
        return `<feDisplacementMap in="SourceGraphic" in2="slope" scale="${strength * 2 * ratio}" xChannelSelector="R" yChannelSelector="G" result="move${i}"/>
          <feColorMatrix in="move${i}" type="matrix" values="${r} 0 0 0 0  0 ${g} 0 0 0  0 0 ${b} 0 0  0 0 0 1 0" result="band${i}"/>`;
      };
      def.lastElementChild.remove();
      def.insertAdjacentHTML(
        'beforeend',
        one(0, 1 + delta) +
          one(1, 1) +
          one(2, 1 - delta) +
          '<feComposite in="band0" in2="band1" operator="arithmetic" k2="1" k3="1" result="mix"/><feComposite in="mix" in2="band2" operator="arithmetic" k2="1" k3="1"/>'
      );
    }
    if (old) old.replaceWith(def);
    else svg.append(def);
    use();
  }

  // The fallback distorts a registered copy of the local photo, never
  // foreground text. Its visible rectangles share the viewport coordinates.
  let fallbackPhoto = null;
  function clearCopies() {
    if (!fallbackPhoto) return;
    for (const el of document.querySelectorAll('.opticalCopy')) {
      el.classList.remove('opticalCopy');
      filterKeys.delete(el);
      for (const k of ['--cropSize', '--cropAt', '--offsetMap']) el.style.removeProperty(k);
    }
    fallbackPhoto = null;
  }
  function copyWallpaper() {
    syncImage();
    if (!bgReady || !image) {
      clearCopies();
      return;
    }
    const w = innerWidth,
      h = innerHeight,
      scale = (Math.max(w / image.width, h / image.height) * prefs.zoom) / 100;
    const sw = image.width * scale,
      sh = image.height * scale;
    const left = ((w - sw) * prefs.posX) / 100,
      top = ((h - sh) * prefs.posY) / 100;
    fallbackPhoto = image;
    let i = 0;
    for (const el of document.querySelectorAll('#screen>.surface,#moduleList>.surface')) {
      i++;
      if (el.classList.contains('group') && root.classList.contains('groupWall')) continue;
      const r = el.getBoundingClientRect();
      if (r.bottom < -12 || r.top > h + 12 || !r.width || !r.height) continue;
      el.classList.add('opticalCopy');
      el.style.setProperty('--cropSize', sw + 'px ' + sh + 'px');
      el.style.setProperty('--cropAt', left - r.left + 'px ' + (top - r.top) + 'px');
      mapFor(el, 'photo' + i, 58, Math.hypot(prefs.imageBlur, prefs.blur * 0.53), true);
    }
  }
  function release() {
    clearCopies();
    for (const el of [dock, $('lensSelector'), $('panel')]) {
      if (!el) continue;
      el.style.removeProperty('backdrop-filter');
      filterKeys.delete(el);
    }
    if (svg) {
      svg.remove();
      svg = null;
    }
    root.classList.remove('refracting');
    plane.hidden = true;
    active = false;
    down = false;
    pressure = side = 0;
  }
  function paint() {
    frame = 0;
    if (prefs.material !== 'liquid') {
      if (active) release();
      return;
    }
    if (document.hidden) return;
    active = true;
    if (!disabled) {
      plane.hidden = false;
      try {
        drawPanels();
      } catch (e) {
        disabled = true;
        plane.hidden = true;
        root.classList.remove('refracting');
        console.info('Using glass fallback:', e.message);
      }
    }
    if (disabled) copyWallpaper();
    else clearCopies();
    mapFor(dock, 'tray', 19, Math.max(7, prefs.blur));
    mapFor($('lensSelector'), 'chip', 12, 1.5);
    if (here()) mapFor($('panel'), 'sheet', 27, prefs.modalBlur);
    if (!disabled && !down && (pressure > 0.012 || side > 0.012)) {
      pressure *= 0.78;
      side *= 0.75;
      request();
    }
  }
  function request() {
    if (!frame && (active || prefs.material === 'liquid')) frame = requestAnimationFrame(paint);
  }
  plane.addEventListener('webglcontextlost', (e) => {
    e.preventDefault();
    disabled = true;
    root.classList.remove('refracting');
    plane.hidden = true;
    request();
  });
  plane.addEventListener('webglcontextrestored', () => {
    gl = null;
    disabled = false;
    request();
  });
  if (window.ResizeObserver) {
    const watch = new ResizeObserver(request);
    for (const id of ['stage', 'panel', 'tabs']) watch.observe($(id));
  }
  window.addEventListener('resize', request);
  window.addEventListener('scroll', request, { passive: true });
  document.addEventListener('visibilitychange', request);
  document.addEventListener(
    'pointerdown',
    (e) => {
      if (!active || disabled || !moving() || here()) return;
      down = true;
      lastX = e.clientX / innerWidth;
      lastY = e.clientY / innerHeight;
      pressure = 1;
      side = 0.2;
      request();
    },
    { passive: true }
  );
  document.addEventListener(
    'pointermove',
    (e) => {
      if (!down) return;
      lastX = e.clientX / innerWidth;
      lastY = e.clientY / innerHeight;
      request();
    },
    { passive: true }
  );
  const end = () => {
    if (down) {
      down = false;
      request();
    }
  };
  window.addEventListener('pointerup', end);
  window.addEventListener('pointercancel', end);
  window.addEventListener('blur', end);
  return { request };
})();
function lenses() {
  lensRenderer.request();
}

// Keep the selector under the finger during a drag. A normal tap still uses
// the buttons so TalkBack, keyboard control and activation semantics are intact.
(() => {
  const rail = $('tabs');
  let drag = null,
    suppress = 0;
  function track(x) {
    const r = rail.getBoundingClientRect();
    rail.style.setProperty('--glint', x - r.left + 'px');
    const pad = parseFloat(getComputedStyle(rail).paddingLeft);
    const step = (r.width - 2 * pad) / 4;
    const index = clamp((x - r.left - pad) / step - 0.5, 0, 3);
    drag.index = Math.round(index);
    rail.style.setProperty('--motion', (index - page) * step + 'px');
    [...rail.querySelectorAll('button')].forEach((b, i) =>
      b.classList.toggle('hoverTab', i === drag.index)
    );
  }
  rail.addEventListener('pointerdown', (e) => {
    if (working || here() || !e.isPrimary || e.button !== 0) return;
    drag = { id: e.pointerId, x: e.clientX, index: page, moved: false };
    rail.style.setProperty('--glint', e.clientX - rail.getBoundingClientRect().left + 'px');
    rail.classList.add('gripping');
    if (e.target.closest('button')) e.target.closest('button').classList.add('hoverTab');
  });
  rail.addEventListener('pointermove', (e) => {
    if (!drag || e.pointerId !== drag.id || (!drag.moved && Math.abs(e.clientX - drag.x) < 5)) return;
    if (!drag.moved) {
      drag.moved = true;
      rail.setPointerCapture(e.pointerId);
    }
    track(e.clientX);
  });
  function finish(e) {
    if (!drag || (e.pointerId !== undefined && e.pointerId !== drag.id)) return;
    const { moved, index } = drag;
    drag = null;
    rail.classList.remove('gripping');
    rail.style.removeProperty('--motion');
    rail.style.removeProperty('--glint');
    rail.querySelectorAll('.hoverTab').forEach((n) => n.classList.remove('hoverTab'));
    if (moved && e.type === 'pointerup') {
      suppress = performance.now() + 180;
      if (!working && !here() && index !== page) navigate(index);
    }
  }
  rail.addEventListener(
    'click',
    (e) => {
      if (e.detail !== 0 && performance.now() < suppress) {
        e.preventDefault();
        e.stopPropagation();
      }
    },
    true
  );
  window.addEventListener('pointerup', finish);
  window.addEventListener('pointercancel', finish);
  window.addEventListener('blur', finish);
})();
