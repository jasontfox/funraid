import SwiftUI

struct ConnectionView: View {
    let state: FunraidState
    let editing: Bool
    let showDiagnostics: (() -> Void)?
    let onDone: () -> Void

    @State private var address: String
    @State private var apiKey = ""
    @State private var errorMessage: String?
    @State private var isSubmitting = false
    @State private var confirmsRemoval = false

    init(
        state: FunraidState,
        editing: Bool = false,
        showDiagnostics: (() -> Void)? = nil,
        onDone: @escaping () -> Void = {}
    ) {
        self.state = state
        self.editing = editing
        self.showDiagnostics = showDiagnostics
        self.onDone = onDone
        _address = State(initialValue: editing ? state.profile?.origin.absoluteString ?? "" : "")
    }

    var body: some View {
        Form {
            Section {
                TextField("HTTPS address", text: $address, prompt: Text("https://tower.example.ts.net"))
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField(editing ? "New API key" : "API key", text: $apiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text("Unraid server")
            } footer: {
                Text(editing
                     ? "The saved key is reused when the address stays the same."
                     : "Use the trusted HTTPS URL and a read-only key from Settings → Management Access in Unraid.")
            }
            .listRowBackground(Color.mochaSurface)
            .disabled(isSubmitting)

            if let message = errorMessage ?? state.startupError {
                Section {
                    Label(message, systemImage: "exclamationmark.circle")
                        .foregroundStyle(Color.mochaWarning)
                }
                .listRowBackground(Color.mochaSurface)
            }

            Section {
                Button(action: connect) {
                    Text(isSubmitting ? "Connecting…" : (editing ? "Save connection" : "Connect"))
                }
                .buttonStyle(ActionButtonStyle(symbol: "link", primary: true, busy: isSubmitting))
                .disabled(isSubmitting || address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .announceActionProgress("Connecting…", busy: isSubmitting)
                if editing {
                    Button("Remove server", role: .destructive) { confirmsRemoval = true }
                        .buttonStyle(ActionButtonStyle(symbol: "trash"))
                        .disabled(isSubmitting)
                }
            }
            .listRowBackground(Color.mochaSurface)

            if !editing { FunraidFooter(showDiagnostics: showDiagnostics) }
        }
        .scrollContentBackground(.hidden)
        .background(Color.mochaBase)
        .interactiveDismissDisabled(isSubmitting)
        .alert("Remove saved server?", isPresented: $confirmsRemoval) {
            Button("Remove server", role: .destructive) { removeServer() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This clears the saved address and key from Funraid.")
        }
    }

    private func connect() {
        guard !isSubmitting else { return }
        let submittedGeneration = state.generation
        let submittedAddress = address
        let submittedKey = apiKey
        isSubmitting = true
        errorMessage = nil
        Task {
            defer { isSubmitting = false }
            do {
                try await state.connect(address: submittedAddress, enteredKey: submittedKey)
                apiKey = ""
                onDone()
            } catch is CancellationError {
                return
            } catch {
                guard state.generation == submittedGeneration, !Task.isCancelled else { return }
                errorMessage = error.localizedDescription
            }
        }
    }

    private func removeServer() {
        do {
            try state.removeProfile()
            apiKey = ""
            onDone()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
