import OpenInkCore
import UIKit

/// A block shown in a text document's flow as one attachment character alone in its
/// paragraph (0033): sketch strips and tables.
protocol DocumentBlockAttachment: NSTextAttachment {
    var blockID: BlockID { get }
    /// The block as it is now.
    var blockContent: BlockContent { get }
}

extension SketchAttachment: DocumentBlockAttachment {
    var blockContent: BlockContent { .sketch(sketch) }
}

/// A table in a text document (0033): the canvas table block of 0022, drawn by the same
/// `CanvasTable` code as a picture in the flow, scaled down to the column when wider.
/// It never changes; an edit puts a new attachment in its place, so undo can restore the old one.
final class TableAttachment: NSTextAttachment, DocumentBlockAttachment {
    let blockID: BlockID
    let table: TableContent

    var blockContent: BlockContent { .table(table) }

    init(blockID: BlockID, table: TableContent) {
        self.blockID = blockID
        self.table = table
        super.init(data: nil, ofType: nil)
        image = Self.picture(table, color: .label)
    }

    /// Copy and paste archive attachments; a table isn't rebuilt from an archive.
    required init?(coder: NSCoder) {
        return nil
    }

    /// The table's size at 100 %.
    static func naturalSize(_ table: TableContent) -> CGSize {
        CanvasTable(id: BlockID(), origin: .zero, content: table).frame.size
    }

    /// The table drawn with `color` lines and text.
    static func picture(_ table: TableContent, color: UIColor) -> UIImage {
        let canvasTable = CanvasTable(id: BlockID(), origin: .zero, content: table)
        let size = canvasTable.frame.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        return UIGraphicsImageRenderer(size: CGSize(width: max(size.width, 1), height: max(size.height, 1)), format: format).image { _ in
            canvasTable.draw(in: CGRect(origin: .zero, size: size), scale: 1, color: color)
        }
    }

    override func attachmentBounds(for attributes: [NSAttributedString.Key: Any], location: NSTextLocation, textContainer: NSTextContainer?,
                                   proposedLineFragment: CGRect, position: CGPoint) -> CGRect {
        let size = Self.naturalSize(table)
        let width = min(size.width, max(proposedLineFragment.width - 2, 100))
        return CGRect(x: 0, y: 0, width: width, height: size.height * width / max(size.width, 1))
    }
}
