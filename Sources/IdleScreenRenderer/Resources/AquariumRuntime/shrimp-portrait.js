// A pixel portrait is only allocated when a living shrimp is selected.
// Static scenery is rasterized once. No stage, age or colors are written back.
function AquariumShrimpPortrait() {
  'use strict';
  const W = 512,
    H = 288,
    { sin, cos, PI, round, abs, floor, min, max, pow } = Math;
  function surface(w = W, h = H) {
    let c = document.createElement('canvas');
    c.width = w;
    c.height = h;
    return c.getContext('2d');
  }
  let g,
    bk = surface(),
    fg = surface(),
    out = surface(),
    seed = 19,
    r = () => (seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0) / 4294967296,
    pick = (a) => a[floor(r() * a.length)];
  function dot(x, y, c, w = 1, h = w) {
    g.fillStyle = c;
    g.fillRect(round(x), round(y), w, h);
  }
  function line(c, x, y, X, Y, w = 1) {
    let n = Math.ceil(Math.max(abs(x - X), abs(y - Y))) || 1;
    for (let a = 0; a <= n; a++) dot(x + ((X - x) * a) / n, y + ((Y - y) * a) / n, c, w);
  }
  function path(c, w, ...a) {
    for (let i = 2; i < a.length; i += 2) line(c, a[i - 2], a[i - 1], a[i], a[i + 1], w);
  }
  function arc(c, w, x, y, X, Y, u, v) {
    let n = Math.ceil(Math.hypot(x - u, y - v) * 1.6 + abs(y - Y) * 1.2 + 8);
    for (let i = 0; i <= n; i++) {
      let t = i / n,
        s = 1 - t;
      dot(x * s * s + 2 * X * t * s + u * t * t, y * s * s + 2 * Y * t * s + v * t * t, c, w);
    }
  }
  function glow(x, y, s, c) {
    let a = g.createRadialGradient(x, y, 0, x, y, s);
    a.addColorStop(0, c);
    a.addColorStop(1, 'transparent');
    dot(x - s, y - s, a, s * 2, s * 2);
  }
  function blob(x, y, w, h, c) {
    for (let j = -floor(h); j <= h; j++) {
      let z = round(w * Math.sqrt(1 - (j * j) / h / h));
      dot(x - z, y + j, c, 2 * z + 1, 1);
    }
  }
  function leaf(x, y, dx, dy, w, colors) {
    let a = r() * 0.9 - 0.45,
      d = Math.hypot(dx, dy),
      vx = -dy / d,
      vy = dx / d;
    for (let i = 0; i < d * 1.5; i++) {
      let k = i / (d * 1.5),
        b = Math.sin(PI * k),
        X = x + dx * k + vx * b * w * a,
        Y = y + dy * k + vy * b * w * a,
        rad = w * pow(b, 0.72) * (0.7 + k * 0.5);
      line(colors[0], X, Y, X - vx * rad, Y - vy * rad);
      line(colors[1], X, Y, X + vx * rad, Y + vy * rad);
      if (i % 2 === 0) dot(X, Y, colors[2]);
      if (k > 0.4 && i % 6 < 4) dot(X + vx * rad, Y + vy * rad, colors[2]);
    }
  }
  let plant = (x, y, len, dir, colors) => {
    let px = x,
      py = y;
    for (let i = 0; i < 10; i++) {
      const X = px + (dir * len) / 10 + (r() - 0.5) * 4,
        Y = py - len / 10;
      line(colors[0], px, py, X, Y, 2);
      let l = len * (0.09 + r() * 0.15);
      leaf(X, Y, (i % 2 ? 1 : -1) * l * 1.2, -l, l * 0.32, colors);
      px = X;
      py = Y;
    }
  };
  let floorY = (x) =>
    211 - 9 * sin((x - 130) / 72) - 0.035 * (x - 260) + 4 * sin(x * 0.049) + 2 * sin(0.103 * x);
  function forest() {
    g = bk;
    seed = 813;
    let a = g.createLinearGradient(0, 0, 0, H);
    ['#135657', '#0c4346', '#072a32', '#041619', '#020d13'].forEach((c, i) => a.addColorStop(i / 4, c));
    dot(0, 0, a, W, H);
    glow(309, -23, 280, '#88edcaad');
    glow(374, 12, 185, '#98e4b487');
    for (let i = 0; i < 76; i++) {
      let x = r() * 610 - 60;
      g.globalAlpha = 0.04 + r() * 0.14;
      leaf(x, 246, 90 * r() - 45, -80 - r() * 245, 4 + r() * 24, ['#0a3236', '#043136', '#529d79']);
    }
    g.globalAlpha = 1;
    for (let j = 0; j < 40; j++) {
      let x = r() * 520;
      plant(x, 252, 65 + r() * 107, r() - 0.5, ['#083035', '#093437', '#174d46']);
    }
    for (let i = 0; i < 34; i++) {
      let x = 280 + r() * 210,
        y = 0;
      g.globalAlpha = 0.01 + r() * 0.075;
      let a = g.createLinearGradient(0, 0, 0, 214);
      a.addColorStop(0, '#f6ffbd');
      a.addColorStop(1, '#86efb700');
      g.fillStyle = a;
      g.beginPath();
      g.moveTo(x, 0);
      let d = 1 + r() ** 3 * 30;
      g.lineTo(x + d, 0);
      g.lineTo(x + d * 2 - 144, 231);
      g.lineTo(x - 151, 231);
      g.fill();
    }
    g.globalAlpha = 1;
    for (let i = 0; i < 170; i++) {
      const x = r() * W,
        y = r() * H;
      glow(x, y, 2 + 8 * r(), '#98ffd51c');
    }
    for (let i = 0; i < 25; i++) {
      let x = r() > 0.5 ? r() * 105 : 430 + r() * 117;
      plant(x, 227, 88 + r() * 168, r() * 0.65 - 0.325, ['#062124', '#0c3635', '#1e5542']);
    }
    for (let i = 0; i < 14; i++)
      leaf(r() * 210 - 18, -12, -r() * 67, 16 + r() * 48, 24 * r() + 3, [
        '#08252a',
        '#073233',
        '#126054',
      ]);
    for (let i = 0; i < 23; i++)
      arc('#0a3a39', 1, 70 + r() * 95, -3, 76 + r() * 24, 9, 62 + r() * 114, r() * 60);
    for (let i = 0; i < 14; i++)
      leaf(490 + 50 * r(), -9, -r() * 90, 25 + r() * 20, 6 + r() * 13, [
        '#153e30',
        '#1b583b',
        '#26724b',
      ]);
    for (let i = 0; i < 18; i++) {
      let x = i % 2 ? r() * 100 : 410 + r() * 110;
      leaf(x, 242, (x > 327 ? 1 : -1) * r() * 67, -55 - r() * 112, 11 + r() * 16, [
        '#051d20',
        '#082c26',
        '#104130',
      ]);
    }
    for (let i = 0; i < 7; i++)
      plant(370 + r() * 164, 239, 36 + r() * 76, 0.32, ['#0b2c27', '#144d39', '#297049']);
    for (let x = 0; x < W; x++) {
      let y = floorY(x);
      dot(x, y, '#06151b', 1, 95);
      for (let j = 0; j < 16; j++) {
        let dy = r() * 65;
        dot(
          x,
          y + dy,
          pick(['#0b2120', '#17292b', '#0f2127', '#102d26']),
          2 + floor(r() * 9),
          2 + floor(r() * 6),
        );
      }
    }
    for (let i = 0; i < 15200; i++) {
      let x = r() * W,
        d = r() ** 2 * 44,
        y = floorY(x) + d + r() * 9 - 5,
        k = Math.min(5, Math.max(0, floor(3.6 + r() * 3.1 - d / 8 - abs(266 - x) / 110))),
        c = ['#071e20', '#10322a', '#1a5032', '#38753d', '#6e9f43', '#afd663'][k];
      dot(x, y, c, 1 + floor(r() * 4), 1 + floor(r() * 2));
    }
    for (let i = 0; i < 1020; i++) {
      let x = r() * W,
        y = floorY(x) + r() * 9,
        h = (2 + r() * 9) * (abs(x - 263) < 91 ? 0.46 : 1.25),
        d = r() * 8 - 4;
      let c = pick(['#2b6b33', '#4b9439', '#387633', '#79ad48']);
      line(c, x, y, x + d, y - h);
      dot(x + d, y - h, pick(['#7eb751', '#adc950', '#badd67']), 2, 1);
    }
    for (let i = 0; i < 145; i++) {
      let x = r() * W,
        y = floorY(x) + 27 + 52 * r(),
        rad = 3 + 12 * r();
      blob(x, y, rad, rad * 0.57, '#061619');
      blob(x, y - rad * 0.2, rad * 0.85, rad * 0.39, pick(['#0d2825', '#17322a', '#112924', '#0a201d']));
      dot(x - rad * 0.43, y - rad * 0.59, '#274234', round(rad * 0.75), 1);
    }
    g = fg;
    for (let i = 0; i < 136; i++) {
      let x = r() * W;
      leaf(
        x,
        307,
        (r() - 0.5) * 101,
        -r() * 65 - 15,
        5 + 17 * r(),
        pick([
          ['#05171a', '#0b2721', '#144332'],
          ['#0b2521', '#103829', '#205032'],
          ['#071f20', '#0a2e27', '#154a3b'],
        ]),
      );
    }
    for (let i = 0; i < 36; i++) {
      let x = r() > 0.5 ? r() * 45 : 476 + r() * 48;
      leaf(x, 300, (r() - 0.5) * 77, -65 - r() * 140, 7 + 21 * r(), ['#021017', '#051e1e', '#0d3227']);
    }
  }
  forest();
  const paint = {
    red: ['#41172a', '#792035', '#b4232d', '#ea3528', '#ff5b37', '#ff9062', '#ffd59a', '#ffecd0'],
    'blue-dream': [
      '#10132c',
      '#0c2452',
      '#0f3a8e',
      '#1165ce',
      '#249df9',
      '#53c6ff',
      '#a7edff',
      '#efffff',
    ],
    'yellow-goldenback': [
      '#532620',
      '#8b411b',
      '#c16b07',
      '#e8a014',
      '#ffcf2d',
      '#ffe964',
      '#fff1a7',
      '#fffdd9',
    ],
    'green-jade': [
      '#072023',
      '#073c35',
      '#07644d',
      '#0f955d',
      '#2fbf6b',
      '#7ee591',
      '#bdffad',
      '#f1ffdf',
    ],
    'red-rili': ['#461c30', '#85202d', '#b82630', '#ea392e', '#ff6942', '#ff956b', '#ffd39e', '#fff2d4'],
    'red-galaxy-pinto': [
      '#341225',
      '#611627',
      '#8c1423',
      '#b82223',
      '#ec4328',
      '#fe8351',
      '#ffd39e',
      '#fff2d4',
    ],
  };
  let pale = ['#304852', '#56757b', '#75979a', '#98bcb8', '#c9d9c4', '#e8edcf', '#f6f6e7', '#ffffff'];
  function animal(t, key, stage, walking, behavior, distance, feed, molt) {
    // A full step spans about a tenth of the animal's length. Stance covers
    // two thirds of each step and the shorter return stroke lifts the foot.
    const cycle = distance * 9.5;
    const rest = behavior === 'premolt' || behavior === 'recover';
    const pickPhase = t * 1.28 + 0.08 * sin(t * 2.1);
    const reach = max(0, sin(2 * PI * pickPhase)) ** 2;
    const flick = molt >= 0.8 && molt < 2.3 ? sin((PI * (molt - 0.8)) / 1.5) : 0;
    const fan = max(0, sin(t * 1.72 + sin(t * 0.56))) ** 2;
    const probe = max(0, sin(t * 1.25 + 1.1)) ** 5;
    const C = paint[key],
      B = key === 'red-rili' || key === 'red-galaxy-pinto' ? pale : C;
    const p = sin(t * 1.53 + 0.7 * sin(t * 0.57)),
      q = sin(t * 2.3 + 0.45 * sin(t * 0.83)),
      h = round(p + sin(2 * PI * cycle) * 0.7 + feed * (3 + 3 * reach)),
      ty = round(sin(t * 1.3) * 1.8 + 3 * fan - 13 * flick);
    seed = 313;
    // Back legs, swimmerets and egg fan
    for (let side of [-1, 1]) {
      for (let i = 0; i < 5; i++) {
        const phase = (cycle + 0.27 * i + (side < 0 ? 0.5 : 0)) % 1;
        const swing = max(0, (phase - 0.67) / 0.33);
        const lift = sin(PI * swing) ** 2;
        const sweep = phase < 0.67 ? 0.5 - phase / 0.67 : -0.5 + swing * swing * (3 - 2 * swing);
        const X = 238 + i * 13,
          Y = 155 + (i > 2 ? 3 : 0) + h;
        let foot = X - 31 + i * 13 + side * 5 + 16 * sweep;
        let f = floorY(foot) - 1 - 6 * lift;
        if (i === 4) {
          // The front claws take turns reaching down, then carrying food to the mouth.
          const u = (pickPhase + (side < 0 ? 0.5 : 0)) % 1;
          const scoop = 0.5 - 0.5 * cos(2 * PI * u);
          const activity = rest ? 0 : 0.21 + feed * 0.79;
          foot = 304 + side * 3 + activity * (13 * sin(2 * PI * u) + 10 * scoop);
          f = 156 + h + activity * (floorY(foot) - 158 - h) * scoop;
        }
        const knee = (X + foot) / 2 - 6 + i * 3,
          joint = (Y + f) / 2 - lift * 3;
        path(side < 0 ? C[1] : C[3], 2, X, Y, knee, joint, foot, f - 5, foot + 3, f);
        if (side > 0) {
          line(C[5], X, Y, knee, joint);
          dot(knee, joint, C[6], 3, 2);
          line(C[5], foot, f - 5, foot + 3, f);
          if (i === 4) path(C[6], 1, foot, f - 4, foot + 6, f - 6, foot + 5, f - 2);
        }
      }
      if (side < 0 && stage === 'berried')
        for (let i = 0; i < 34; i++) {
          let a = r() * PI * 2,
            d = Math.sqrt(r()),
            x = 216 + 29 * d * cos(a),
            y = 159 + 13 * d * sin(a) + q;
          blob(x, y, 4, 4, '#924124');
          blob(x, y - 1, 3, 3, pick(['#f6b731', '#ef8b27', '#ffc945']));
          dot(x - 1, y - 3, '#ffe68b', 2, 1);
        }
      for (let i = 0; i < 5; i++) {
        let x = 165 + i * 14,
          y = 157 - (i === 0 ? 0 : 5);
        const amplitude = stage === 'berried' ? 2 + 7 * fan : rest ? 0.6 : 1.7 + 3 * fan;
        const sw = sin(t * 10 - i * 0.91 + side * 0.34) * amplitude;
        path(side === 1 ? B[4] : C[1], 2, x, y, x - 3 + sw, y + 11, x - 10 + sw, y + 17);
        path(B[5], 1, x, y + 4, x + sw, y + 13, x - 9 + sw, y + 18);
      }
    }
    // Keep pigment attached to the shell as its segments move.
    seed = 705;
    // Tapered shell with pigment and a dorsal reflection
    function shell(x1, x2, top, low, palette, part) {
      for (let x = x1; x <= x2; x++) {
        seed = 131 + x * 509;
        let z = (x - x1) / (x2 - x1),
          a = round(top(z)),
          b = round(low(z));
        for (let y = a; y <= b; y++) {
          let k = (y - a) / (b - a + 1),
            v = sin(k * PI + 0.58) * 1.8 + 1.88 + 0.55 * sin(x * 0.093 + k * 4) + r() * 0.82;
          if (k < 0.11) v += 1.3;
          if (k > 0.8) v -= 0.32;
          if (r() < 0.035) v += 1.35;
          if (y === a) v = 6;
          if (y === b) v = 1;
          if (
            ([
              'red-white',
              'red-pinto',
              'black-pinto',
              'red-king-kong',
              'black-king-kong',
              'crystal-black',
            ].includes(key) &&
              ((part && sin(x * 0.146 - k) > 0.18) || (!part && x > 269 && x < 285))) ||
            (key === 'black-rili' && part && x > 145 && x < 216)
          )
            dot(x, y, pale[max(1, min(7, floor(v + 1)))]);
          else if (
            ['tangerine-tiger', 'orange-eye-blue-tiger', 'amano'].includes(key) &&
            part &&
            sin(x * 0.32 - k * 2) > 0.79
          )
            dot(x, y, C[0]);
          else if (
            key === 'red-galaxy-pinto' &&
            ((part && sin(x * 0.16 - k + 1.4) > 0.15) ||
              (!part && k < 0.65 && cos(x * 0.28 + k * 6) > 0.71) ||
              (!part && r() < 0.13))
          )
            dot(x, y, pale[max(1, min(7, floor(v + 1.25)))]);
          else dot(x, y, palette[max(0, min(7, floor(v)))]);
        }
      }
    }
    for (let i = 0; i < 4; i++) {
      let x = 92 + i * 5,
        y = 154 + i * 9 + ty;
      arc(C[1], 6, 150, 158 + ty, x + 22, y - 9, x, y);
      arc(C[3 + (i % 2)], 4, 151, 158 + ty, x + 22, y - 9, x, y);
      arc(C[5], 1, 151, 157 + ty, x + 22, y - 10, x, y);
      path(C[6], 1, x, y + 1, x + 1, y + 5, x + 8, y + 3);
    }
    let top = (x) => 112 + (x - 218) ** 2 * 0.005 + ty * max(0, (210 - x) / 80) + h,
      low = (x) => 157 + (x - 207) ** 2 * 0.0017 + ty * max(0, (210 - x) / 80) + h;
    shell(
      131,
      259,
      (z) => top(131 + 128 * z),
      (z) => low(131 + 128 * z),
      B,
      1,
    );
    seed = 915;
    for (let x of [140, 155, 173, 193, 216, 238]) {
      let y = top(x),
        l = low(x);
      arc(B[1], 2, x, y + 2, x - 3, y + 15, x + 9, l);
      arc(B[5], 1, x + 2, y + 1, x - 1, y + 15, x + 11, l - 2);
      arc(B[2], 1, x + 4, y + 5, x + 3, y + 21, x + 14, l - 4);
      for (let j = 0; j < 6; j++) {
        let u = x + 4 + r() * 9;
        dot(u, top(u) + 3 + r() * 7, B[6], 1 + floor(r() * 4), 1);
      }
    }
    // Carapace, rostrum and sensory appendages
    const face = 314;
    shell(
      231,
      face,
      (z) => 112 + h + 16 * z * z - 3 * sin(PI * z) + 12 * max(0, z - 0.8),
      (z) => 154 + h + 11 * sin(PI * z) - 9 * z ** 9,
      C,
      0,
    );
    arc(C[1], 2, 241, 114 + h, 247, 136, 232, 154 + h);
    arc(C[5], 1, 244, 114 + h, 250, 136, 235, 155 + h);
    for (let i = 0; i < 120; i++) {
      let x = 250 + r() * 51,
        y = 120 + r() * 38;
      dot(x, y, pick([C[2], C[5], C[4], C[4], C[6]]), 1 + floor(r() * 3), 1);
    }
    arc(C[6], 2, 217, 113 + h, 258, 109 + h, 297, 124 + h);
    for (let j = 0; j < 6; j++) line(C[4], 290, 123 + j + h, 332 - j * 2, 118 + j + h);
    for (let j = 0; j < 7; j++)
      line(C[6], 303 + j * 4, 122 - j * 0.6 + h, 305 + j * 4, 119 - j * 0.7 + h);
    const sweep = (rest ? 4 : 18) * probe;
    arc(C[5], 1, 306, 139 + h, 365, 96 + q * 6 + sweep * 0.42, 428 - 7 * probe, 71 + p * 14 + sweep);
    arc(C[6], 1, 310, 138 + h, 377, 98 + p * 9, 465 - 6 * probe, 119 + q * 15 + sweep * 0.5);
    arc(C[4], 1, 309, 141 + h, 370, 128 + q * 6 + feed * 18, 405, 163 + p * 12 + feed * 21);
    arc(C[5], 1, 305, 132 + h, 308, 85 + q * 5, 259, 60 + p * 9);
    arc(C[6], 1, 309, 133 + h, 297, 89 + q * 6, 222, 82 + p * 9);
    for (let i = 0; i < 4; i++) {
      let j = sin(t * (rest ? 2 : 11) + i) * (0.4 + feed);
      path(C[(i % 2) + 3], 2, 301, 148 + h, 319 + j * 3, 151 + i * 3, 316 + 6 * j, 163 + i * 3);
    }
    blob(304, 131 + h, 7, 7, C[1]);
    blob(305, 130 + h, 6, 6, '#101522');
    blob(305, 130 + h, 4, 5, key === 'orange-eye-blue-tiger' ? '#f69c23' : '#070c12');
    dot(306, 126 + h, '#fffde7', 3, 3);
    dot(302, 133 + h, '#6e6267', 2, 1);
  }
  // Build a hue ramp from the shipped sprite for every additional stock color.
  function sampleShell(key) {
    const canvas = real(key, 'adult', 0);
    const data = canvas.getContext('2d').getImageData(0, 0, 34, 20).data;
    let colors = [];
    for (let y = 6; y <= 11; y++)
      for (let x = 7; x < 24; x++) {
        const i = 4 * (34 * y + x);
        if (data[i + 3] > 48) colors.push(Array.from(data.slice(i, i + 3)));
      }
    const brightness = (a) => a[0] * 0.3 + a[1] * 0.6 + a[2] * 0.1;
    colors.sort((a, b) => brightness(a) - brightness(b));
    if (!colors.length) return pale;
    return [0, 0.06, 0.15, 0.3, 0.49, 0.68, 0.88, 0.99].map((p, j) => {
      let rgb = colors[floor(colors.length * p)].map((c) =>
        round(j < 3 ? c * (0.48 + j * 0.17) : c + (255 - c) * max(0, j - 4) * 0.14),
      );
      return 'rgb(' + rgb.join(',') + ')';
    });
  }
  let film = null;
  const glyphs = ' .:;*/o+xo#%8@';
  const atlas = surface(glyphs.length * 6, 10);
  atlas.font = 'bold 10px Menlo,monospace';
  atlas.fillStyle = '#fff';
  for (let i = 1; i < glyphs.length; i++) atlas.fillText(glyphs[i], 6 * i, 8, 6);

  function real(key, stage, n) {
    const source = AquariumShrimpVarieties.variants.includes(key)
      ? AquariumShrimpVarieties
      : AquariumPatternShrimpV2;
    return source.createSprite('shrimp', n, 'daylight', key, { stage }).canvas;
  }
  function shot(
    t,
    key,
    stage,
    view,
    light,
    walking,
    behavior,
    facing,
    distance = walking ? t * 0.12 : 0,
    feed = Number(behavior === 'graze' || behavior === 'eat'),
    molt = Infinity,
  ) {
    if (!Object.hasOwn(paint, key)) paint[key] = sampleShell(key);
    g = out;
    g.imageSmoothingEnabled = false;
    g.drawImage(bk.canvas, 0, 0);
    seed = 85;
    for (let i = 0; i < 98; i++) {
      let x = r() * W + 3 * sin(t * 0.66 + i) + t * 0.3,
        y = (r() * H - ((t * (1 + r() * 6)) % H) + H) % H;
      g.globalAlpha = 0.16 + r() * 0.54;
      dot(x % W, y, '#dbffce', r() < 0.11 ? 2 : 1);
      if (i % 8 === 2) glow(x % W, y, 5, '#bbff9999');
    }
    g.globalAlpha = 1;
    for (let i = 0; i < 9; i++) {
      let x = 50 + (i % 2) * 335 + 42 * r() + 6 * sin(i + t),
        y = 210 - ((r() * 225 + 14 * t) % 225);
      g.globalAlpha = 0.55;
      let d = 1 + floor(r() * 3);
      dot(x - d, y, '#a0e8cf', 1, d);
      dot(x + d, y, '#3ba19a', 1, d);
      dot(x - 1, y - d + 1, '#ddffda', d, 1);
      dot(x - 1, y + d, '#85b7aa', d, 1);
    }
    g.globalAlpha = 0.44;
    blob(248, 204, 104, 6, '#001e16');
    g.globalAlpha = 1;
    const scale = stage === 'juvenile' ? 0.65 : 1;
    g.save();
    // Follow the animal. Its feet supply the gait, without a periodic sideways slide.
    g.translate(252, 202);
    g.scale(facing < 0 ? -scale : scale, scale);
    g.translate(-252, -202);
    animal(t, key, stage, walking, behavior, distance, feed, molt);
    g.restore();
    g.drawImage(fg.canvas, 0, 0);
    if (light === 'off') dot(0, 0, '#020821b0', W, H);
    if (light === 'warm') {
      g.globalCompositeOperation = 'screen';
      dot(0, 0, '#d26a0e38', W, H);
      g.globalCompositeOperation = 'multiply';
      dot(0, 0, '#ffd49f', W, H);
    }
    if (light === 'moonlight') {
      g.globalCompositeOperation = 'multiply';
      dot(0, 0, '#537bc7', W, H);
      g.globalCompositeOperation = 'screen';
      glow(325, -19, 262, '#345ac975');
    }
    g.globalCompositeOperation = 'source-over';
    let a = g.createRadialGradient(266, 128, 97, 266, 128, 298);
    a.addColorStop(0, '#020e1900');
    a.addColorStop(1, '#010815b0');
    dot(0, 0, a, W, H);
    if (view === 'glyphs') {
      if (!film) film = surface(1024, 576);
      const data = g.getImageData(0, 0, W, H).data;
      film.clearRect(0, 0, 1024, 576);
      for (let y = 0; y < H; y += 5)
        for (let x = 0; x < W; x += 3) {
          const i = (y * W + x) * 4,
            l = max(data[i], data[i + 1], data[i + 2]);
          if (l >= 24)
            film.drawImage(atlas.canvas, min(13, floor(l / 18)) * 6, 0, 6, 10, x * 2, y * 2, 6, 10);
        }
      film.globalCompositeOperation = 'source-in';
      film.imageSmoothingEnabled = false;
      film.drawImage(g.canvas, 0, 0, 1024, 576);
      film.globalCompositeOperation = 'destination-over';
      film.fillStyle = '#020d12';
      film.fillRect(0, 0, 1024, 576);
      film.globalCompositeOperation = 'source-over';
      return film.canvas;
    }
    return g.canvas;
  }
  return { shot };
}
