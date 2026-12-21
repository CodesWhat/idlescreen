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
    // Group moss into little shelves, leaving the feet easy to read.
    for (let i = 0; i < 3300; i++) {
      let x = r() * W,
        d = r() ** 2 * 44,
        y = floorY(x) + d + r() * 9 - 5,
        k = Math.min(5, Math.max(0, floor(3.6 + r() * 3.1 - d / 8 - abs(266 - x) / 110))),
        c = ['#071e20', '#10322a', '#1a5032', '#38753d', '#6e9f43', '#afd663'][k];
      dot(2 * floor(x / 2), 2 * floor(y / 2), c, 2 + 2 * floor(r() * 3), 2 + 2 * floor(r() * 2));
    }
    for (let i = 0; i < 315; i++) {
      let x = r() * W,
        y = floorY(x) + r() * 9,
        h = (2 + r() * 9) * (abs(x - 263) < 91 ? 0.46 : 1.25),
        d = r() * 8 - 4;
      let c = pick(['#2b6b33', '#4b9439', '#387633', '#79ad48']);
      line(c, x, y, x + d, y - h, 2);
      dot(x + d, y - h, pick(['#7eb751', '#adc950', '#badd67']), 3, 2);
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
      let x = r() > 0.5 ? r() * 30 - 8 : 490 + r() * 33;
      leaf(x, 300, (r() - 0.5) * 34, -65 - r() * 117, 7 + 15 * r(), ['#021017', '#051e1e', '#0d3227']);
    }
  }
  forest();
  // Rasterize the scenery once on a finer grid than the animal.
  const scenery = surface(W / 2, H / 2);
  for (const layer of [bk, fg]) {
    scenery.clearRect(0, 0, W / 2, H / 2);
    scenery.imageSmoothingEnabled = false;
    scenery.drawImage(layer.canvas, 0, 0, W / 2, H / 2);
    layer.clearRect(0, 0, W, H);
    layer.imageSmoothingEnabled = false;
    layer.drawImage(scenery.canvas, 0, 0, W, H);
  }
  // Eight shell tones plus ink and three accents. Color breaks and markings
  // are tied to the plates, so they don't shimmer between animation frames.
  const ink = '#130f22';
  const bands = ['#49627a', '#a3c1c5', '#fff2ce'];
  const gold = ['#91431f', '#f6a322', '#ffdf62'];
  const ramps = {
    cherry: ['#49162d', '#831f38', '#b62337', '#de3032', '#f34a32', '#ff7841', '#ffb46b', '#fff2bc'],
    wine: ['#310f28', '#621433', '#95203c', '#bb1f38', '#de3032', '#f85a3a', '#ff9160', '#ffe7ad'],
    orange: ['#4a1929', '#862d22', '#bd481e', '#e46b16', '#fb8e19', '#ffaf39', '#ffd677', '#fff5ba'],
    lemon: ['#4a2520', '#8d4718', '#bd6b0f', '#e39611', '#ffbf24', '#ffe34d', '#fff48e', '#fffdd9'],
    blue: ['#101633', '#152958', '#1e4694', '#2268c1', '#3193ed', '#4fbff2', '#90e6ff', '#e0ffff'],
    navy: ['#0d1230', '#152453', '#193981', '#1c54b0', '#277ed7', '#47aef8', '#80e3ff', '#e6ffff'],
    jade: ['#072023', '#093a34', '#09604a', '#118359', '#22b969', '#60df88', '#a3fca4', '#ecffcf'],
    frost: ['#192944', '#28517a', '#487fba', '#60b1df', '#94d6ed', '#c4e8f2', '#e9f3fc', '#fffefa'],
    pearl: ['#283548', '#446073', '#708995', '#9eafb1', '#bbcfca', '#d3e3da', '#eef5e8', '#fffdf0'],
    honey: ['#502e31', '#915336', '#bc804c', '#daaa66', '#f2ce84', '#fbe3a9', '#fff1c5', '#fffde3'],
    amano: ['#273037', '#445053', '#677465', '#8c9979', '#acb48c', '#cbd3a0', '#e4eab9', '#fff9d2'],
    onyx: ['#101123', '#1a2030', '#252c42', '#323d50', '#47556b', '#66788a', '#a7bbb9', '#f2f3d9'],
    cocoa: ['#201228', '#371c2b', '#532537', '#743533', '#944a38', '#bb7448', '#dbab7c', '#ffe3ad'],
  };
  const colors = {
    red: 'cherry',
    'red-rili': 'cherry',
    'red-white': 'cherry',
    'red-king-kong': 'wine',
    'red-pinto': 'wine',
    'red-galaxy-pinto': 'wine',
    orange: 'orange',
    'orange-rili': 'orange',
    'tangerine-tiger': 'orange',
    yellow: 'lemon',
    'yellow-goldenback': 'lemon',
    blue: 'blue',
    'blue-dream': 'navy',
    'orange-eye-blue-tiger': 'navy',
    'blue-bolt': 'frost',
    'green-jade': 'jade',
    'golden-bee': 'honey',
    snowball: 'pearl',
    amano: 'amano',
    'chocolate-black-rose': 'cocoa',
    'black-king-kong': 'onyx',
    'crystal-black': 'onyx',
    'black-rili': 'onyx',
    'black-pinto': 'onyx',
  };
  const sprite = surface(168, 96);
  // Tail fan to rostrum spans columns 20–115. Each contour is a list of
  // [last column, row] runs, kept independent of the lighting and backdrop.
  const back = [
    [36, 51],
    [39, 49],
    [42, 47],
    [46, 45],
    [49, 43],
    [53, 41],
    [58, 39],
    [64, 37],
    [72, 36],
    [86, 35],
    [94, 36],
    [99, 37],
    [103, 38],
    [106, 40],
    [108, 42],
    [109, 44],
  ];
  const belly = [
    [36, 56],
    [40, 55],
    [45, 54],
    [50, 53],
    [56, 52],
    [64, 51],
    [71, 52],
    [79, 53],
    [85, 54],
    [94, 55],
    [99, 54],
    [103, 52],
    [106, 50],
    [108, 48],
    [109, 46],
  ];
  const contour = (steps) =>
    Array.from({ length: 76 }, (_, i) => steps.find(([end]) => end >= i + 34)[1]);
  const ridge = contour(back),
    underside = contour(belly);
  const seams = [41, 48, 56, 65, 75, 85];
  function animal(t, key, stage, behavior, distance, feed, molt, sign, scale) {
    const C = ramps[colors[key]] || ramps.cherry;
    const cycle = distance * 9.5,
      rest = behavior === 'premolt' || behavior === 'recover';
    const pickPhase = t * 1.28 + 0.08 * sin(t * 2.1),
      reach = max(0, sin(2 * PI * pickPhase)) ** 2;
    const flick = molt >= 0.8 && molt < 2.3 ? sin((PI * (molt - 0.8)) / 1.5) : 0;
    const fan = max(0, sin(t * 1.72 + sin(t * 0.56))) ** 2;
    const probe = max(0, sin(t * 1.25 + 1.1)) ** 5;
    const breath = sin(t * 1.53 + 0.7 * sin(t * 0.57)),
      sway = sin(t * 2.3 + 0.45 * sin(t * 0.83));
    const nod = round(0.42 * breath + 0.26 * sin(2 * PI * cycle) + feed * (1 + reach));
    const tail = round(0.66 * sin(t * 1.3) + fan - 5 * flick);
    const rise = (x) => round(tail * max(0, (61 - x) / 27) + nod * max(0, (x - 70) / 39));
    const ground = (x) => round(68 + (floorY(252 + sign * (x - 84) * scale) - 204) / scale);
    const stripe = key === 'red-white' || key === 'crystal-black';
    const pinto = key.endsWith('pinto'),
      rili = key.endsWith('rili');
    const tiger = key.endsWith('tiger'),
      king = key.endsWith('king-kong');
    const accent = rili || pinto || stripe || king || key === 'blue-bolt' ? bands : gold;

    // Each leg has a planted stance and a shorter return stroke. Front claws
    // alternate between the substrate and the mouth while feeding.
    for (const side of [-1, 1]) {
      const far = side < 0;
      for (let i = 0; i < 5; i++) {
        const phase = (cycle + 0.27 * i + (far ? 0.5 : 0)) % 1;
        const swing = max(0, (phase - 0.67) / 0.33),
          lift = sin(PI * swing) ** 2;
        const sweep = phase < 0.67 ? 0.5 - phase / 0.67 : -0.5 + swing * swing * (3 - 2 * swing);
        const x = 79 + i * 5,
          y = 51 + nod;
        let toe = round(x - 11 + i * 5 + side * 2 + 6 * sweep),
          end = ground(toe) - round(2 * lift);
        if (i === 4) {
          const u = (pickPhase + (far ? 0.5 : 0)) % 1;
          const scoop = 0.5 - 0.5 * cos(2 * PI * u),
            activity = rest ? 0 : 0.24 + feed * 0.76;
          toe = round(104 + side * 2 + activity * (4 * sin(2 * PI * u) + 3 * scoop));
          end = round(54 + nod + activity * (ground(toe) - 54 - nod) * scoop);
        }
        const knee = round((x + toe) / 2 - 3 + i),
          joint = round((y + end) / 2 - lift);
        path(C[far ? 1 : 2], 2, x, y, knee, joint, toe, end - 2);
        path(C[far ? 2 : 5], 1, x, y, knee, joint, toe, end - 2, toe + 1, end);
        if (!far) {
          dot(knee, joint, C[6], 2);
          if (i === 4) path(C[6], 1, toe, end - 2, toe + 3, end - 3, toe + 2, end - 1);
          else dot(toe + 1, end, C[6], 2);
        }
      }
      if (far && stage === 'berried') {
        for (let row = 0; row < 3; row++) {
          for (let i = 0; i < 6 - row; i++) {
            const x = 57 + 4 * i + row * 2,
              y = 52 + row * 3 + round(sway * 0.6 + sin(i + 0.9 * t) * 0.6);
            dot(x, y, accent[0], 4, 4);
            dot(x + 1, y, accent[1], 2, 3);
            dot(x, y + 1, accent[1], 3);
            dot(x + 1, y, accent[2]);
          }
        }
      }
      for (let i = 0; i < 5; i++) {
        const x = 51 + i * 5,
          y = 51 + rise(x);
        const amp = stage === 'berried' ? 1 + 2 * fan : rest ? 0.3 : 0.65 + 1.2 * fan;
        const tip = round(x - 3 + amp * sin(t * 10 - i * 0.91 + side * 0.34));
        path(C[far ? 1 : 3], 2, x, y, tip + 2, y + 4, tip, y + 6);
        if (!far) path(C[5], 1, x, y + 1, tip + 2, y + 4, tip, y + 6);
      }
    }

    // Three separate blades of the tail fan.
    for (let i = 0; i < 3; i++) {
      const x = 20 + 2 * i,
        y = 51 + i * 6 + tail + round(flick * (i - 1));
      const bend = y - 1 - i;
      path(C[0], 4, 35, 52 + tail, 27 + i, bend, x, y);
      path(C[3], 3, 35, 52 + tail, 27 + i, bend, x, y);
      path(C[5], 1, 36, 52 + tail, 27 + i, bend, x, y);
      dot(x, y, C[6], 3);
      dot(x, y + 2, C[2], 3);
    }
    // Stepped bands, a small checker transition and a broken dorsal highlight.
    // No per-frame noise or continuous gradients inside the animal.
    for (let x = 34; x <= 109; x++) {
      const top = ridge[x - 34] + rise(x),
        bottom = underside[x - 34] + rise(x);
      for (let y = top; y <= bottom; y++) {
        const down = y - top,
          up = bottom - y,
          height = bottom - top;
        const u = x - floor(down / 5);
        const seam = seams.includes(u);
        const rim = seams.includes(u - 1);
        const white =
          (rili && u >= 48 && u < 76) ||
          (stripe && ((u >= 42 && u < 52) || (u >= 63 && u < 76) || (u >= 88 && u < 97))) ||
          (king && (u < 40 || (u >= 60 && u < 66))) ||
          (pinto && ((u < 77 && u % 14 < 6) || (x > 82 && x < 101 && down < 4))) ||
          (key === 'blue-bolt' && u < 58);
        let k = up < 3 ? 1 : up < 5 ? 2 : down <= 3 ? 5 : down < height * 0.56 ? 4 : 3;
        if (up === 5 && (x + down) % 2 === 0 && x % 11 < 5) k = 2;
        if (down === 1) k = x % 14 < 10 || key === 'yellow-goldenback' ? 6 : 5;
        if (key === 'yellow-goldenback' && down === 2) k = 7;
        if (seam) k = down < 4 ? 3 : 1;
        if (rim && down > 2 && up > 3) k = down < 5 ? 6 : 4;
        if (tiger && down > 1 && down < height - 3 && (x + floor(down / 3)) % 10 < 2) k = 1;
        if (key === 'amano' && up === 6 && x % 7 < 3) k = 1;
        let color = white ? accent[k < 3 ? 0 : k < 5 ? 1 : 2] : C[k];
        if (up === 0 || down === 0 || x === 109) color = down === 0 && x < 99 ? C[1] : C[0];
        dot(x, y, color);
      }
    }
    for (const [x, y, w] of [
      [49, 3, 2],
      [57, 2, 3],
      [67, 1, 5],
      [78, 2, 4],
      [87, 2, 5],
      [95, 3, 3],
    ]) {
      dot(x, ridge[x - 34] + y + rise(x), C[7], w);
    }
    for (const [x, y] of [
      [89, 43],
      [93, 45],
      [94, 43],
      [97, 47],
      [100, 44],
      [85, 41],
    ]) {
      dot(x, y + rise(x), key === 'red-galaxy-pinto' ? bands[2] : C[5], 2);
    }

    // Rostrum, articulated feelers and a single bright glint in the eye.
    const h = nod,
      scan = round((rest ? 1 : 6) * probe);
    path(C[1], 2, 104, 42 + h, 112, 40 + h, 114, 40 + h);
    path(C[6], 1, 103, 41 + h, 111, 39 + h, 115, 39 + h);
    dot(110, 38 + h, C[6]);
    dot(113, 38 + h, C[6]);
    arc(
      C[5],
      1,
      106,
      44 + h,
      123,
      31 + round(sway * 2),
      145 - round(3 * probe),
      24 + round(breath * 4) + scan,
    );
    arc(
      C[6],
      1,
      107,
      45 + h,
      130,
      34 + round(breath * 3),
      158 - round(2 * probe),
      39 + round(sway * 5 + scan / 2),
    );
    arc(
      C[4],
      1,
      108,
      47 + h,
      129,
      42 + round(sway * 2 + feed * 6),
      140,
      54 + round(breath * 4 + feed * 6),
    );
    arc(C[5], 1, 106, 42 + h, 103, 29 + round(sway * 2), 86, 20 + round(breath * 3));
    for (let i = 0; i < 3; i++) {
      const j = round(sin(t * (rest ? 2 : 11) + i) * (0.5 + feed));
      path(C[i + 3], 1, 101, 50 + h, 108 + j, 51 + i + h, 109 + j, 54 + i + h);
    }
    dot(102, 39 + h, ink, 4, 6);
    dot(101, 40 + h, ink, 6, 4);
    dot(102, 40 + h, key === 'orange-eye-blue-tiger' ? gold[1] : C[0], 4, 3);
    if (key !== 'orange-eye-blue-tiger') dot(102, 41 + h, ink, 4, 3);
    else dot(103, 41 + h, ink, 2, 2);
    dot(104, 40 + h, C[7], 2);
    dot(105, 41 + h, C[7]);
    dot(102, 43 + h, C[5]);
  }
  let film = null;
  const glyphs = ' .:;*/o+xo#%8@';
  const atlas = surface(glyphs.length * 6, 10);
  atlas.font = 'bold 10px Menlo,monospace';
  atlas.fillStyle = '#fff';
  for (let i = 1; i < glyphs.length; i++) atlas.fillText(glyphs[i], 6 * i, 8, 6);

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
    // Composite integer multiples of the same grid for adults and young.
    // Shade the water separately so the vignette never adds new shell tones.
    if (light === 'moonlight') {
      g.globalCompositeOperation = 'screen';
      glow(325, -19, 262, '#345ac975');
      g.globalCompositeOperation = 'source-over';
    }
    const vignette = g.createRadialGradient(266, 128, 97, 266, 128, 298);
    vignette.addColorStop(0, '#020e1900');
    vignette.addColorStop(1, '#010815b0');
    dot(0, 0, vignette, W, H);
    const scale = stage === 'juvenile' ? 2 : 3,
      sign = facing < 0 ? -1 : 1;
    g.drawImage(fg.canvas, 0, 0);
    g = sprite;
    g.clearRect(0, 0, 168, 96);
    animal(t, key, stage, behavior, distance, feed, molt, sign, scale);
    g = out;
    g.save();
    g.translate(252, 204);
    g.scale(sign, 1);
    g.drawImage(sprite.canvas, -84 * scale, -68 * scale, 168 * scale, 96 * scale);
    g.restore();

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
      dot(0, 0, '#345ac92a', W, H);
    }
    g.globalCompositeOperation = 'source-over';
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
