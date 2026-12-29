import Foundation
import IdleScreenCamera
import Testing

@testable import IdleScreenSystem

private let registrationPairs: [(CameraAgentRegistrationState, CameraAgentServiceRegistration)] = [
  (.notRegistered, .notRegistered),
  (.enabled, .enabled),
  (.requiresApproval, .requiresApproval),
  (.notFound, .notFound),
]

enum SuccessOutcomeKind: CaseIterable, Sendable {
  case refreshed, registered, unregistered, replaced

  func outcome(_ state: CameraAgentRegistrationState) -> CameraAgentRegistrationOutcome {
    switch self {
    case .refreshed: .refreshed(state)
    case .registered: .registered(state)
    case .unregistered: .unregistered(state)
    case .replaced: .replaced(state)
    }
  }
}

private func failedOutcome(
  _ state: CameraAgentRegistrationState,
  operation: CameraAgentRegistrationOperation = .replace
) -> CameraAgentRegistrationOutcome {
  .failed(
    operation: operation,
    state: state,
    diagnostic: CameraAgentRegistrationDiagnostic(
      underlyingError: NSError(
        domain: "CameraAgentTests", code: 7,
        userInfo: [NSLocalizedDescriptionKey: "registration refused"])))
}

enum IdentityField: CaseIterable, Sendable {
  case processIdentifier, processIncarnationEpoch, bundleIdentifier, serviceIdentifier
  case bundleVersion, marketingVersion, signingIdentifier, teamIdentifier
  case codeDirectoryHash, executableSHA256, launchAgentSHA256, provisioningProfileSHA256
  case sourceAppPath
}

private func identity(
  changing field: IdentityField? = nil,
  uppercasedHashes: Bool = false
) throws -> IdleScreenCameraAgentIdentity {
  func hash(_ digit: String, _ length: Int, _ changed: IdentityField) -> String {
    let value = String(repeating: field == changed ? "f" : digit, count: length)
    return uppercasedHashes ? value.uppercased() : value
  }
  return try #require(
    IdleScreenCameraAgentIdentity(
      processIdentifier: field == .processIdentifier ? 43 : 42,
      processIncarnationEpoch: field == .processIncarnationEpoch ? 1001 : 1000,
      bundleIdentifier: field == .bundleIdentifier ? "com.example.other" : "com.example.agent",
      serviceIdentifier: field == .serviceIdentifier ? "com.example.other" : "com.example.service",
      bundleVersion: field == .bundleVersion ? "2" : "1",
      marketingVersion: field == .marketingVersion ? "1.1" : "1.0",
      signingIdentifier: field == .signingIdentifier ? "com.example.other" : "com.example.signing",
      teamIdentifier: field == .teamIdentifier ? "ZYXWV98765" : "ABCDE12345",
      codeDirectoryHash: hash("a", 40, .codeDirectoryHash),
      executableSHA256: hash("b", 64, .executableSHA256),
      launchAgentSHA256: hash("c", 64, .launchAgentSHA256),
      provisioningProfileSHA256: hash("d", 64, .provisioningProfileSHA256),
      sourceAppPath: field == .sourceAppPath
        ? "/Applications/Other.app" : "/Applications/IdleScreen.app"
    ))
}

@MainActor
@Suite("Camera agent mappings")
struct CameraAgentMappingTests {
  @Test("each registration state has its own service registration", arguments: registrationPairs)
  func registrationState(
    state: CameraAgentRegistrationState, expected: CameraAgentServiceRegistration
  ) {
    #expect(IdleScreenAppDelegate.cameraRegistration(from: state) == expected)
  }

  @Test(
    "a successful outcome reports the state it carries",
    arguments: SuccessOutcomeKind.allCases, registrationPairs)
  func successfulOutcome(
    kind: SuccessOutcomeKind,
    pair: (CameraAgentRegistrationState, CameraAgentServiceRegistration)
  ) {
    let outcome = kind.outcome(pair.0)

    #expect(IdleScreenAppDelegate.cameraRegistration(from: outcome) == pair.1)
    #expect(IdleScreenAppDelegate.cameraRegistrationState(from: outcome) == pair.0)
  }

  @Test(
    "a failed outcome is a failed registration that keeps its state",
    arguments: [
      CameraAgentRegistrationState.notRegistered, .enabled, .requiresApproval, .notFound,
    ])
  func failedRegistration(state: CameraAgentRegistrationState) {
    for operation in [CameraAgentRegistrationOperation.register, .unregister, .replace] {
      let outcome = failedOutcome(state, operation: operation)

      #expect(IdleScreenAppDelegate.cameraRegistration(from: outcome) == .failed)
      #expect(IdleScreenAppDelegate.cameraRegistrationState(from: outcome) == state)
    }
  }

  @Test("a replacement that ends up enabled succeeds")
  func replacementEnabled() {
    #expect(
      IdleScreenAppDelegate.cameraReplacement(from: .replaced(.enabled)) == .succeeded(.enabled))
  }

  @Test("a replacement that needs approval points to Login Items")
  func replacementNeedsApproval() {
    #expect(
      IdleScreenAppDelegate.cameraReplacement(from: .replaced(.requiresApproval))
        == .failed(
          "The replacement needs approval in Login Items.",
          serviceRegistration: .requiresApproval))
  }

  @Test(
    "a replacement that does not become enabled fails",
    arguments: [
      (CameraAgentRegistrationState.notRegistered, CameraAgentServiceRegistration.notRegistered),
      (.notFound, .notFound),
    ])
  func replacementNotEnabled(
    state: CameraAgentRegistrationState, registration: CameraAgentServiceRegistration
  ) {
    #expect(
      IdleScreenAppDelegate.cameraReplacement(from: .replaced(state))
        == .failed(
          "The replacement was submitted but did not become enabled.",
          serviceRegistration: registration))
  }

  @Test("a failed replacement reports the diagnostic", arguments: registrationPairs)
  func replacementFailed(
    state: CameraAgentRegistrationState, registration: CameraAgentServiceRegistration
  ) {
    #expect(
      IdleScreenAppDelegate.cameraReplacement(from: failedOutcome(state))
        == .failed(
          "CameraAgentTests (7): registration refused", serviceRegistration: registration))
  }

  @Test(
    "a replacement answered by another operation fails, even when enabled",
    arguments: [SuccessOutcomeKind.refreshed, .registered, .unregistered], registrationPairs)
  func replacementUnexpected(
    kind: SuccessOutcomeKind,
    pair: (CameraAgentRegistrationState, CameraAgentServiceRegistration)
  ) {
    #expect(
      IdleScreenAppDelegate.cameraReplacement(from: kind.outcome(pair.0))
        == .failed(
          "The camera agent replacement returned an unexpected operation result.",
          serviceRegistration: pair.1))
  }

  @Test(
    "each identity classification has its matching observation",
    arguments: [
      (
        CameraAgentIdentityHealthClassification.unknown,
        CameraAgentHelperIdentityObservation.unknown
      ),
      (.absent, .absent),
      (.stale, .stale),
      (.mismatched, .mismatched),
      (.current, .current),
    ])
  func identityObservation(
    classification: CameraAgentIdentityHealthClassification,
    expected: CameraAgentHelperIdentityObservation
  ) {
    #expect(IdleScreenAppDelegate.cameraIdentityObservation(from: classification) == expected)
  }

  @Test("every identity field changes the generation identifier", arguments: IdentityField.allCases)
  func generationIdentifierChanges(field: IdentityField) throws {
    let original = IdleScreenAppDelegate.cameraAgentGenerationIdentifier(try identity())
    let changed = IdleScreenAppDelegate.cameraAgentGenerationIdentifier(
      try identity(changing: field))

    #expect(original != changed)
  }

  @Test("hash letter case does not change the generation identifier")
  func generationIdentifierIgnoresHashCase() throws {
    let lowercase = try identity()
    let uppercase = try identity(uppercasedHashes: true)
    #expect(lowercase.codeDirectoryHash != uppercase.codeDirectoryHash)

    #expect(
      IdleScreenAppDelegate.cameraAgentGenerationIdentifier(lowercase)
        == IdleScreenAppDelegate.cameraAgentGenerationIdentifier(uppercase))
  }

  @Test("the generation identifier names the helper inside the source app")
  func generationIdentifierHelperPath() throws {
    #expect(
      IdleScreenAppDelegate.cameraAgentGenerationIdentifier(try identity()).contains(
        "path=/Applications/IdleScreen.app/Contents/Helpers/IdleScreenCameraAgent.app;"))
  }
}
