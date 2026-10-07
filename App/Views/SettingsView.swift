import DictatorKit
import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var address = Settings().address
    @State private var token = Settings().token
    @State private var check: Check = .idle

    private enum Check {
        case idle, running
        case ok(String)
        case failed(String)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("mac.example.ts.net", text: $address)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("API token (optional)", text: $token)
                } header: {
                    Text("whisper-sidecar")
                } footer: {
                    Text("The address of your sidecar. Without http:// or https://, Dictator uses https for host names and http for IP addresses.")
                }

                Section {
                    Button("Check connection", systemImage: "antenna.radiowaves.left.and.right", action: runCheck)
                        .disabled(Server(address: address) == nil)
                    switch check {
                    case .idle:
                        EmptyView()
                    case .running:
                        ProgressView()
                    case .ok(let message):
                        Label(message, systemImage: "checkmark.circle").foregroundStyle(.green)
                    case .failed(let message):
                        Label(message, systemImage: "xmark.circle").foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        save()
                        dismiss()
                    }
                }
            }
        }
    }

    private func save() {
        let settings = Settings()
        settings.address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        settings.token = token.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func runCheck() {
        guard let server = Server(address: address, token: token) else { return }
        check = .running
        Task {
            do {
                let info = try await server.info()
                if let backend = info.backend {
                    check = .ok([backend, info.model].compactMap(\.self).joined(separator: ", "))
                } else {
                    check = .failed(info.loadError ?? "The sidecar has no backend loaded.")
                }
            } catch {
                check = .failed(error.localizedDescription)
            }
        }
    }
}
