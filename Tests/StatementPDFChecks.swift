import Foundation
import PDFKit
import CoreGraphics
import CoreText

@main struct StatementPDFChecks {
    static func main() throws {
        let account = "KZ000000000000000000"
        let period = "Balance statement for the period from 01.09.2026 to 30.09.2026"
        let issuer = "JSC «Kaspi Bank», BIC CASPKZKA"
        let cover = "To Whom It May Concern\n\(period) is attached.\n\(account)\n\(issuer)"
        let header = "Kaspi Gold\n\(period)\nAccount number:\(account)\nDate Amount Transaction Details\n\(issuer)"
        precondition(KaspiPDFParser.hasMatchingCover(cover, statement: header))
        precondition(!KaspiPDFParser.hasMatchingCover(cover, statement: nil))
        precondition(!KaspiPDFParser.hasMatchingCover(cover, statement: header.replacingOccurrences(of: account, with: "KZ100000000000000000")))
        precondition(!KaspiPDFParser.hasMatchingCover(cover, statement: header.replacingOccurrences(of: "30.09.2026", with: "29.09.2026")))
        precondition(!KaspiPDFParser.hasMatchingCover("Hello\n\(issuer)", statement: header))
        precondition(!KaspiPDFParser.hasMatchingCover(cover, statement: header.replacingOccurrences(of: "CASPKZKA", with: "OTHERBIC")))
        precondition(KaspiPDFParser.hasMatchingCover(cover, statement: header + "\n20.09.2026 - 10,00 ₸ Transfers KZ100000000000000000"))
        let note = "The section “Transaction summary”, in the lines “Receipts from your accounts”, “Credit proceeds”, “Transfers to your accounts” contains information about the client's transactions between accounts in Kaspi."
        precondition(KaspiPDFParser.isExplanatoryPage(note + "\n" + issuer))
        precondition(KaspiPDFParser.isExplanatoryPage(note.replacingOccurrences(of: ", ", with: ",\n") + "\n" + issuer))
        precondition(!KaspiPDFParser.isExplanatoryPage(note + "\n20.09.2026 - 100,00 ₸ Purchases Shop\n" + issuer))
        precondition(!KaspiPDFParser.isExplanatoryPage(note + "\n" + issuer.replacingOccurrences(of: "CASPKZKA", with: "OTHERBIC")))

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tengely-synthetic-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        var bounds = CGRect(x: 0, y: 0, width: 595, height: 842)
        let context = CGContext(url as CFURL, mediaBox: &bounds, nil)!
        func draw(_ text: String, x: CGFloat = 40, y: CGFloat, size: CGFloat = 10) {
            let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
            let string = NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
            context.textPosition = CGPoint(x: x, y: y)
            CTLineDraw(CTLineCreateWithAttributedString(string), context)
        }
        context.beginPDFPage(nil)
        draw("To Whom It May Concern", y: 790)
        draw(period + " is attached.", y: 760)
        draw("Account number(s):" + account, y: 730)
        draw(issuer, y: 25)
        context.endPDFPage()

        context.beginPDFPage(nil)
        draw("Kaspi Gold", y: 800)
        draw(period, y: 780)
        draw("Account number:" + account, y: 760)
        draw("Currency: KZT", y: 740)
        let summary = [
            "Transaction summary:", "Card balance 01.09.2026 + 0,00 ₸",
            "Replenishment + 0,00 ₸", "Receipts from your accounts + 100,00 ₸",
            "Credit proceeds + 50,00 ₸", "Transfers - 0,00 ₸",
            "Transfers to your accounts - 30,00 ₸", "Purchases - 20,00 ₸",
            "Withdrawals + 0,00 ₸", "Others + 0,00 ₸", "Card balance 30.09.2026 + 100,00 ₸",
        ]
        for (index, line) in summary.enumerated() { draw(line, y: 720 - CGFloat(index) * 16) }
        for (text, x) in [("Date", 50.0), ("Amount", 170), ("Transaction", 300), ("Details", 400)] { draw(text, x: x, y: 500) }
        let rows: [(String, [String], String)] = [
            ("+ 100,00 ₸", ["Receipt from your", "account"], "From own account"),
            ("+ 50,00 ₸", ["Credit proceeds"], "Loan"),
            ("- 30,00 ₸", ["Transfer to your", "account"], "To own account"),
            ("- 20,00 ₸", ["Purchases"], "Shop"),
        ]
        for (index, row) in rows.enumerated() {
            let y = 470 - CGFloat(index) * 40
            draw("20.09.26", x: 50, y: y)
            draw(row.0, x: 150, y: y)
            for (line, text) in row.1.enumerated() { draw(text, x: 290, y: y - CGFloat(line) * 12) }
            draw(row.2, x: 400, y: y)
        }
        draw("The amount is blocked. The bank expects the confirmation of the payment system.", y: 280, size: 8)
        draw(issuer, y: 25)
        context.endPDFPage()
        context.closePDF()

        let parser = KaspiPDFParser()
        let parsed = parser.parse(pdfURL: url)
        precondition(parsed.errors.isEmpty && parsed.transactions.count == 4, "Synthetic PDF failed: \(parsed.errors)")
        let byMerchant = Dictionary(uniqueKeysWithValues: parsed.transactions.map { ($0.merchant, $0) })
        precondition(byMerchant["From own account"]?.amount == 100)
        precondition(byMerchant["From own account"]?.category == .internalTransfers)
        precondition(byMerchant["To own account"]?.amount == -30)
        precondition(byMerchant["To own account"]?.category == .internalTransfers)
        precondition(byMerchant["Loan"]?.category == .loans)
        let direct = parser.parseExtractedPages([
            "20.09.2026 + 100,00 ₸ Receipt from your account From own account",
            "20.09.2026 - 30,00 ₸ Transfer to your account To own account",
            "20.09.2026 + 50,00 ₸ Credit proceeds Loan",
        ])
        precondition(direct.errors.isEmpty && direct.transactions.count == 3)
        print("PASS: attached certificate verification, account/period matching, PDF column geometry and wrapped own-account/credit types")
    }
}
