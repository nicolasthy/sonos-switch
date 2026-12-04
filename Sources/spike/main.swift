let arguments = Array(CommandLine.arguments.dropFirst())

switch arguments.first {
case "discover":
    await DiscoverCommand.run(arguments: Array(arguments.dropFirst()))
default:
    print("usage: spike <command> [args]")
    print("commands:")
    print("  discover [--timeout <s>] [--source bonjour|ssdp]   list Sonos speakers on the LAN")
}
