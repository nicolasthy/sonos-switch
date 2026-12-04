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
case "state":
    await StateCommand.run(arguments: Array(arguments.dropFirst()))
case "volume":
    await VolumeCommand.run(arguments: Array(arguments.dropFirst()))
case "spotify":
    await SpotifyCommand.run(arguments: Array(arguments.dropFirst()))
case "fallback":
    await SpotifyCommand.fallback(arguments: Array(arguments.dropFirst()))
default:
    print("usage: spike <command> [args]")
    print("commands:")
    print("  discover [--timeout <s>] [--source bonjour|ssdp]   list Sonos speakers on the LAN")
    print("  topology                         show Sonos groups and coordinators")
    print("  group <room> <room> …            group rooms, first room is the coordinator")
    print("  ungroup                          make every room standalone")
    print("  state [--watch] [--interval <s>] [--seconds <n>] [--runs <n>]   poll rooms, groups, volume, mute, transport")
    print("  volume [<room> [<0-100>]]        show or set a room volume")
    print("  volume group <room> [<0-100>]    show or set the volume of the group containing <room>")
    print("  spotify web-token set|status|clear   manage the optional pasted web token (private route, unsupported, against Spotify's developer terms)")
    print("  fallback --to <room> [--via auto|connect|queue] [--resume] [--dry-run] [--cleanup] [--latency-ms <n>]   move what Spotify.app plays on this Mac to a Sonos room (Sonos queue, or the unsupported private Connect route with a web token)")
}
