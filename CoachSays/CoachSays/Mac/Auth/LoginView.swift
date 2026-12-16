#if os(macOS)
import SwiftUI
import WorkoutCore
import Persistence
import TrainerRoadSync

/// Optional TrainerRoad sign-in, shown as a sheet. Only needed for syncing.
struct LoginView: View {
    @Environment(AuthStore.self) private var authStore
    @State private var username = ""
    @State private var password = ""

    var body: some View {
        VStack(spacing: 20) {
            Text("Sign In to TrainerRoad")
                .font(.title2)
                .fontWeight(.semibold)

            Text("Optional — only needed to sync workouts with TrainerRoad.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            VStack(spacing: 12) {
                TextField("Email", text: $username)
                    .textFieldStyle(.roundedBorder)
                    .disabled(authStore.isLoggingIn)

                SecureField("Password", text: $password)
                    .textFieldStyle(.roundedBorder)
                    .disabled(authStore.isLoggingIn)
                    .onSubmit { login() }
            }
            .frame(width: 280)

            if let error = authStore.loginError {
                Text(error)
                    .foregroundStyle(.red)
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 280)
            }

            HStack {
                Button("Cancel") {
                    authStore.loginError = nil
                    authStore.showSignIn = false
                }
                .keyboardShortcut(.cancelAction)
                .disabled(authStore.isLoggingIn)

                Button(action: login) {
                    if authStore.isLoggingIn {
                        ProgressView()
                            .scaleEffect(0.7)
                            .frame(width: 80)
                    } else {
                        Text("Sign In")
                            .frame(width: 80)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(username.isEmpty || password.isEmpty || authStore.isLoggingIn)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(40)
        .frame(width: 400)
    }

    private func login() {
        guard !username.isEmpty, !password.isEmpty else { return }
        Task { await authStore.login(username: username, password: password) }
    }
}
#endif
