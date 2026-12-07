// StreamStateResponseDecodingTests.swift
// The console (xHome) service's status reply carries `errorDetails` with null fields while
// nothing is wrong. Decoding that strictly failed every console stream on its first poll.
//

import Foundation
import Testing
@testable import StratixModels

@Suite
struct StreamStateResponseDecodingTests {
    private func decode(_ json: String) throws -> StreamStateResponse {
        try JSONDecoder().decode(StreamStateResponse.self, from: Data(json.utf8))
    }

    @Test
    func consoleReplyWithNullErrorFields_decodesWithoutError() throws {
        let reply = try decode(#"{"state":"Provisioning","errorDetails":{"code":null,"message":null}}"#)
        #expect(reply.state == "Provisioning")
        #expect(reply.errorDetails == nil)
    }

    @Test
    func replyWithNullOrMissingErrorDetails_decodes() throws {
        #expect(try decode(#"{"state":"Provisioned","errorDetails":null}"#).errorDetails == nil)
        #expect(try decode(#"{"state":"ReadyToConnect"}"#).state == "ReadyToConnect")
    }

    @Test
    func failedReply_keepsTheServerError() throws {
        let reply = try decode(#"{"state":"Failed","errorDetails":{"code":"WNSError","message":"WaitingForServerToRegister"}}"#)
        #expect(reply.state == "Failed")
        #expect(reply.errorDetails == StreamStateResponse.ErrorDetails(code: "WNSError", message: "WaitingForServerToRegister"))
    }

    @Test
    func numericErrorCode_isKeptAsText() throws {
        let reply = try decode(#"{"state":"Failed","errorDetails":{"code":42,"message":"boom"}}"#)
        #expect(reply.errorDetails == StreamStateResponse.ErrorDetails(code: "42", message: "boom"))
    }

    @Test
    func errorWithOnlyAMessage_stillCounts() throws {
        let reply = try decode(#"{"state":"Failed","errorDetails":{"code":null,"message":"console is off"}}"#)
        #expect(reply.errorDetails == StreamStateResponse.ErrorDetails(code: "", message: "console is off"))
    }
}
