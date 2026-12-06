import AppIntents

struct SAVEAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SavePlaceFromURLIntent(),
            phrases: [
                "Save this place to \(.applicationName)",
                "Add this URL to \(.applicationName)",
                "\(.applicationName) save this place"
            ],
            shortTitle: "Save URL",
            systemImageName: "tray.and.arrow.down"
        )

        AppShortcut(
            intent: SaveScreenshotIntent(),
            phrases: [
                "Save screenshot to \(.applicationName)",
                "Analyze screenshot with \(.applicationName)",
                "截圖存進 \(.applicationName)"
            ],
            shortTitle: "Save Screenshot",
            systemImageName: "camera.viewfinder"
        )

        AppShortcut(
            intent: AskSaveMemoryIntent(),
            phrases: [
                "Ask \(.applicationName) memory",
                "What did I save in \(.applicationName)",
                "\(.applicationName) recent memory"
            ],
            shortTitle: "Ask Memory",
            systemImageName: "sparkles"
        )
    }
}
