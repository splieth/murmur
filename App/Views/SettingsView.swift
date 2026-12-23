import MurmurKit
import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var address = Settings().address
    @State private var token = Settings().token
    @State private var viaOpenAI = Settings().viaOpenAI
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
                    Text("The address of your sidecar. Without http:// or https://, Murmur uses https for host names and http for IP addresses.")
                }

                Section {
                    Toggle("Transcribe with OpenAI", isOn: $viaOpenAI)
                } footer: {
                    Text("The sidecar passes your recordings on to OpenAI and does not use its own model. They leave your computer, and OpenAI's terms apply. The sidecar needs an OpenAI API key for this.")
                }
                .onChange(of: viaOpenAI) { check = .idle }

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
        settings.viaOpenAI = viaOpenAI
    }

    private func runCheck() {
        guard let server = Server(address: address, token: token, viaOpenAI: viaOpenAI) else { return }
        check = .running
        Task {
            do {
                check = .ok(try await server.info().summary(viaOpenAI: server.viaOpenAI))
            } catch {
                check = .failed(error.localizedDescription)
            }
        }
    }
}
