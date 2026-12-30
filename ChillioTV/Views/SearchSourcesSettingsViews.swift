import SwiftUI

// MARK: - Smart Search, QR Mobile Pairing & Sources Manager, and Settings

struct SmartSearchView: View {
    @EnvironmentObject private var repo: LibraryRepository
    @State private var query: String = ""
    @State private var selectedItem: MediaItem?

    private var results: [MediaItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return repo.trendingItems }
        return repo.visibleItems.filter { item in
            item.title.lowercased().contains(q)
                || (item.originalTitle?.lowercased().contains(q) ?? false)
                || item.groupCategory.lowercased().contains(q)
                || item.genres.contains(where: { $0.lowercased().contains(q) })
                || item.cast.contains(where: { $0.name.lowercased().contains(q) })
        }
    }

    private let columns = [GridItem(.adaptive(minimum: 260, maximum: 290), spacing: 32)]

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientThemeBackground(theme: repo.theme, backdropURL: nil)

                ScrollView {
                    LazyVGrid(columns: columns, spacing: 38) {
                        ForEach(results) { item in
                            PosterCardView(item: item) {
                                if item.kind == .liveChannel {
                                    repo.startPlayback(item: item)
                                } else {
                                    selectedItem = item
                                }
                            }
                        }
                    }
                    .padding(52)
                }
            }
            .searchable(
                text: $query,
                prompt: L10n.t("ابحث عن قناة، فيلم، مسلسل، أو ممثل...", "Search channels, movies, series, or cast...", lang: repo.language)
            )
            .navigationDestination(item: $selectedItem) { item in
                MediaDetailView(item: item)
            }
        }
    }
}

// MARK: - Unified Sources & Phone QR Code Pairing Screen

struct SourcesAndQRView: View {
    @EnvironmentObject private var repo: LibraryRepository
    @ObservedObject private var server: CompanionPairingServer

    @State private var showAddSheet: Bool = false
    @State private var draftType: SourceType = .xtreamCodes
    @State private var draftName: String = ""
    @State private var draftServerURL: String = ""
    @State private var draftUsername: String = ""
    @State private var draftPassword: String = ""
    @State private var draftAPIToken: String = ""
    @State private var draftEPGURL: String = ""

    init(server: CompanionPairingServer) {
        self.server = server
    }

    var body: some View {
        ZStack {
            AmbientThemeBackground(theme: repo.theme, backdropURL: nil)

            HStack(alignment: .top, spacing: 40) {
                // Left Panel: Instant QR Code Phone Pairing
                VStack(spacing: 22) {
                    Label(
                        L10n.t("الاقتران السريع من الجوال عبر QR", "Quick Phone Pairing via QR", lang: repo.language),
                        systemImage: "qrcode.viewfinder"
                    )
                    .font(.title3.bold())
                    .foregroundStyle(repo.theme.accentColor)

                    Text(L10n.t(
                        "امسح رمز QR بكاميرا جوالك (على نفس شبكة Wi-Fi) للصق روابط Xtream أو M3U أو Stremio أو Real-Debrid مباشرة بدون الكتابة بريموت Apple TV.",
                        "Scan this QR code with your phone on the same Wi-Fi network to paste Xtream, M3U, Stremio, or Real-Debrid links effortlessly.",
                        lang: repo.language
                    ))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                    if let qrImg = server.qrCodeImage {
                        Image(uiImage: qrImg)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 250, height: 250)
                            .padding(18)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    } else {
                        ProgressView()
                            .frame(width: 250, height: 250)
                    }

                    Text(server.pairingURLString)
                        .font(.headline.monospaced())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.45), in: Capsule())

                    if let lastReceived = server.lastReceivedMessage {
                        Label(
                            L10n.t("تم استلام: \(lastReceived)", "Received: \(lastReceived)", lang: repo.language),
                            systemImage: "checkmark.circle.fill"
                        )
                        .foregroundStyle(.green)
                        .font(.callout.bold())
                    }
                }
                .padding(36)
                .frame(width: 540)
                .background(repo.theme.cardSurfaceColor, in: RoundedRectangle(cornerRadius: 30, style: .continuous))

                // Right Panel: Connected Sources & Manual Add
                VStack(alignment: .leading, spacing: 24) {
                    HStack {
                        Text(L10n.t("المصادر المتصلة (\(repo.accounts.count))", "Connected Sources (\(repo.accounts.count))", lang: repo.language))
                            .font(.title2.bold())
                        Spacer()
                        Button {
                            showAddSheet = true
                        } label: {
                            Label(L10n.t("إضافة مصدر يدوياً", "Add Source", lang: repo.language), systemImage: "plus")
                        }

                        Button {
                            Task { await repo.syncAllSources() }
                        } label: {
                            Label(
                                repo.isSyncing
                                    ? L10n.t("جاري المزامنة...", "Syncing...", lang: repo.language)
                                    : L10n.t("تحديث الكل", "Sync All", lang: repo.language),
                                systemImage: "arrow.clockwise"
                            )
                        }
                    }

                    if let err = repo.lastErrorMessage {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    if repo.accounts.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(L10n.t("يعمل التطبيق حالياً بوضع العرض التجريبي المدمج.", "Currently running with the built-in showcase catalog.", lang: repo.language))
                                .font(.headline)
                            Text(L10n.t("امسح رمز QR على اليمين أو اضغط (إضافة مصدر يدوياً) لربط اشتراك Xtream Codes أو M3U أو إضافات Stremio أو Real-Debrid.", "Scan the QR code or click Add Source to connect your Xtream Codes, M3U playlist, Stremio add-ons, or Real-Debrid account.", lang: repo.language))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        .padding(28)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(repo.theme.cardSurfaceColor, in: RoundedRectangle(cornerRadius: 24))
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 16) {
                                ForEach(repo.accounts) { account in
                                    HStack(spacing: 18) {
                                        Image(systemName: account.type.iconName)
                                            .font(.title2)
                                            .foregroundStyle(repo.theme.accentColor)
                                            .frame(width: 48)

                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(account.name)
                                                .font(.headline)
                                            Text("\(account.type.displayName) • \(account.serverURL)")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        Button(role: .destructive) {
                                            repo.removeAccount(account)
                                        } label: {
                                            Image(systemName: "trash")
                                        }
                                    }
                                    .padding(22)
                                    .background(repo.theme.cardSurfaceColor, in: RoundedRectangle(cornerRadius: 20))
                                }
                            }
                        }
                    }
                }
            }
            .padding(48)
        }
        .onAppear {
            server.start()
        }
        .sheet(isPresented: $showAddSheet) {
            manualAddSourceSheet
        }
    }

    private var manualAddSourceSheet: some View {
        NavigationStack {
            Form {
                Picker(L10n.t("نوع المصدر", "Source Type", lang: repo.language), selection: $draftType) {
                    ForEach(SourceType.allCases) { st in
                        Text(st.displayName).tag(st)
                    }
                }
                TextField(L10n.t("اسم المصدر", "Display Name", lang: repo.language), text: $draftName)

                if draftType != .realDebrid {
                    TextField(
                        draftType == .stremioAddon ? "https://addon.example.com/manifest.json" : "http://server.example.com:8080",
                        text: $draftServerURL
                    )
                }

                if draftType == .xtreamCodes {
                    TextField("Username", text: $draftUsername)
                    SecureField("Password", text: $draftPassword)
                }

                if draftType == .realDebrid {
                    SecureField("Real-Debrid Bearer API Token", text: $draftAPIToken)
                }

                if draftType == .xtreamCodes || draftType == .m3uPlaylist {
                    TextField(L10n.t("رابط XMLTV EPG (اختياري)", "Optional XMLTV EPG URL", lang: repo.language), text: $draftEPGURL)
                }

                Button(L10n.t("إضافة ومزامنة الآن", "Save & Sync", lang: repo.language)) {
                    let acc = SourceAccount(
                        name: draftName.isEmpty ? draftType.displayName : draftName,
                        type: draftType,
                        serverURL: draftServerURL,
                        username: draftUsername,
                        password: draftPassword,
                        apiToken: draftAPIToken,
                        epgURL: draftEPGURL
                    )
                    repo.addAccount(acc)
                    draftName = ""
                    draftServerURL = ""
                    draftUsername = ""
                    draftPassword = ""
                    draftAPIToken = ""
                    draftEPGURL = ""
                    showAddSheet = false
                }
            }
            .navigationTitle(L10n.t("إضافة مصدر جديد", "New Source", lang: repo.language))
        }
    }
}

// MARK: - Settings Screen (Themes, Dual Engine, Subtitles, API Keys, iCloud Sync)

struct SettingsView: View {
    @EnvironmentObject private var repo: LibraryRepository

    var body: some View {
        ZStack {
            AmbientThemeBackground(theme: repo.theme, backdropURL: nil)

            Form {
                Section(L10n.t("الملف الشخصي النشط والمزامنة السحابية", "Active Profile & iCloud Sync", lang: repo.language)) {
                    HStack {
                        Label(
                            repo.activeProfile?.name ?? "Default",
                            systemImage: repo.activeProfile?.avatarSymbol ?? "person.circle"
                        )
                        Spacer()
                        Button(L10n.switchProfile(repo.language)) {
                            repo.activeProfile = nil
                        }
                    }

                    Button {
                        Task {
                            await repo.cloudSync.pushToCloud(accounts: repo.accounts, profiles: repo.profiles)
                        }
                    } label: {
                        HStack {
                            Label(L10n.t("مزامنة الآن مع iCloud", "Sync Now with iCloud", lang: repo.language), systemImage: "icloud.and.arrow.up")
                            Spacer()
                            Text(repo.cloudSync.syncStatusMessage)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Button {
                        Task {
                            if let restored = await repo.cloudSync.pullFromCloud() {
                                repo.accounts = restored.accounts
                                repo.profiles = restored.profiles
                            }
                        }
                    } label: {
                        Label(L10n.t("استعادة البيانات من iCloud", "Restore from iCloud", lang: repo.language), systemImage: "icloud.and.arrow.down")
                    }
                }

                Section(L10n.t("المظهر واللغة والتقييمات", "Theme, Language & Poster Badges", lang: repo.language)) {
                    Picker(L10n.t("اللغة (Language)", "Language", lang: repo.language), selection: $repo.language) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(lang.displayName).tag(lang)
                        }
                    }

                    Picker(L10n.t("ثيم الواجهة", "Interface Theme", lang: repo.language), selection: $repo.theme) {
                        ForEach(ChillioThemeID.allCases) { th in
                            Text(th.localizedTitle(isArabic: repo.isArabic)).tag(th)
                        }
                    }

                    Picker(L10n.t("شارات التقييم على البوسترات", "Poster Rating Badges", lang: repo.language), selection: $repo.posterRatingDisplay) {
                        Text(L10n.t("IMDb + Rotten Tomatoes", "IMDb + Rotten Tomatoes", lang: repo.language)).tag(PosterRatingDisplay.allBadges)
                        Text(L10n.t("IMDb فقط", "IMDb Only", lang: repo.language)).tag(PosterRatingDisplay.imdbOnly)
                        Text(L10n.t("إخفاء", "Hidden", lang: repo.language)).tag(PosterRatingDisplay.hidden)
                    }
                }

                Section(L10n.t("محرك الفيديو والترجمة", "Dual Video Engine & Subtitles", lang: repo.language)) {
                    Picker(L10n.t("محرك التشغيل", "Playback Engine", lang: repo.language), selection: $repo.playerEngine) {
                        ForEach(PlayerEngineMode.allCases) { mode in
                            Text(mode.title(isArabic: repo.isArabic)).tag(mode)
                        }
                    }

                    Picker(L10n.t("الارتفاع الرأسي للترجمة", "Subtitle Vertical Position", lang: repo.language), selection: $repo.subtitleAppearance.verticalPosition) {
                        ForEach(SubtitleVerticalPosition.allCases) { pos in
                            Text(pos.title(isArabic: repo.isArabic)).tag(pos)
                        }
                    }

                    Picker(L10n.t("خلفية الترجمة", "Subtitle Background", lang: repo.language), selection: $repo.subtitleAppearance.backgroundMode) {
                        ForEach(SubtitleBackgroundMode.allCases) { bg in
                            Text(bg.title(isArabic: repo.isArabic)).tag(bg)
                        }
                    }
                }

                Section(L10n.t("مفاتيح الإثراء الذكي والترجمات (اختياري)", "Metadata & Subtitles API Keys", lang: repo.language)) {
                    TextField("TMDB API v3 Key", text: $repo.tmdbAPIKey)
                    TextField("OpenSubtitles.com REST API Key", text: $repo.openSubtitlesAPIKey)
                }
            }
            .padding(40)
        }
    }
}
