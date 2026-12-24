/// What idlescreenctl prints. Every line is fixed text, so nothing from a payload, a message or a path can reach the terminal.
public enum IdleScreenAgentCommandLine {
  public static let usage = """
    Usage: idlescreenctl <command> --app-group group.com.idlescreen.shared [options]

    Commands:
      hook       --provider codex|claude
                 Reads the provider's JSON payload on standard input.
      status     --provider codex|claude --session <id>
                 --state working|needsAttention|done|error
                 [--title <text>] [--message <text>] [--timeout <seconds>]
                 [--priority <-100 to 100>] [--look <Saved Look identifier>]
      clear      --provider codex|claude --session <id>
      clear-all

    Options come in --name value pairs. --timeout is clamped between 15 seconds and 24 hours.
    -h, --help, help  Show this help.
    """

  public static func isHelpRequest(_ arguments: [String]) -> Bool {
    ["--help", "-h", "help"].contains(arguments.first)
  }

  /// The one line a failure writes to standard error. Success writes nothing.
  public static func failureLine(for result: IdleScreenAgentCommandResult) -> String? {
    let problem: String
    switch result {
    case .success:
      return nil
    case .usage:
      problem = "the arguments aren't valid. Run idlescreenctl --help."
    case .malformedInput:
      problem = "the hook input couldn't be read. Send the provider's JSON on standard input."
    case .unavailable:
      problem =
        "shared storage isn't available. Use a signed copy of IdleScreen with --app-group group.com.idlescreen.shared."
    case .storageFailure:
      problem =
        "couldn't read or save IdleScreen's shared data. Open IdleScreen and check Settings → Diagnostics."
    }
    return "idlescreenctl: " + problem
  }
}
