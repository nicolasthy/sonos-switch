import Testing
@testable import SpotifyKit

@Test func challengeMatchesRFC7636AppendixB() {
    #expect(PKCE.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
}

@Test func generatedVerifierHasLengthAndCharset() {
    let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    for _ in 0..<50 {
        let pkce = PKCE.generate()
        #expect(pkce.verifier.count == 64)
        #expect(pkce.verifier.allSatisfy(allowed.contains))
        #expect(pkce.challenge == PKCE.challenge(for: pkce.verifier))
        #expect(!pkce.challenge.contains("="))
    }
}

@Test func generatedVerifiersDiffer() {
    #expect(PKCE.generate().verifier != PKCE.generate().verifier)
}
