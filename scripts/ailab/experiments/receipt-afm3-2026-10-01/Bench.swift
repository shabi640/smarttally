import Foundation
import FoundationModels
import CoreGraphics
import CoreText
import ImageIO

// 只记录用量，Analyzer/提示词/schema/温度与生产完全相同。没有生成上限、没有写账。
enum ProbeMetrics {
    static var usage: [String: Int] = [:]
    static func capture(_ value: LanguageModelSession.Usage) {
        usage = ["inputTokens": value.input.totalTokenCount,
                 "outputTokens": value.output.totalTokenCount,
                 "reasoningTokens": value.output.reasoningTokenCount,
                 "cachedTokens": value.input.cachedTokenCount]
    }
}
enum LedgerDiagnostics {
    static func step(_ value: String) { emit(["diagnostic": value]) }
}
func emit(_ value: [String: Any]) {
    let data = try! JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
    FileHandle.standardOutput.write(data + Data([10]))
}

@main struct ReceiptBenchmark {
    static func image() -> CGImage {
        let ctx = CGContext(data: nil, width: 600, height: 400, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 600, height: 400))
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, 34, nil),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1)]
        let rows = [("MERCADO CENTRAL", ""), ("Bread", "1.20"), ("Milk", "0.89"), ("Coffee", "3.45"), ("TOTAL", "£5.54")]
        for (index, row) in rows.enumerated() {
            let y = CGFloat(400 - 60 - 62 * index)
            let label = CTLineCreateWithAttributedString(NSAttributedString(string: row.0, attributes: attrs))
            ctx.textPosition = CGPoint(x: 40, y: y); CTLineDraw(label, ctx)
            let amount = CTLineCreateWithAttributedString(NSAttributedString(string: row.1, attributes: attrs))
            let width = CTLineGetTypographicBounds(amount, nil, nil, nil)
            ctx.textPosition = CGPoint(x: 560 - width, y: y); CTLineDraw(amount, ctx)
        }
        return ctx.makeImage()!
    }

    static func main() async {
        let caseID = CommandLine.arguments.dropFirst().first ?? "two-column"
        emit(["case": caseID, "os": ProcessInfo.processInfo.operatingSystemVersionString,
              "availability": String(describing: SystemLanguageModel.default.availability)])
        var text: String
        let expected: Double
        let expectedCurrency: String
        do {
            switch caseID {
            case "two-column":
                let receipt = image()
                if CommandLine.arguments.count > 2 {
                    let url = URL(fileURLWithPath: CommandLine.arguments[2])
                    let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
                    CGImageDestinationAddImage(dest, receipt, nil); CGImageDestinationFinalize(dest)
                }
                // glyphVerifier=nil 是明确的测量边界；本探针不打包分类器模型。
                text = try await ReceiptOCR.recognize(cgImage: receipt, glyphVerifier: nil).text
                expected = 5.54; expectedCurrency = "GBP"
            case "payment":
                text = "TESCO\nPayment Complete\nAmount Paid\t£12.50\nVisa Debit"
                expected = 12.50; expectedCurrency = "GBP"
            case "discount":
                text = "CAFE CENTRAL\nCoffee\t4.50\nLunch\t10.00\nSubtotal\t14.50\nDiscount\t2.00\nTOTAL\t€12.50\nCash\t20.00\nChange\t7.50"
                expected = 12.50; expectedCurrency = "EUR"
            default:
                emit(["error": "unknown case"]); return
            }
            emit(["case": caseID, "ocr": text, "expectedAmount": expected, "expectedCurrency": expectedCurrency])
            let start = ContinuousClock.now
            do {
                let result = try await TransactionAIAnalyzer().analyze(text: text,
                    availableCategories: ["Food", "Shopping", "Transport", "Other"], layout: .reconstructed)
                let duration = start.duration(to: .now).components
                let seconds = Double(duration.seconds) + Double(duration.attoseconds) / 1e18
                emit(["case": caseID, "seconds": seconds, "usage": ProbeMetrics.usage,
                      "amount": result.amount, "currency": result.currency, "merchant": result.merchant,
                      "category": result.category, "date": result.date, "card": result.cardName,
                      "amountCorrect": abs(result.amount - expected) < 0.00001,
                      "currencyCorrect": result.currency == expectedCurrency])
            } catch {
                let duration = start.duration(to: .now).components
                emit(["case": caseID, "seconds": Double(duration.seconds) + Double(duration.attoseconds) / 1e18,
                      "usage": ProbeMetrics.usage, "error": String(describing: error)])
            }
        } catch { emit(["case": caseID, "ocrError": String(describing: error)]) }
    }
}
