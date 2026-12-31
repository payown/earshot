import SwiftUI
import UniformTypeIdentifiers

struct ListeningPlacesSettingsView: View {
    #if EARSHOT_NAVIGATION_PREVIEW
    @Environment(PreviewLinks.self) private var links: PreviewLinks?
    #endif
    @Environment(ListeningPlacesService.self) private var service
    @Environment(PlayerService.self) private var player
    @State private var choosingFolder = false
    @State private var selectionError: String?
    @State private var forgetting = false
    @State private var confirmingRemoval = false

    var body: some View {
        Form {
            Section {
                Text("Listening Places can share this device's episode positions and played state with a folder you choose. Receiving playback places is a separate choice. Subscription exchange has its own switch.")
                Text("iCloud Sync separately syncs your Earshot library and listening progress between your devices through your private iCloud account. Listening Places does not require iCloud Sync or an Earshot account.")
            }

            #if EARSHOT_NAVIGATION_PREVIEW
            if links != nil {
                Section("On this device") {
                    NavigationLink("In-progress episodes") { PreviewListeningPlaces() }
                    PreviewPinMenu(link: .listeningPlaces)
                }
            }
            #endif

            Section("Folder") {
                LabeledContent("Selected folder", value: service.folderName ?? "None")

                Button(service.folderName == nil ? "Choose Folder" : "Choose a Different Folder") {
                    choosingFolder = true
                }
                .accessibilityHint("Opens the folder picker. Earshot creates a Listening Places folder inside your selection.")
            }

            Section {
                Toggle("Share listening places", isOn: Binding(
                    get: { service.enabled },
                    set: { value in Task { await service.setEnabled(value) } }
                ))
                .disabled(service.folderName == nil)
                .accessibilityHint("Writes this device's episode positions and played state to the selected folder")

                Toggle("Include podcast and episode names", isOn: Binding(
                    get: { service.includeLabels },
                    set: { value in Task { await service.setIncludeLabels(value) } }
                ))
                .disabled(!service.enabled)
                .accessibilityHint("Off keeps readable podcast and episode names out of the shared file")
            } header: {
                Text("Sharing")
            } footer: {
                Text("Names are off by default. Episode identifiers are shortened hashes. Sharing playback alone omits feed URLs.")
            }

            Section {
                Toggle("Receive playback places", isOn: Binding(
                    get: { service.receivePlaybackEnabled },
                    set: { service.setReceivePlaybackEnabled($0) }
                ))
                .disabled(service.folderName == nil)
                .accessibilityHint("Reads eligible public podcast playback places at launch and when you choose Sync Playback Now, and checks the next Queue episode before automatic playback. Does not import follows or folders.")

                Button("Sync Playback Now") {
                    Task {
                        await service.syncPlaybackNow(
                            loadedEpisodeID: { player.nowPlayingEpisode?.persistentModelID }
                        )
                    }
                }
                .disabled(!service.receivePlaybackEnabled || service.isReceivingPlayback)

                Text(service.receivePlaybackStatus)
                    .accessibilityLabel("Receiving status: \(service.receivePlaybackStatus)")
            } header: {
                Text("Receiving")
            } footer: {
                Text("Only podcasts verified as public and allowed on this device are eligible. A loaded episode waits until you leave it. Earshot checks the next Queue episode before automatic playback. If the folder provider is slow, playback uses the saved place already on this device. Your folder provider may need time to download new files.")
            }

            PlacesLibrarySection()

            Section("Status") {
                Text(statusText)
                    .accessibilityLabel("Listening Places status: \(statusText)")

                Button("Write Now") {
                    Task { await service.writeNow() }
                }
                .disabled((!service.enabled && !service.library.reviewed && !service.withdrawing) || service.status == .writing)
                .accessibilityHint("Writes the changes you have chosen to share")

                if service.folderName != nil {
                    Button("Disconnect Without Removing File") { forgetting = true }
                        .confirmationDialog("Leave the old file in place and disconnect?", isPresented: $forgetting,
                                            titleVisibility: .visible) {
                            Button("Disconnect", role: .destructive) {
                                Task { await service.forgetUnavailableFolder() }
                            }
                        } message: {
                            Text("The old file stays readable. Remove it in Files if you own it. Choosing a folder again uses a new device ID. Your library stays here.")
                        }
                    Button("Stop Sharing and Remove This Device", role: .destructive) {
                        confirmingRemoval = true
                    }
                    .accessibilityHint("Removes only this device's Listening Places file and forgets the selected folder")
                }
            }
        }
        .navigationTitle("Listening Places")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(
            isPresented: $choosingFolder,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                Task { await service.chooseFolder(url, enableSharing: false) }
            case .failure(let error):
                selectionError = error.localizedDescription
            }
        }
        .alert("Could Not Choose Folder", isPresented: Binding(
            get: { selectionError != nil },
            set: { if !$0 { selectionError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(selectionError ?? "Choose a folder and try again.")
        }
        .confirmationDialog(
            "Stop sharing listening places?",
            isPresented: $confirmingRemoval,
            titleVisibility: .visible
        ) {
            Button("Stop Sharing and Remove This Device", role: .destructive) {
                Task { await service.stopSharingAndRemoveDeviceFile() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Earshot will remove only this device's JSON file. Your listening progress stays in Earshot, and other devices' files are not changed.")
        }
    }

    private var statusText: String {
        switch service.status {
        case .notConfigured: "Choose a folder to begin."
        case .off: "Sharing is off."
        case .ready: "Ready. No changes need to be written."
        case .writing:
            "Writing listening places."
        case .lastWritten(let date): "Last written \(date.formatted(date: .abbreviated, time: .shortened))."
        case .failed(let message):
            "Could not write listening places. \(message)"
        }
    }
}
