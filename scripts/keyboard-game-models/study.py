from math import sin, cos, radians
from mathutils import Vector as V, Matrix
from shapes import (
    WHITE,
    GREEN,
    PURPLE,
    ORANGE,
    BLUE,
    INK,
    UMBER,
    OCEAN,
    verts,
    faces,
    colors,
    points,
    face,
    loft,
    polygon,
    box,
    rings_z,
    angles,
    tube,
    spike,
    start,
    finish,
    mark_eye,
)


def whale():
    start()
    # A blunt bow, long narrowing caudal peduncle, and broad, notched flukes.
    profile = [
        (-2.24, 0.54, 0.07, 0.40),
        (-2.02, 0.92, 0.06, 0.77),
        (-1.41, 1.14, 0.07, 1.02),
        (-0.59, 1.14, 0.06, 1.06),
        (0.41, 0.89, -0.03, 0.85),
        (1.33, 0.48, -0.08, 0.46),
        (1.98, 0.26, 0.19, 0.24),
        (2.34, 0.22, 0.72, 0.15),
    ]
    body = [
        [(w * sin(t), y, z + h * cos(t)) for t in angles(10)] for y, w, z, h in profile
    ]
    loft(
        body,
        lambda i, j: WHITE if 3 <= j <= 6 else BLUE,
        ends=(BLUE, BLUE),
    )
    for s in (-1, 1):
        # Upturned, swept tips so the notch reads at a shallow angle too.
        fluke = [
            (s * x, y, z)
            for x, y, z in [
                (-0.085, 2.21, 0.65),
                (0.46, 2.02, 0.85),
                (1.06, 2.247, 1.09),
                (1.385, 2.689, 1.479),
                (1.118, 2.722, 1.128),
                (0.45, 2.87, 0.94),
                (0.035, 2.61, 0.73),
            ]
        ]
        spike(fluke, (s * 0.54, 2.32, 1.20), BLUE)
        fin = [
            (s * x, y, z)
            for x, y, z in [
                (0.81, -1.05, -0.14),
                (1.24, -0.98, -0.17),
                (1.91, 0.11, -0.83),
                (1.95, 0.51, -1.04),
                (1.51, 0.49, -0.76),
                (0.82, -0.2, -0.30),
            ]
        ]
        polygon(fin, (0, 0, 0.18), OCEAN)

        def eye(x, y, z, w, h, c):
            pts = [
                (s * (x + dx), y + dx * 0.18, z + dz)
                for dx, dz in [
                    (-w, 0),
                    (-w * 0.62, h),
                    (w * 0.72, h),
                    (w, 0.1 * h),
                    (w * 0.55, -h),
                    (-w * 0.63, -h),
                ]
            ]
            spike(pts, (s * (x - 0.23), y + 0.20, z), c)

        eye(0.431, -2.279, 0.177, 0.201, 0.194, WHITE)
        mark_eye()
        eye(0.436, -2.309, 0.175, 0.136, 0.145, INK)
        # Split plume above the blowhole.
        tube(
            [
                (s * 0.052, -0.88, 1.02, 0.083),
                (s * 0.114, -0.90 + s * 0.12, 1.51, 0.105),
                (s * 0.41, -0.90 + s * 0.32, 1.78, 0.116),
                (s * 0.79, -0.88 + s * 0.48, 1.62, 0.06),
            ],
            4,
            WHITE,
            axis=(0, 1, 0),
        )
        y = -0.88 + s * 0.48
        spike(
            [
                (s * 0.73, y, 1.38),
                (s * 0.89, y + 0.13, 1.31),
                (s * 1.03, y, 1.38),
                (s * 0.89, y - 0.13, 1.30),
            ],
            (s * 0.82, y, 1.60),
            BLUE,
        )
    tube(
        [
            (0, -0.88, 1.055, 0.118),
            (-0.097, -0.842, 1.588, 0.14),
            (-0.423, -0.648, 1.97, 0.121),
            (-0.67, -0.48, 1.87, 0.07),
        ],
        3,
        WHITE,
        axis=(0.54, 0.84, 0),
    )
    tube(
        [
            (-0.98, -1.78, -0.056, 0.059),
            (-0.85, -2.052, -0.114, 0.068),
            (-0.46, -2.261, -0.220, 0.06),
            (0.46, -2.261, -0.220, 0.06),
            (0.85, -2.052, -0.114, 0.068),
            (0.98, -1.78, -0.056, 0.059),
        ],
        4,
        INK,
        axis=(0, 0, 1),
    )
    polygon(
        [(-0.055, 0.08, 0.7), (-0.055, 0.78, 1.01), (-0.055, 0.75, 0.52)],
        (0.11, 0, 0),
        BLUE,
    )
    # Bend the tail away from the plume, leaving the face nearly head-on.
    for v in verts:
        if v.y > 0:
            v.x += 0.217 * v.y**2
    finish("whale", 31, 9)


def cat():
    start()
    # Sitting tabby, separate forelegs and an upright hook in the tail.
    loft(
        rings_z(
            [
                (0, 0.13, -1.38, 0.65, 0.72),
                (0, 0.12, -0.85, 0.75, 0.80),
                (0, -0.06, -0.06, 0.61, 0.55),
                (0, -0.14, 0.43, 0.49, 0.48),
            ],
            7,
        ),
        lambda i, j: WHITE if j in (0, 6) else ORANGE,
        ends=(ORANGE, ORANGE),
    )
    loft(
        rings_z(
            [
                (0, -0.42, 0.13, 0.47, 0.52),
                (0, -0.36, 0.53, 0.89, 0.75),
                (0, -0.31, 1.13, 0.80, 0.73),
                (0, -0.25, 1.37, 0.52, 0.52),
            ],
            10,
            0.5,
        ),
        lambda i, j: WHITE if i == 0 and j in (8, 9, 0) else ORANGE,
        ends=(WHITE, ORANGE),
    )
    for s in (-1, 1):
        spike(
            [
                (s * 0.135, -0.74, 1.24),
                (s * 0.795, -0.54, 0.837),
                (s * 0.66, -0.08, 0.841),
                (s * 0.22, 0.04, 1.18),
            ],
            (s * 0.868, -0.42, 1.984),
            ORANGE,
        )
        spike(
            [
                (s * 0.351, -0.736, 1.307),
                (s * 0.72, -0.613, 1.151),
                (s * 0.803, -0.507, 1.789),
            ],
            (s * 0.63, -0.43, 1.323),
            UMBER,
        )
        loft(
            rings_z(
                [
                    (s * 0.62, 0.10, -1.44, 0.38, 0.68),
                    (s * 0.68, 0.07, -0.89, 0.435, 0.63),
                    (s * 0.57, 0.11, -0.56, 0.21, 0.30),
                ],
                4,
                0.5,
            ),
            ORANGE,
        )
        loft(
            rings_z(
                [
                    (s * 0.304, -0.628, -1.33, 0.274, 0.285),
                    (s * 0.36, -0.48, -0.295, 0.287, 0.32),
                    (s * 0.305, -0.30, 0.032, 0.152, 0.17),
                ],
                4,
                0.5,
            ),
            ORANGE,
        )
        loft(
            rings_z(
                [
                    (s * 0.31, -0.76, -1.46, 0.29, 0.38),
                    (s * 0.31, -0.76, -1.21, 0.23, 0.29),
                ],
                5,
                0.5,
            ),
            WHITE,
        )

        def mask(x, y, z, shape, c):
            spike(
                [(s * (x + dx), y + 0.40 * dx, z + dz) for dx, dz in shape],
                (s * (x - 0.08), y + 0.20, z),
                c,
            )

        mask(
            0.367,
            -1.045,
            0.864,
            [
                (-0.174, 0.120),
                (0.154, 0.131),
                (0.192, -0.052),
                (0.026, -0.181),
                (-0.167, -0.106),
            ],
            GREEN,
        )
        mark_eye()
        mask(
            0.367,
            -1.086,
            0.864,
            [
                (-0.087, 0.059),
                (0.004, 0.106),
                (0.096, 0.054),
                (0.083, -0.068),
                (0, -0.118),
                (-0.079, -0.061),
            ],
            INK,
        )
        for i in (0, 1):
            z = 0.591 - i * 0.136
            outer = 0.731 - i * 0.4
            polygon(
                [
                    (s * 0.31, -1.084, z - 0.031),
                    (s * 0.31, -1.084, z + 0.040),
                    (s * 1.143, -0.995, outer + 0.020),
                    (s * 1.143, -0.995, outer - 0.018),
                ],
                (0, 0.127, 0),
                WHITE,
            )
    spike(
        [(-0.154, -1.13, 0.678), (0.154, -1.13, 0.678), (0, -1.19, 0.49)],
        (0, -0.98, 0.60),
        INK,
    )
    tube(
        [
            (0, 0.55, -1.11, 0.22),
            (0.61, 1.00, -1.06, 0.23),
            (1.18, 0.87, -0.79, 0.219),
            (1.54, 0.67, -0.26, 0.20),
            (1.60, 0.56, 0.39, 0.20),
            (1.438, 0.52, 0.972, 0.19),
            (1.089, 0.50, 0.926, 0.168),
        ],
        4,
        lambda i, j: UMBER if i in (2, 4) else (WHITE if i == 5 else ORANGE),
        axis=(0, 1, 0),
        ends=(ORANGE, WHITE),
    )
    finish("cat", 12, 8)


def ball():
    start()
    tilt = Matrix.Rotation(radians(-42), 3, "Y") @ Matrix.Rotation(radians(24), 3, "X")
    rows = [
        [tilt @ V((sin(t) * cos(el), -cos(t) * cos(el), sin(el))) for t in angles(16)]
        for el in map(radians, [-78, -60, -40, -20, 0, 20, 40, 60, 78])
    ]
    gores = (ORANGE, WHITE, BLUE, WHITE, GREEN, WHITE, PURPLE, WHITE)
    loft(
        rows,
        lambda i, j: gores[j // 2],
        ends=(BLUE, BLUE),
    )
    finish("ball", -48, 17)


def apple():
    start()
    profile = [
        (-0.89, 0.25, 0.03),
        (-0.943, 0.56, -0.038),
        (-0.66, 0.82, -0.006),
        (0.106, 1.094, 0.014),
        (0.53, 1.038, 0.025),
        (0.76, 0.80, 0.17),
        (0.80, 0.53, 0.188),
        (0.67, 0.23, 0.04),
        (0.59, 0.092, 0),
    ]
    rings = [
        [(r * sin(t), -r * cos(t), z - d * cos(2 * t)) for t in angles(12)]
        for z, r, d in profile
    ]
    loft(
        rings,
        GREEN,
    )
    # Inset the white glint into a facet of the skin so it vanishes on the horizon.
    panel = 3 * 12 + 10
    a, b, c, d = faces.pop(panel)
    del colors[panel]

    def skin(u, v):
        low = verts[a].lerp(verts[b], u)
        high = verts[d].lerp(verts[c], u)
        return low.lerp(high, v)

    inner = points(
        [skin(0.39, 0.34), skin(0.70, 0.34), skin(0.93, 0.938), skin(0.62, 0.938)]
    )
    outer = [a, b, c, d]
    for i in range(4):
        face([outer[i - 1], outer[i], inner[i], inner[i - 1]], GREEN)
    face(inner, WHITE)
    tube(
        [(0, 0, 0.55, 0.10), (-0.08, 0, 1.12, 0.088), (-0.21, 0.02, 1.49, 0.080)],
        6,
        UMBER,
    )
    leaf = [
        (-0.105, 0, 1.13),
        (0.23, -0.24, 1.16),
        (0.6, -0.27, 1.29),
        (1.056, -0.04, 1.565),
        (0.57, 0.23, 1.61),
        (0.16, 0.18, 1.47),
    ]
    spike(leaf, (0.39, 0.01, 1.698), GREEN)
    finish("apple", -16, 9)


def bus():
    start()
    # Body, roof, hood, inset glass and tires.
    box(0, 0.22, 0.12, 1.84, 3.98, 1.98, ORANGE)
    box(0, 0.22, 1.135, 1.96, 4.09, 0.16, ORANGE)
    box(0, -2.03, -0.30, 1.83, 0.71, 1.00, ORANGE)

    def panel(x, y, z, w, h, c, side=False):
        if side:
            spike(
                [
                    (x, y + sy * w / 2, z + sz * h / 2)
                    for sy, sz in [(-1, -1), (1, -1), (1, 1), (-1, 1)]
                ],
                (x * 0.94, y, z),
                c,
            )
        else:
            spike(
                [
                    (x + sx * w / 2, y, z + sz * h / 2)
                    for sx, sz in [(-1, -1), (1, -1), (1, 1), (-1, 1)]
                ],
                (x, y * 0.94, z),
                c,
            )

    for s in (-1, 1):
        for i in range(5):
            panel(0.927 * s, -1.324 + i * 0.765, 0.57, 0.618, 0.73, BLUE, True)
        panel(0.927 * s, 0.22, -0.131, 3.95, 0.097, INK, True)
        panel(0.435 * s, -1.784, 0.593, 0.761, 0.68, BLUE)
        panel(0.72 * s, -2.399, -0.161, 0.283, 0.25, WHITE)
        panel(0.71 * s, 2.22, -0.336, 0.21, 0.32, PURPLE)
        for y in (-1.57, 1.39):

            def wheel(x, r):
                return [
                    (s * x, y + r * sin(t), -0.78 + r * cos(t)) for t in angles(8, 0.5)
                ]

            loft(
                [wheel(0.81, 0.501), wheel(1.10, 0.501), wheel(1.124, 0.218)],
                INK,
                ends=(INK, WHITE),
            )
    box(0, -2.399, -0.222, 0.93, 0.07, 0.49, INK)
    for z in (-0.3, -0.145):
        panel(0, -2.449, z, 0.77, 0.058, WHITE)
    box(0, -2.43, -0.684, 1.99, 0.18, 0.22, WHITE)
    panel(0, 2.226, 0.57, 1.52, 0.72, BLUE)
    box(0, 2.226, -0.684, 1.99, 0.14, 0.20, INK)
    for s in (-1, 1):
        panel(s * 0.728, -1.841, 1.135, 0.167, 0.102, WHITE)
        panel(s * 0.503, -1.841, 1.135, 0.167, 0.102, UMBER)
    finish("bus", 55, 14)


def key():
    start()

    # Construct a ring with a real hole by linking the inner and outer loops.
    def oval(r, z):
        return [(-0.99 + r * cos(t), r * sin(t), z) for t in angles(12)]

    circles = [
        oval(r, z)
        for r, z in (
            (0.516, -0.16),
            (0.516, 0.16),
            (0.91, 0.16),
            (1, 0.074),
            (1, -0.074),
            (0.91, -0.16),
        )
    ]
    ids = loft(
        circles,
        ORANGE,
    )
    del faces[-2:], colors[-2:]
    for j in range(12):
        k = (j + 1) % 12
        face([ids[0][j], ids[-1][j], ids[-1][k], ids[0][k]], ORANGE)
    shape = [
        (-0.23, 0.23),
        (2.20, 0.23),
        (2.20, -0.68),
        (1.84, -0.68),
        (1.84, -0.39),
        (1.53, -0.39),
        (1.53, -0.84),
        (1.13, -0.84),
        (1.13, -0.22),
        (-0.23, -0.22),
    ]
    polygon([(x, y, -0.124) for x, y in shape], (0, 0, 0.248), ORANGE)
    box(0.22, 0, 0, 0.232, 0.765, 0.415, ORANGE)
    box(1.30, 0.11, 0.13, 1.73, 0.089, 0.08, WHITE)
    box(1.30, 0.11, -0.13, 1.73, 0.089, 0.08, WHITE)
    rot = Matrix.Rotation(radians(23), 3, "Z") @ Matrix.Rotation(radians(18), 3, "X")
    verts[:] = [rot @ v for v in verts]
    finish("key", -12, 56)


models = (whale, cat, ball, apple, bus, key)
