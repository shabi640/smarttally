import Foundation
import Testing
@testable import finance

struct ExchangeRateRequestTests {
    @Test("汇率请求有界等待，只发送归一化币种路径")
    func requestHasTimeoutAndPreservesProvider() throws {
        let request = try LiveExchangeRateFetcher.request(base: " gbp\n")
        #expect(request.url?.absoluteString == "https://api.exchangerate-api.com/v4/latest/GBP")
        #expect(request.timeoutInterval == 12)
        #expect(request.httpMethod == "GET" && request.httpBody == nil)
    }

    @Test("非法币种与路径注入在发网前拒绝", arguments: ["", " ", "GBP/../../USD", "GBP?name=Alice", "not a currency"])
    func invalidBaseNeverBuildsRequest(_ base: String) {
        #expect(throws: URLError.self) { try LiveExchangeRateFetcher.request(base: base) }
    }
}
