import Foundation
import simd

/// Pixels are opaque 0xAARRGGBB, top row first (BGRA bytes on a Mac).
enum KeyboardGameRenderer {
  // Each row is a material. Four light levels, then a UI accent.
  static let inks: [[UInt32]] = [
    [0x6878ac, 0xa2b6dc, 0xdce8ff, 0xfffcf5, 0xfffcf5],
    [0x095839, 0x139d4b, 0x42dd59, 0x89ff64, 0x74ff66],
    [0x50198f, 0x8034d6, 0xb462ff, 0xdc96ff, 0xcf82ff],
    [0xad370e, 0xe55b0f, 0xff9228, 0xffc354, 0xffac3d],
    [0x103f99, 0x165fde, 0x279afa, 0x6dccff, 0x53caff],
    [0x080718, 0x11102a, 0x202342, 0x31375c, 0x8392cc],
    [0x55201a, 0x873414, 0xac420e, 0xd65a16, 0xfa7228],
    [0x0b195a, 0x102f93, 0x1457cd, 0x1d81ec, 0x479aff],
    [0x422b2a, 0x654337, 0x895c43, 0xb1815c, 0xd3aa79],  // Brown
    [0xa33d62, 0xde638b, 0xff91b2, 0xffc2d2, 0xffd3df],  // Pink
    [0x80253e, 0xb53a5b, 0xe95378, 0xff7891, 0xff9aad],  // Rose
    [0xb65a0c, 0xe69b10, 0xffce22, 0xfff06a, 0xfff8ba],  // Gold
    [0x88182f, 0xc52736, 0xf44940, 0xff7952, 0xff996d],  // Red
    [0x985b36, 0xc08652, 0xe6b378, 0xffda9e, 0xffeabd],  // Sand
    [0xec4009, 0xff620b, 0xff8610, 0xffad22, 0xffe259],  // Lava
    [0x864324, 0xb96c34, 0xe7a050, 0xffd07a, 0xffdba6],  // Honey
    [0x364255, 0x627083, 0x98a8ba, 0xcddbea, 0xebf0fc],  // Silver
    [0x112821, 0x204332, 0x365c38, 0x608248, 0x729552],  // Dark green
  ].map { $0.map { $0 | 0xff00_0000 } }

  struct Frame {
    let width, height: Int
    var pixels: [UInt32]
    var tap = KeyboardGameTap()
    var hands: [KeyboardGameHand] = []

    init(width: Int, height: Int) {
      precondition(width > 0 && height > 0)
      self.width = width
      self.height = height
      pixels = Array(repeating: 0xff00_0000, count: width * height)
    }
  }

  fileprivate typealias Point = SIMD3<Float>
  fileprivate struct Translucency: Decodable {
    let ink, opacity: Int
  }

  struct Mesh {
    fileprivate let translucency: Translucency?
    fileprivate let vertices: [Point]
    fileprivate let faces: [SIMD3<Int32>]
    fileprivate let colors: [Int]
    fileprivate let radius, bottom, top, pitch: Float
    let yaw: Float

    private struct Raw: Decodable {
      let vertices: [SIMD3<Float>]
      let faces: [SIMD3<Int32>]
      let colors: [Int]
      let yaw, pitch: Float
      let translucency: Translucency?
    }

    enum Invalid: Error { case mesh }

    init(data: Data) throws {
      let r = try JSONDecoder().decode(Raw.self, from: data)
      guard !r.vertices.isEmpty, (80...400).contains(r.faces.count),
        r.faces.allSatisfy({ simd_reduce_min($0) >= 0 && simd_reduce_max($0) < r.vertices.count }),
        r.colors.count == r.faces.count,
        r.colors.allSatisfy({ inks.indices.contains($0) }),
        r.vertices.allSatisfy({ simd_reduce_max(abs($0)) < 1e6 }),
        abs(r.pitch) <= 90, abs(r.yaw) <= 360
      else { throw Invalid.mesh }
      if let material = r.translucency {
        guard r.colors.contains(material.ink), (1...99).contains(material.opacity)
        else { throw Invalid.mesh }
      }
      translucency = r.translucency
      faces = r.faces
      colors = r.colors
      yaw = r.yaw * .pi / 180
      let tilt = r.pitch * Float.pi / 180
      pitch = tilt
      // A single turntable pivot and scale for the whole revolution.
      let xy = r.vertices.map { SIMD2($0.x, $0.y) }
      let center = (xy.reduce(xy[0], simd_min) + xy.reduce(xy[0], simd_max)) / 2
      let points = r.vertices.map { $0 - Point(center, 0) }
      vertices = points
      let radii = points.map { hypot($0.x, $0.y) }
      radius = radii.max() ?? 0
      let extents = zip(points, radii).map { ($0.z * cos(tilt), $1 * abs(sin(tilt))) }
      bottom = extents.map { $0.0 - $0.1 }.min() ?? 0
      top = extents.map { $0.0 + $0.1 }.max() ?? 0
      guard radius > 0, top > bottom else { throw Invalid.mesh }
    }
  }

  // Keep a far-to-near list per pixel in one shared buffer for translucent surfaces.
  private struct Layers {
    struct Sample {
      let z: Float
      let color: UInt32
      let translucent: Bool
      var next: Int
    }

    var heads: [Int]
    var samples: [Sample] = []

    init(pixelCount: Int) {
      heads = Array(repeating: -1, count: pixelCount)
      samples.reserveCapacity(pixelCount)
    }

    mutating func insert(_ color: UInt32, translucent: Bool, at pixel: Int, depth: Float) {
      var previous = -1
      var index = heads[pixel]
      while index >= 0 && samples[index].z <= depth {
        previous = index
        index = samples[index].next
      }
      let sample = Sample(z: depth, color: color, translucent: translucent, next: index)
      if previous < 0 {
        heads[pixel] = samples.count
      } else {
        samples[previous].next = samples.count
      }
      samples.append(sample)
    }

    func composite(over frame: inout Frame, opacity: Int) {
      for pixel in heads.indices where heads[pixel] >= 0 {
        var index = heads[pixel]
        var last = -Float.infinity
        while index >= 0 {
          let sample = samples[index]
          index = sample.next
          // Shared triangle edges must contribute only once.
          guard sample.z > last + 0.0001 else { continue }
          last = sample.z
          guard sample.translucent else {
            frame.pixels[pixel] = sample.color
            continue
          }
          var result: UInt32 = 0xff00_0000
          for shift in [0, 8, 16] {
            let front = Int((sample.color >> shift) & 255)
            let back = Int((frame.pixels[pixel] >> shift) & 255)
            let channel = (front * opacity + back * (100 - opacity) + 50) / 100
            result |= UInt32(channel) << shift
          }
          frame.pixels[pixel] = result
        }
      }
    }
  }

  /// Orthographic turn about Blender Z. The angle is relative to the model's home pose, in radians.
  static func render(
    _ mesh: Mesh, angle: Float, width: Int = 128, height: Int = 104
  ) -> Frame {
    precondition(width > 4 && height > 4 && angle.isFinite)
    var frame = Frame(width: width, height: height)
    let scale =
      min(Float(width - 4) / (mesh.radius * 2), Float(height - 4) / (mesh.top - mesh.bottom))
    let a = mesh.yaw + angle.truncatingRemainder(dividingBy: 2 * .pi)
    let c = cos(a)
    let s = sin(a)
    let p = cos(mesh.pitch)
    let q = sin(mesh.pitch)
    let center = Point(
      Float(width) / 2, Float(height) / 2 + (mesh.top + mesh.bottom) * scale / 2, 0)
    let points = mesh.vertices.map { v -> Point in
      let d = s * v.x - c * v.y
      return center + scale * Point(c * v.x + s * v.y, q * d - p * v.z, p * d + q * v.z)
    }
    let layered = mesh.translucency != nil
    var depth = Array(repeating: -Float.infinity, count: layered ? 0 : width * height)
    var layers = Layers(pixelCount: layered ? width * height : 0)
    let sun = simd_normalize(Point(-0.48, -0.76, 0.54))
    for (i, f) in mesh.faces.enumerated() {
      let v = points[Int(f.x)]
      let u = points[Int(f.y)]
      let w = points[Int(f.z)]
      // The downward Y axis reverses winding.
      let e = w - v
      let h = u - v
      let normal = cross(e, h)
      guard normal.z > 0.00001 else { continue }
      let lo = simd_min(v, simd_min(u, w))
      let hi = simd_max(v, simd_max(u, w))
      let x0 = max(0, Int(floor(lo.x)))
      let x1 = min(width, Int(ceil(hi.x)))
      let y0 = max(0, Int(floor(lo.y)))
      let y1 = min(height, Int(ceil(hi.y)))
      guard x1 > x0, y1 > y0 else { continue }
      let inv = 1 / normal.z
      let light = dot(simd_normalize(normal), sun)
      let band = light < -0.18 ? 0 : light < 0.22 ? 1 : light < 0.68 ? 2 : 3
      let ink = inks[mesh.colors[i]]
      let color = ink[band]
      let translucent = mesh.colors[i] == mesh.translucency?.ink
      for y in y0..<y1 {
        let dy = Float(y) + 0.5 - v.y
        for x in x0..<x1 {
          let dx = Float(x) + 0.5 - v.x
          let b = (dx * h.y - dy * h.x) * inv
          let c = (dy * e.x - dx * e.y) * inv
          if b < -0.00001 || c < -0.00001 || b + c > 1.00001 { continue }
          let z = v.z + b * e.z + c * h.z
          let k = y * width + x
          if layered {
            layers.insert(color, translucent: translucent, at: k, depth: z)
          } else if z > depth[k] {
            depth[k] = z
            frame.pixels[k] = color
          }
        }
      }
    }
    if let material = mesh.translucency {
      layers.composite(over: &frame, opacity: material.opacity)
    }
    return frame
  }
}
