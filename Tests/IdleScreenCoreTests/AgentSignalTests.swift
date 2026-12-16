import Foundation
import Testing

@testable import IdleScreenCore

@Suite("Agent signal contract")
struct AgentSignalTests {
  @Test("explicit display text becomes bounded plain text")
  func sanitizesDisplayText() throws {
    let createdAt = Date(timeIntervalSince1970: 1_786_295_958)
    let signal = try IdleScreenAgentSignal.validated(
      provider: .codex,
      sessionID: "thread-123",
      eventID: "turn-456",
      state: .needsAttention,
      title: "  **Build**\u{001B}[31m alert  ",
      message: "First\tline\n<script>secret</script>\nThird line\nIgnored line",
      temporaryLookID: nil,
      priority: 7,
      createdAt: createdAt,
      expiresAt: createdAt.addingTimeInterval(300),
      acknowledgedAt: nil,
      nonce: "nonce-789",
      validatedAt: createdAt
    )

    #expect(signal.title == "Build alert")
    #expect(signal.message == "First line\nsecret\nThird line")
    #expect(signal.message?.utf8.count ?? 0 <= 280)
    #expect(signal.schemaVersion == 1)
  }

  @Test("future signal schemas fail closed")
  func rejectsFutureSchema() throws {
    let createdAt = Date(timeIntervalSince1970: 1_786_295_958)
    let signal = try IdleScreenAgentSignal.validated(
      provider: .claude,
      sessionID: "session-1",
      eventID: "event-1",
      state: .working,
      title: nil,
      message: nil,
      temporaryLookID: nil,
      priority: 0,
      createdAt: createdAt,
      expiresAt: createdAt.addingTimeInterval(60),
      acknowledgedAt: nil,
      nonce: "nonce-1",
      validatedAt: createdAt
    )
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let payload = try #require(
      String(
        data: encoder.encode(signal),
        encoding: .utf8
      ))
    let futurePayload = payload.replacingOccurrences(
      of: #""schemaVersion":1"#,
      with: #""schemaVersion":999"#
    )
    let data = try #require(futurePayload.data(using: .utf8))
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601

    #expect(throws: IdleScreenAgentSignal.ValidationError.unsupportedSchema(999)) {
      try decoder.decode(IdleScreenAgentSignal.self, from: data)
    }
  }

  @Test("active arbitration is urgent deterministic and expiry aware")
  func arbitratesActiveSignals() throws {
    let now = Date(timeIntervalSince1970: 1_786_295_958)
    let signals = try [
      makeSignal(
        sessionID: "working",
        state: .working,
        priority: 100,
        createdAt: now.addingTimeInterval(-5),
        expiresAt: now.addingTimeInterval(60)
      ),
      makeSignal(
        sessionID: "error",
        state: .error,
        priority: 100,
        createdAt: now.addingTimeInterval(-4),
        expiresAt: now.addingTimeInterval(60)
      ),
      makeSignal(
        sessionID: "attention-old",
        state: .needsAttention,
        priority: 4,
        createdAt: now.addingTimeInterval(-3),
        expiresAt: now.addingTimeInterval(60)
      ),
      makeSignal(
        sessionID: "attention-new",
        state: .needsAttention,
        priority: 4,
        createdAt: now.addingTimeInterval(-2),
        expiresAt: now.addingTimeInterval(60)
      ),
      makeSignal(
        sessionID: "expired",
        state: .needsAttention,
        priority: 99,
        createdAt: now.addingTimeInterval(-20),
        expiresAt: now.addingTimeInterval(-1)
      ),
      makeSignal(
        sessionID: "idle",
        state: .idle,
        priority: 100,
        createdAt: now.addingTimeInterval(-1),
        expiresAt: now.addingTimeInterval(60)
      ),
    ]

    let active = IdleScreenAgentSignalArbitrator.activeSignal(
      in: signals,
      at: now
    )

    #expect(active?.sessionID == "attention-new")
  }

  private func makeSignal(
    sessionID: String,
    state: IdleScreenAgentSignalState,
    priority: Int,
    createdAt: Date,
    expiresAt: Date,
    acknowledgedAt: Date? = nil
  ) throws -> IdleScreenAgentSignal {
    try IdleScreenAgentSignal.validated(
      provider: .codex,
      sessionID: sessionID,
      eventID: "event-\(sessionID)",
      state: state,
      title: nil,
      message: nil,
      temporaryLookID: nil,
      priority: priority,
      createdAt: createdAt,
      expiresAt: expiresAt,
      acknowledgedAt: acknowledgedAt,
      nonce: "nonce-\(sessionID)",
      validatedAt: createdAt
    )
  }

  @Test("validation rejects every malformed identifier, priority, timeline and lifetime")
  func rejectsInvalidInputs() throws {
    let createdAt = Date(timeIntervalSince1970: 1_786_295_958)
    func validate(
      sessionID: String = "session-1",
      eventID: String = "event-1",
      nonce: String = "nonce-1",
      priority: Int = 0,
      created: Date? = nil,
      expiresAt: Date? = nil,
      acknowledgedAt: Date? = nil
    ) throws -> IdleScreenAgentSignal {
      let created = created ?? createdAt
      return try IdleScreenAgentSignal.validated(
        provider: .codex,
        sessionID: sessionID,
        eventID: eventID,
        state: .working,
        title: nil,
        message: nil,
        temporaryLookID: nil,
        priority: priority,
        createdAt: created,
        expiresAt: expiresAt ?? created.addingTimeInterval(60),
        acknowledgedAt: acknowledgedAt,
        nonce: nonce,
        validatedAt: createdAt
      )
    }
    typealias Failure = IdleScreenAgentSignal.ValidationError

    for bad in [
      "", "has space", "slash/inside", "uni\u{00E9}code", String(repeating: "a", count: 129),
    ] {
      #expect(throws: Failure.invalidIdentifier(field: "sessionID")) {
        try validate(sessionID: bad)
      }
      #expect(throws: Failure.invalidIdentifier(field: "eventID")) {
        try validate(eventID: bad)
      }
      #expect(throws: Failure.invalidIdentifier(field: "nonce")) {
        try validate(nonce: bad)
      }
    }
    #expect(try validate(sessionID: String(repeating: "a", count: 128)).sessionID.count == 128)

    let low = IdleScreenAgentSignal.minimumPriority - 1
    let high = IdleScreenAgentSignal.maximumPriority + 1
    #expect(throws: Failure.invalidPriority(low)) { try validate(priority: low) }
    #expect(throws: Failure.invalidPriority(high)) { try validate(priority: high) }
    #expect(
      try validate(priority: IdleScreenAgentSignal.maximumPriority).priority
        == IdleScreenAgentSignal.maximumPriority)

    #expect(throws: Failure.invalidTimeline) {
      try validate(expiresAt: createdAt)
    }
    #expect(throws: Failure.invalidTimeline) {
      try validate(expiresAt: createdAt.addingTimeInterval(-1))
    }
    #expect(throws: Failure.invalidTimeline) {
      try validate(created: createdAt.addingTimeInterval(5 * 60 + 1))
    }
    #expect(throws: Failure.invalidTimeline) {
      try validate(acknowledgedAt: createdAt.addingTimeInterval(-1))
    }
    #expect(
      try validate(created: createdAt.addingTimeInterval(5 * 60)).createdAt
        == createdAt.addingTimeInterval(5 * 60))

    let limit = IdleScreenAgentSignal.maximumTimeToLive
    #expect(throws: Failure.expirationTooDistant) {
      try validate(expiresAt: createdAt.addingTimeInterval(limit + 1))
    }
    #expect(
      try validate(expiresAt: createdAt.addingTimeInterval(limit)).expiresAt
        == createdAt.addingTimeInterval(limit))
  }

  private func makeProviderSignal(
    provider: IdleScreenAgentProvider = .codex,
    sessionID: String,
    state: IdleScreenAgentSignalState = .working,
    priority: Int = 0,
    createdAt: Date,
    acknowledgedAt: Date? = nil
  ) throws -> IdleScreenAgentSignal {
    try IdleScreenAgentSignal.validated(
      provider: provider,
      sessionID: sessionID,
      eventID: "event-\(sessionID)",
      state: state,
      title: nil,
      message: nil,
      temporaryLookID: nil,
      priority: priority,
      createdAt: createdAt,
      expiresAt: createdAt.addingTimeInterval(120),
      acknowledgedAt: acknowledgedAt,
      nonce: "nonce-\(sessionID)",
      validatedAt: createdAt
    )
  }

  private func sanitized(title: String? = nil, message: String? = nil) throws
    -> (title: String?, message: String?)
  {
    let createdAt = Date(timeIntervalSince1970: 1_786_295_958)
    let signal = try IdleScreenAgentSignal.validated(
      provider: .codex,
      sessionID: "session-text",
      eventID: "event-text",
      state: .working,
      title: title,
      message: message,
      temporaryLookID: nil,
      priority: 0,
      createdAt: createdAt,
      expiresAt: createdAt.addingTimeInterval(60),
      acknowledgedAt: nil,
      nonce: "nonce-text",
      validatedAt: createdAt
    )
    return (signal.title, signal.message)
  }

  @Test("an acknowledgement hides a completed signal and nothing else")
  func acknowledgementOnlyHidesCompletion() throws {
    let now = Date(timeIntervalSince1970: 1_786_295_958)
    let created = now.addingTimeInterval(-10)
    let acknowledgedAt = now.addingTimeInterval(-5)
    let doneAcknowledged = try makeProviderSignal(
      sessionID: "done-ack", state: .done, createdAt: created, acknowledgedAt: acknowledgedAt)
    let doneUnacknowledged = try makeProviderSignal(
      sessionID: "done-open", state: .done, createdAt: created)
    let workingAcknowledged = try makeProviderSignal(
      sessionID: "working-ack", state: .working, createdAt: created,
      acknowledgedAt: acknowledgedAt)

    #expect(
      IdleScreenAgentSignalArbitrator.activeSignal(in: [doneAcknowledged], at: now) == nil)
    #expect(
      IdleScreenAgentSignalArbitrator.activeSignalsPerProvider(
        in: [doneAcknowledged], at: now
      ).isEmpty)
    for visible in [doneUnacknowledged, workingAcknowledged] {
      #expect(
        IdleScreenAgentSignalArbitrator.activeSignal(in: [visible], at: now) == visible)
      #expect(
        IdleScreenAgentSignalArbitrator.activeSignalsPerProvider(in: [visible], at: now)
          == [visible])
    }
  }

  @Test("per-provider arbitration keeps one strongest signal per provider, strongest first")
  func arbitratesPerProvider() throws {
    let now = Date(timeIntervalSince1970: 1_786_295_958)
    let created = now.addingTimeInterval(-10)
    let codexWorking = try makeProviderSignal(
      provider: .codex, sessionID: "codex-working", state: .working, createdAt: created)
    let codexError = try makeProviderSignal(
      provider: .codex, sessionID: "codex-error", state: .error, createdAt: created)
    let claudeAttention = try makeProviderSignal(
      provider: .claude, sessionID: "claude-attention", state: .needsAttention,
      createdAt: created)
    let claudeWorking = try makeProviderSignal(
      provider: .claude, sessionID: "claude-working", state: .working, createdAt: created)

    #expect(
      IdleScreenAgentSignalArbitrator.activeSignalsPerProvider(
        in: [codexWorking, codexError, claudeWorking, claudeAttention], at: now)
        == [claudeAttention, codexError])
  }

  @Test("equal states fall back to priority, then creation time, then a stable key")
  func arbitrationTieBreaks() throws {
    let now = Date(timeIntervalSince1970: 1_786_295_958)

    // Higher priority beats a newer, lower-priority signal.
    let urgentOld = try makeProviderSignal(
      sessionID: "urgent-old", priority: 50, createdAt: now.addingTimeInterval(-20))
    let calmNew = try makeProviderSignal(
      sessionID: "calm-new", priority: 5, createdAt: now.addingTimeInterval(-2))
    for order in [[urgentOld, calmNew], [calmNew, urgentOld]] {
      #expect(IdleScreenAgentSignalArbitrator.activeSignal(in: order, at: now) == urgentOld)
    }

    // At equal priority the newer signal wins even when its key sorts later.
    let earlyKeyOld = try makeProviderSignal(
      sessionID: "a-old", createdAt: now.addingTimeInterval(-20))
    let lateKeyNew = try makeProviderSignal(
      sessionID: "b-new", createdAt: now.addingTimeInterval(-2))
    for order in [[earlyKeyOld, lateKeyNew], [lateKeyNew, earlyKeyOld]] {
      #expect(IdleScreenAgentSignalArbitrator.activeSignal(in: order, at: now) == lateKeyNew)
    }

    // Fully tied signals resolve to the lexically smallest key, in either input order.
    let created = now.addingTimeInterval(-10)
    let first = try makeProviderSignal(sessionID: "a-tie", createdAt: created)
    let second = try makeProviderSignal(sessionID: "b-tie", createdAt: created)
    for order in [[first, second], [second, first]] {
      #expect(IdleScreenAgentSignalArbitrator.activeSignal(in: order, at: now) == first)
    }
  }

  @Test("display text is bounded by UTF-8 bytes without splitting a character")
  func truncatesByUTF8Bytes() throws {
    let overlongTitle = try sanitized(title: String(repeating: "a", count: 100)).title
    #expect(overlongTitle == String(repeating: "a", count: 80))

    let exactTitle = String(repeating: "a", count: 80)
    #expect(try sanitized(title: exactTitle).title == exactTitle)

    let accented = try sanitized(title: String(repeating: "\u{00E9}", count: 50)).title
    #expect(accented == String(repeating: "\u{00E9}", count: 40))
    #expect(accented?.utf8.count == 80)

    let message = try sanitized(message: String(repeating: "b", count: 400)).message
    #expect(message == String(repeating: "b", count: 280))
  }

  @Test("terminal escape sequences are removed along with their payload")
  func removesTerminalEscapes() throws {
    #expect(try sanitized(title: "a\u{1B}]0;window\u{07}b").title == "ab")
    #expect(try sanitized(title: "a\u{1B}]0;window\u{1B}\\b").title == "ab")
    #expect(try sanitized(title: "a\u{1B}[31mb").title == "ab")
    // An unrecognized escape drops only its one introducer character.
    #expect(try sanitized(title: "a\u{1B}xb\u{07}c").title == "abc")
  }

  @Test("control characters are dropped and other whitespace becomes a space")
  func normalizesControlAndWhitespaceScalars() throws {
    #expect(try sanitized(title: "a\rb").title == "a b")
    #expect(try sanitized(title: "a\u{0085}b").title == "a b")
    #expect(try sanitized(title: "a\u{0001}b\u{007F}c\u{009F}d").title == "abcd")
  }
}
