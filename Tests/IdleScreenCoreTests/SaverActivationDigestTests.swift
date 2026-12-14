import Testing

@testable import IdleScreenCore

@Suite("Saver activation digest validation")
struct SaverActivationDigestTests {
  @Test("digest characters at the hex boundaries are accepted", arguments: ["0", "9", "a", "f"])
  func boundaryCharactersAccepted(character: String) {
    #expect(decision(replacingDigestCharacterWith: character).isVerified)
  }

  @Test(
    "digest characters just outside the hex range are rejected",
    arguments: ["/", ":", "`", "g", "A", "F", "\u{7F}", "\u{80}"]
  )
  func outsideCharactersRejected(character: String) {
    #expect(!decision(replacingDigestCharacterWith: character).isVerified)
  }

  @Test("a 64-byte digest with a high byte is rejected")
  func highByteRejected() {
    // "é" is two UTF-8 bytes, so 62 ASCII characters keep the count at 64.
    let digest = String(repeating: "a", count: 62) + "é"
    #expect(digest.utf8.count == 64)
    let decision = IdleScreenSaverActivationDecisionInput(
      policy: .trustworthyActivationCapability,
      c6DecisionSHA256: digest,
      c6EvidenceSetSHA256: String(repeating: "a", count: 64),
      generatedFromVerifiedC6Decision: true
    )
    #expect(!decision.isVerified)
  }

  private func decision(
    replacingDigestCharacterWith character: String
  ) -> IdleScreenSaverActivationDecisionInput {
    IdleScreenSaverActivationDecisionInput(
      policy: .trustworthyActivationCapability,
      c6DecisionSHA256: character + String(repeating: "a", count: 63),
      c6EvidenceSetSHA256: String(repeating: "a", count: 64),
      generatedFromVerifiedC6Decision: true
    )
  }
}
