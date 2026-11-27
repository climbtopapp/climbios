import SwiftUI

/// Reworked "Me" tab: Personal Grade, Rankings, and Regional Vote Insights
/// Gated behind the $0.99 Personal Grade StoreKit 2 paywall (Product ID: "grade", Apple ID: "6792864994")
/// Settings remains accessible in the top header so all users can manage profile, Dark Mode, Instagram handle, and Account Deletion.
struct ProfileView: View {
    @EnvironmentObject var appState: AppState
    @StateObject private var storeKit = StoreKitManager.shared

    @State private var rankStats: UserRankStats?
    @State private var regionalStats: [RegionalVoteStat] = []
    @State private var isLoadingData = false
    @State private var instagramHandle = ""
    @State private var isSavingIg = false

    private var hasAccess: Bool {
        storeKit.isGradePurchased || (appState.currentProfile?.hasGradePass ?? false)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Always-visible top user header with Settings button (Guideline 5.1.1(v) compliant)
                topProfileHeader

                if hasAccess {
                    unlockedDashboard
                } else {
                    paywallView
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ClimbTheme.bgPrimary)
        .sheet(isPresented: $appState.showSettings) {
            SettingsView()
                .environmentObject(appState)
        }
        .task {
            await loadData()
        }
        .onChange(of: storeKit.isGradePurchased) { _, purchased in
            if purchased {
                Task {
                    await appState.syncGradePurchaseToProfile()
                    await loadUnlockedAnalytics()
                }
            }
        }
    }

    // MARK: - Top Header (Always Accessible)

    private var topProfileHeader: some View {
        HStack(spacing: 12) {
            AsyncImage(url: URL(string: appState.currentProfile?.avatarUrl ?? "")) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    Rectangle().fill(ClimbTheme.bgPrimary)
                }
            }
            .frame(width: 54, height: 54)
            .clipped()
            .overlay(
                Rectangle()
                    .stroke(ClimbTheme.borderColor, lineWidth: 2)
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(appState.currentProfile?.firstName ?? maskEmail(appState.currentProfile?.email))
                    .font(ClimbTheme.displayFont(size: 20))
                    .foregroundColor(ClimbTheme.textMain)
                    .lineLimit(1)

                Text("Region: \(appState.currentProfile?.state ?? "Unknown")")
                    .font(ClimbTheme.bodyFont(size: 12))
                    .foregroundColor(ClimbTheme.textMuted)
                    .lineLimit(1)
            }

            Spacer()

            Button(action: { appState.showSettings = true }) {
                HStack(spacing: 5) {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 13))
                    Text("Settings")
                }
            }
            .buttonStyle(BrutalistSmallButtonStyle())
        }
        .padding(14)
        .background(ClimbTheme.bgSecondary)
        .overlay(
            Rectangle()
                .stroke(ClimbTheme.borderColor, lineWidth: ClimbTheme.borderWidth)
        )
    }

    // MARK: - Paywall ($0.99 Personal Grade)

    private var paywallView: some View {
        VStack(spacing: 18) {
            // Hero Badge
            VStack(spacing: 10) {
                ZStack {
                    Rectangle()
                        .fill(ClimbTheme.primaryColor)
                        .frame(width: 56, height: 56)
                        .overlay(
                            Rectangle()
                                .stroke(ClimbTheme.borderColor, lineWidth: ClimbTheme.borderWidth)
                        )
                    Image(systemName: "lock.fill")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundColor(ClimbTheme.primaryButtonText)
                }

                Text("PERSONAL GRADE")
                    .font(ClimbTheme.logoFont(size: 40))
                    .foregroundColor(ClimbTheme.primaryColor)
                    .shadow(color: .black, radius: 0, x: 2, y: 2)

                Text("Unlock your complete Climb Report — see your 0–100 grade, live rankings, and which regions vote you highest and lowest.")
                    .font(ClimbTheme.bodyFont(size: 13))
                    .foregroundColor(ClimbTheme.textMuted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)
            }

            // Preview Cards
            VStack(spacing: 10) {
                paywallFeatureRow(
                    icon: "chart.bar.fill",
                    title: "Personal Grade (0–100)",
                    subtitle: "Exact rating score based on head-to-head votes",
                    lockedBadge: "? / 100"
                )
                paywallFeatureRow(
                    icon: "trophy.fill",
                    title: "Your Official Rankings",
                    subtitle: "Global, Regional, and Club leaderboard positions",
                    lockedBadge: "#?"
                )
                paywallFeatureRow(
                    icon: "map.fill",
                    title: "Regional Vote Insights",
                    subtitle: "See which regions vote you most & least highly",
                    lockedBadge: "TOP / LOW"
                )
            }

            // Price Tag
            VStack(spacing: 4) {
                Text(storeKit.gradeProduct?.displayPrice ?? "$0.99")
                    .font(ClimbTheme.displayFont(size: 40))
                    .foregroundColor(ClimbTheme.accentColor)
                    .shadow(color: .black, radius: 0, x: 2, y: 2)

                Text("One-time purchase • Lifetime access")
                    .font(ClimbTheme.bodyFont(size: 12))
                    .fontWeight(.bold)
                    .foregroundColor(ClimbTheme.textMuted)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(ClimbTheme.bgPrimary)
            .overlay(
                Rectangle()
                    .stroke(ClimbTheme.borderColor, lineWidth: 2)
            )

            if let errorMsg = storeKit.errorMessage {
                Text(errorMsg)
                    .font(ClimbTheme.bodyFont(size: 12))
                    .fontWeight(.bold)
                    .foregroundColor(ClimbTheme.errorColor)
                    .multilineTextAlignment(.center)
            }

            // Purchase CTA
            Button(action: {
                Task {
                    let success = await storeKit.purchaseGrade()
                    if success {
                        await appState.syncGradePurchaseToProfile()
                        await loadUnlockedAnalytics()
                        appState.showToastMessage("Personal Grade unlocked!", type: .success)
                    }
                }
            }) {
                HStack(spacing: 8) {
                    if storeKit.isLoading {
                        ProgressView().tint(ClimbTheme.primaryButtonText)
                    } else {
                        Image(systemName: "lock.open.fill")
                            .font(.system(size: 14))
                        Text("Unlock Personal Grade (\(storeKit.gradeProduct?.displayPrice ?? "$0.99"))")
                    }
                }
            }
            .buttonStyle(BrutalistPrimaryButtonStyle(isFullWidth: true))
            .disabled(storeKit.isLoading)

            // Restore Purchases (Required by App Store Review Guidelines 3.1.1)
            Button("Restore Purchases") {
                Task {
                    await storeKit.restorePurchases()
                    if storeKit.isGradePurchased {
                        await appState.syncGradePurchaseToProfile()
                        await loadUnlockedAnalytics()
                        appState.showToastMessage("Personal Grade restored!", type: .success)
                    } else if let err = storeKit.errorMessage {
                        appState.showToastMessage(err, type: .error)
                    } else {
                        appState.showToastMessage("No previous Personal Grade purchase found.", type: .info)
                    }
                }
            }
            .font(ClimbTheme.bodyFont(size: 13))
            .fontWeight(.bold)
            .foregroundColor(ClimbTheme.textMuted)
            .disabled(storeKit.isLoading)
            .padding(.top, 2)
        }
        .brutalistCard(padding: 20)
    }

    private func paywallFeatureRow(icon: String, title: String, subtitle: String, lockedBadge: String) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Rectangle()
                    .fill(ClimbTheme.primaryLight)
                    .frame(width: 38, height: 38)
                    .overlay(
                        Rectangle()
                            .stroke(ClimbTheme.borderColor, lineWidth: 2)
                    )
                Image(systemName: icon)
                    .font(.system(size: 16))
                    .foregroundColor(ClimbTheme.accentColor)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(ClimbTheme.bodyFont(size: 14))
                    .fontWeight(.bold)
                    .foregroundColor(ClimbTheme.textMain)
                Text(subtitle)
                    .font(ClimbTheme.bodyFont(size: 11))
                    .foregroundColor(ClimbTheme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()

            Text(lockedBadge)
                .font(ClimbTheme.displayFont(size: 12))
                .foregroundColor(ClimbTheme.textMuted)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(ClimbTheme.bgPrimary)
                .overlay(
                    Rectangle()
                        .stroke(ClimbTheme.borderColor, lineWidth: 1.5)
                )
        }
        .padding(10)
        .background(ClimbTheme.bgPrimary.opacity(0.6))
        .overlay(
            Rectangle()
                .stroke(ClimbTheme.borderColor, lineWidth: 2)
        )
    }

    // MARK: - Unlocked Analytics Dashboard

    private var unlockedDashboard: some View {
        VStack(spacing: 16) {
            personalGradeHeroCard
            rankingsCard
            regionalInsightsCard
            instagramQuickCard
            shareProfileButton
        }
    }

    private var numericScore: Int {
        guard let elo = appState.currentProfile?.elo else { return 80 }
        return min(100, max(1, Int((80.0 + (elo - 1200.0) * 0.04).rounded())))
    }

    private var totalRegionalVotesReceived: Int {
        regionalStats.reduce(0) { $0 + $1.totalVotes }
    }

    private var overallWinRateDisplay: String {
        let total = totalRegionalVotesReceived
        guard total > 0 else { return "--" }
        let wins = regionalStats.reduce(0) { $0 + $1.wins }
        let pct = (Double(wins) / Double(total)) * 100.0
        return String(format: "%.0f%%", pct)
    }

    private var personalGradeHeroCard: some View {
        VStack(spacing: 14) {
            HStack {
                Text("PERSONAL GRADE")
                    .font(ClimbTheme.bodyFont(size: 14))
                    .fontWeight(.bold)
                    .foregroundColor(ClimbTheme.primaryColor)
                    .tracking(1)
                Spacer()
                Text("OUT OF 100")
                    .font(ClimbTheme.bodyFont(size: 11))
                    .fontWeight(.bold)
                    .foregroundColor(ClimbTheme.textMuted)
            }

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(numericScore)")
                    .font(ClimbTheme.displayFont(size: 56))
                    .foregroundColor(ClimbTheme.textMain)
                    .shadow(color: ClimbTheme.primaryColor, radius: 0, x: 3, y: 3)

                Text("/ 100")
                    .font(ClimbTheme.displayFont(size: 22))
                    .foregroundColor(ClimbTheme.textMuted)

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    Text("WIN RATE")
                        .font(ClimbTheme.bodyFont(size: 10))
                        .fontWeight(.bold)
                        .foregroundColor(ClimbTheme.textMuted)
                    Text(overallWinRateDisplay)
                        .font(ClimbTheme.displayFont(size: 20))
                        .foregroundColor(ClimbTheme.accentColor)
                }
            }

            // Brutalist progress meter
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(ClimbTheme.bgPrimary)
                    Rectangle()
                        .fill(ClimbTheme.primaryColor)
                        .frame(width: max(6, geo.size.width * CGFloat(numericScore) / 100.0))
                }
            }
            .frame(height: 16)
            .overlay(
                Rectangle()
                    .stroke(ClimbTheme.borderColor, lineWidth: 2)
            )
        }
        .brutalistCard(padding: 20)
    }

    private var rankingsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("YOUR RANKINGS")
                .font(ClimbTheme.bodyFont(size: 15))
                .fontWeight(.bold)
                .foregroundColor(ClimbTheme.primaryColor)
                .tracking(1)
                .padding(.bottom, 8)

            Rectangle()
                .fill(ClimbTheme.borderColor)
                .frame(height: 2)
                .padding(.bottom, 12)

            rankRow(icon: "globe", label: "Global Rank", value: globalRankDisplay)

            Rectangle()
                .fill(ClimbTheme.borderColor)
                .frame(height: 2)
                .padding(.vertical, 8)
                .opacity(0.25)

            rankRow(icon: "mappin.circle.fill", label: "Region Rank", value: stateRankDisplay)

            Rectangle()
                .fill(ClimbTheme.borderColor)
                .frame(height: 2)
                .padding(.vertical, 8)
                .opacity(0.25)

            rankRow(icon: "person.3.fill", label: "Club Rank", value: clubRankDisplay)
        }
        .brutalistCard(padding: 20)
    }

    private func rankRow(icon: String, label: String, value: String) -> some View {
        HStack {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 14))
                    .foregroundColor(ClimbTheme.accentColor)
                Text(label)
                    .font(ClimbTheme.bodyFont(size: 14))
                    .foregroundColor(ClimbTheme.textMuted)
            }
            Spacer()
            Text(value)
                .font(ClimbTheme.displayFont(size: 16))
                .foregroundColor(ClimbTheme.textMain)
        }
        .padding(.vertical, 2)
    }

    // MARK: - Regional Insights Card

    private var highestRatedRegion: RegionalVoteStat? {
        let minSample = regionalStats.filter { $0.totalVotes >= 3 }
        let pool = minSample.isEmpty ? regionalStats : minSample
        return pool.max { a, b in
            if a.winRate != b.winRate { return a.winRate < b.winRate }
            return a.wins < b.wins
        }
    }

    private var lowestRatedRegion: RegionalVoteStat? {
        guard regionalStats.count >= 2 else { return nil }
        let minSample = regionalStats.filter { $0.totalVotes >= 3 }
        let pool = minSample.count >= 2 ? minSample : regionalStats
        return pool.min { a, b in
            if a.winRate != b.winRate { return a.winRate < b.winRate }
            return a.losses > b.losses
        }
    }

    private var regionalInsightsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("REGIONAL VOTE INSIGHTS")
                    .font(ClimbTheme.bodyFont(size: 15))
                    .fontWeight(.bold)
                    .foregroundColor(ClimbTheme.primaryColor)
                    .tracking(1)

                Text("Which regions vote you most highly and least highly")
                    .font(ClimbTheme.bodyFont(size: 12))
                    .foregroundColor(ClimbTheme.textMuted)
            }

            if isLoadingData {
                HStack {
                    Spacer()
                    ProgressView().tint(ClimbTheme.accentColor)
                    Spacer()
                }
                .padding(.vertical, 20)
            } else if regionalStats.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "map")
                        .font(.system(size: 28))
                        .foregroundColor(ClimbTheme.textMuted)
                    Text("No Regional Data Yet")
                        .font(ClimbTheme.bodyFont(size: 14))
                        .fontWeight(.bold)
                        .foregroundColor(ClimbTheme.textMain)
                    Text("As users across different regions vote on your photo, your highest and lowest voting regions will appear here.")
                        .font(ClimbTheme.bodyFont(size: 12))
                        .foregroundColor(ClimbTheme.textMuted)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            } else {
                // Highlight Boxes: Highest & Lowest
                HStack(spacing: 12) {
                    if let top = highestRatedRegion {
                        regionHighlightBox(
                            title: "MOST HIGHLY",
                            icon: "arrow.up.right",
                            stat: top,
                            accent: ClimbTheme.successColor
                        )
                    }

                    if let low = lowestRatedRegion {
                        regionHighlightBox(
                            title: "LEAST HIGHLY",
                            icon: "arrow.down.right",
                            stat: low,
                            accent: ClimbTheme.errorColor
                        )
                    }
                }

                Rectangle()
                    .fill(ClimbTheme.borderColor)
                    .frame(height: 2)
                    .opacity(0.25)

                // Full Breakdown List
                VStack(spacing: 10) {
                    ForEach(regionalStats) { stat in
                        VStack(spacing: 4) {
                            HStack {
                                Text(stat.region)
                                    .font(ClimbTheme.bodyFont(size: 13))
                                    .fontWeight(.bold)
                                    .foregroundColor(ClimbTheme.textMain)
                                    .lineLimit(1)

                                Spacer()

                                Text("\(stat.wins)W - \(stat.losses)L")
                                    .font(ClimbTheme.bodyFont(size: 11))
                                    .foregroundColor(ClimbTheme.textMuted)

                                Text(String(format: "%.0f%%", stat.winRate))
                                    .font(ClimbTheme.displayFont(size: 13))
                                    .foregroundColor(ClimbTheme.accentColor)
                                    .frame(width: 44, alignment: .trailing)
                            }

                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Rectangle()
                                        .fill(ClimbTheme.bgPrimary)
                                    Rectangle()
                                        .fill(stat.winRate >= 50 ? ClimbTheme.successColor.opacity(0.85) : ClimbTheme.errorColor.opacity(0.85))
                                        .frame(width: max(4, geo.size.width * CGFloat(min(100, max(0, stat.winRate))) / 100.0))
                                }
                            }
                            .frame(height: 8)
                            .overlay(
                                Rectangle()
                                    .stroke(ClimbTheme.borderColor, lineWidth: 1)
                            )
                        }
                    }
                }
            }
        }
        .brutalistCard(padding: 20)
    }

    private func regionHighlightBox(title: String, icon: String, stat: RegionalVoteStat, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(accent)
                Text(title)
                    .font(ClimbTheme.bodyFont(size: 10))
                    .fontWeight(.bold)
                    .foregroundColor(accent)
                    .tracking(0.5)
            }

            Text(stat.region)
                .font(ClimbTheme.displayFont(size: 15))
                .foregroundColor(ClimbTheme.textMain)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(String(format: "%.0f%%", stat.winRate))
                    .font(ClimbTheme.displayFont(size: 22))
                    .foregroundColor(ClimbTheme.textMain)
                Text("(\(stat.totalVotes) votes)")
                    .font(ClimbTheme.bodyFont(size: 10))
                    .foregroundColor(ClimbTheme.textMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(ClimbTheme.bgPrimary)
        .overlay(
            Rectangle()
                .stroke(accent, lineWidth: 2)
        )
    }

    // MARK: - Instagram Handle & Share

    private var instagramQuickCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                InstagramLogoView(size: 13, color: ClimbTheme.primaryColor)
                Text("Instagram Handle")
                    .font(ClimbTheme.bodyFont(size: 12))
                    .fontWeight(.bold)
                    .foregroundColor(ClimbTheme.primaryColor)
                    .textCase(.uppercase)
                    .tracking(1)
            }

            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    Text("@")
                        .font(ClimbTheme.bodyFont(size: 15))
                        .fontWeight(.bold)
                        .foregroundColor(ClimbTheme.primaryColor)
                        .padding(.leading, 10)

                    TextField("yourusername", text: $instagramHandle)
                        .font(ClimbTheme.bodyFont(size: 14))
                        .foregroundColor(ClimbTheme.textMain)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .padding(.vertical, 8)
                        .padding(.trailing, 8)
                }
                .background(ClimbTheme.bgPrimary)
                .overlay(
                    Rectangle()
                        .stroke(ClimbTheme.borderColor, lineWidth: ClimbTheme.borderWidth)
                )

                Button(action: {
                    Task {
                        isSavingIg = true
                        let clean = instagramHandle.replacingOccurrences(of: "@", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
                        _ = await appState.saveInstagramHandle(rawHandle: clean)
                        isSavingIg = false
                    }
                }) {
                    if isSavingIg {
                        ProgressView().tint(ClimbTheme.textMain)
                    } else {
                        Text("Save")
                            .font(ClimbTheme.bodyFont(size: 13))
                            .fontWeight(.bold)
                    }
                }
                .buttonStyle(BrutalistSmallButtonStyle())
                .disabled(isSavingIg)
            }
        }
        .brutalistCard(padding: 16)
    }

    private var shareProfileButton: some View {
        Button(action: shareProfile) {
            HStack(spacing: 8) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 16))
                Text("Share Profile")
            }
        }
        .buttonStyle(BrutalistPrimaryButtonStyle(isFullWidth: true))
    }

    // MARK: - Helpers

    private var globalRankDisplay: String {
        if let stats = rankStats, let r = stats.globalRank, let t = stats.totalGlobal, t > 0 {
            return "#\(r) / \(t)"
        }
        return "--"
    }

    private var stateRankDisplay: String {
        if let stats = rankStats, let r = stats.stateRank, let t = stats.totalState, t > 0 {
            return "#\(r) / \(t)"
        }
        return "--"
    }

    private var clubRankDisplay: String {
        guard appState.currentClubInfo != nil else { return "No Club" }
        if let myIndex = appState.currentClubMembers.firstIndex(where: { $0.userId == appState.currentUser?.id }) {
            return "#\(myIndex + 1) / \(appState.currentClubMembers.count)"
        }
        return "--"
    }

    private func loadData() async {
        await appState.fetchUserProfile()
        instagramHandle = appState.currentProfile?.instagramHandle?.replacingOccurrences(of: "@", with: "") ?? ""
        if hasAccess {
            await loadUnlockedAnalytics()
        }
    }

    private func loadUnlockedAnalytics() async {
        isLoadingData = true
        async let ranksTask = appState.loadUserRanks()
        async let regionsTask = appState.loadRegionalVoteStats()
        rankStats = await ranksTask
        regionalStats = await regionsTask
        isLoadingData = false
    }

    private func shareProfile() {
        guard let profile = appState.currentProfile else { return }

        let firstName = profile.firstName ?? "A climber"
        let eloGrade = eloToGrade(profile.elo)
        let globalRank = globalRankDisplay

        let shareText = "Check out \(firstName)'s profile on Climb! Personal Grade: \(eloGrade) (Global Rank: \(globalRank)). Join Climb to step up and make your way to the top!\n\nhttps://climb.side-eye.xyz"

        let activityVC = UIActivityViewController(
            activityItems: [shareText],
            applicationActivities: nil
        )

        if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let rootVC = windowScene.windows.first?.rootViewController {
            rootVC.present(activityVC, animated: true)
        }
    }
}
