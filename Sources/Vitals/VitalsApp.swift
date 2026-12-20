import AppKit

@main
enum VitalsApp {
    @MainActor
    static func main() {
        let args = CommandLine.arguments
        if args.count == 3, args[1] == "--write-icon" {
            do {
                try DockTileView.writeIconPNG(to: URL(fileURLWithPath: args[2]))
            } catch {
                FileHandle.standardError.write(Data("Cannot generate Vitals icon: \(error)\n".utf8))
                Darwin.exit(EXIT_FAILURE)
            }
            return
        }

        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.setActivationPolicy(PresentationMode.showsDockIcon ? .regular : .accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}
