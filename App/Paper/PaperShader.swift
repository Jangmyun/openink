import Foundation

/// Metal source for the sheet shader, compiled at runtime so building the app
/// needs no Metal toolchain. `PaperUniforms` must match PaperMetalView.swift.
enum PaperShader {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;
    
    // Must match `PaperUniforms` in PaperMetalView.swift (144 bytes).
    struct PaperUniforms {
        float2 origin;          // canvas point at the view's top-left
        float scale;            // screen points per canvas point (zoom)
        float step;             // pattern spacing, canvas points
        float pixelsPerPoint;   // view contentScaleFactor
        int pattern;            // 0 blank, 1 dots, 2 grid, 3 lines, 4 cornell
        float4 background;
        float4 ink;             // pattern color, alpha = strength
        float2 pageOrigin;      // top-left of the first page, canvas points
        float2 pageSize;
        float pageStride;       // page height + gap
        int pageCount;          // 0 = one endless sheet
        float4 desk;            // color around and between pages
        float3 cornell;         // title bottom, cue right, summary top (page points)
        float4 margin;          // x: margin line of ruled pages (page points), 0 = none
        float4 marginColor;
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
        // Pixel → canvas coordinates.
        float2 canvas = u.origin + (in.position.xy / u.pixelsPerPoint) / u.scale;
    
        // Page notes: the desk shows outside pages; patterns start at each page's corner.
        if (u.pageCount > 0) {
            float2 local = canvas - u.pageOrigin;
            float index = floor(local.y / u.pageStride);
            float y = local.y - index * u.pageStride;
            if (local.x < 0 || local.x > u.pageSize.x || index < 0 || index >= float(u.pageCount) || y > u.pageSize.y) {
                return u.desk;
            }
            canvas = float2(local.x, y);
        }
    
        if (u.pattern == 0) {
            return u.background;
        }
    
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
    
            if (u.pattern == 4 && u.pageCount > 0) {
                // Ruled only between the title band and the summary area,
                // plus heavier dividers for the title, cue column and summary.
                float title = u.cornell.x, cue = u.cornell.y, summary = u.cornell.z;
                if (canvas.y <= title + 1.0 || canvas.y >= summary - 1.0) coverage = 0.0;
                float toPixels = u.scale * u.pixelsPerPoint;
                float heavy = 0.9 * u.pixelsPerPoint;
                float titleLine = clamp(heavy + 0.5 - abs(canvas.y - title) * toPixels, 0.0, 1.0);
                float summaryLine = clamp(heavy + 0.5 - abs(canvas.y - summary) * toPixels, 0.0, 1.0);
                float cueLine = (canvas.y > title && canvas.y < summary)
                    ? clamp(heavy + 0.5 - abs(canvas.x - cue) * toPixels, 0.0, 1.0) : 0.0;
                float dividers = max(max(titleLine, summaryLine), cueLine);
                coverage = max(coverage, min(dividers * 1.8, 1.0));
            }
        }
    
        float3 color = mix(u.background.rgb, u.ink.rgb, u.ink.a * coverage);
        if (u.pageCount > 0 && u.margin.x > 0.0) {
            float halfMargin = 0.6 * u.pixelsPerPoint;
            float m = clamp(halfMargin + 0.5 - abs(canvas.x - u.margin.x) * u.scale * u.pixelsPerPoint, 0.0, 1.0);
            color = mix(color, u.marginColor.rgb, u.marginColor.a * m);
        }
        return float4(color, 1.0);
    }
    """
}
