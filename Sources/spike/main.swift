let arguments = Array(CommandLine.arguments.dropFirst())

switch arguments.first {
case "discover":
    await DiscoverCommand.run(arguments: Array(arguments.dropFirst()))
case "topology":
    await TopologyCommand.run(arguments: Array(arguments.dropFirst()))
case "group":
    await GroupCommand.run(arguments: Array(arguments.dropFirst()))
case "ungroup":
    await GroupCommand.ungroup()
default:
    print("usage: spike <command> [args]")
    print("commands:")
    print("  discover [--timeout <s>] [--source bonjour|ssdp]   list Sonos speakers on the LAN")
    print("  topology                         show Sonos groups and coordinators")
    print("  group <room> <room> …            group rooms, first room is the coordinator")
    print("  ungroup                          make every room standalone")
}
