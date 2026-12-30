import SwiftUI

// MARK: - Household Profile Selector & Siri Remote 4-Digit PIN Pad

struct ProfilePickerView: View {
    @EnvironmentObject private var repo: LibraryRepository

    @State private var pendingLockedProfile: UserProfile?
    @State private var enteredPIN: String = ""
    @State private var pinErrorShake: Bool = false
    @State private var showCreateProfileSheet: Bool = false

    // New Profile Form
    @State private var newName: String = ""
    @State private var newAvatar: String = "person.crop.circle.fill"
    @State private var newAccent: String = "#38BDF8"
    @State private var newPIN: String = ""
    @State private var newIsKids: Bool = false

    private let avatarChoices = [
        "sparkles.tv.fill", "film.stack.fill", "face.smiling.inverse",
        "gamecontroller.fill", "sportscourt.fill", "star.circle.fill"
    ]

    var body: some View {
        ZStack {
            AmbientThemeBackground(theme: repo.theme, backdropURL: nil)

            VStack(spacing: 48) {
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        Image(systemName: "play.tv.fill")
                            .font(.system(size: 46))
                            .foregroundStyle(repo.theme.accentColor)
                        Text("ChillioTV")
                            .font(.system(size: 52, weight: .heavy, design: .rounded))
                    }
                    Text(L10n.whosWatching(repo.language))
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 38) {
                    ForEach(repo.profiles) { profile in
                        Button {
                            handleProfileTap(profile)
                        } label: {
                            VStack(spacing: 18) {
                                ZStack(alignment: .bottomTrailing) {
                                    Circle()
                                        .fill(
                                            LinearGradient(
                                                colors: [Color(hex: profile.accentHex), Color(hex: profile.accentHex).opacity(0.45)],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .frame(width: 190, height: 190)
                                        .overlay(
                                            Image(systemName: profile.avatarSymbol)
                                                .font(.system(size: 70))
                                                .foregroundStyle(.white)
                                        )

                                    if profile.isLocked {
                                        Image(systemName: "lock.fill")
                                            .font(.headline)
                                            .foregroundStyle(.black)
                                            .padding(12)
                                            .background(Color.white, in: Circle())
                                    } else if profile.isKidsProfile {
                                        Text("KIDS")
                                            .font(.caption2.weight(.black))
                                            .foregroundStyle(.black)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(Color.green, in: Capsule())
                                    }
                                }

                                Text(profile.name)
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(.white)
                            }
                            .padding(24)
                        }
                        .buttonStyle(.card)
                    }

                    // Add New Household Profile Card
                    Button {
                        showCreateProfileSheet = true
                    } label: {
                        VStack(spacing: 18) {
                            Circle()
                                .strokeBorder(Color.white.opacity(0.25), lineWidth: 3)
                                .frame(width: 190, height: 190)
                                .overlay(
                                    Image(systemName: "plus")
                                        .font(.system(size: 56, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.8))
                                )
                            Text(L10n.t("إضافة ملف", "Add Profile", lang: repo.language))
                                .font(.title3)
                                .foregroundStyle(.secondary)
                        }
                        .padding(24)
                    }
                    .buttonStyle(.card)
                }
            }
        }
        .sheet(item: $pendingLockedProfile) { lockedProfile in
            pinUnlockSheet(for: lockedProfile)
        }
        .sheet(isPresented: $showCreateProfileSheet) {
            createProfileSheet
        }
    }

    private func handleProfileTap(_ profile: UserProfile) {
        if profile.isLocked {
            enteredPIN = ""
            pinErrorShake = false
            pendingLockedProfile = profile
        } else {
            repo.selectProfile(profile)
        }
    }

    private func pinUnlockSheet(for profile: UserProfile) -> some View {
        VStack(spacing: 30) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 56))
                .foregroundStyle(repo.theme.accentColor)

            Text(L10n.t("أدخل رمز PIN لملف \(profile.name)", "Enter PIN for \(profile.name)", lang: repo.language))
                .font(.title2.bold())

            HStack(spacing: 20) {
                ForEach(0..<4, id: \.self) { idx in
                    Circle()
                        .fill(idx < enteredPIN.count ? repo.theme.accentColor : Color.white.opacity(0.2))
                        .frame(width: 24, height: 24)
                }
            }
            .offset(x: pinErrorShake ? -12 : 0)

            LazyVGrid(columns: Array(repeating: GridItem(.fixed(110), spacing: 16), count: 3), spacing: 16) {
                ForEach(1...9, id: \.self) { digit in
                    pinDigitButton("\(digit)", profile: profile)
                }
                Button(L10n.t("مسح", "Clear", lang: repo.language)) {
                    enteredPIN = ""
                }
                pinDigitButton("0", profile: profile)
                Button(L10n.t("إلغاء", "Cancel", lang: repo.language)) {
                    pendingLockedProfile = nil
                }
            }
        }
        .padding(50)
    }

    private func pinDigitButton(_ digit: String, profile: UserProfile) -> some View {
        Button(digit) {
            guard enteredPIN.count < 4 else { return }
            enteredPIN.append(digit)
            if enteredPIN.count == 4 {
                if enteredPIN == profile.pinCode {
                    pendingLockedProfile = nil
                    repo.selectProfile(profile)
                } else {
                    withAnimation(.default.repeatCount(3, autoreverses: true)) {
                        pinErrorShake.toggle()
                    }
                    enteredPIN = ""
                }
            }
        }
        .font(.title2.bold())
    }

    private var createProfileSheet: some View {
        NavigationStack {
            Form {
                TextField(L10n.t("اسم الملف الشخصي", "Profile Name", lang: repo.language), text: $newName)
                Picker(L10n.t("الأيقونة", "Avatar", lang: repo.language), selection: $newAvatar) {
                    ForEach(avatarChoices, id: \.self) { icon in
                        Label(icon, systemImage: icon).tag(icon)
                    }
                }
                Toggle(L10n.t("ملف مخصص للأطفال (إخفاء محتوى البالغين)", "Kids Profile", lang: repo.language), isOn: $newIsKids)
                TextField(L10n.t("رمز حماية PIN من 4 أرقام (اختياري)", "Optional 4-Digit PIN", lang: repo.language), text: $newPIN)

                Button(L10n.t("حفظ الملف الشخصي", "Create Profile", lang: repo.language)) {
                    guard !newName.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                    repo.addProfile(
                        name: newName,
                        avatarSymbol: newAvatar,
                        accentHex: newAccent,
                        pinCode: newPIN.count == 4 ? newPIN : nil,
                        isKids: newIsKids
                    )
                    newName = ""
                    newPIN = ""
                    showCreateProfileSheet = false
                }
            }
            .navigationTitle(L10n.t("ملف شخصي جديد", "New Profile", lang: repo.language))
        }
    }
}
