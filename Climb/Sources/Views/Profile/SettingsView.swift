import SwiftUI

/// Settings modal/sheet
/// Matches the web's settings-modal
struct SettingsView: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject private var themeManager = ThemeManager.shared
    @Environment(\.dismiss) var dismiss

    @State private var firstName = ""
    @State private var instagramHandle = ""
    @State private var votePref = "everyone"
    @State private var selectedCity: City?
    @State private var originalFirstName = ""
    @State private var originalInstagramHandle = ""
    @State private var originalVotePref = "everyone"
    @State private var originalStateName = ""
    @State private var isSaving = false
    @State private var showPhotoSourceDialog = false
    @State private var isPreparingPhoto = false
    @State private var showLogoutConfirm = false
    @State private var showDeleteConfirm = false
    @State private var showDeleteFinalConfirm = false

    private var normalizedCurrentInstagram: String {
        instagramHandle
            .replacingOccurrences(of: "@", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasUnsavedChanges: Bool {
        let currentName = firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentState = selectedCity?.name ?? ""
        return currentName != originalFirstName
            || normalizedCurrentInstagram != originalInstagramHandle
            || votePref != originalVotePref
            || currentState != originalStateName
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 20) {
                    avatarSection
                    firstNameField
                    instagramHandleSection
                    genderSection
                    votePrefSection
                    CityPickerView(selectedCity: $selectedCity)
                    appearanceSection
                    restorePurchasesButton
                    contactSupportButton
                    legalLinksSection
                    signOutButton
                    deleteAccountSection
                }
                .padding(20)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if hasUnsavedChanges {
                    stickySaveBar
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: hasUnsavedChanges)
            .background(ClimbTheme.bgSecondary)
            .navigationTitle("Edit Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: { dismiss() }) {
                        Text("✕")
                            .font(.title2)
                            .foregroundColor(ClimbTheme.textMuted)
                    }
                }
            }
        }
        .onAppear { loadCurrentValues() }
        .photoSelectionFlow(
            showSourceDialog: $showPhotoSourceDialog,
            isPreparingPhoto: $isPreparingPhoto,
            onError: { message in
                appState.showToastMessage(message, type: .error)
            },
            onCropped: { cropped in
                Task { await uploadNewPhoto(cropped) }
            }
        )
        .alert("Sign Out", isPresented: $showLogoutConfirm) {
            Button("Sign Out", role: .destructive) {
                Task {
                    await appState.signOut()
                    dismiss()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Are you sure you want to sign out?")
        }
        .alert("Delete Account", isPresented: $showDeleteConfirm) {
            Button("Delete Permanently", role: .destructive) {
                showDeleteFinalConfirm = true
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Are you sure you want to permanently delete your account? This cannot be undone. All your data, votes, photos, and club memberships will be erased.")
        }
        .alert("Final Confirmation", isPresented: $showDeleteFinalConfirm) {
            Button("Yes, Delete My Account", role: .destructive) {
                Task {
                    await appState.deleteAccount()
                    dismiss()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This is your last chance. Tap to permanently delete your account.")
        }
    }

    private var avatarSection: some View {
        VStack(spacing: 10) {
            AsyncImage(url: URL(string: appState.currentProfile?.avatarUrl ?? "")) { phase in
                if case .success(let image) = phase {
                    image.resizable().scaledToFill()
                } else {
                    Rectangle().fill(ClimbTheme.bgPrimary)
                }
            }
            .frame(width: 100, height: 100)
            .clipped()
            .overlay(
                Rectangle()
                    .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8]))
                    .foregroundColor(ClimbTheme.borderColor)
            )

            Button(action: { showPhotoSourceDialog = true }) {
                Text(isPreparingPhoto ? "Loading Photo..." : "Change Photo")
            }
            .buttonStyle(BrutalistSmallButtonStyle())
            .disabled(isPreparingPhoto)
        }
    }

    private var supportMailURL: URL {
        URL(string: "mailto:anything@vexaiulkoo.resend.app?subject=Climb%20App%20Support") ?? URL(fileURLWithPath: "/")
    }

    private var firstNameField: some View {
        BrutalistTextField(
            label: "First Name",
            text: $firstName,
            placeholder: "Your first name",
            autocapitalization: .words,
            textContentType: .givenName
        )
    }

    private var instagramHandleSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Instagram Handle")
                .font(ClimbTheme.bodyFont(size: 14))
                .fontWeight(.bold)
                .foregroundColor(ClimbTheme.primaryColor)
                .textCase(.uppercase)
                .tracking(1)

            HStack(spacing: 4) {
                Text("@")
                    .font(ClimbTheme.bodyFont(size: 16))
                    .fontWeight(.bold)
                    .foregroundColor(ClimbTheme.primaryColor)
                    .padding(.leading, 12)

                TextField("yourusername", text: $instagramHandle)
                    .font(ClimbTheme.bodyFont(size: 16))
                    .foregroundColor(ClimbTheme.textMain)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                    .padding(.vertical, 12)
                    .padding(.trailing, 12)
            }
            .background(ClimbTheme.bgPrimary)
            .overlay(
                Rectangle()
                    .stroke(ClimbTheme.borderColor, lineWidth: ClimbTheme.borderWidth)
            )

            Text("Optional: Let others view your Instagram from Climb.")
                .font(ClimbTheme.bodyFont(size: 12))
                .foregroundColor(ClimbTheme.textMuted)
        }
    }

    private var genderSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Gender")
                .font(ClimbTheme.bodyFont(size: 14))
                .fontWeight(.bold)
                .foregroundColor(ClimbTheme.primaryColor)
                .textCase(.uppercase)
                .tracking(1)

            Text(genderDisplay)
                .font(ClimbTheme.bodyFont(size: 16))
                .foregroundColor(ClimbTheme.textMuted)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ClimbTheme.bgSecondary)
                .overlay(
                    Rectangle()
                        .stroke(ClimbTheme.borderColor, lineWidth: ClimbTheme.borderWidth)
                )

            Text("Gender cannot be changed.")
                .font(ClimbTheme.bodyFont(size: 12))
                .foregroundColor(ClimbTheme.textMuted)
        }
    }

    private var votePrefSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("I want to vote on")
                .font(ClimbTheme.bodyFont(size: 14))
                .fontWeight(.bold)
                .foregroundColor(ClimbTheme.primaryColor)
                .textCase(.uppercase)
                .tracking(1)

            HStack(spacing: 8) {
                ForEach(["male", "female", "everyone"], id: \.self) { pref in
                    Button(action: { votePref = pref }) {
                        Text(pref == "everyone" ? "Everyone" : (pref == "male" ? "Boys" : "Girls"))
                            .font(ClimbTheme.bodyFont(size: 14))
                            .fontWeight(.bold)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(votePref == pref ? ClimbTheme.primaryColor : ClimbTheme.bgSecondary)
                            .foregroundColor(ClimbTheme.textMain)
                            .overlay(
                                Rectangle()
                                    .stroke(ClimbTheme.borderColor, lineWidth: votePref == pref ? 3 : 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Appearance")
                .font(ClimbTheme.bodyFont(size: 14))
                .fontWeight(.bold)
                .foregroundColor(ClimbTheme.primaryColor)
                .textCase(.uppercase)
                .tracking(1)

            VStack(spacing: 12) {
                // Auto switch that reacts to system settings
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Auto (Match System)")
                            .font(ClimbTheme.bodyFont(size: 15))
                            .fontWeight(.bold)
                            .foregroundColor(ClimbTheme.textMain)
                        Text("Follow iOS system Light / Dark mode")
                            .font(ClimbTheme.bodyFont(size: 12))
                            .foregroundColor(ClimbTheme.textMuted)
                    }

                    Spacer()

                    Toggle("", isOn: $themeManager.autoMatchSystem)
                        .labelsHidden()
                        .tint(ClimbTheme.accentColor)
                }

                Divider()
                    .background(ClimbTheme.borderColor.opacity(0.3))

                // Manual Dark Mode toggle
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Dark Mode")
                            .font(ClimbTheme.bodyFont(size: 15))
                            .fontWeight(.bold)
                            .foregroundColor(themeManager.autoMatchSystem ? ClimbTheme.textMuted : ClimbTheme.textMain)
                        Text(themeManager.autoMatchSystem ? "Auto switch enabled" : (themeManager.isDarkMode ? "Dark mode on" : "Dark mode off"))
                            .font(ClimbTheme.bodyFont(size: 12))
                            .foregroundColor(ClimbTheme.textMuted)
                    }

                    Spacer()

                    Toggle("", isOn: $themeManager.isDarkMode)
                        .labelsHidden()
                        .tint(ClimbTheme.accentColor)
                        .disabled(themeManager.autoMatchSystem)
                        .opacity(themeManager.autoMatchSystem ? 0.35 : 1.0)
                }
            }
            .padding(14)
            .background(ClimbTheme.bgSecondary)
            .overlay(
                Rectangle()
                    .stroke(ClimbTheme.borderColor, lineWidth: ClimbTheme.borderWidth)
            )
        }
    }

    private var stickySaveBar: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(ClimbTheme.borderColor)
                .frame(height: 2)

            saveButton
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
        }
        .background(ClimbTheme.bgSecondary)
    }

    private var saveButton: some View {
        Button(action: { Task { await saveSettings() } }) {
            if isSaving {
                ProgressView().tint(.black)
            } else {
                Text("Save Changes")
            }
        }
        .buttonStyle(BrutalistPrimaryButtonStyle(isFullWidth: true))
        .disabled(isSaving)
    }

    private var restorePurchasesButton: some View {
        Button(action: {
            Task {
                appState.showToastMessage("Restoring purchases...", type: .info)
                await StoreKitManager.shared.restorePurchases()
                if StoreKitManager.shared.isGradePurchased {
                    await appState.syncGradePurchaseToProfile()
                    appState.showToastMessage("Personal Grade unlocked and restored!", type: .success)
                } else if let error = StoreKitManager.shared.errorMessage {
                    appState.showToastMessage(error, type: .error)
                } else {
                    appState.showToastMessage("Purchases restored.", type: .success)
                }
            }
        }) {
            Text("Restore Purchases")
                .font(ClimbTheme.bodyFont(size: 16))
                .fontWeight(.bold)
                .textCase(.uppercase)
                .foregroundColor(ClimbTheme.textMain)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(ClimbTheme.bgSecondary)
                .overlay(
                    Rectangle()
                        .stroke(ClimbTheme.borderColor, lineWidth: ClimbTheme.borderWidth)
                )
        }
        .buttonStyle(.plain)
    }

    private var contactSupportButton: some View {
        Link(destination: supportMailURL) {
            Text("Contact Support")
                .font(ClimbTheme.bodyFont(size: 16))
                .fontWeight(.bold)
                .textCase(.uppercase)
                .foregroundColor(ClimbTheme.textMain)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(ClimbTheme.bgSecondary)
                .overlay(
                    Rectangle()
                        .stroke(ClimbTheme.borderColor, lineWidth: ClimbTheme.borderWidth)
                )
        }
        .buttonStyle(.plain)
    }

    private var legalLinksSection: some View {
        HStack(spacing: 12) {
            Link(destination: URL(string: "https://climb.side-eye.xyz/privacy.html")!) {
                Text("Privacy Policy")
                    .font(ClimbTheme.bodyFont(size: 14))
                    .fontWeight(.bold)
                    .textCase(.uppercase)
                    .foregroundColor(ClimbTheme.textMain)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(ClimbTheme.bgSecondary)
                    .overlay(
                        Rectangle()
                            .stroke(ClimbTheme.borderColor, lineWidth: ClimbTheme.borderWidth)
                    )
            }
            .buttonStyle(.plain)

            Link(destination: URL(string: "https://climb.side-eye.xyz/terms.html")!) {
                Text("Terms of Use")
                    .font(ClimbTheme.bodyFont(size: 14))
                    .fontWeight(.bold)
                    .textCase(.uppercase)
                    .foregroundColor(ClimbTheme.textMain)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(ClimbTheme.bgSecondary)
                    .overlay(
                        Rectangle()
                            .stroke(ClimbTheme.borderColor, lineWidth: ClimbTheme.borderWidth)
                    )
            }
            .buttonStyle(.plain)
        }
    }

    private var signOutButton: some View {
        Button("Sign Out") {
            showLogoutConfirm = true
        }
        .font(ClimbTheme.bodyFont(size: 16))
        .fontWeight(.bold)
        .textCase(.uppercase)
        .foregroundColor(ClimbTheme.errorColor)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color.clear)
        .overlay(
            Rectangle()
                .stroke(ClimbTheme.errorColor, lineWidth: ClimbTheme.borderWidth)
        )
    }

    private var deleteAccountSection: some View {
        VStack(spacing: 6) {
            Rectangle()
                .fill(ClimbTheme.borderColor)
                .frame(height: 2)
                .padding(.vertical, 12)
                .opacity(0.3)

            Button("Delete Account") {
                showDeleteConfirm = true
            }
            .font(ClimbTheme.bodyFont(size: 14))
            .foregroundColor(ClimbTheme.errorColor)

            Text("This will permanently delete your account and all data.")
                .font(ClimbTheme.bodyFont(size: 12))
                .foregroundColor(ClimbTheme.textMuted)
                .multilineTextAlignment(.center)
        }
    }

    private var genderDisplay: String {
        guard let gender = appState.currentProfile?.gender else { return "" }
        return gender.capitalized
    }

    private func loadCurrentValues() {
        let name = appState.currentProfile?.firstName ?? ""
        let cleanIg = (appState.currentProfile?.instagramHandle ?? "")
            .replacingOccurrences(of: "@", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let pref = appState.currentProfile?.votePreference ?? "everyone"
        let stateName = appState.currentProfile?.state ?? ""
        let matchedCity = stateName.isEmpty ? nil : CITIES.first { $0.name == stateName }

        firstName = name
        instagramHandle = cleanIg
        votePref = pref
        selectedCity = matchedCity

        originalFirstName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        originalInstagramHandle = cleanIg
        originalVotePref = pref
        originalStateName = matchedCity?.name ?? ""
    }

    private func saveSettings() async {
        guard let city = selectedCity else {
            appState.showToastMessage("Please select a region.", type: .error)
            return
        }

        isSaving = true
        let trimmedName = firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanIg = normalizedCurrentInstagram
        do {
            try await appState.updateProfile(
                firstName: trimmedName,
                votePref: votePref,
                state: city.name,
                lat: city.lat,
                lng: city.lng
            )
            _ = await appState.saveInstagramHandle(rawHandle: cleanIg, silent: true)
            originalFirstName = trimmedName
            originalInstagramHandle = cleanIg
            originalVotePref = votePref
            originalStateName = city.name
            appState.showToastMessage("Settings saved!", type: .success)
            dismiss()
            await appState.loadNextMatchup()
        } catch {
            appState.showToastMessage("Failed to save settings.", type: .error)
        }
        isSaving = false
    }

    private func uploadNewPhoto(_ cropped: UIImage) async {
        guard let imageData = cropped.jpegData(compressionQuality: 0.85) else { return }

        appState.showToastMessage("Uploading photo...", type: .info)
        do {
            _ = try await appState.uploadAvatar(imageData: imageData)
            appState.showToastMessage("Profile photo updated!", type: .success)
        } catch {
            appState.showToastMessage("Failed to update photo.", type: .error)
        }
    }
}
