#if DEBUG
import UIKit

/// Sample files for checking imports without the file picker.
enum DebugImport {
    /// Writes three images (two portrait, one landscape) to a temporary folder.
    static func sampleImages() -> [URL] {
        let folder = URL.temporaryDirectory.appending(path: "DebugImport")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let specs: [(String, CGSize, UIColor)] = [
            ("칠판 사진", CGSize(width: 900, height: 1200), .systemTeal),
            ("판서 2", CGSize(width: 900, height: 1200), .systemOrange),
            ("가로 사진", CGSize(width: 1600, height: 900), .systemPurple),
        ]
        return specs.map { name, size, color in
            let image = UIGraphicsImageRenderer(size: size).image { context in
                color.setFill()
                context.fill(CGRect(origin: .zero, size: size))
                (name as NSString).draw(at: CGPoint(x: 60, y: 60), withAttributes: [
                    .font: UIFont.boldSystemFont(ofSize: 90), .foregroundColor: UIColor.white,
                ])
            }
            let url = folder.appending(path: "\(name).jpg")
            try? image.jpegData(compressionQuality: 0.9)?.write(to: url)
            return url
        }
    }
}
#endif
