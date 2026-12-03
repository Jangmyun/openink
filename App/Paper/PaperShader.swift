import Foundation

/// Metal source for the sheet shader, compiled at runtime so building the app
/// needs no Metal toolchain. `PaperUniforms` must match PaperMetalView.swift.
enum PaperShader {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;
    
    // Must match `PaperUniforms` in PaperMetalView.swift (64 bytes).
    struct PaperUniforms {
        float2 origin;          // canvas point at the view's top-left
        float scale;            // screen points per canvas point (zoom)
        float step;             // pattern spacing, canvas points
        float pixelsPerPoint;   // view contentScaleFactor
        int pattern;            // 0 blank, 1 dots, 2 grid, 3 lines
        float4 background;
        float4 ink;             // pattern color, alpha = strength
    };
    
    struct VertexOut {
        float4 position [[position]];
    };
    
    // One triangle covering the whole viewport.
    vertex VertexOut paper_vertex(uint vid [[vertex_id]]) {
        const float2 corners[3] = { float2(-1, -1), float2(3, -1), float2(-1, 3) };
        VertexOut out;
        out.position = float4(corners[vid], 0, 1);
        return out;
    }
    
    fragment float4 paper_fragment(VertexOut in [[stage_in]], constant PaperUniforms &u [[buffer(0)]]) {
        if (u.pattern == 0) {
            return u.background;
        }
    
        // Pixel → canvas coordinates.
        float2 canvas = u.origin + (in.position.xy / u.pixelsPerPoint) / u.scale;
    
        // Distance (in screen pixels) to the nearest grid line on each axis.
        float2 cell = canvas / u.step;
        float2 dist = abs(fract(cell + 0.5) - 0.5) * u.step * u.scale * u.pixelsPerPoint;
    
        float coverage;
        if (u.pattern == 1) {
            float radius = 1.3 * u.pixelsPerPoint;
            coverage = clamp(radius + 0.5 - length(dist), 0.0, 1.0);
        } else {
            float halfWidth = 0.5 * u.pixelsPerPoint;   // 1pt lines
            float horizontal = clamp(halfWidth + 0.5 - dist.y, 0.0, 1.0);
            float vertical = clamp(halfWidth + 0.5 - dist.x, 0.0, 1.0);
            coverage = u.pattern == 2 ? max(horizontal, vertical) : horizontal;
        }
    
        return float4(mix(u.background.rgb, u.ink.rgb, u.ink.a * coverage), 1.0);
    }
    """
}
